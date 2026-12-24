---
title: 變更 Nutanix AHV 主機與 Prism Central IP 位址
description: 依 AHV 11.2 與 Prism Central pc.2024.3.1 官方手冊變更 AHV 主機 IP（nmcli）與 Prism Central IP（external_ip_reconfig）；不包含變更 CVM IP。
status: draft
appliesTo: [Nutanix AHV 11.2, Nutanix Prism Central pc.2024.3.1]
updated: 2026-12-24
source:
  - title: Nutanix AHV Administration Guide (AHV 11.2)
    url: https://portal.nutanix.com/page/documents/list
  - title: Nutanix Prism Central Infrastructure Guide (pc.2024.3.1)
    url: https://portal.nutanix.com/page/documents/list
tags: [nutanix, ahv, prism-central, network]
---

本頁整理兩項受手冊涵蓋的 IP 變更程序：**變更 AHV 主機 IP** 與 **變更 Prism Central IP**。

> [!IMPORTANT]
> **本頁不包含變更 CVM IP 的步驟。** 變更 CVM IP 必須停止整座 Nutanix 叢集且風險極高，手邊手冊未涵蓋該流程；若需變更 CVM IP，請務必查閱 Nutanix Support Portal 的對應 AOS 官方文件，並於作業前先聯絡 Nutanix 原廠支援確認。

## 適用範圍

- **適用**：變更單一或多台 AHV 11.2 主機的 IP／子網路遮罩／閘道／VLAN，或使用 `external_ip_reconfig` 變更單節點／多節點 Prism Central VM 的外部 IP。
- **不適用**：
  - **變更 CVM IP**（請依 Portal 的 AOS 文件並先洽原廠支援）。
  - **Nutanix Cloud Clusters（NC2）**不支援變更 Prism Central VM IP。
  - **已部署 Nutanix Kubernetes Engine（NKE）、Nutanix Kubernetes Platform（NKP）或 Nutanix Objects 的環境不可變更 Prism Central VM IP**（官方手冊明載部署後不支援變更 PC IP）。
- **變更內容**：依序將目標 AHV 主機放入維護模式、停止 Acropolis、透過 IPMI Console 以 `nmcli` 修改 `br0`／`ovs-port-br0`、重啟 `genesis` 與 `cluster start` 並退出維護模式；或於停止 PC 叢集服務後執行 `external_ip_reconfig`、重啟 PC VM、重配 CMSP 與 PE／PC 信任關係。
- **所需權限**：AHV 主機 IPMI Console `root` 權限、CVM 與 Prism Central VM 的 `nutanix` SSH 權限、Prism Element 管理員權限。
- **服務影響**：**變更 AHV 主機 IP 時，叢集內所有使用者 VM 必須全部關閉停機**，且修改期間該主機管理連線會中斷（須經由 IPMI Console 操作）；變更 Prism Central IP 期間，Prism Central 所有功能與管理介面將全程無法使用。

## 事前準備

1. **建立 IP 對照表**：列出每台受影響節點與 Prism Central 的舊 IP、新 IP、前綴長度（如 `/24`）、新閘道與新 VLAN ID；確認**所有 CVM 與 AHV 主機變更後仍位於同一子網路**。
2. **確認備援通道與新網段可通**：確認每台 AHV 主機的 **IPMI Console** 可正常登入，且交換器端已預先開通目標 VLAN 與新網段路由。
3. **執行變更前健康檢查**：先在 CVM 執行 `ncc health_checks run_all` 確認叢集無異常，並確認已排妥停機維護時段。
4. 設定範例變數（請替換為實際值）：

```bash
export NEW_AHV_IP="192.0.2.31/24"
export NEW_GW="192.0.2.1"
export NEW_VLAN="100"
```

## 執行步驟

### 情境 A：變更 AHV 主機 IP、遮罩、閘道與 VLAN

> [!WARNING]
> **以下步驟必須依序執行、不可調換**，且進出維護模式**全程必須使用 CLI，不可混用 Prism Web Console**。修改 `br0` 與 VLAN 時**務必透過 IPMI Console（或本機鍵盤螢幕）以 `root` 登入 AHV 主機操作**，不要在遠端 SSH 執行。若驗證失敗或叢集異常，**請停下來聯絡 Nutanix 原廠支援**。

1. **確認叢集容錯並關閉所有使用者 VM**：
   - 先確認叢集目前可容忍至少 1 顆節點失效（Data Resiliency 正常）；**若無法容忍單節點失效，請勿繼續**。
   - 安全關閉叢集內的**所有使用者 VM**。
2. **以 CLI 將目標 AHV 主機放入維護模式並停止 Acropolis**：SSH 登入任一 CVM，查出目標主機 IP、進入維護模式並確認狀態（若一次要變更**多台**主機，**務必先把所有目標主機逐一放入維護模式並以 `acli host.get` 確認完成，最後才執行一次 `allssh genesis stop acropolis`**，因為 Acropolis 停止後 `acli` 即無法使用）：

```bash
acli host.list
acli host.enter_maintenance_mode <Host_IP>
acli host.get <Host_IP>
```

預期結果：每台目標主機的 `acli host.get` 皆顯示 `node_state` 為 `EnteredMaintenanceMode`、`schedulable` 為 `False`。全部確認後，再執行一次指令停止全叢集 Acropolis 服務：

```bash
allssh genesis stop acropolis
```

3. **透過 IPMI Console 修改 AHV 主機 `br0`（與選用 VLAN）**：以 `root` 登入目標 AHV 主機 IPMI Console，修改 IPv4 位址與閘道並啟用連線：

```bash
nmcli con modify br0 ipv4.addresses "${NEW_AHV_IP}" ipv4.gateway "${NEW_GW}"
nmcli con up br0
```

若需一併變更主機 VLAN，設定 `ovs-port-br0` 的 access VLAN tag、檢視確認並重新啟用：

```bash
nmcli con modify ovs-port-br0 ovs-port.tag "${NEW_VLAN}" ovs-port.vlan-mode access
nmcli -f ovs-port con show ovs-port-br0
nmcli con up ovs-port-br0
```

4. 在 AHV Console 測試連通性（`ping` 新閘道、其他 CVM 與其他 AHV 主機）；若有多台主機需變更，逐台重複步驟 3–4。
5. **重啟目標節點 CVM 的 `genesis`**：登入該 AHV 主機上運行的 **CVM**（`nutanix`），重啟 `genesis` 服務讓叢集套用新主機位址：

```bash
genesis restart
```

預期結果：輸出顯示 `Stopping Genesis pids [...]` 與 `Genesis started on pids [...]`。

6. **啟動叢集服務、退出維護模式並確認新位址**：
   - 在任一 CVM 啟動叢集服務（重啟 Acropolis）並確認 `acli host.list` 已顯示更新後的新 IP：

```bash
cluster start
acli host.list
```

   - 使用更新後的新 IP 退出維護模式並確認狀態恢復（若一次變更多台主機，**每台主機皆須逐一退出維護模式並確認**）：

```bash
acli host.exit_maintenance_mode <New_Host_IP>
acli host.get <New_Host_IP>
```

預期結果：`acli host.get` 顯示 `node_state` 為 `kAcropolisNormal`（或 `AcropolisNormal`）且 `schedulable` 為 `True`。

   - 登入**非原維護節點**的另一台 CVM，確認 `Hypervisor Address` 已更新為新 IP：

```bash
ncli host list
```

   - 確認全部正常後，重新開啟所有使用者 VM。

---

### 情境 B：變更 Prism Central VM IP（`external_ip_reconfig`）

> [!CAUTION]
> **Nutanix Cloud Clusters（NC2）**以及已部署 **NKE、NKP 或 Objects** 的環境，官方不支援變更 Prism Central IP，請勿執行本節步驟。

1. **事前檢查並停止 Prism Central 叢集服務**（在 PC 仍使用舊 IP 時執行）：
   - 安排 Prism Central 停機維護視窗並備妥新舊 IP 對照表；若同時需要變更承載 PC 的 AOS 叢集之 CVM／主機 IP，**必須先改完 AOS 叢集 IP**。
   - SSH（`nutanix`）登入任一 PC VM（單機 PC 亦適用），確認狀態與 NCC 健康檢查正常後停止 PC 叢集服務：

```bash
cluster status
ncc health_checks run_all
cluster stop
```

預期結果：等待輸出顯示除 `Zeus` 與 `Scavenger` 以外的所有服務皆為 `DOWN` 後才可繼續。

2. **執行 `external_ip_reconfig`**：在 PC VM 執行官方重配腳本，依提示輸入新的子網路遮罩、閘道與外部 IP：

```bash
external_ip_reconfig
```

   - 成功會顯示 `External IP reconfig finished successfully. Restart all the CVMs and start the cluster.`（官方註明：此處指的是**重啟 Prism Central VMs**，而非 AOS 的 CVMs）。
   - 若顯示 `External IP reconfig Failed`，**立刻停下來**並檢查日誌 `cat ~/data/logs/ip_reconfig.log`，聯絡 Nutanix 原廠支援排查。
3. **（僅限 AHV Managed Network 且跨新 IP 範圍時執行）調整網卡與 IP Pool**：
   - 若 PC VM 位於 AHV **unmanaged network**、ESXi 叢集，或新 IP 仍在同一 IP 範圍內，**跳過本步驟**直接執行步驟 4。
   - 若位於 AHV **managed network（啟用 IPAM）且跨 IP 範圍**，**先不要啟動 PC VM**（官方明載僅支援 **VLAN Basic subnet**，不可用於 Network Controller-based Advanced VLAN Subnet）：SSH 登入承載 PC 的 AOS 叢集任一 CVM，更新 PC VM 網卡 IP（將變數換為實際名稱、MAC 與新 IP）：

```bash
acli vm.nic_update <pc-vm-name> <pc-vm-mac> request_ip=true ip=<pc-vm-ip>
```

   - 接著登入該 AOS 叢集的 Prism Element Web Console → **VM > Table** 查出 PC VM 連接的網路名稱，再至 **Settings > Network Configuration** 編輯對應網路的 **IP Address Pools**，調整 IP 範圍以涵蓋新的 PC IP。
4. **重啟每台 PC VM、驗證新 IP 並啟動服務**：
   - 透過承載叢集重啟所有 PC VM（或單台 PC VM）；開機完成後逐台 SSH 登入驗證新 IP，再於任一 PC VM 啟動叢集服務：

```bash
python cluster/bin/external_ip_reconfig_verify.py
cluster start
```

5. **重新設定 Microservices Infrastructure（CMSP）與 PE／PC 信任關係**：
   - **必須以 `nutanix` 帳號登入**控制平面 PC VM 執行以下指令（`pc.2024.3` 起已內建 `mspserviceregistry-cli`，不需另行下載），完成 CMSP IP 重配並查詢 PC Cluster UUID：

```bash
PYTHONPATH="$HOME/cluster/bin" "${HOME%/*}/docker/msp_controller/bootstrap/msp_tools/cmsp-scripts/cmsp_ip_reconfig"
ncli cluster info
```

   - SSH 登入每一座已納管 Prism Element 叢集的 CVM 重建信任關係。若為 **Scale-out Prism Central（具備 Cluster VIP）**，執行：

```bash
python bin/update_zeus_trustsetup.py --cluster_uuid=<cluster-uuid> --cluster_vip=<cluster-vip> --cluster_fqdn=<prism-central-fqdn> --service_vm_ip_list=<comma-separated-pcvm-ips>
```

   - 若為 **單台 Prism Central VM（無 Cluster VIP）**：請依 *Prism Central Infrastructure Guide*「Reconfiguring Microservices Infrastructure and Trust Communications」同一節程序處理，或聯絡 Nutanix 原廠支援協助。
6. **確認註冊狀態與 Microservices 健康**：
   - 登入每座已納管 Prism Element Web Console 首頁，確認 **Prism Central Registration** 顯示 `OK`（重開後可能需等數分鐘）。
   - 在 PC VM 執行健康檢查確認 Microservices Infrastructure 正常：

```bash
mspctl cluster health prism-central
```

## 驗證

1. **AHV 主機驗證**：於 AHV 主機確認可 `ping` 通閘道與其他節點，並於非維護節點的 CVM 確認主機位址、排程狀態與叢集服務皆正常：

```bash
acli host.list
ncli host list
cluster status
```

預期結果：`acli host.list` 與 `ncli host list` 皆顯示更新後的 AHV 主機 IP，主機已退出維護模式，所有 CVM 服務為 `UP`，且所有使用者 VM 均已正常啟動。

2. **Prism Central 驗證**：使用新 IP 開啟 `https://<NEW-PC-IP>:9440` 登入 Prism Central，確認各 Prism Element 首頁 **Prism Central Registration** 為 `OK`，且 `mspctl cluster health prism-central` 回報健康。

## 復原

- **AHV 主機**：若修改完 `br0`／`ovs-port-br0` 即發現新網段不通，直接在同一個 IPMI Console 視窗用相同的 `nmcli con modify` 指令將 `br0` 改回「事前準備」記錄的舊 IP 與舊閘道並執行 `nmcli con up br0`；**若先前曾變更 VLAN，也須對 `ovs-port-br0` 改回舊 VLAN tag 並執行 `nmcli con up ovs-port-br0`**。接著執行 `genesis restart`，並**完整走完情境 A 步驟 6**（`cluster start` → `acli host.list` → 逐台 `acli host.exit_maintenance_mode` 與 `acli host.get` → 另一台 CVM `ncli host list` → 重開使用者 VM）。
- **Prism Central**：若 `external_ip_reconfig` 失敗或重啟後異常，保留 `~/data/logs/ip_reconfig.log` 並聯絡 Nutanix 原廠支援處理，切勿反覆強行重跑。

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| 修改 `br0` 後無法連到閘道或其他節點 | 檢查 `nmcli -f ovs-port con show ovs-port-br0` 的 VLAN tag 是否與交換器埠一致，以及新 IP 是否仍在 CVM 同一子網路 |
| `external_ip_reconfig` 報 `Failed` | 執行 `cat ~/data/logs/ip_reconfig.log` 查明失敗步驟，停手並提供日誌給 Nutanix Support |
| 需要連 CVM IP 一起變更 | 不可沿用本頁流程；變更 CVM IP 需停整個叢集，請依 Portal 的 AOS 官方文件並先向原廠確認 |
