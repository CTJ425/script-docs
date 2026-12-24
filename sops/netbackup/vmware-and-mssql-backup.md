---
title: NetBackup 11.3 VMware 與 SQL Server 備份還原
description: 依 NetBackup 11.3 VMware 與 SQL Server 管理員指南整理 vCenter 註冊、VMware 保護計畫／還原，以及 SQL Server 智慧政策與 NORECOVERY 還原處理。
status: draft
appliesTo: [NetBackup 11.3, VMware vSphere, Microsoft SQL Server]
updated: 2026-12-24
source:
  - title: NetBackup 11.3 for VMware Administrator's Guide
    url: https://docs.cohesity.com/docs/netbackup/11.3/166027891-174067130-0
  - title: NetBackup 11.3 for Microsoft SQL Server Administrator's Guide
    url: https://docs.cohesity.com/docs/netbackup/11.3/166028765-174067121-0
  - title: Microsoft Learn RESTORE Statements (Transact-SQL)
    url: https://learn.microsoft.com/en-us/sql/t-sql/statements/restore-statements-transact-sql?view=sql-server-ver17
tags: [netbackup, cohesity, vmware, mssql, backup, restore]
---

NetBackup 11.3 透過 Web UI 的 Protection Plan（保護計畫）或政策管理 VMware 虛擬機與 Microsoft SQL Server 資料庫備份還原。本頁整理兩項常見作業流程，以及 SQL Server 採用 `NORECOVERY` 分段還原後讓資料庫上線的處理方式。

## 適用範圍

- **適用**：已完成建置的 NetBackup 11.3 環境（見 [在 RHEL 安裝 NetBackup 11.3 Primary Server](./primary-server-install.md)），需建立 VMware 虛擬機保護與還原，以及 SQL Server 資料庫／交易記錄備份還原。
- **不適用**：無適當 vSphere 權限或未安裝 NetBackup Client（SQL 代理程式需求）之主機。
- **變更內容**：於 NetBackup Web UI 註冊 vCenter 與 SQL 認證、建立保護計畫／政策、執行備份與還原；SQL 還原階段視需求調整資料庫恢復狀態。
- **所需權限**：NetBackup Web UI 管理員權限、具備官方指南所需 vSphere 權限的 vCenter 服務帳號，以及於目標 SQL Server 具備 **`sysadmin`** 角色**且為 Windows `Administrators` 群組成員**的帳號。
- **服務影響**：備份作業依快照與 VSS 執行，僅有短暫凍結；還原至原 VM 或原 SQL 資料庫會覆寫現有資料，演練務必選用異地／異名還原。

## 事前準備

1. **VMware 端**：
   - 準備具備 *NetBackup for VMware Administrator's Guide* 所列必要 vSphere 權限的 vCenter 帳號（不建議直接使用高權限個人帳號）。
   - 確認 NetBackup Backup Host（Media Server／Appliance）與 vCenter／ESXi 間網路與埠口暢通。
2. **SQL Server 端**：
   - 目標 Windows／SQL Server 主機已安裝相容版本的 NetBackup Client，並已向 Primary Server 完成憑證註冊。
   - 準備於目標 SQL Server 實例具有 **`sysadmin`** 角色**且為 Windows `Administrators` 群組成員**的備份服務帳號。
   - 若需進行交易記錄（Transaction Log）時間點還原，確認資料庫復原模式為 **Full**（完整復原模式）。

## 執行步驟

### 情境 A：VMware 虛擬機備份與還原

#### 1. 註冊 vCenter 與建立 VMware 保護計畫

1. 登入 NetBackup Web UI，進入 **Workloads > VMware** → **Servers**，新增 vCenter Server 並填入專屬服務帳號認證，待探索完成後即可於 **Virtual machines** 清單看到所有受管 VM。
2. 進入 **Protection > Protection plans** 建立（或選取）VMware 保護計畫（設定備份排程、保留期、目標儲存與進階選項如排除特定磁碟；亦可使用傳統 VMware Policy）。
3. 將目標虛擬機或 **Intelligent VM Group** 訂閱（Subscribe）至該保護計畫，手動觸發一次備份（Backup now）並於 **Activity monitor** 確認成功。

#### 2. 還原 VMware 虛擬機

> [!CAUTION]
> 若選擇還原並覆寫原虛擬機（Original Location），將直接取代現行運作中的 VM；演練測試請改選 **Alternate location**（異地或異名還原）並斷開或切換至隔離網路。

1. 在 **Workloads > VMware** 選取目標 VM → **Recovery points**，挑選出目標還原時間點。
2. 依需求選擇還原類型：
   - **Restore virtual machine**：完整還原 VM 至原位置或異地（Alternate location）。
   - **Instant access VM**：直接由備份儲存掛載快速啟動驗證（不需等待完整資料搬移）。
   - **Restore files and folders**：單檔／資料夾層級還原或直接下載。
3. 完成精靈並於 **Activity monitor** 監控還原任務至成功。

---

### 情境 B：Microsoft SQL Server 備份與還原

#### 1. 探索實例與建立 SQL Server 智慧政策／保護計畫

1. 登入 NetBackup Web UI，進入 **Workloads > Microsoft SQL Server**，探索目標主機上的 SQL Server 實例（含單機資料庫或 Availability Group），為實例註冊具 **`sysadmin`** 角色且為 **Windows `Administrators` 群組成員**的認證。
2. 使用 **SQL Server Intelligent Policy** 或 **Protection plan**（可自動探索實例內新增的資料庫與可用性群組），設定完整備份（Full）與交易記錄備份（Transaction Log）排程。
3. 手動執行一次完整備份（必要時加跑一次交易記錄備份），於 **Activity monitor** 確認父子任務皆成功。

#### 2. 執行資料庫還原（完整恢復 vs 分段 `NORECOVERY` 恢復）

> [!WARNING]
> 覆寫原 SQL 實例上的同名資料庫會導致該時間點之後的未備份交易遺失；建議演練時優先還原至測試實例或指定不同資料庫名稱。

1. 在 **Workloads > Microsoft SQL Server** 選取目標資料庫 → **Recovery points**，選擇目標時間點，透過 **Actions > Perform complete database recovery**（或對應還原精靈）執行還原：
   - **一次完整恢復（Complete database recovery）**：由 NetBackup 自動挑選所需的完整／差異／交易記錄備份，並在完成後將復原狀態設為 **Recover**（資料庫恢復上線可正常連線）。
   - **分段手動套用交易記錄**：先將完整備份的復原狀態設為 **Restoring**（`NORECOVERY`／非運作），再依序以 **Restoring** 狀態套用各筆中繼交易記錄，**最後一筆交易記錄**才選擇 **Recover** 狀態讓資料庫上線。

#### 3. 處理 `NORECOVERY` 還原後停在「正在還原（Restoring）」的資料庫

若分段還原時最後一步誤選為 **Restoring**（`NORECOVERY`），或確定已無後續交易記錄需要套用，資料庫會停在 `RESTORING` 狀態而無法開啟。在 SQL Server Management Studio（SSMS）開啟新查詢，確認資料庫名稱後執行：

```sql
RESTORE DATABASE <資料庫名稱> WITH RECOVERY;
```

> [!NOTE]
> 一旦執行 `WITH RECOVERY`，SQL Server 會完成復原回滾並讓資料庫上線，**之後無法再對同一還原序列套用後續（較新）的差異備份或交易記錄備份**。

## 驗證

1. **VMware 驗證**：於 vSphere Client 確認還原出的測試 VM 正常開機、系統與資料完整（驗證後清除臨時測試 VM）。
2. **SQL Server 驗證**：於 NetBackup **Activity monitor** 確認還原父子工作皆為完成狀態（Status 0），並於 SSMS 查詢確認資料庫已上線：

```sql
SELECT name, state_desc FROM sys.databases WHERE name = '<資料庫名稱>';
```

預期結果：`state_desc` 應為 `ONLINE`，且可正常查詢目標資料表。

## 復原

- **備份設定**：於 NetBackup Web UI 取消 VM／SQL 實例的保護計畫訂閱，並停用或刪除測試用保護計畫與政策。
- **覆寫還原**：若已覆寫原 VM 或原 SQL 資料庫，被覆寫前的未備份狀態不可逆，僅能由更早或還原前預先留存的備份／尾端交易記錄重新還原。

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| SQL 還原完成後資料庫一直顯示「正在還原（Restoring）」無法連線 | 還原選項留在了 `NORECOVERY`；確認不需再套用後續交易記錄後執行 `RESTORE DATABASE <資料庫名稱> WITH RECOVERY;` |
| SQL 實例探索或備份報權限不足 | 確認註冊的 SQL 認證帳號具備目標實例的 **`sysadmin`** 角色，且為 **Windows `Administrators` 群組成員** |
| VMware 探索不到 VM 或快照失敗 | 核對 vCenter 服務帳號是否具備官方指南要求的 vSphere 權限，並檢查 Backup Host 到 vCenter／ESXi 的網路連通 |
