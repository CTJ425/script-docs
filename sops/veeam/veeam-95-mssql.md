---
title: Veeam 9.5 備份與還原 SQL Server 2014 資料庫
description: 歷史紀錄：在 Veeam Backup & Replication 9.5 啟用應用程式感知與交易記錄截斷來備份 SQL Server 2014，並執行時間點資料庫還原。
status: deprecated
appliesTo: [Veeam Backup & Replication 9.5, SQL Server 2014, Windows Server 2012 R2]
updated: 2026-12-24
source:
  - title: Veeam Product Lifecycle
    url: https://www.veeam.com/product-lifecycle.html
  - title: SQL Server 2014 Lifecycle
    url: https://learn.microsoft.com/en-us/lifecycle/products/sql-server-2014
  - title: Veeam 9.5 SQL Server Transaction Log Settings（Archived）
    url: https://helpcenter.veeam.com/archive/backup/95/vsphere/backup_job_vss_sql_vm.html
  - title: Veeam Current Application-Aware Processing（現行版本替代文件）
    url: https://helpcenter.veeam.com/docs/vbr/userguide/backup_job_vss_vm.html
tags: [veeam, mssql, sql-server, backup, restore, windows]
---

> [!WARNING]
> 本頁為約 2017 年實驗環境的歷史紀錄。SQL Server 2014 延伸支援已於 **2024-07-09** 結束，Veeam Backup & Replication 9.5 與 Windows Server 2012 R2 均已停止支援。現行環境請參考 [Veeam Application-Aware Processing](https://helpcenter.veeam.com/docs/vbr/userguide/backup_job_vss_vm.html)。

備份執行 SQL Server 的虛擬機時，必須開啟 **Application-Aware Processing**（透過 VSS 確保資料庫交易一致）並妥善設定**交易記錄（Transaction Log）截斷或定期備份**，避免日誌檔無限膨脹撐爆磁碟，同時支援時間點還原（Point-in-Time Recovery）。

## 適用範圍

- **適用**：已完成 Veeam 9.5 與備份存放庫建置（見 [Veeam 9.5 安裝與 Linux 備份存放庫設定](./veeam-95-install.md)），需對 SQL Server 2014 虛擬機（`192.0.2.236`）執行應用程式感知備份與單一資料庫時間點還原。
- **不適用**：與其他第三方 SQL 交易記錄備份工具同時開啟交易記錄截斷（會破壞交易記錄鏈，若已有其他工具備份 log 應選 Copy-Only／Do not truncate）。
- **變更內容**：於 Veeam 建立含應用程式感知與 SQL 交易記錄處理的 Backup Job；還原階段會將指定時間點的資料庫寫回目標 SQL Server。
- **所需權限**：Veeam 管理員權限、SQL Server 虛擬機的 Guest OS 管理員帳號（需同時具 SQL `sysadmin` 權限以進行 VSS 與記錄處理）。
- **服務影響**：備份時 VSS 凍結僅造成短暫 I/O 停頓；**還原至原 SQL Server 會覆寫現有同名資料庫**。

## 事前準備

1. 確認 Veeam 9.5 主機（`192.0.2.235`）、SQL Server 2014 主機（`192.0.2.236`）與備份存放庫（`192.0.2.230`）皆已就緒。
2. 確認要進行時間點還原的 SQL 資料庫復原模式為 **Full**（完整復原模式）；若為 Simple 模式則不支援定期交易記錄備份，僅能還原至影像備份時間點。
3. 確認沒有其他備份軟體同時對同一 SQL 執行個體執行交易記錄截斷。

## 執行步驟

### 1. 建立含應用程式感知與 SQL 交易記錄設定的備份工作

1. 開啟 Veeam Console，在 **Backup & Replication** 新增 **Backup Job**，加入 SQL Server 2014 虛擬機。
2. **Storage**：選取先前建好的 Backup Repository（如 `Linux-Repo-01`）。
3. **Guest Processing**：
   - 勾選 **Enable application-aware processing**，並點選 **Applications**。
   - 選取該 SQL 虛擬機點選 **Edit**：
     - **General** 分頁：選擇 **Require successful processing**（確保 VSS 失敗時工作明確報錯，不產出不一致備份）。
     - **SQL** 分頁：依復原需求選擇交易記錄處理模式：
       - **Backup logs periodically（backed up logs are truncated）**：定期備份交易記錄並在成功後截斷，支援細粒度時間點還原（RPO 低）。
       - **Truncate logs**：每次影像備份成功後自動截斷交易記錄（僅能還原至影像備份時間點，不保留中間交易記錄）。
       - 若另有其他工具管理 SQL 交易記錄，改選 **Do not truncate logs**（或 Copy-Only），避免破壞外部工具的記錄鏈。
   - 於 **Guest OS credentials** 點選 **Add**，填入具備客體系統與 SQL 管理權限的帳號密碼。
4. **Schedule**：設定定期排程後完成精靈，並執行一次手動備份確認結果為 **Success**。

### 2. 透過 Veeam Explorer 還原 SQL 資料庫

> [!CAUTION]
> 選擇 **Restore point-in-time state to `<原伺服器>`** 會**直接覆寫原 SQL Server 上的同名資料庫**，該時間點之後的所有交易變更都會遺失。若需比對資料或演練，請優先選擇 **Restore to another server**（或指定不同的資料庫名稱）。

1. 在 Veeam Console 工具列點選 **Restore** → 選擇對應虛擬化平台 → **Application items** → **Microsoft SQL Server**。
2. 選取已備份的 SQL 虛擬機與目標**還原時間點**，填寫或略過 **Restore Reason**，點選 **Finish** 啟動 **Veeam Explorer for Microsoft SQL Server**。
3. 展開左側 SQL 執行個體與資料庫清單，對目標資料庫按右鍵：
   - 覆寫原伺服器：選取 **Restore point-in-time state to `<原伺服器>`**（注意覆寫風險）。
   - 還原至他機或異名測試：選取 **Restore to another server**。
4. 在時間點頁面選擇還原至該備份點狀態，或拖曳時間軸指定由交易記錄涵蓋的精確時間點，確認目標認證後點選 **Restore**。

## 驗證

1. 確認 Veeam Explorer 顯示資料庫還原成功。
2. 開啟 SSMS 連線至目標 SQL Server，確認資料庫狀態為 `ONLINE` 且資料表內容符合預期時間點：

```sql
SELECT name, state_desc FROM sys.databases WHERE name = '<資料庫名稱>';
```

預期結果：`state_desc` 應顯示 `ONLINE`，查詢目標資料表可讀到預期資料。

## 復原

- **備份工作**：於 Veeam Console 刪除該 Backup Job 並視需要移除對應備份檔。
- **覆寫還原**：若已對原伺服器執行覆寫還原，原資料庫被覆蓋前的未備份狀態**無法撤銷**（需先在還原前另做一次尾端交易記錄或手動備份才可回復）。

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| 交易記錄檔持續成長未截斷 | 檢查 SQL 分頁是否選到 `Do not truncate logs`、資料庫是否處於 Full 模式卻未排程定期備份 log，或 VSS 處理是否有權限錯誤 |
| 無法指定備份點之間的任意時間點還原 | 確認目標資料庫為 Full 復原模式且 SQL 設定已啟用 `Backup logs periodically` 並已有成功產出的 log 備份 |
| Guest Processing 認證失敗 | 確認 Guest OS credentials 帳號對目標主機具本機管理員權限，且在 SQL Server 內具 `sysadmin` 角色 |
