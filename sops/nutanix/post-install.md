---
title: Nutanix 叢集安裝後基礎設定
description: 在 Prism Element 完成新叢集安裝後的必要設定：變更預設密碼、DNS、NTP、儲存容器、資源保留、SMTP 告警、Pulse、NCC 健康檢查與 LCM Inventory。
status: draft
appliesTo: [Nutanix Prism Element 7.6, Nutanix AOS 7.x, NCC 6.0, LCM 3.4]
updated: 2026-12-24
source:
  - title: Nutanix Prism Element Web Console Guide (Prism 7.6)
    url: https://portal.nutanix.com/page/documents/list
  - title: Nutanix Cluster Check (NCC) Guide (NCC 6.0.0)
    url: https://portal.nutanix.com/page/documents/list
  - title: Nutanix Life Cycle Manager Guide (LCM 3.4)
    url: https://portal.nutanix.com/page/documents/list
tags: [nutanix, prism-element, ncc, lcm, post-install]
---

新叢集透過 Foundation 部署完成後，在正式建立工作負載前，應先於 Prism Element 完成帳號安全、時間／名稱解析、儲存容器、備援容量保留、告警與健康檢查設定。

## 適用範圍

- **適用**：剛完成建置的 Nutanix AOS／AHV 叢集，需執行上線前基礎設定。
- **不適用**：由 Prism Central 統一接管後之跨叢集策略設定（部分項目上線後改由 Prism Central 管理）。
- **變更內容**：更新管理帳號密碼，設定 DNS、NTP、Storage Container、Rebuild Capacity Reservation、SMTP 告警信、Pulse、執行 NCC 檢查與 LCM Inventory。
- **所需權限**：Prism Element 管理員帳號（`admin`）與 CVM SSH 帳號（`nutanix`）。
- **服務影響**：變更 Name Servers 後最多需等待約 5 分鐘生效，期間依賴 DNS 的功能可能短暫異常；其餘設定不影響服務。

## 事前準備

1. 確認已完成叢集建置且可開啟 `https://<Cluster-VIP>:9440`（見 [使用 Foundation 部署 Nutanix 新叢集](./foundation-install.md)）。
2. 準備以下環境資訊：
   - 內部 DNS 伺服器 IP（最多可設 3 台，例如 `192.0.2.10`）
   - 內部 NTP 伺服器 IP（官方建議**至少 5 個**穩定非 Windows 來源，例如 `192.0.2.10`；3 個僅為最低限度且無備援、4 個為具備援最低門檻）
   - 內部 SMTP 伺服器位址、連接埠與告警收件人信箱
   - 若環境需透過 Proxy 連外以啟用 Pulse，另備 Proxy IP 與連接埠

## 執行步驟

### 1. 立即變更預設密碼

首次登入 Prism Element、CVM、AHV 主機與各節點 IPMI 時，**務必依原廠文件立即變更所有預設密碼**，並妥善保存於密碼管理工具。

### 2. 設定 DNS（Name Servers）與 NTP

> [!IMPORTANT]
> **建立儲存容器前務必先確認 NTP 時間同步正常。** 官方手冊提醒，若 CVM 時間超前實際時間，容器內檔案時間戳可能異常，甚至導致叢集服務無法啟動。

1. 登入 Prism Element，點選右上角齒輪圖示（**Settings**）→ **Name Servers**：輸入內部 DNS IP（IPv4）後按 **Add**（最多 3 筆，生效最多約 5 分鐘）。
2. 在 **Settings** → **NTP Servers**：加入**至少 5 個**穩定且非限速的**非 Windows NTP 來源**並確認所有 CVM 與主機時間一致：
   - **不要使用 Windows 時間來源（含 Active Directory 網域控制站）**；AD 環境的最佳實務是讓 Nutanix 叢集與網域控制站同步至**同一組非 Windows NTP 來源**。
   - **Hyper-V 叢集例外**：因 Kerberos 需求加入網域時會自動將網域控制站加入 NTP 清單，此時須額外補充非 Windows NTP 來源使總數達至少 5 個。

### 3. 建立儲存容器與啟用 Rebuild Capacity Reservation

1. 切換至 **Storage** 頁面，檢視系統預設建立的儲存池與預設容器；依工作負載需求點選 **+ Storage Container** 建立新容器，設定適當的名稱、複本數（Replication Factor）與儲存效率選項（如 Compression）。
2. 在 **Storage** 頁面啟用 **Reserve Rebuild Capacity**，讓系統依 Failure Domain 與容錯等級自動保留節點故障自我修復所需空間。啟用前須同時符合以下條件：
   - 叢集至少 **3 節點**，且**不可與 Replication Factor 1（RF1）並用**。
   - 叢集**只能有預設儲存池（default storage pool）**（啟用後亦不可建立額外儲存池）。
   - **手動容器保留（manual container reservation）**必須在啟用前先設定完成。
   - 啟用前叢集總已用空間**不得超過計算後彈性容量（Resilient Capacity）的 90%**（接近上限可能導致 VM 中斷）。

> [!WARNING]
> 啟用 Rebuild Capacity Reservation 後，一旦叢集已用空間達到彈性容量上限（Resilient Capacity Limit），叢集將**停止接受寫入**以保護容錯能力。上線後須持續監控容量告警。

### 4. 設定 SMTP 告警信與 Pulse

1. 在 **Settings** → **SMTP Server**：填入內部 SMTP 伺服器位址、連接埠、發信位址與認證（視伺服器需求），完成後發送測試信確認可送達告警收件人。
2. 在 **Settings** → **Pulse**：依資安政策啟用 **Pulse**（原廠建議啟用以便自動向 Nutanix Support 回報健康遙測與建立案例；若為嚴格無外網的 Dark Site 則維持停用）。

### 5. 執行完整 NCC 健康檢查

使用 SSH 登入任一台 CVM 執行全部健康檢查（或於 Prism Element 的 **Health** → **Actions** → **Run Checks** 執行）：

```bash
ncc health_checks run_all
```

預期結果：所有檢查皆回報 `PASS` 或 `INFO`；若出現 `WARN`／`FAIL`，依輸出提示排除後再上線。

### 6. 執行首次 LCM Inventory

1. 在 Prism Element 切換至 **LCM** 頁面，進入 **Inventory** 分頁。
2. 點選 **Perform Inventory** 掃描叢集所有節點的軟體與韌體版本（無外網環境請先依 [使用 LCM 進行 Nutanix 升級](./lcm-upgrade.md) 準備 Dark Site 來源）。

## 驗證

1. 在 Prism Element **Health** 頁面確認無未解決的 Critical／Warning 告警，且剛執行的 `ncc health_checks run_all` 全部通過。
2. 確認 **SMTP** 測試告警信已正確收到。
3. 在 **LCM > Inventory** 確認各節點 AOS、AHV、BMC 與 BIOS 版本均已列出。
4. 在 CVM 確認時間同步與叢集狀態正常：

```bash
cluster status
```

預期結果：所有服務皆為 `UP`。

## 復原

本頁為初始化基礎組態，各項設定皆可於 Prism Element **Settings**／**Storage** 頁面逐項修改或移除（例如刪除多餘 DNS／NTP 項目、刪除未存放資料的 Storage Container 或關閉 Rebuild Capacity Reservation）；變更後的密碼無法退回預設密碼。

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| 剛改完 DNS 後名稱解析暫時異常 | 官方明載 Name Servers 變更最多需要 5 分鐘生效，稍候再驗 |
| 無法啟用 Rebuild Capacity Reservation | 確認叢集至少 3 節點、未啟用 RF1、僅存在預設儲存池、已完成手動容器保留設定，且總已用空間不超過彈性容量的 90% |
| LCM Inventory 失敗或逾時 | 檢查叢集對外網路／Proxy 設定是否正確，或確認是否屬於無外網環境而需改設 Dark Site 本機 Web Server |
