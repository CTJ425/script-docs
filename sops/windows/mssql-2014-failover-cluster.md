---
title: Windows Server 2012 R2 建置 SQL Server 2014 容錯移轉叢集（FCI）
description: 歷史紀錄：在 Windows Server 2012 R2 以 iSCSI 共用儲存（實驗環境）建立 WSFC、MSDTC 與雙節點 SQL Server 2014 容錯移轉叢集執行個體。
status: deprecated
appliesTo: [SQL Server 2014, Windows Server 2012 R2, Windows Server Failover Clustering]
updated: 2026-12-24
source:
  - title: SQL Server 2014 Lifecycle
    url: https://learn.microsoft.com/en-us/lifecycle/products/sql-server-2014
  - title: Windows Server 2012 R2 Lifecycle
    url: https://learn.microsoft.com/en-us/lifecycle/products/windows-server-2012-r2
  - title: Windows Server Failover Cluster with SQL Server（現行版本替代文件）
    url: https://learn.microsoft.com/en-us/sql/sql-server/failover-clusters/windows/windows-server-failover-clustering-wsfc-with-sql-server?view=sql-server-ver17
  - title: Create a New SQL Server Failover Cluster (SQL Server 2014)
    url: https://learn.microsoft.com/en-us/previous-versions/sql/2014/sql-server/failover-clusters/install/create-a-new-sql-server-failover-cluster-setup?view=sql-server-2014
  - title: Create a new SQL Server failover cluster (Setup)（現行版本替代文件）
    url: https://learn.microsoft.com/en-us/sql/sql-server/failover-clusters/install/create-a-new-sql-server-failover-cluster-setup?view=sql-server-ver17
tags: [windows, mssql, sql-server, failover-cluster, wsfc]
---

> [!WARNING]
> 本頁為 2017 年實驗環境的歷史紀錄。SQL Server 2014 延伸支援已於 **2024-07-09** 結束（ESU 第 3 年至 2027-07），Windows Server 2012 R2 延伸支援已於 **2023-10-10** 結束。現行環境請參考 [Windows Server Failover Cluster with SQL Server](https://learn.microsoft.com/en-us/sql/sql-server/failover-clusters/windows/windows-server-failover-clustering-wsfc-with-sql-server?view=sql-server-ver17)。

這份紀錄在雙節點 Windows Server 2012 R2（`mssql1`、`mssql2`）上透過 Windows 容錯移轉叢集（WSFC）部署 SQL Server 2014 容錯移轉叢集執行個體（FCI）。原稿部分安裝精靈截圖來自 SQL Server 2012，本文流程與選項名稱已對照 SQL Server 2014 官方安裝架構整理。

## 適用範圍

- **適用**：Windows Server 2012 R2 雙節點網域環境建置 SQL Server 2014 FCI（單一叢集共用儲存架構）。
- **不適用**：正式環境使用單台 Windows iSCSI 目標伺服器提供共用磁碟（本頁以 `witness` 建 iSCSI Target **僅限實驗環境**；正式環境應使用具硬體備援的 SAN／FC 或高可用儲存）。
- **變更內容**：設定實驗用 iSCSI 共用磁碟（Quorum、MSDTC、System/User 資料磁碟），建立 WSFC 與 MSDTC 叢集角色，於節點 1 建立 SQL FCI，再將節點 2 加入叢集。
- **所需權限**：具備在 AD 建立電腦物件（CNO／VCO）權限與兩節點本機系統管理員權限的網域帳號。
- **服務影響**：全新建置不影響既有服務；驗證階段的節點移轉會造成數十秒資料庫連線中斷。

## 事前準備

1. **網域與網路規劃**（所有主機皆已加入 `example.com` 網域，DNS 指向 `192.0.2.225`）：
   - `server1.example.com`（`192.0.2.225`）：AD DC 與 DNS
   - `mssql1.example.com`（對外 `192.0.2.195`、心跳 `198.51.100.113`）：SQL 節點 1
   - `mssql2.example.com`（對外 `192.0.2.196`、心跳 `198.51.100.114`）：SQL 節點 2
   - `witness.example.com`（`192.0.2.228`）：實驗用 iSCSI Target 伺服器
   - 叢集用保留固定 IP：`SQL-Cluster`（`192.0.2.197`）、`SQL-DTC`（`192.0.2.198`）、SQL 網路名稱 `sql2014.example.com`（`192.0.2.194`）
2. 在 `mssql1` 與 `mssql2` 確認「對外服務網卡」的網路繫結順序高於心跳網卡，且兩台皆已預先安裝 `.NET Framework 3.5`（方法見 [SQL Server 2014 單機版](./mssql-2014-standalone.md)）。
3. **帳號安全原則**：於 AD 建立專屬最低權限的 SQL Server 網域服務帳戶（例如 `EXAMPLE\svc-sql`）；**`sa` 與 SQL 服務帳戶均不可使用網域 `Administrator`**（原稿僅因實驗便利暫用，正式環境嚴禁比照）。

## 執行步驟

### 1. 建立實驗用 iSCSI 共用磁碟並連線（正式環境改由 SAN 掛載）

1. 在 `mssql1` 與 `mssql2` 透過 **新增角色及功能** 安裝 **容錯移轉叢集** 功能，以及 **應用程式伺服器** → **分散式交易**。
2. 在 `witness` 安裝 **檔案和存放服務** → **檔案和 iSCSI 服務** → **iSCSI 目標伺服器**。
3. 於 `witness` 的 **伺服器管理員** → **檔案和存放服務** → **iSCSI**，新增 4 顆 iSCSI 虛擬磁碟並指派給同一 iSCSI 目標（IQN 依 `iqn.<YYYY-MM>.<反寫網域>:<名稱>` 命名，例如 `iqn.2017-06.com.example:witness`，啟動器存取清單加入 `mssql1` 與 `mssql2`）：
   - `Quorum`（仲裁磁碟，約 1 GB）
   - `MSDTC`（分散式交易協調器磁碟，約 1 GB）
   - `System Disk`（約 20 GB，實驗用途）
   - `User Disk`（資料存放磁碟，約 20 GB，實驗用途）
4. 在 `mssql1` 與 `mssql2` 開啟 **工具** → **iSCSI 啟動器**，搜尋 `witness` 並執行 **快速連線**，再到 **磁碟區和裝置** 點選 **自動設定**。
5. **僅在 `mssql1` 一台**開啟 **磁碟管理**，將 4 顆共用磁碟依序上線、初始化並建立 NTFS 磁碟區（切勿兩台同時初始化造成磁碟區損毀）。

### 2. 驗證設定、建立 WSFC 與 MSDTC 角色（於 `mssql1` 執行）

1. 開啟 **工具** → **容錯移轉叢集管理員**，在 **管理** 點選 **驗證設定**，加入 `mssql1.example.com` 與 `mssql2.example.com`，選擇 **執行所有測試**。
2. 檢視驗證報告，確認所有必要測試皆無「失敗」（警告需確認可接受）後，點選 **建立叢集**：
   - 加入 `mssql1` 與 `mssql2`。
   - 叢集存取點名稱填 `SQL-Cluster`，IP 設為固定位址 `192.0.2.197`。
   - 建立完成後，確認系統已自動把 `Quorum` 磁碟設為見證仲裁磁碟。
3. 設定 **MSDTC** 叢集角色：在 **角色** 按右鍵選 **設定角色** → **分散式交易協調器（DTC）** → 名稱填 `SQL-DTC`、IP 填 `192.0.2.198` → 選取 `MSDTC` 磁碟完成建立。

### 3. 在第一個節點（`mssql1`）安裝 SQL Server 2014 FCI

1. 執行 SQL Server 2014 `setup.exe`，於左側 **安裝** 點選 **新的 SQL Server 容錯移轉叢集安裝**。
2. 輸入產品金鑰（實驗選 Evaluation）、接受授權條款並通過安裝規則檢查（不可有失敗項）。
3. **功能選取**：勾選 **Database Engine Services**（及視需求勾選複寫、全文檢索與管理工具）。
4. **執行個體組態**：**SQL Server 網路名稱**填 `sql2014`（對應 `sql2014.example.com`），選用預設執行個體（`MSSQLSERVER`）。
5. **叢集資源群組**：沿用預設名稱；**叢集磁碟選取**：勾選 SQL 資料用共用磁碟（`Quorum` 與 `MSDTC` 磁碟因已被 WSFC／DTC 佔用，在此頁顯示為不可選屬正常現象）。
6. **叢集網路組態**：**取消勾選 DHCP**，指定固定 IP `192.0.2.194`。
7. **伺服器組態**：為 SQL Server 與 SQL Server Agent 指定事前建立的**專屬網域服務帳戶**（不可用網域 `Administrator`）。
8. **Database Engine 組態**：選擇混合模式（設定強密碼給 `sa`）並點選 **加入目前使用者**；在 **資料目錄** 分頁務必確認資料庫檔案路徑位於剛選取的**共用磁碟**上。
9. 確認摘要後點選 **安裝**，完成後於容錯移轉叢集管理員確認 SQL Server 角色狀態為「正在執行」。

### 4. 將第二個節點（`mssql2`）加入叢集

1. 在 `mssql2` 執行 SQL Server 2014 `setup.exe`，點選 **安裝** → **將節點加入到 SQL Server 容錯移轉叢集**。
2. 通過安裝規則檢查，在 **叢集節點組態** 確認選取的是 `mssql1` 已建好的 `MSSQLSERVER` 執行個體與叢集網路組態。
3. **伺服器組態**：輸入與 `mssql1` 相同的專屬網域服務帳戶密碼。
4. 確認摘要無誤後點選 **安裝**，等待完成。

## 驗證

1. 在 **容錯移轉叢集管理員** → **角色**，對 SQL Server 角色按右鍵選 **移動** → **選取節點** → 選擇 `mssql2`。
2. 確認角色順利移轉並在 `mssql2` 回到「正在執行」狀態，共用磁碟與 IP `192.0.2.194` 皆跟隨轉移。
3. 以 SSMS 連線至叢集網路名稱 `sql2014.example.com`，確認可正常連線並查詢：

```sql
SELECT SERVERPROPERTY('ComputerNamePhysicalNetBIOS') AS ActiveNode,
       SERVERPROPERTY('IsClustered') AS IsClustered;
```

預期結果：`ActiveNode` 顯示 `MSSQL2`，`IsClustered` 為 `1`。

## 復原

1. 先於 `mssql2`（被動節點）執行 SQL Server 2014 安裝媒體的移除精靈，選擇 **從 SQL Server 容錯移轉叢集移除節點**；再於 `mssql1` 移除最後一個 SQL 叢集節點。
2. 在 **容錯移轉叢集管理員** 刪除 `SQL-DTC` 角色，並於叢集名稱按右鍵選擇 **其他動作** → **終結叢集**。
3. 視需要於 `mssql1`、`mssql2` 中斷 iSCSI 連線並卸除實驗用 iSCSI 虛擬磁碟。

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| 叢集驗證報告出現儲存或網路「失敗」 | 必須先排除所有失敗項目再建立叢集；常見原因為 iSCSI 啟動器未對兩節點開放存取、防火牆阻擋或網卡子網路設定不一致 |
| 叢集磁碟選取畫面看不到 Quorum 與 MSDTC 磁碟 | 正常現象；這兩顆磁碟已由 WSFC 仲裁與 MSDTC 角色佔用，SQL 執行個體只能選取剩餘的可用資料磁碟 |
| SQL 移轉至 `mssql2` 後無法啟動 | 確認兩節點皆安裝相同 Service Pack／更新層級、服務帳戶密碼一致，且資料目錄確實位於共用磁碟而非本機 `C:` 槽 |
