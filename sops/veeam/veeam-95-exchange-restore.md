---
title: Veeam 9.5 備份與還原 Exchange 2013 信箱項目
description: 歷史紀錄：在 Veeam Backup & Replication 9.5 建立 Exchange 2013 虛擬機備份工作，並透過 Veeam Explorer 執行單一信箱或郵件項目還原。
status: deprecated
appliesTo: [Veeam Backup & Replication 9.5, Exchange Server 2013, Windows Server 2012 R2]
updated: 2026-12-24
source:
  - title: Veeam Product Lifecycle
    url: https://www.veeam.com/product-lifecycle.html
  - title: Exchange Server 2013 Lifecycle
    url: https://learn.microsoft.com/en-us/lifecycle/products/exchange-server-2013
  - title: Veeam Backup & Replication Current User Guide（現行版本替代文件）
    url: https://helpcenter.veeam.com/docs/vbr/userguide/overview.html
tags: [veeam, exchange, backup, restore, windows]
---

> [!WARNING]
> 本頁為約 2017 年實驗環境的歷史紀錄。Exchange Server 2013 延伸支援已於 **2023-04-11** 結束，Veeam Backup & Replication 9.5 與 Windows Server 2012 R2 均已停止支援。現行環境請參考 [Veeam Backup & Replication User Guide](https://helpcenter.veeam.com/docs/vbr/userguide/overview.html)。

這份紀錄透過 Veeam 9.5 對執行 Exchange Server 2013 的虛擬機進行影像層級備份（含應用程式感知處理），再利用 **Veeam Explorer for Microsoft Exchange** 直接從備份檔還原單一信箱或特定郵件，不需還原整台虛擬機。

## 適用範圍

- **適用**：已完成 Veeam 9.5 與備份存放庫建置（見 [Veeam 9.5 安裝與 Linux 備份存放庫設定](./veeam-95-install.md)），需備份 Exchange 2013 虛擬機（例如 `server2.example.com`／`server3.example.com`）並執行細粒度郵件項目還原。
- **不適用**：Exchange Online（Microsoft 365）或新版 Veeam v12／v13 環境。
- **變更內容**：在 Veeam 建立 Exchange VM 的 Backup Job 並執行備份；還原階段會將指定信箱或郵件寫回目標 Exchange 伺服器。
- **所需權限**：Veeam 管理員權限、Exchange 虛擬機的 Guest OS 管理員帳號，以及具備還原目標信箱寫入權限的 Exchange 帳戶（具 `ApplicationImpersonation` 或對應管理角色）。
- **服務影響**：備份期間 VSS 凍結會造成極短暫 I/O 停頓；還原至原信箱時若選擇覆寫模式會更動既有郵件，應先確認還原目標與選項。

## 事前準備

1. 確認 Veeam 9.5 主機（`192.0.2.235`）、AD DC（`192.0.2.225`）、Exchange 2013 主機（`192.0.2.226`、`192.0.2.227`）與備份存放庫（`192.0.2.230`）皆已就緒且名稱解析正常。
2. 確認 Exchange 2013 虛擬機所屬虛擬化平台已加入 Veeam 的 **Managed Servers**。
3. 備妥具備 Exchange 虛擬機管理權限的 Guest OS 認證與目標信箱還原帳號。

## 執行步驟

### 1. 建立 Exchange 虛擬機備份工作

1. 開啟 Veeam Console，在 **Home** → **Backup Job** 建立新的虛擬機備份工作，輸入工作名稱（例如 `Exchange-2013-Backup`）。
2. **Virtual Machines**：點選 **Add**，加入要備份的 Exchange 2013 虛擬機。
3. **Storage**：於 **Backup repository** 選取先前建好的存放庫（例如 `Linux-Repo-01`），設定保留點數。
4. **Guest Processing**：勾選 **Enable application-aware processing**，並設定 Guest OS 認證，確保備份前透過 VSS 讓 Exchange 資料庫進入一致狀態並正確處理交易記錄。
5. **Schedule**：依需求設定定期排程（實驗測試時可先不啟用自動排程），檢閱摘要後完成建立。
6. 於工作清單對該工作按右鍵選 **Start** 執行手動備份，等待狀態顯示 **Success**。

### 2. 透過 Veeam Explorer 還原信箱或郵件項目

> [!WARNING]
> 直接將項目還原回原信箱時，請確認還原目標位置與是否會覆寫既有項目；若不確定影響範圍，可先匯出為 `.pst` 或還原至測試資料夾驗證後再移回原信箱。

1. 在 Veeam Console 工具列點選 **Restore** → 選擇對應虛擬化平台 → 選取 **Application items**。
2. 選取 **Microsoft Exchange**，依精靈選擇已備份的 Exchange 虛擬機與目標**還原時間點（Restore Point）**。
3. **Restore Reason** 可依稽核需求填寫或留空，點選 **Finish** 啟動 **Veeam Explorer for Microsoft Exchange**。
4. 等待載入 Exchange 資料庫並展開信箱清單，找到要還原的信箱（Mailbox）、資料夾或單封郵件。
5. 對目標項目按右鍵，選取 **Restore to <原信箱>**（或選擇 **Restore to...** 指定其他信箱／資料夾）。
6. 依精靈填寫目標信箱位址、具寫入權限的 Exchange 帳戶認證，以及目標 Exchange 伺服器 IP 或網域名稱（FQDN）。
7. 點選 **Restore** 開始還原並等待完成提示。

## 驗證

1. 確認 Veeam Explorer 顯示項目還原成功（無失敗計數）。
2. 以 OWA 或 Outlook 登入目標信箱，確認已遺失的郵件或資料夾已恢復且內容可正常開啟。

## 復原

- 備份工作本身不修改 Exchange 資料庫，若要清理實驗設定，於 Veeam Console 刪除該 Backup Job 並視需要於 **Backups > Disk** 刪除測試備份檔。
- 若還原項目時不慎還原到錯誤資料夾，直接於目標信箱刪除誤還原的測試項目即可；若曾覆寫既有項目則需從前一次備份再次還原。

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| Veeam Explorer 開啟備份點時找不到 Exchange 資料庫 | 確認備份工作有勾選 **Enable application-aware processing** 且該次備份的 VSS 處理成功 |
| 還原階段連線目標 Exchange 失敗或權限不足 | 確認目標 Exchange FQDN／IP 與 EWS 連線暢通，且使用的認證帳號具備目標信箱的還原權限（如 `ApplicationImpersonation`） |
| Exchange 交易記錄持續膨脹未截斷 | 檢查 Guest Processing 中是否已啟用交易記錄截斷，以及 VSS Writer 狀態（`vssadmin list writers`）是否全為正常 |
