---
title: 設定 Linux NIC Bonding（nmcli）
description: 使用 NetworkManager 的 nmcli 在 RHEL 9 家族主機建立網路介面 Bonding，提供容錯或頻寬彙總。
status: draft
appliesTo: [RHEL 9.4+, Rocky Linux 9.4+, AlmaLinux 9.4+, NetworkManager]
updated: 2026-12-24
source:
  - title: RHEL 9 Configuring a network bond
    url: https://docs.redhat.com/en/documentation/red_hat_enterprise_linux/9/html/configuring_and_managing_networking/configuring-network-bonding_configuring-and-managing-networking
tags: [linux, rhel, network, bonding, nmcli]
---

NIC Bonding 將多張實體網卡結合成單一邏輯介面（controller），提供容錯備援或頻寬彙總。RHEL 9 已棄用舊版 `ifcfg` 腳本、`modprobe.d` 模組設定與 NIC teaming（`teamd`），改由 `NetworkManager` 與 `nmcli` 統一管理。

## 適用範圍

- **適用**：RHEL 9 家族主機，具備兩張以上實體（或虛擬）網卡，需建立容錯或彙總介面。
- **不適用**：無本機 Console 或帶外管理（IPMI／iDRAC／iLO／虛擬機主控台）卻直接透過 SSH 變更現行管理網卡的情境。
- **變更內容**：建立 `bond0` controller 連線與兩個 port 連線，並停用原本的單卡連線設定檔。
- **所需權限**：`root` 或具 `sudo` 權限的帳號。
- **服務影響**：切換網卡連線時會短暫中斷網路；若設定錯誤會導致遠端失聯。

### Bonding 模式與交換器需求對照

| 模式 | 名稱 | 行為摘要 | 交換器端需求 |
| --- | --- | --- | --- |
| `0` | `balance-rr` | 輪詢分送封包（容易亂序） | 需靜態 EtherChannel（非 LACP） |
| `1` | `active-backup` | 單卡運作、其餘待命容錯（本篇主線） | 不需要交換器設定 |
| `2` | `balance-xor` | 依雜湊規則分送封包 | 需靜態 EtherChannel（非 LACP） |
| `3` | `broadcast` | 所有介面同時傳送相同封包 | 需靜態 EtherChannel（非 LACP） |
| `4` | `802.3ad` | 動態鏈路彙總（LACP），需同速同雙工 | 需設定 LACP（802.3ad） |
| `5` | `balance-tlb` | 出站依負載分流，進站由單卡接收 | 不需要交換器設定 |
| `6` | `balance-alb` | 透過 ARP 改寫來源 MAC 達進出站分流 | 不需要交換器設定（部分虛擬交換器不支援） |

## 事前準備

> [!CAUTION]
> 調整網路介面可能立刻中斷 SSH 連線。請先確認可透過本機 Console、BMC（IPMI／iDRAC／iLO）或虛擬機主控台登入主機，再開始操作。

1. 查看目前裝置與連線名稱，記下要納入 bonding 的兩張網卡名稱與原本的連線名稱（復原會用到）：

```bash
nmcli device status
nmcli connection show
```

2. 若選用 `802.3ad`（模式 4），先請網路管理者在交換器對應埠啟用 LACP。
3. 設定變數，把範例值換成實際介面名稱與網路參數（若第二張網卡原本沒有既有的連線設定檔，後續略過 `OLD_CON2` 相關指令即可）：

```bash
export BOND_NAME="bond0"
export NIC1="enp1s0"
export NIC2="enp2s0"
export OLD_CON1="enp1s0"
export OLD_CON2="enp2s0"
export BOND_IP="192.0.2.20/24"
export BOND_GW="192.0.2.1"
export BOND_DNS="192.0.2.10"
```

## 執行步驟

### 1. 建立 Bond controller 連線

預設使用不需交換器設定的 `active-backup`，並開啟 `miimon=100`（每 100 ms 偵測鏈路狀態）：

```bash
nmcli connection add type bond con-name "${BOND_NAME}" ifname "${BOND_NAME}" \
  bond.options "mode=active-backup,miimon=100"
```

若交換器已設定 LACP（802.3ad），改執行以下指令取代上面那行：

```bash
nmcli connection add type bond con-name "${BOND_NAME}" ifname "${BOND_NAME}" \
  bond.options "mode=802.3ad,miimon=100,xmit_hash_policy=layer3+4"
```

### 2. 設定 Bond 的 IPv4 位址與閘道

```bash
nmcli connection modify "${BOND_NAME}" \
  ipv4.addresses "${BOND_IP}" \
  ipv4.gateway "${BOND_GW}" \
  ipv4.dns "${BOND_DNS}" \
  ipv4.method manual
```

若改用 DHCP，將上面改為 `nmcli connection modify "${BOND_NAME}" ipv4.method auto`。若不使用 IPv6，可加上 `ipv6.method disabled`。

### 3. 將兩張實體網卡加入為 Bond port

```bash
nmcli connection add type ethernet port-type bond \
  con-name "${BOND_NAME}-port1" ifname "${NIC1}" controller "${BOND_NAME}"

nmcli connection add type ethernet port-type bond \
  con-name "${BOND_NAME}-port2" ifname "${NIC2}" controller "${BOND_NAME}"
```

### 4. 停用既有單卡連線並啟用 Bond

> [!WARNING]
> 停用原有連線並啟用 `${BOND_NAME}` 的瞬間網路會中斷；若走 SSH 操作，連線一斷後續指令不保證會執行。**以下步驟請務必在 Console 執行。**

避免開機時舊設定檔與 Bond port 互搶網卡，先停用原本連線的自動啟動（若第二張網卡無既有連線檔則略過 `OLD_CON2`），設定啟用 Bond 時一併自動啟用全部 port（`connection.autoconnect-ports 1`），再啟用 Bond：

```bash
nmcli connection modify "${OLD_CON1}" connection.autoconnect no
nmcli connection modify "${OLD_CON2}" connection.autoconnect no
nmcli connection down "${OLD_CON1}" || true
nmcli connection down "${OLD_CON2}" || true
nmcli connection modify "${BOND_NAME}" connection.autoconnect-ports 1
nmcli connection up "${BOND_NAME}"
```

預期結果：`nmcli` 回報 `${BOND_NAME}` 與兩個 port 連線已成功啟用。

## 驗證

1. 檢查 NetworkManager 連線與介面位址：

```bash
nmcli connection show --active
ip addr show "${BOND_NAME}"
```

預期結果：`${BOND_NAME}`、`${BOND_NAME}-port1` 與 `${BOND_NAME}-port2` 皆為啟用狀態，且 `${BOND_NAME}` 持有 `${BOND_IP}`。

2. 查看核心 bonding 驅動狀態：

```bash
cat "/proc/net/bonding/${BOND_NAME}"
```

預期結果：`Bonding Mode` 顯示所選模式，`MII Status` 為 `up`，兩張實體介面皆列在 `Slave Interface` 下且 `MII Status: up`。若使用 `active-backup`，會標示其中一張為 `Currently Active Slave`；若使用 `802.3ad`，應同時確認 `802.3ad info` 中 `Partner Mac Address` 非全零，代表已與交換器完成 LACP 協商。

3. 容錯切換測試（建議在維護時段與 Console 下操作）：

從另一台主機持續 `ping` `${BOND_IP}`，拔除目前使用中網卡的網路線（或在交換器 shutdown 該埠），再檢查 `/proc/net/bonding/${BOND_NAME}`：

預期結果：`Currently Active Slave` 應自動切換到另一張正常網卡，`ping` 最多遺失少數封包後恢復連線；插回網路線後該介面狀態回到 `MII Status: up`。

## 復原

> [!WARNING]
> 復原同樣會短暫中斷網路，請在 Console 執行。此處假設「事前準備」記下的 `${OLD_CON1}`（及若有使用的 `${OLD_CON2}`）尚未刪除；若第二張網卡原本無設定檔則略過 `OLD_CON2`。

```bash
nmcli connection down "${BOND_NAME}" || true
nmcli connection delete "${BOND_NAME}-port1" "${BOND_NAME}-port2" "${BOND_NAME}"
nmcli connection modify "${OLD_CON1}" connection.autoconnect yes
nmcli connection modify "${OLD_CON2}" connection.autoconnect yes
nmcli connection up "${OLD_CON1}"
```

確認 `ip addr show "${NIC1}"` 已取回原本位址且對外連線正常。

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| 選用 `802.3ad` 但封包不通或 `Partner Mac Address` 為全零 | 確認交換器對應埠已啟用 LACP，且兩張網卡速率與雙工模式一致（`ethtool <nic>`） |
| 虛擬機（如 ESXi）用 `balance-alb` 無法連線 | 虛擬交換器預設封鎖偽造來源 MAC，請改用 `active-backup` 或在虛擬化層處理備援 |
| 重開機後 Bond 沒起來或 IP 跑回舊網卡 | 檢查 `nmcli -f NAME,AUTOCONNECT connection show`，確認舊連線的 `AUTOCONNECT` 為 `no` |
| 需要兩組以上 Bonding | 直接用 `nmcli` 再建立 `bond1` 與其 port 即可，各組可獨立設定不同模式，不需改 `/etc/modprobe.d/` |
| RHEL 9.0–9.3 執行 `nmcli` 報不支援 `port-type`／`controller` | `port-type`、`controller` 與 `connection.autoconnect-ports` 自 RHEL 9.4 起引入；舊版改用 `slave-type bond`、`master "${BOND_NAME}"` 與 `connection.autoconnect-slaves 1` |
