---
title: Windows Server 2012 R2 安裝 SQL Server 2014 單機版
description: 歷史紀錄：在 Windows Server 2012 R2 補齊 .NET Framework 3.5 先決條件並安裝 SQL Server 2014 單機預設執行個體。
status: deprecated
appliesTo: [SQL Server 2014, Windows Server 2012 R2]
updated: 2026-12-24
source:
  - title: SQL Server 2014 Lifecycle
    url: https://learn.microsoft.com/en-us/lifecycle/products/sql-server-2014
  - title: Windows Server 2012 R2 Lifecycle
    url: https://learn.microsoft.com/en-us/lifecycle/products/windows-server-2012-r2
  - title: Install SQL Server（現行版本替代文件）
    url: https://learn.microsoft.com/en-us/sql/database-engine/install-windows/install-sql-server?view=sql-server-ver17
  - title: RESTORE Statements (Transact-SQL)
    url: https://learn.microsoft.com/en-us/sql/t-sql/statements/restore-statements-transact-sql?view=sql-server-ver17
tags: [windows, mssql, sql-server, database]
---

> [!WARNING]
> 本頁為舊環境的歷史紀錄。SQL Server 2014 延伸支援已於 **2024-07-09** 結束（ESU 第 3 年至 2027-07），Windows Server 2012 R2 延伸支援已於 **2023-10-10** 結束。現行環境請參考 [Install SQL Server](https://learn.microsoft.com/en-us/sql/database-engine/install-windows/install-sql-server?view=sql-server-ver17)。

這份紀錄記錄在 Windows Server 2012 R2（`mssql1`，`192.0.2.195`）上以安裝精靈部署 SQL Server 2014 單機預設執行個體（`MSSQLSERVER`）的流程，並特別記下離線環境安裝 `.NET Framework 3.5` 的做法。

## 適用範圍

- **適用**：Windows Server 2012 R2 主機安裝 SQL Server 2014 單機版（實驗或舊系統參考）。
- **不適用**：SQL Server 2014 容錯移轉叢集（見 [SQL Server 2014 容錯移轉叢集](./mssql-2014-failover-cluster.md)）或新版 SQL Server（2019／2022／2025）。
- **變更內容**：安裝 `.NET Framework 3.5` 功能、SQL Server 2014 資料庫引擎及所選元件。
- **所需權限**：本機系統管理員權限。
- **服務影響**：全新安裝不影響既有服務；安裝完成後若需遠端連線，需在 Windows 防火牆放行 TCP 1433。

## 事前準備

1. 準備 SQL Server 2014 安裝媒體（ISO），以及對應的 **Windows Server 2012 R2 安裝光碟／ISO**（離線補裝 `.NET Framework 3.5` 時會用到 `sources\sxs` 目錄）。
2. 規劃資料庫服務帳戶與登入驗證：
   - **服務帳戶**：單機環境使用預設虛擬帳戶（如 `NT Service\MSSQLSERVER`），或建立專屬最低權限的網域／本機服務帳戶，**切勿使用網域 `Administrator`**。
   - **`sa` 帳戶**：若因舊系統需求啟用混合模式，務必設定高強度密碼並妥善保管，**不可將 `sa` 或網域 `Administrator` 當成一般應用程式連線帳號**。

## 執行步驟

### 1. 預先安裝 `.NET Framework 3.5`

SQL Server 2014 安裝規則檢查要求系統已具備 `.NET Framework 3.5 SP1`。在 Windows Server 2012 R2 上未預載該檔案時，需指定安裝光碟路徑：

1. 開啟 **伺服器管理員** → **儀表板** → **新增角色及功能**，進到 **功能** 頁勾選 **.NET Framework 3.5 功能**。
2. 在確認頁點選下方 **指定替代來源路徑**，輸入已掛載之 Windows Server 2012 R2 光碟的 `sources\sxs` 路徑（例如 `D:\sources\sxs`），按 **確定** 後開始安裝。

### 2. 啟動 SQL Server 2014 安裝精靈

1. 掛載 SQL Server 2014 安裝媒體並以系統管理員執行 `setup.exe`。
2. 在「SQL Server 安裝中心」點選左側 **安裝** → **新增 SQL Server 獨立安裝或將功能加入至現有安裝**。
3. **產品金鑰**：實驗環境選取 **Evaluation** 版（正式環境輸入合法金鑰）；**授權條款**勾選同意；**Microsoft Update** 依環境需求決定是否勾選。
4. **安裝規則**：確認無「失敗」項目（常見的「Windows 防火牆」警告可先檢視，待安裝完畢後再依實際需求開埠）。

### 3. 選擇功能與設定執行個體

1. **安裝角色**：選擇 **SQL Server 功能安裝**。
2. **功能選取**：勾選所需功能（原稿實驗環境為全選；實務建議僅勾選實際需要的項目，如 **Database Engine Services**、**管理工具 - 完整**，避免多開未使用的 Analysis／Reporting Services 擴大攻擊面）。
3. **執行個體組態**：選取 **預設執行個體**（`MSSQLSERVER`）。

### 4. 設定伺服器組態與驗證模式

1. **伺服器組態（服務帳戶）**：保留預設虛擬帳戶（或改用專屬最低權限服務帳戶），切勿使用網域 `Administrator`。
2. **Database Engine 組態**：
   - 選取 **混合模式（SQL Server 驗證和 Windows 驗證）**（若無舊應用程式相容需求，建議僅用 Windows 驗證），輸入高強度 `sa` 密碼。
   - 點選 **加入目前使用者** 將維運帳號加入 SQL Server 管理員。
3. 若有勾選 Analysis Services（多維度模式）或 Reporting Services（原生模式「安裝和設定」），在各自設定頁同樣點選 **加入目前使用者**。
4. **準備安裝**：確認摘要無誤後點選 **安裝**，等待所有元件顯示「成功」。

## 驗證

1. 開啟 **SQL Server Management Studio（SSMS）**，以本機預設執行個體（`mssql1` 或 `localhost`）登入。
2. 新增查詢確認版本與執行個體運作正常：

```sql
SELECT @@SERVERNAME AS ServerName, @@VERSION AS SqlVersion;
```

預期結果：成功登入並回傳 `mssql1` 與 SQL Server 2014 版本資訊。

## 復原

1. 開啟 **控制台** → **程式和功能**，選取 **Microsoft SQL Server 2014 (64-bit)** 並點選 **解除安裝** → **移除**。
2. 依移除精靈勾選要移除的 `MSSQLSERVER` 執行個體與共用功能並完成解除安裝。
3. 若要連同 `.NET Framework 3.5` 移除，於伺服器管理員透過 **移除角色及功能** 取消勾選該功能。

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| 功能規則檢查卡在缺少 `.NET Framework 3.5 SP1` | 依步驟 1 指定 Windows Server 2012 R2 光碟的 `sources\sxs` 路徑補裝後，在安裝精靈按 **重新執行** |
| 遠端用戶端連不到 SQL Server | 確認 SQL Server 組態管理員已啟用 TCP/IP 協議，且 Windows 防火牆已放行 TCP 1433 |
| 資料庫還原後一直停在「正在還原（Restoring）」無法開啟 | 還原時選到 `NORECOVERY`（Not recovered）且沒有後續交易記錄要套用；確認無需再還原 log 後，執行 `RESTORE DATABASE <資料庫名稱> WITH RECOVERY;` 讓資料庫上線 |
