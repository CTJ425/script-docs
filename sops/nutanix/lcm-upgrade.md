---
title: 使用 LCM 進行 Nutanix 軟體與韌體升級
description: 依 Nutanix LCM 3.4 與 NCC 6.0 官方手冊執行升級前 NCC 健康檢查、LCM Inventory、連網與離線（Dark Site）升級順序及驗證。
status: draft
appliesTo: [Nutanix LCM 3.4, Nutanix AOS 7.x, Nutanix AHV 11.2, NCC 6.0]
updated: 2026-12-24
source:
  - title: Nutanix Life Cycle Manager Guide (LCM 3.4)
    url: https://portal.nutanix.com/page/documents/list
  - title: Nutanix Cluster Check (NCC) Guide (NCC 6.0.0)
    url: https://portal.nutanix.com/page/documents/list
tags: [nutanix, lcm, upgrade, firmware, ncc]
---

Life Cycle Manager（LCM）提供統一介面管理 Nutanix 叢集的軟體（AOS、AHV、NCC、Foundation、Prism Central 等）與受支援硬體平台的韌體更新。**注意：LCM 框架本身不支援降版**；升級前必須先通過 NCC 健康檢查並執行 Inventory。

## 適用範圍

- **適用**：透過 Prism Element 或 Prism Central 的 LCM 執行連網（Connected Site）或離線（Dark Site）軟體／韌體升級（韌體更新僅支援官方清單內的硬體平台，如 NX、Dell XC、Lenovo HX、HPE DX 等）。
- **不適用**：不支援 1-click LCM 升級的特定獨立元件，或將已升級的 LCM 框架降版回舊版。
- **變更內容**：更新 LCM Inventory、選擇並套用軟體或韌體更新（升級期間 LCM 會依序將節點置入維護模式、遷移 VM 並重開節點）。
- **所需權限**：Prism Element 管理員權限或 Prism Central 具 LCM 權限的角色（如 Super Admin／Prism Admin），以及 CVM SSH（`nutanix`）。
- **服務影響**：LCM 會以滾動方式逐節點升級以維持高可用性；若叢集存在不可線上遷移的 VM（如 passthrough、RF1、主機關聯），升級到該節點時這些 VM 會被關機或阻擋升級。

## 事前準備

1. **執行升級前 NCC 健康檢查**：SSH 登入任一 CVM 執行全部健康檢查（或在 Prism Element **Health > Actions > Run Checks**）：

```bash
ncc health_checks run_all
```

預期結果：所有項目為 `PASS` 或 `INFO`；官方明載若出現 `WARN`／`FAIL`／`ERROR`，必須先排除後再開始升級，無法解決則洽 Nutanix Support。

2. **確認資料彈性與維護時段**：於 Prism Element 首頁確認 **Data Resiliency Status** 為正常（OK），並確認不可遷移 VM 已安排處理。
3. **依網路環境準備更新來源**：
   - **連網環境（Connected Site）**：確認叢集可存取 Nutanix 釋出站台（若有 Proxy，先在 Prism 設定完成）。
   - **離線環境（Dark Site）**：自 Nutanix Support Portal 下載最新的 LCM Framework bundle 與目標軟體／韌體 bundle，並備妥內部本機 Web Server（HTTP／HTTPS）或準備透過 Direct Upload 上傳至 LCM。亦可搭配 **Dark Site Upgrade Orchestrator（DUO）**，透過單一 **Nutanix Compatibility Bundle** 分析目前環境可用的更新項目，並自動產出所需離線套件清單（YAML）與下載腳本。

## 執行步驟

### 1. 設定 LCM 來源（離線環境先做；連網環境略過）

Prism Element 與 Prism Central 的 LCM `Settings` 皆提供兩種離線更新來源（`Source`）：**Dark Site**（Direct Upload 直接上傳）與 **Local Web Server**（本機 Web 伺服器，URL 結尾**必須為 `/release`**）。

- **Prism Element**：登入 Prism Element → **LCM** → 工具列點選 **Settings**，在 **Update Source** 下的 **Source** 選擇 **Dark Site**（使用 Direct Upload）或 **Local Web Server**（填入以 `/release` 結尾的本機伺服器 URL）。
- **Prism Central**：登入 Prism Central → **Admin Center > LCM** → 切換至 **Prism Element Clusters** 或 **Prism Central Cluster** 分頁並勾選目標叢集開啟側邊欄 → 點選 **Settings**，在 **Source** 下拉選單選擇 **Dark Site**（Direct Upload）或 **Local Web Server**（填入以 `/release` 結尾的本機伺服器 URL）。
- 若離線套件包含新版 LCM 框架，先完成 LCM Framework 更新。

### 2. 執行 LCM Inventory

1. 在 LCM 頁面切換至 **Inventory** 分頁。
2. 點選 **Perform Inventory** 掃描叢集所有節點目前的軟體與韌體版本。
3. 等待 Inventory 完成，確認所有節點與元件清單皆正確顯示。

> [!NOTE]
> 官方手冊提醒：若節點曾被移出機箱再裝回，該節點的 Inventory 資訊不會保留，必須重新執行 **Perform Inventory**。

### 3. 確認升級順序並規劃更新項目

> [!WARNING]
> **Nutanix 官方警告：切勿將硬體韌體更新當作升級流程的第一步。**

依 *LCM 3.4 Guide*「Recommended Upgrade Order for Sequential Upgrades」，無論**連網（Connected Site）或離線（Dark Site）環境**，只要是**逐項個別升級元件**（或包含不支援 1-click 升級的元件），皆應依以下順序執行（連網環境若所有選取元件皆支援 1-click 升級，則可交由 LCM 依相依性自動排程）：

1. **Self-Service VM（若有獨立部署）**：先升級 Self-Service VM（若 Self-Service 為 Prism Central 內建則先升 Prism Central）。
2. **Prism Central 叢集**：
   1. 執行 **LCM Inventory**（同時更新 LCM 框架；此步驟不升級其他元件）。
   2. 升級並執行 **NCC**。
   3. 升級 **Prism Central**。
3. **Prism Element 叢集**：
   1. 執行 **LCM Inventory**（同時更新 LCM 框架；此步驟不升級其他元件）。
   2. 升級並執行 **NCC**。
   3. （若距上次 Inventory 超過 24 小時，再執行一次 LCM Inventory）依序升級 **Foundation / Foundation Platforms** → **Cluster Maintenance Utilities** → **AOS** → **AHV**。
   4. **再次執行 LCM Inventory**，升級可用的**硬體韌體**（BIOS、BMC、HBA、NIC、磁碟韌體等）。
   5. 若有非 AHV Hypervisor，完成 Hypervisor 升級並再次執行 Inventory；最後更新其他 Nutanix 軟體（如 Files Storage、License Manager agent 等）與其餘可用更新。
   6. **再次執行 NCC** 驗證叢集健康。

### 4. 檢視升級計畫並開始更新

1. 切換至 **Updates**（Software／Firmware）分頁，勾選本階段要升級的元件與目標版本。
2. 點選 **View Upgrade Plan** 檢視系統列出的相依性、預估步驟與是否需要重開節點。
3. 確認無誤後點選 **Apply Updates**，並於 **Tasks** 與 LCM 介面監控逐節點滾動升級進度。

## 驗證

1. 升級任務全部完成後，回到 **LCM > Inventory** 再次執行 **Perform Inventory**，確認所有節點皆顯示為目標軟體／韌體版本。
2. SSH 登入任一 CVM 確認叢集服務與健康檢查皆正常：

```bash
cluster status
ncc health_checks run_all
```

預期結果：所有節點服務為 `UP`，NCC 全部檢查回報 `PASS` 或 `INFO`，且無節點停留在維護模式。

## 復原

- **LCM 框架本身不支援降版**（官方明載不支援將已安裝的 LCM 降回舊版）。
- 若升級過程中途失敗或某節點卡住，**切勿強制重開節點或混用 CLI 退出維護模式**，請保留 Tasks 錯誤訊息與日誌並立即聯絡 Nutanix 原廠支援處理。

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| 升級前預檢被擋下 | 執行 `ncc health_checks run_all` 並先排除所有 `FAIL`／`WARN`（常見如空間不足、磁碟告警、時間未同步） |
| 離線環境 Inventory 讀不到新套件 | 確認本機 Web Server 可從所有 CVM 存取、已放妥對應版本的 LCM Framework 與 DUO／bundle 檔案，且校驗碼無誤 |
| 升級卡在單一節點無法遷移 VM | 檢查是否有設定 CPU／PCI passthrough、RF1 或主機關聯的不可遷移 VM，依計畫先行關機後再續行 |
