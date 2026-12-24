---
title: 安裝 Nutanix Community Edition 2.1（僅限實驗環境）
description: 依 Nutanix Community Edition 2.1 官方手冊準備相容硬體與開機媒體、在裸機安裝 CE 2.1、建立單節點或多節點叢集並登入 Prism。
status: draft
appliesTo: [Nutanix Community Edition 2.1]
updated: 2026-12-24
source:
  - title: Getting Started with Community Edition (CE 2.1)
    url: https://portal.nutanix.com/page/documents/list
tags: [nutanix, community-edition, ahv, lab]
---

> [!WARNING]
> **Nutanix Community Edition（CE）僅限個人學習、測試與實驗室使用，不可用於正式環境。** CE 僅提供社群支援，即便組織持有其他 Nutanix 商業授權，官方亦不對 CE 叢集提供技術支援或商業等級效能保證。

Nutanix CE 2.1 在單台（或 3／4 台）標準 x86 裸機上提供 AHV、AOS 與 Prism 完整超融合體驗。需特別留意：**既有單節點 CE 叢集無法直接擴充為多節點叢集**，若日後需要 3 或 4 節點必須摧毀重建。

## 適用範圍

- **適用**：實驗室裸機主機（1 節點、3 節點或 4 節點）部署 Nutanix Community Edition 2.1。
- **不適用**：正式生產環境、需要企業技術支援的工作負載，或企圖由 1 節點線上擴充成 3 節點叢集的情境。
- **變更內容**：清除目標硬碟資料並安裝 CE 2.1（AHV＋CVM），初始化單節點或多節點叢集。
- **所需權限**：目標主機本機 Console／BIOS／IPMI 存取權限，以及有效的 **Nutanix Community 帳號**（下載映像與首次驗證必需）。
- **服務影響**：安裝過程會格式化所選的 Hypervisor 開機碟、CVM 磁碟與資料碟；僅能用於全新或可清空之實驗主機。

## 事前準備

1. **確認硬體符合 CE 2.1 建議規格**：
   - **CPU**：Intel Sandy Bridge（支援 VT-x 與 AVX）或 AMD Zen 以上世代，至少 **4 核心**（其中 2 核心保留給 CVM）；**CE 不支援 Intel Efficiency cores（E-cores），須先於 BIOS 關閉 E-cores**。
   - **記憶體**：最低 **32 GB RAM**（若要啟用 deduplication／compression 或跑較多使用者 VM，建議至少 64 GB）。
   - **網路卡**：Intel 1 GbE（`e1000e`）／2.5 GbE（`igc`）或 Realtek 1 GbE／2.5 GbE（`r8169`），且需具備**對外網際網路連線**（驗證 Nutanix Community 帳號用）。
   - **儲存與 HBA**：AHCI SATA 或 LSI HBA（建議 IT mode，或 IR mode 搭配 passthrough／RAID 0）；每節點至少 **3 顆獨立磁碟**（最多 4 顆）：
     1. Hypervisor 開機碟（1 顆）
     2. CVM 熱層磁碟（至少 1 顆 **200 GB 以上非 NVMe SSD**；若要建置具 RF2 容錯的單節點，需 2 顆 CVM 碟與 2 顆資料碟）
     3. 冷層資料碟（至少 **500 GB**，單節點最高 18 TB，HDD 或 SSD 皆可）
2. **準備開機安裝媒體**：
   - 使用有效帳號登入 Nutanix Community Edition 論壇並完成 CE 註冊（同一個 Email），下載最新 CE 2.1 Installer ISO 並核對 MD5。
   - 可透過 IPMI 虛擬光碟直接掛載 ISO，或以 Rufus／UNetBootin 寫入 USB 3.0 以上隨身碟（避免安裝逾時）。
3. **規劃網路 IP**：每節點準備 1 個 AHV 主機 IP 與 1 個 CVM IP（例如 `192.0.2.41` 與 `192.0.2.42`）、子網路遮罩、閘道、DNS IP、NTP IP，以及叢集虛擬 IP（Cluster VIP，如 `192.0.2.40`）。

## 執行步驟

### 1. 從安裝媒體開機並執行裸機安裝

1. 從 CE 2.1 ISO（虛擬媒體或 USB 3.0）開機進入安裝精靈，選擇鍵盤配置。
2. **磁碟指派**：分別指派 **Hypervisor（H）** 開機碟、**CVM（C）** SSD 磁碟與 **Data（D）** 冷層磁碟。
3. **網路設定**：填入該節點的 **Host IP**、**CVM IP**、子網路遮罩與預設閘道（若要建置單節點叢集，也可依精靈選項設定，或安裝後以步驟 2 手動建立）。
4. 閱讀並同意 **EULA**，確認無誤後開始安裝；完成後移除安裝媒體並重開機。

### 2. 建立 CE 叢集

主機重開機並等待 CVM 自動啟動後，使用 SSH（`nutanix` 帳號，首次登入密碼依原廠文件，登入後立刻變更）登入其中一台 CVM：

- **建立單節點叢集**（預設 `redundancy_factor=1`；若配置了 2 顆 CVM 碟＋2 顆資料碟則可設為 `2`）：

```bash
cluster -s <cvm-ip> --redundancy_factor=1 create
```

- **建立多節點叢集**（3 或 4 節點，以逗號分隔所有節點的外部 CVM IP，預設 RF2）：

```bash
cluster -s <cvm1-ip>,<cvm2-ip>,<cvm3-ip> create
```

> [!NOTE]
> 指令中的 `<cvm-ip>` 必須填安裝時分配的外部 CVM IP，不可填 CVM 內部位址。

### 3. 設定叢集參數並登入 Prism Element

1. 在 CVM 透過 `ncli` 設定叢集名稱、DNS（Name Server）、**叢集外部 IP（External IP，官方明載為必要設定）**與 NTP 伺服器（將角括號換成實際值）：

```bash
ncli cluster edit-params new-name=<cluster_name>
ncli cluster add-to-name-servers servers=<dns_ip>
ncli cluster set-external-ip-address external-ip-address=<cluster_ip>
ncli cluster add-to-ntp-servers servers=<ntp_ip>
```

2. 叢集參數設定完成後，於瀏覽器開啟 `https://<cluster_ip>:9440`（或任一 `<cvm-ip>`）。
3. 首次登入時依指示使用 Nutanix Community 帳號完成驗證、設定 Prism 管理員密碼，並於 **Settings** 複核各項叢集設定。

## 驗證

SSH 登入任一台 CVM 確認叢集服務皆為 `UP`：

```bash
cluster status
```

預期結果：所有節點的叢集服務皆顯示 `UP`，且可由瀏覽器正常開啟 Prism Element Web Console 並看到主機與儲存空間資訊。

## 復原

> [!CAUTION]
> **執行 `cluster destroy` 會永久清除叢集上所有資料與組態且無法復原。** 操作前務必確認沒有任何需要保留的虛擬機或資料。

若安裝設定錯誤或需要把單節點改為多節點叢集，依以下順序摧毀叢集：

1. 先關閉叢集內的**所有使用者 VM**。
2. SSH 登入 CVM 停止叢集服務，並在提示確認時輸入 `I agree`：

```bash
cluster stop
```

3. 執行 `cluster status` 確認除 `Zeus` 與 `Scavenger` 以外的所有服務皆已變為 `DOWN`，再執行摧毀指令：

```bash
cluster status
cluster destroy
```

4. 完成後即可重新執行 `cluster -s ... create` 或從 CE 2.1 ISO 重新安裝。

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| 安裝或開機階段出現 CPU 不相容／異常當機 | 確認 Intel 處理器已在 BIOS **關閉 E-cores** 且開啟 VT-x |
| USB 開機安裝過程發生逾時失敗 | 改用 USB 3.0 以上隨身碟或改透過 BMC／IPMI 虛擬媒體掛載 ISO |
| 無法將既有單節點 CE 擴充成 3 節點 | CE 2.1 不支援由單節點直接擴充為多節點，必須先摧毀單節點叢集再以 3／4 節點重新建立 |
| 首次登入 Prism 無法通過社群帳號驗證 | 確認 CE 節點可連外網際網路，且註冊 CE 用的 Email 與 Nutanix Community 帳號一致 |
