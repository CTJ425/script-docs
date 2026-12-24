---
title: Veeam Backup & Replication 9.5 升級與組態備份還原
description: 歷史紀錄：執行 Veeam 組態備份、停用所有工作並從 8.0 U3／9.0 升級至 Veeam 9.5（含 Enterprise Manager、更新套件與元件升級）。
status: deprecated
appliesTo: [Veeam Backup & Replication 9.5]
updated: 2026-12-24
source:
  - title: Veeam Product Lifecycle
    url: https://www.veeam.com/product-lifecycle.html
  - title: Veeam 9.5 Upgrading to Veeam Backup & Replication 9.5（Archived）
    url: https://helpcenter.veeam.com/archive/backup/95/vsphere/upgrade_vbr.html
  - title: Veeam 9.5 Configuration Backup and Restore（Archived）
    url: https://helpcenter.veeam.com/archive/backup/95/vsphere/vbr_config.html
  - title: Veeam Current Upgrading to Veeam Backup & Replication（現行版本替代文件）
    url: https://helpcenter.veeam.com/docs/vbr/userguide/upgrade_vbr.html
  - title: Veeam Current Configuration Backup and Restore（現行版本替代文件）
    url: https://helpcenter.veeam.com/docs/vbr/userguide/vbr_config.html
tags: [veeam, upgrade, backup, configuration, windows]
---

> [!WARNING]
> 本頁為 2017 年舊環境的歷史紀錄。Veeam Backup & Replication 9.5 已停止支援。現行環境請參考 [Upgrading to Veeam Backup & Replication](https://helpcenter.veeam.com/docs/vbr/userguide/upgrade_vbr.html) 與 [Configuration Backup and Restore](https://helpcenter.veeam.com/docs/vbr/userguide/vbr_config.html)。

升級至 Veeam Backup & Replication 9.5 必須先做好組態與 SQL 資料庫備份、停用所有排程與 Backup Copy 工作，依序升級 Enterprise Manager（若有部署）、Veeam 主程式、累積更新（Update），最後升級各 Proxy 與 Repository 元件。

## 適用範圍

- **適用**：由受支援的舊版本就地升級至 Veeam Backup & Replication 9.5（含累積更新，如 9.5 Update 2），以及執行組態備份與還原。
- **支援的來源版本**：依 Veeam 9.5 官方文件，僅支援從 **Veeam Backup & Replication 9.0（任意更新）** 或 **8.0 Update 3** 直接升級；更舊版本須先透過中繼版本升級或聯絡 Veeam 技術支援。
- **不適用**：Veeam v12／v13 現行環境（支援路徑與新版 PostgreSQL／作業系統需求不同）。
- **變更內容**：匯出組態備份、停用備份工作、就地升級 Enterprise Manager 與 VBR 伺服器資料庫結構、更新遠端 Proxy／Repository 元件並重新啟用工作。
- **所需權限**：Veeam 主機與 Enterprise Manager 主機本機系統管理員權限、對 Veeam SQL 組態資料庫具結構變更權限（`db_owner`／`sysadmin`）。
- **服務影響**：升級期間所有備份與複寫工作必須暫停；資料庫結構升級為**單向變更**，失敗時須靠事前備份的組態與 SQL 資料庫還原。

## 事前準備

1. 確認目前版本符合支援來源（**9.0 任意更新** 或 **8.0 Update 3**），且作業系統與 SQL Server 版本符合 9.5 系統需求。
2. 備妥 Veeam 9.5 安裝媒體（ISO）、累積更新安裝檔（如 9.5 Update 2）與有效 9.5 授權檔（`.lic`）。
3. **執行手動組態備份（Configuration Backup）並備份 SQL 組態資料庫**：
   - 在 Veeam Console 左上角主選單點選 **Configuration Backup**，確認已啟用組態備份（建議開啟加密並妥善保存密碼）、選定存放庫後點選 **Backup now** 立即執行一次並確認完成。
   - 若使用外部 SQL Server，同時對 Veeam Backup 與 Enterprise Manager 使用的 SQL 資料庫各做一次完整備份（Full Backup），並將備份檔另存於安全位置。
4. **停用所有排程與持續型工作**：確認沒有正在執行中的備份、還原或複寫工作，將所有定期 Backup Job 與 Backup Copy Job 設為 **Disabled**，避免升級過程中自動觸發。

## 執行步驟

### 1. 升級 Veeam Backup Enterprise Manager（若有部署，須先於主伺服器升級）

1. 掛載 Veeam 9.5 ISO 執行 `Setup.exe`，點選 **Upgrade** → **Veeam Backup Enterprise Manager**。
2. 接受授權條款，於 **License** 頁提供新版 9.5 授權檔（若有更新）。
3. 在 **Service Account** 與 **SQL Server Instance** 步驟，**務必選取舊版 Enterprise Manager 原本使用的同一台 SQL Server、執行個體與資料庫**。
4. 確認檢查無誤後完成升級。

### 2. 升級 Veeam Backup & Replication 主伺服器

1. 在 Veeam 主伺服器執行 `Setup.exe`，點選 **Upgrade** → **Veeam Backup & Replication**。
2. 確認精靈偵測到既有版本並列出待升級元件，匯入對應授權檔並指定服務帳戶。
3. 在 **SQL Server Instance** 步驟，**務必選取舊版原本使用的同一台 SQL Server、執行個體與資料庫**，精靈會自動升級資料庫結構。
4. 點選 **Install** 完成主程式升級，必要時依提示重新開機。

### 3. 安裝累積更新（例如 9.5 Update 2）

1. 確認所有 Veeam Console 皆已關閉且無進行中的工作。
2. 執行累積更新安裝檔（如 `VeeamBackup&Replication_9.5.0.<build>_Update2.exe`），依精靈完成更新。

### 4. 升級受管元件（Proxy／Repository）並重新啟用工作

1. 升級完成後首次開啟 Veeam Console，系統會自動偵測需要更新元件的遠端伺服器（Backup Proxy、Backup Repository、WAN Accelerator 等）並跳出元件升級精靈。
2. 勾選所有需升級的受管伺服器，執行元件更新並確認全數顯示成功。
3. 將事前停用的 Backup Job 與 Backup Copy Job 重新設為 **Enabled**。

### 5. 組態還原程序（僅在主機重建或災難回復時使用）

> [!WARNING]
> 執行組態還原（Restore）會**覆寫目前 Veeam 資料庫中的工作設定與基礎架構組態**，且還原前必須先停用所有執行中的工作。

1. 在新安裝或待回復的同版本 Veeam 主機開啟 Console，點選左上角主選單 → **Configuration Backup** → 點選 **Restore**。
2. 選取先前匯出的 `.bco` 組態備份檔（若有加密則輸入當時設定的密碼）。
3. 選擇還原模式（**Restore** 還原至既有環境，或 **Migrate** 遷移至新伺服器），指定目標 SQL Server 與資料庫後完成精靈。

## 驗證

1. 在 Veeam Console 點選左上角主選單 → **Help** → **About**，確認版本號已更新為目標 9.5 版本（含 Update 建置編號）。
2. 至 **Backup Infrastructure** 檢查所有 Proxy、Backup Repository 與 Managed Servers 皆無「元件過舊」或連線告警。
3. 手動觸發一項低風險測試 Backup Job，確認備份執行成功，並確認 **Configuration Backup** 排程維持啟用。

## 復原

Veeam 資料庫結構升級不可直接降版解除安裝回舊版。若升級失敗須退回原版本：

1. 解除安裝失敗的 Veeam 9.5 主程式與相關元件。
2. 重新安裝原本版本（如 8.0 Update 3 或 9.0）與原本的累積更新。
3. 還原事前準備階段備份的 SQL Server 資料庫，或以步驟 5 匯入升級前的 `.bco` 組態備份檔，確認工作與存放庫設定恢復正常後再重新啟用工作。

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| 升級精靈拒絕開始並提示版本不受支援 | 確認目前版本至少為 8.0 Update 3 或 9.0；更舊版本須先升級至受支援的中繼版本 |
| 升級後遠端 Proxy／Repository 無法執行備份 | 於 **Backup Infrastructure > Managed Servers** 檢查是否有主機標示元件未更新，手動點選 **Upgrade** 完成元件同步 |
| 升級過程中無法連線或更新 SQL 資料庫 | 確認 SQL Server 服務正常運行、登入帳號具 `db_owner`／`sysadmin` 權限，且沒有選錯執行個體或新建成空白資料庫 |
