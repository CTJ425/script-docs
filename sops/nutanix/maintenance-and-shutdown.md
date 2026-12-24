---
title: Nutanix 單節點維護模式與整座叢集關機／開機
description: 依 AHV 11.2 官方手冊執行單節點進出維護模式（Web 或 CLI 擇一），以及整座 AHV 叢集的安全關機與開機順序。
status: draft
appliesTo: [Nutanix AHV 11.2, Nutanix AOS 7.x, Nutanix Prism Element 7.6]
updated: 2026-12-24
source:
  - title: Nutanix AHV Administration Guide (AHV 11.2)
    url: https://portal.nutanix.com/page/documents/list
  - title: Nutanix Cluster Check (NCC) Guide (NCC 6.0.0)
    url: https://portal.nutanix.com/page/documents/list
tags: [nutanix, ahv, maintenance, shutdown]
---

Nutanix 單節點維護與整座叢集關機各有嚴格順序。進出維護模式務必**全程只用同一介面（Web 或 CLI 擇一，不可混用）**；整座叢集關機前則必須先確認所有客體 VM 與上層產品服務已關機，只剩 CVM 後才停止叢集。

## 適用範圍

- **適用**：多節點 Nutanix AHV 叢集，執行單節點維護（更換硬體、調整網路）或計畫性整座叢集關機／開機。
- **不適用**：**單節點叢集不可將 CVM 與 AHV 主機放入維護模式**（官方明載應直接先關閉所有使用者 VM 後再執行維護）。
- **變更內容**：將單一 AHV 節點移入／移出維護模式，或依序停止所有 VM、停止叢集服務、關閉 CVM 與實體主機，維護完後反向開機。
- **所需權限**：Prism Element 管理員權限、CVM SSH（`nutanix`）與各節點 IPMI 電源管理權限。
- **服務影響**：RF2 叢集同一時間**最多只能關閉 1 顆節點**（若需關 2 顆以上必須改關整座叢集）；帶 CPU／PCI passthrough、主機關聯（pinned）或 RF1 的不可遷移 VM 在進維護模式時會被關機。

## 事前準備

1. **確認資料彈性與健康狀態**：SSH 登入任一 CVM 執行完整健康檢查並解決所有 `FAIL`／`ERROR`：

```bash
ncc health_checks run_all
```

> [!CAUTION]
> 若叢集出現**加密憑證過期**或**外部 KMS 無法連線**的告警，**整座叢集關機前務必先排除**，否則重開機後可能導致叢集資料遺失。

2. 確認手邊具備所有節點的 **IPMI 管理存取權限**（整座關機／開機需要透過 IPMI 控制電源）。
3. 記錄所有節點的 CVM IP 與 Hypervisor IP：

```bash
ncli host ls
acli host.list
```

## 執行步驟

### 情境 A：單節點進出維護模式

> [!WARNING]
> **進入與退出維護模式必須使用同一種方式。** 用 Prism Web Console 進就必須用 Web Console 出；用 CLI 進就必須用 CLI 出。官方手冊明載混用 Web 與 CLI 會破壞維護工作流程，影響後續升級與 CVM 服務恢復。

#### 方式 1：使用 Prism Element Web Console（官方建議；需要單節點關機時請用此方式）

1. 登入 Prism Element，切換至 **Hardware** → **Table** → **Host**。
2. 選取目標節點，點選 **Enter Maintenance Mode**；若有不可線上遷移的 VM，先點選 **View these VMs** 確認清單，勾選 **Power-off VMs that can not migrate** 後確認進入。
3. 等待節點完成 VM 遷移——**進入維護模式時系統會自動關閉該節點的 CVM**。
4. **（若需關閉單一節點電源）**：待節點成功進入維護模式且 CVM 已關機後，透過 SSH（`root`）登入該 AHV 主機執行安全關機：

```bash
shutdown -h now
```

5. 維護完成後，若先前已關閉主機電源，**務必先透過 IPMI 或實體電源鍵將主機開機**並等待主機與 CVM 自動啟動就緒，再回到 **Hardware > Table > Host** 選取該節點，點選 **Exit Maintenance Mode** 恢復排程與 CVM 服務。

#### 方式 2：使用 CLI（主機與 CVM 皆進入維護模式）

1. SSH 登入**非目標節點**的 CVM，將目標 AHV 主機放入維護模式並確認狀態（把 `<hypervisor-ip>` 換成目標主機 IP；加上 `non_migratable_vm_action=acpi_shutdown` 才會自動關閉不可遷移 VM，預設 `block` 會擋下）：

```bash
acli host.enter_maintenance_mode <hypervisor-ip> wait=true non_migratable_vm_action=acpi_shutdown
acli host.get <hypervisor-ip>
```

預期結果：`acli host.get` 顯示 `node_state` 為 `EnteredMaintenanceMode`、`schedulable` 為 `False`。

2. 再次確認叢集目前可容忍單節點失效後，查詢目標節點的 host ID 並將該節點的 **CVM** 放入維護模式：

```bash
svmips -d
ncli host edit id=<host-ID> enable-maintenance-mode=true
```

3. SSH 登入該目標節點的 CVM，確認只剩下 `Genesis`、`Scavenger`、`Xmount`、`Zookeeper` 四個服務運行（**若出現其他服務仍在運行，立刻停止操作並排查**）：

```bash
genesis status | grep -v "\[\]"
```

4. 維護完畢後，依**相反順序**退出維護模式（先退出 CVM，再退出 AHV 主機）：
   - 從**另一台** CVM 退出該 CVM 的維護模式並確認所有服務恢復 `UP`：

```bash
ncli host edit id=<host-ID> enable-maintenance-mode=false
cluster status | grep -v UP
```

   - 將 AHV 主機退出維護模式並確認狀態恢復（`node_state` 為 `AcropolisNormal`／`kAcropolisNormal`、`schedulable` 為 `True`）：

```bash
acli host.exit_maintenance_mode <hypervisor-ip>
acli host.get <hypervisor-ip>
```

---

### 情境 B：整座 AHV 叢集關機與開機順序

#### 整座叢集關機

> [!IMPORTANT]
> 若關機目的是將叢集實體搬遷至**不同網路子網路**，**必須事前聯絡 Nutanix 原廠支援完成前置準備**，不可直接關機搬遷。

1. 先處理同步複寫（若有設定 DR）與上層產品服務：
   - **主要叢集（Primary Cluster）**：**先**執行受保護實體的跨叢集即時遷移（cross-cluster live migration），遷移完成後**再**於原主要叢集暫停或停用同步複寫。
   - **復原叢集（Recovery Cluster）**：**先**暫停或停用同步複寫，避免主要叢集上的 VM 發生凍結（freeze）問題。
   - 依各產品手冊關閉建置於叢集上的 Nutanix 產品與服務 VM（例如 Nutanix Files FSVM）。
2. 從客體作業系統內安全關閉所有使用者 VM，並在 CVM 確認**所有使用者 VM 均已關機（只剩 CVM 運行）**：

```bash
acli vm.list power_state=on
```

預期結果：不再列出任何開機中的使用者 VM。

3. 停止整個 Nutanix 叢集並確認狀態為 `stop`：

```bash
cluster stop
cluster status
```

預期結果：`cluster status` 顯示 `The state of the cluster: stop`（註：`Zeus`、`Scavenger`、`Xmount`、`VIPMonitor`、`IkatProxy` 等系統服務維持 `UP` 屬正常現象）。

4. 逐一 SSH 登入**每一台 CVM** 執行關機，並 `ping` 每個 CVM IP 確認全數關閉：

```bash
sudo shutdown -P now
```

5. 登入每一台節點的 **IPMI Web Console**，執行有序關機（例如 **Remote Control > Power Control > Power Off Server - Orderly Shutdown**，實際選單依硬體世代略有不同），再 `ping` 每個 AHV 主機 IP 確認全數關機。

#### 整座叢集開機

1. 按下各節點實體電源鍵或透過各節點 **IPMI Web Console** 啟動所有節點電源，確認所有節點已通電開機。
2. 最後一台節點開機後**等待約 5 分鐘**，讓所有 AHV 主機與 CVM 自動啟動就緒。
3. SSH 登入任一台 CVM，啟動叢集服務並確認全部服務為 `UP`：

```bash
cluster start
cluster status
```

4. 依官方手冊順序，**先啟動使用者客體 VM**，接著再依各產品文件**啟動 AOS 功能與 Nutanix 產品服務 VM**（例如 FSVMs）。

## 驗證

1. 確認所有節點與叢集服務皆為 `UP`：

```bash
cluster status
acli host.list
```

預期結果：所有 CVM 服務皆顯示 `UP`，且沒有節點仍停留在不可排程（unschedulable／maintenance）狀態。

2. 執行健康檢查確認資料彈性完全恢復：

```bash
ncc health_checks run_all
```

預期結果：檢查結果為 `PASS`／`INFO`，且 Prism Element 首頁 **Data Resiliency Status** 顯示正常（OK）。

## 復原

- 若單節點進入維護模式時因不可遷移 VM 而卡在 `entering maintenance mode`，先手動關閉或遷移該 VM，或改用同一介面退出維護模式。
- 若整座叢集剛執行完 `cluster stop` 尚未關閉 CVM 就決定取消維護，直接執行 `cluster start` 即可恢復叢集運作。

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| 混用 Web 與 CLI 進出維護模式後 CVM 服務未拉起 | 屬官方禁止操作，依該節點原本進入維護模式的方式重新確認狀態，若卡住請聯絡 Nutanix Support |
| `acli host.enter_maintenance_mode` 無法完成 | 檢查是否有設為 `block` 擋下的不可遷移 VM（passthrough、affinity、RF1），先關閉該 VM 或改帶 `non_migratable_vm_action=acpi_shutdown` |
| `cluster stop` 後仍有幾個服務顯示 `UP` | `Zeus`、`Scavenger`、`Xmount`、`VIPMonitor`、`IkatProxy` 原本就會在 stop 後保持 `UP`，只要看到 `The state of the cluster: stop` 即為成功 |
