---
title: 使用 Nutanix Move 從 VMware ESXi 遷移虛擬機至 AHV
description: 依 Nutanix Move 6.2 官方手冊整理從 VMware ESXi 遷移 VM 至 Nutanix AHV 的前置條件、VirtIO 驅動、快照與 CBT 注意事項、Cutover 切換與回復處理。
status: draft
appliesTo: [Nutanix Move 6.2, Nutanix AHV 11.2, VMware ESXi]
updated: 2026-12-24
source:
  - title: Nutanix Move User Guide (Move 6.2)
    url: https://portal.nutanix.com/page/documents/list
tags: [nutanix, move, migration, vmware, ahv]
---

Nutanix Move 用於將虛擬機從 VMware ESXi 增量複製並最小停機切換（Cutover）至 Nutanix AHV。遷移前必須確認客體作業系統受支援、備妥 VirtIO 驅動，並避免備份軟體在遷移期間干擾 VMware 快照與 CBT。

## 適用範圍

- **適用**：將執行受支援客體作業系統（如 Windows Server 2008 R2–2025、RHEL 6–10 等）的 VMware ESXi 虛擬機遷移至 Nutanix AHV 叢集。
- **不適用**：
  - **Active Directory 網域控制站（DC）與 Microsoft Exchange Server**：官方手冊明確建議不要直接用 Move 遷移，應在目標環境新建 DC 移轉 FSMO 或平行建置新版 Exchange 再遷移信箱。
  - **UEFI 韌體的 Windows 7／Windows Server 2008 R2 及更早版本**（AHV 不支援其 UEFI 模式）、啟用客體作業系統重複資料刪除（Deduplication）的 VM，以及掛載**獨立磁碟（independent disks）**或 **PCIe pass-through** 裝置的 VM。
- **變更內容**：於 Prism Element 部署 Move VM、註冊來源 vCenter／ESXi 與目標 AHV 叢集、建立遷移計畫執行初始複製（Seeding）與增量同步，最後進行 Cutover 切換。
- **所需權限**：Prism Element 管理員、來源 vCenter／ESXi 管理帳號，以及待遷移 VM 內部管理員帳號（供自動準備 VirtIO 與保留 IP）。
- **服務影響**：初始與增量同步期間不中斷來源 VM；**Cutover 階段會關閉來源 VM、中斷來源 VM 網卡連線、執行最後一次增量同步並在 AHV 上開機**，造成短暫停機。

## 事前準備

1. **檢查來源 VM 快照與 CBT 狀態**：

> [!CAUTION]
> **若來源 VM 尚未啟用 CBT（Changed Block Tracking），Nutanix Move 會自動啟用 CBT，並刪除來源 VM 所有既有快照，且無法復原。** 建立遷移計畫前，務必先確認來源 VM 是否有需保留的快照。

   - 已啟用 CBT 的來源 VM，其既有快照數量須**少於 30 個**。
   - 若第三方備份軟體（例如 Veeam）在備份完成後會重設／停用 CBT，且與 Move 的資料同步或 Cutover 重疊，會導致**遷移失敗而必須 Discard 重來**。遷移期間應暫停該 VM 的排程備份，或確保備份不會變更 CBT 設定。
2. **確認客體系統、防毒軟體、VirtIO 與網路保留需求**：
   - Move 自動準備模式會為 Windows／Linux VM 注入對應 **Nutanix VirtIO** 驅動；若使用「僅資料遷移（Data-Only）」或手動準備，須預先於 VM 內安裝正確版本的 VirtIO 驅動。
   - **執行中的第三方防毒軟體會妨礙自動準備與 IP 保留腳本**，遷移準備階段須先依規範排除或暫時停用。
   - 若要保留 Windows（Windows 11 與 Windows Server 2025 以前版本）的靜態 IP，確認客體系統已具備 **WMIC** 工具。
   - 確認待遷移 VM 未掛載獨立磁碟（independent disks）或 PCIe pass-through 裝置，且來源與目標間網路連接埠暢通。
3. **部署 Nutanix Move VM**：依官方建議透過 Prism Element UI 將 Move 映像部署於目標 AHV（或 ESXi）叢集，並於首次登入後立即變更預設密碼。

## 執行步驟

### 1. 加入來源（VMware ESXi）與目標（Nutanix AHV）環境

1. 以瀏覽器登入 Nutanix Move 管理介面，在左側 **Environments** 點選 **+ Add Environment**。
2. 新增來源環境：類型選 **VMware ESXi**，輸入 vCenter／ESXi 位址與管理員認證。
3. 新增目標環境：類型選 **Nutanix AOS**，輸入 Prism Element（或 Prism Central）位址與認證。

### 2. 建立遷移計畫（Migration Plan）並啟動初始同步

1. 點選 **Create a Migration Plan**，輸入計畫名稱並選取來源（VMware ESXi）與目標（Nutanix AHV）及目標 Storage Container。
2. 選取要遷移的虛擬機，對應來源與目標的虛擬網路（VLAN／Subnet），並設定目標測試網路（選用）。
3. 設定 **VM Preparation**：選擇自動準備（提供 VM 客體管理員認證，讓 Move 自動安裝 VirtIO 並設定網路保留）或手動準備。
4. 檢閱摘要後點選 **Save and Start**，Move 會利用 VMware 快照與 CBT 進行初始資料複製（Seeding），完成後自動進入定期增量同步。

### 3. 執行切換（Cutover）

> [!NOTE]
> 官方建議在初始資料複製完成後 **1 週內**執行 Cutover；若初始複製在 10 分鐘內完成，預設會等滿 10 分鐘才做下一次增量快照，但仍可手動立即觸發 Cutover。

1. 確認目標 VM 的狀態已變為 **Ready to Cutover**（或 **Scheduled for Cutover**）。
2. 在停機維護視窗內，於 Move Dashboard 選取目標 VM，點選 **Cutover** 並確認執行。
3. Move 會自動關閉來源 ESXi VM、於 vCenter 附加遷移備註並**中斷來源 VM 網卡連線**、執行最終增量同步、在目標 AHV 叢集建立並啟動該 VM，同時移除臨時快照與清理暫存資料。

## 驗證

1. 在 Nutanix Move 介面確認該 VM 狀態顯示遷移完成，且無錯誤告警。
2. 登入 Prism Element → **VM**，確認該 VM 已在目標 AHV 叢集上線，進入主控台檢查：
   - 作業系統正常開機，無藍畫面或磁碟控制器錯誤（VirtIO 正常載入）。
   - IP 位址、閘道、DNS 與業務服務連線皆正常。
3. 確認來源 ESXi 上原 VM 已關機且臨時快照已清理。

## 復原

- **Cutover 完成前取消（Discard／Cancel）**：
  - 在**自動準備模式（Automatic）**下，執行 Discard 或 Cancel 時 Move 會將來源 VM **開機**以執行清理作業，完成後再回復原本的電源狀態——**清理完成前不可使用該 VM**。
  - 在**手動準備模式（Manual）**下，Move 不會自動清理來源 VM，須依官方手冊手動清理。
- **Cutover 後需退回 ESXi**：
  > [!WARNING]
  > Cutover 後若業務在 AHV 端已有新寫入資料，直接切回 ESXi 會遺失這段期間的新異動。
  1. 先將目標 AHV 上剛啟動的 VM 關機（避免 IP 與主機名稱衝突）。
  2. 回到來源 VMware ESXi，因 Cutover 已**中斷來源 VM 的網卡連線**，**務必先重新連接來源 VM 的虛擬網卡**，再移除遷移註記並重新開機，驗證網路與服務恢復正常。

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| 同步或 Cutover 中途失敗 | 檢查是否有備份軟體（如 Veeam）在遷移期間重設了 CBT 或建立衝突快照；修正後須對該 VM 執行 Discard 並重新建立遷移 |
| Windows VM 切換至 AHV 後靜態 IP 遺失 | 確認 Windows 11／Server 2025 以前版本已安裝 WMIC 工具，或手動於客體系統重設網路參數 |
| 切換後 VM 無法開機（找不到開機磁碟） | 確認目標客體系統於事前準備階段已成功注入相容版本的 Nutanix VirtIO 驅動，且 UEFI／BIOS 韌體模式受 AHV 支援 |
