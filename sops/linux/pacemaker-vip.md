---
title: 建置 Pacemaker 雙節點 VIP 高可用叢集
description: 在 RHEL 9 家族雙節點環境以 pcs、Corosync 與 Pacemaker 建置含 IPMI fencing 的虛擬 IP（VIP）高可用叢集。
status: draft
appliesTo: [RHEL 9, Rocky Linux 9, AlmaLinux 9, Pacemaker 2.1, pcs 0.11]
updated: 2026-12-24
source:
  - title: RHEL 9 Creating a Red Hat High-Availability cluster with Pacemaker
    url: https://docs.redhat.com/en/documentation/red_hat_enterprise_linux/9/html/configuring_and_managing_high_availability_clusters/assembly_creating-high-availability-cluster-configuring-and-managing-high-availability-clusters
  - title: RHEL 9 Configuring fencing in a Red Hat High Availability cluster
    url: https://docs.redhat.com/en/documentation/red_hat_enterprise_linux/9/html/configuring_and_managing_high_availability_clusters/assembly_configuring-fencing-configuring-and-managing-high-availability-clusters
  - title: ClusterLabs Clusters from Scratch 2.1 (Active/Passive)
    url: https://clusterlabs.org/projects/pacemaker/doc/2.1/Clusters_from_Scratch/html/active-passive.html
  - title: ClusterLabs Clusters from Scratch 2.1 (Fencing)
    url: https://clusterlabs.org/projects/pacemaker/doc/2.1/Clusters_from_Scratch/html/fencing.html
tags: [linux, rhel, ha, pacemaker, corosync, pcs]
---

這份 SOP 使用 `pcs` 在兩台 RHEL 9 家族主機上建立 Corosync＋Pacemaker 叢集，設定 IPMI fencing（STONITH）並納管單一虛擬 IP（VIP）。**正式環境不可關閉 STONITH 或忽略 quorum**，否則心跳中斷時會發生 split-brain，導致兩節點同時搶佔同一個 VIP 或寫壞共享資料。

## 適用範圍

- **適用**：兩台同網段的 RHEL 9 家族主機，具備可透過 IPMI 遠端重啟的帶外管理介面（BMC／iDRAC／iLO），需要單一故障轉移 VIP。
- **不適用**：沒有任何可用 fencing 裝置的正式環境，或需要三節點以上仲裁（`corosync-qdevice`）與共享儲存／NFS 資源的架構。
- **變更內容**：啟用 HA 套件庫並安裝 `pcs`、`pacemaker` 與 `fence-agents-ipmilan`，開啟 `high-availability` 防火牆規則，建立叢集、STONITH 裝置與 `IPaddr2` 資源。
- **所需權限**：兩節點皆需 `root` 或 `sudo`；另需兩台主機 BMC 的管理帳號密碼。
- **服務影響**：建立叢集不影響現有服務；最後的**選用 fencing 實測**會強制重啟目標節點，務必在維護時段執行。

## 事前準備

1. 兩節點完成時間同步（見 [設定 chrony 時間同步](./chrony.md)），並能透過 DNS 或 `/etc/hosts` 互相解析主機名。
2. 取得一個**與節點同網段、未被使用且排除於 DHCP 之外**的 VIP。
3. 確認兩節點都能連線至對方 BMC 的 IPMI 介面（UDP 623）。
4. 在兩節點設定變數，把範例值換成實際環境（以下以 `node1` 為主要操作節點）：

```bash
export CLUSTER_NAME="ha-vip"
export NODE1="node1.example.com"
export NODE2="node2.example.com"
export NODE1_BMC="198.51.100.11"
export NODE2_BMC="198.51.100.12"
export BMC_USER="ipmi-admin"
export VIP_ADDR="192.0.2.50"
export VIP_CIDR="24"
```

## 執行步驟

### 1. 啟用 HA 套件庫並安裝套件（兩節點皆執行）

- **RHEL 9**（需有效 High Availability Add-On 訂閱）：

```bash
subscription-manager repos --enable=rhel-9-for-x86_64-highavailability-rpms
dnf install -y pcs pacemaker fence-agents-ipmilan
```

- **Rocky Linux 9 / AlmaLinux 9**：

```bash
dnf config-manager --set-enabled highavailability
dnf install -y pcs pacemaker fence-agents-ipmilan
```

### 2. 開啟防火牆、設定 `hacluster` 密碼並啟動 `pcsd`（兩節點皆執行）

```bash
firewall-cmd --permanent --add-service=high-availability
firewall-cmd --reload
passwd hacluster
systemctl enable --now pcsd.service
```

兩節點的 `hacluster` 請設定相同的強密碼（避免使用字典字詞）。

### 3. 驗證節點並建立叢集（僅在 `node1` 執行）

`pcs cluster setup` 在雙節點環境會自動於 Corosync 啟用 `two_node: 1`（同時隱含 `wait_for_all`，確保啟動時兩節點先見過面才接管資源）。

```bash
pcs host auth "${NODE1}" "${NODE2}" -u hacluster
pcs cluster setup "${CLUSTER_NAME}" "${NODE1}" "${NODE2}" --start --enable
```

預期結果：`pcs host auth` 應顯示兩節點皆為 `Authorized`，`pcs cluster setup` 結束後叢集與 `corosync`／`pacemaker` 皆已啟動。

### 4. 設定 IPMI Fencing（僅在 `node1` 執行）

> [!WARNING]
> 以下指令會透過 `read -rs` 互動讀入 BMC 密碼，避免密碼留在 shell 歷史紀錄；但以命令列參數傳遞時仍會短暫出現在程序列表（`ps`），且 `pcs stonith create` 會將密碼寫入 Pacemaker 叢集組態（CIB）。請嚴格控管叢集管理權限，並使用僅具電源控制權限的專屬 BMC 帳號。若兩台主機的 BMC 密碼不同，請分別讀入不同變數（例如 `BMC_PASS1`、`BMC_PASS2`）。

先查看該 agent 參數並用 `-P`（IPMI v2.0 lanplus，與下方 `lanplus=1` 一致）測試 `status` 連線（不會重啟主機）：

```bash
pcs stonith describe fence_ipmilan
read -rs -p "BMC password: " BMC_PASS; echo
fence_ipmilan -P -a "${NODE1_BMC}" -l "${BMC_USER}" -p "${BMC_PASS}" -o status
fence_ipmilan -P -a "${NODE2_BMC}" -l "${BMC_USER}" -p "${BMC_PASS}" -o status
```

兩台皆回報電源狀態正常後，分別為兩節點建立 STONITH 裝置並清掉環境變數。為避免雙節點斷線時互相重啟（fencing race），在 `fence-node1` 加上 `pcmk_delay_base=15s`：當兩節點失聯時，`${NODE2}` 會等 15 秒才對 `${NODE1}` 動手，`${NODE1}` 則立即重啟 `${NODE2}`，確保 `${NODE1}` 留下運作：

```bash
pcs stonith create fence-node1 fence_ipmilan \
  pcmk_host_list="${NODE1}" ip="${NODE1_BMC}" \
  username="${BMC_USER}" password="${BMC_PASS}" lanplus=1 \
  pcmk_delay_base=15s

pcs stonith create fence-node2 fence_ipmilan \
  pcmk_host_list="${NODE2}" ip="${NODE2_BMC}" \
  username="${BMC_USER}" password="${BMC_PASS}" lanplus=1

unset BMC_PASS
```

### 5. 建立 VIP 資源（僅在 `node1` 執行）

> [!NOTE]
> `cidr_netmask` 應填與該網段一致的遮罩長度（例如 `24`），而非一律填 `32`，以便系統正確選用來源介面與路由。若主機有多張網卡在同一網段，可加上 `nic=<iface>` 明確指定介面。

```bash
pcs resource create cluster-vip ocf:heartbeat:IPaddr2 \
  ip="${VIP_ADDR}" cidr_netmask="${VIP_CIDR}" \
  op monitor interval=30s
```

## 驗證

### 1. 檢查叢集與資源狀態

```bash
pcs status
```

預期結果：兩節點皆為 `Online`，`fence-node1`、`fence-node2` 與 `cluster-vip` 皆為 `Started`，且沒有 `stonith-enabled=false` 或失敗告警。

在目前持有 `cluster-vip` 的節點確認 IP 已掛上，並從同網段另一台主機確認可 `ping` 通 `${VIP_ADDR}`：

```bash
ip addr show | grep "${VIP_ADDR}"
```

### 2. 用 standby 測試 VIP 切換（不中斷節點）

> [!NOTE]
> `pcs node standby` **只會驗證 VIP 資源的正常搬移，不會測試到 fencing**。

假設 `cluster-vip` 目前在 `${NODE1}` 上，將其設為 standby 觀察漂移，再恢復上線：

```bash
pcs node standby "${NODE1}"
pcs status
pcs node unstandby "${NODE1}"
```

預期結果：`cluster-vip` 應立即切換至 `${NODE2}`，同網段主機 `ping "${VIP_ADDR}"` 短暫中斷後恢復；`unstandby` 後 `${NODE1}` 回到 `Online`。

### 3. 驗證 Fencing 機制（選用，會重啟節點）

> [!CAUTION]
> `pcs stonith fence` 會透過 BMC **強制重啟**目標節點。僅於維護時段、確認該節點沒有未保護的作業時執行。

```bash
pcs stonith fence "${NODE2}"
```

預期結果：`${NODE2}` 透過 IPMI 強制重啟並於開機後自動重新加入叢集；因驗證 2 執行 `unstandby` 後預設 `resource-stickiness=1` 不會把 VIP 搬回，此時 `cluster-vip` 在 `${NODE2}` 上，fencing 觸發後 `cluster-vip` 會切換回 `${NODE1}` 運作。

## 復原

> [!WARNING]
> 銷毀叢集會立即移除 VIP 並停止所有叢集管理資源，請先確認沒有服務依賴 `${VIP_ADDR}`。

1. 在 `node1` 移除資源並銷毀兩節點的叢集設定：

```bash
pcs resource delete cluster-vip
pcs stonith delete fence-node1
pcs stonith delete fence-node2
pcs cluster destroy --all
```

2. 在兩節點停用 `pcsd` 並移除防火牆規則：

```bash
systemctl disable --now pcsd.service
firewall-cmd --permanent --remove-service=high-availability
firewall-cmd --reload
```

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| 資源停在 `Stopped` 且不啟動 | 多半是 STONITH 未設定或 fence 裝置失敗；不要關閉 STONITH，先看 `pcs status` 與 `pcs stonith status` |
| `fence_ipmilan` 連線失敗 | 確認 BMC 已啟用 IPMI over LAN、UDP 623 暢通，必要時確認是否需移除或保留 `lanplus=1` |
| 兩節點同時重開機後，先起機的單一節點沒有自動拉起資源 | 雙節點 `wait_for_all` 會在兩台都重開時等另一台出現才接管，避免腦裂；確認另一台是否正常連線 |
| 兩個節點互控失敗或同時失聯 | 檢查 Corosync 網路連線、時間同步與 `journalctl -u corosync -u pacemaker` |
