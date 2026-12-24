---
title: 部署 Arcfra ACOS 叢集與 AOC（AECP 6.3）
description: 依 Arcfra Enterprise Cloud Platform 6.3 官方文件規劃硬體與網路需求、安裝 ACOS 6.3.0 節點、透過精靈部署叢集與部署 AOC 管理平台。
status: draft
appliesTo: [Arcfra Enterprise Cloud Platform 6.3, ACOS 6.3.0 (AVE), AOC 4.8 / 4.9]
updated: 2026-12-24
source:
  - title: Arcfra AECP 6.3 Deployment Process
    url: https://docs.arcfra.com/platform/6.3/deployment/aecp/6.3/deployment_process_and_preparation/aecp_installation_guide/aecp_installation_guide_14
  - title: Arcfra ACOS 6.3.0 Cluster Size Requirements
    url: https://docs.arcfra.com/platform/6.3/deployment/cloud-operating-system/6.3.0/deploying_an_acos_cluster/ave_installation_guide/ave_installation_guide_11
  - title: Arcfra ACOS 6.3.0 Network Configuration Requirements
    url: https://docs.arcfra.com/platform/6.3/deployment/cloud-operating-system/6.3.0/deploying_an_acos_cluster/ave_installation_guide/ave_installation_guide_12
  - title: Arcfra ACOS 6.3.0 Installing ACOS on a Physical Server
    url: https://docs.arcfra.com/platform/6.3/deployment/cloud-operating-system/6.3.0/deploying_an_acos_cluster/ave_installation_guide/ave_installation_guide_22
  - title: Arcfra ACOS 6.3.0 Performing the Deployment
    url: https://docs.arcfra.com/platform/6.3/deployment/cloud-operating-system/6.3.0/deploying_an_acos_cluster/ave_installation_guide/ave_installation_guide_39
  - title: Arcfra AOC 4.8.0 Deployment Mode & HA Cluster
    url: https://docs.arcfra.com/platform/6.3/deployment/operation-center/4.8.0/deploying_aoc/aoc_installation_guide/aoc_installation_guide_22
tags: [arcfra, aecp, acos, aoc, deployment]
---

Arcfra Enterprise Cloud Platform（AECP）6.3 以 **ACOS 6.3.0**（搭配原生虛擬化 AVE）提供超融合運算與儲存，並由 **Arcfra Operation Center（AOC）** 集中管理叢集。本頁整理裸機安裝 ACOS、建置叢集與部署 AOC 的標準流程。

## 適用範圍

- **適用**：3 節點以上實體伺服器部署標準非雙活（non-active-active）ACOS 6.3.0（AVE）叢集，並部署獨立版或高可用版 AOC。
- **不適用**：跨站雙活（Active-Active）ACOS 叢集，或基於 VMware ESXi（SCVM）的混合架構部署。
- **變更內容**：設定伺服器 BIOS／UEFI、安裝 ACOS 映像至各節點、透過 Web 部署精靈初始化 ACOS 叢集，以及部署 AOC 並納管叢集。
- **所需權限**：各節點 IPMI／BMC 遠端管理權限、ACOS 部署精靈與 AOC 管理員權限（首次登入密碼依原廠文件，登入後立刻變更）。
- **服務影響**：裸機安裝 ACOS 會清除系統開機碟與所選資料磁碟既有資料，僅適用於全新或已清空之伺服器。

## 事前準備

1. **硬體與叢集規模需求**：
   - **節點數**：單一 ACOS 叢集至少 **3 節點**（最多 255 節點；官方建議單叢集不超過 64 節點以維持最佳效能）。
   - **BIOS 設定**：官方建議所有伺服器統一設為 **UEFI**（若使用 MegaRAID 9560-8i RAID 卡則強制要求 UEFI）；**若伺服器配有 NVMe 磁碟，必須在 BIOS 停用 Intel VMD**，否則 ACOS 無法辨識 NVMe 磁碟。
   - **實體磁碟池規劃**：依原廠硬體相容性清單核對處理器、RAID／HBA 卡、SSD／HDD 與網卡型號並事前規劃磁碟用途與容量規格（**叢集部署完成後不可變更實體磁碟池數量**）。
2. **網路頻寬、拓撲與 IP 規劃**：
   - **二層連線與延遲**：叢集內所有主機必須位於**同一個 Layer 2（L2）網路**；**儲存網路延遲（1400 bytes 以上封包 ping）必須低於 1 ms**。
   - **儲存網路**：必須為 **10 Gbps 以上**。
   - **管理網路**：至少 **1 Gbps 以上**（若管理與儲存網路共用同一個虛擬分散式交換器與網卡埠，該鏈路必須達 **10 Gbps 以上**）。
   - 備妥完整 IP 分配表：各節點 IPMI IP、節點管理 IP、儲存網路 IP、叢集管理虛擬 IP（Cluster Management VIP）、AOC IP、閘道、DNS 與 NTP 伺服器位址。
3. **準備安裝映像與時間同步**：取得相容版本的 ACOS 6.3.0 ISO 與 AOC `tar.gz` 部署映像檔，並確認所有節點系統時間已校準至目前時間。

## 執行步驟

### 1. 在各實體伺服器安裝 ACOS 6.3.0 並以 TUI 設定網路

1. 透過瀏覽器開啟每台節點的 IPMI 主控台，檢查 BIOS 設定（確認為 UEFI、啟用硬體虛擬化，使用 NVMe 時停用 **Intel VMD**）後掛載 ACOS 6.3.0 ISO。
2. 從 ISO 開機後選擇 **Automatic Installation**，依規劃選擇容量規格（**normal** 或 **large**）並依指示選擇系統開機碟與軟體 RAID 1（若使用專屬硬體 RAID 1 則依對應手冊）。**安裝過程不設定管理 IP**，完成後伺服器會自動重開機。
3. 伺服器重開機完成後以預設 `root` 帳號登入（首次登入密碼依原廠文件），透過 **TUI（Terminal User Interface）** 為每台節點設定管理網卡 IP 與網路環境，確認所有節點網卡皆已啟用且彼此可通。

### 2. 透過 Web 部署精靈建立 ACOS 叢集

在瀏覽器輸入任一已安裝 ACOS 節點的管理 IP，開啟部署精靈並閱讀同意服務條款（EULA），依以下順序完成精靈步驟（**叢集管理 VIP 不在此精靈中設定**，而是在部署完成後的 Associate AOC 步驟設定）：

1. **Cluster Settings**：輸入叢集名稱、計算平台選 **Arcfra Virtualization Engine**、災難復原架構選 **Do not enable MultiActive Cluster**，點選 **Scan cluster**。
2. **Scanning the cluster**：掃描並確認所有待加入節點皆出現在清單中（預設先透過 10G 網卡與 IPv6 探索）。
3. **Configuring hosts**：勾選欲加入叢集的**同一容量規格**主機、指定 **master node**，並設定叢集所有主機的 `root` 與 `arcfra` 帳號密碼。
4. **Configuring storage**：選擇儲存分層模式（**Tiered** 或 **Non-tiered**）與核對系統指派的實體磁碟用途及實體磁碟池數量（部署後不可變更實體磁碟池數量）。
5. **Configuring networks**：配置管理網路與儲存網路的虛擬分散式交換器（VDS）、VLAN、IP 位址、DNS 與 NTP 伺服器。
6. **Checking configurations**：逐項核對上述所有設定無誤後，點選 **Perform deployment** 啟動部署，並可透過 **View logs** 監控各節點進度直到完成。

### 3. 完成部署後設定並部署／關聯 Arcfra Operation Center（AOC）

> [!NOTE]
> AOC 支援**獨立單機（Standalone）**與**高可用叢集（HA，需主節點＋備援節點＋見證節點）**兩種模式。依官方文件提醒，若規劃透過 AOC 部署 **Arcfra Kubernetes Engine（AKE）**，目前不支援在 AOC HA 叢集上使用，應選擇 **Standalone** 模式。

叢集部署完成後點選 **Start post-deployment configuration**，依序完成以下三項設定：

1. **設定超級管理員密碼**：設定叢集超級管理員（`root`）密碼並進入下一步。
2. **設定 IPMI 資訊**：填入各主機的 IPMI IP 與認證（強烈建議在此設定，以便在 AOC 檢視機箱拓撲與硬體監控）。
3. **關聯 AOC（Associate AOC）**：
   - 先設定**叢集管理虛擬 IP（Cluster Management VIP）**（建議與節點管理 IP 同網段且可與 AOC 互通）。
   - **部署新 AOC（New AOC）**：上傳本機的 **`tar.gz` AOC 安裝映像檔**、選擇資源規格（Small／Large）、填入 AOC IP／遮罩／閘道，並**設定 AOC 組織名稱（organization name）與超級管理員 `root` 密碼**後開始安裝。安裝完成後不會自動關聯叢集，須點選 **Open AOC**／**Go to AOC** 以剛剛設定的超級管理員 `root` 帳號登入 AOC，點選 **Associate cluster**（或右上角 **Create > Associate cluster**），輸入 Cluster Management VIP 與叢集超級管理員認證完成關聯（如需高可用模式，事後再透過 AOC 擴充備援與見證節點）。
   - **關聯既有 AOC（Existing AOC）**：登入既有 AOC（版本須相容），從右上角 **Create > Associate cluster** 輸入 Cluster Management VIP 與叢集超級管理員認證完成納管。
4. 叢集完成關聯後，接續執行 [Arcfra AECP 6.3 安裝後設定](./post-install.md)。

## 驗證

1. 登入 AOC 管理介面，確認該 ACOS 叢集狀態為健康、所有節點均為在線（Online），且儲存池容量與管理／儲存網路連線無告警。
2. 抽查各主機硬體健康狀態（**Hardware health status**）與網路流控／連通性均正常。

## 復原

- 若 ACOS 叢集在步驟 2 的部署精靈中途失敗，先透過 **View logs** 查明並排除原因後，於**所有節點**執行官方清除部署標記指令，再重新開啟精靈部署：

```bash
zbs-deploy-manage clear_deploy_tag
systemctl restart zbs-deploy-server nginx
```

- 若 AOC 尚未納管任何正式工作負載需重建，解除叢集關聯後刪除該 AOC 虛擬機重新部署即可。

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| ACOS 安裝後無法開機或偵測不到系統碟 | 檢查伺服器 BIOS 是否已設為 **UEFI**（MegaRAID 9560-8i 特別要求 UEFI），並核對硬體相容性清單 |
| 部署精靈的網路檢查失敗 | 確認儲存網路達 10 Gbps 以上、管理與儲存網段連通正常且各節點系統時間已一致 |
| 需要在 AOC 上部署 AKE 卻無法建立 | 確認 AOC 部署模式；官方 6.3 文件明載 AOC 高可用叢集不支援部署 AKE，須改用 Standalone 模式 |
