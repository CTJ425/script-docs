---
title: 使用 Foundation 部署 Nutanix 新叢集
description: 使用 Nutanix Foundation 5.11 規劃網路與 IP、透過 IPMI 連線並映像安裝新節點、建立叢集與執行安裝後健康檢查。
status: draft
appliesTo: [Nutanix Foundation 5.11.x, Nutanix AOS 7.x, Nutanix AHV 11.2]
updated: 2026-12-24
source:
  - title: Nutanix Field Installation Guide (Foundation 5.11.x)
    url: https://portal.nutanix.com/page/documents/list
  - title: Nutanix Cluster Check (NCC) Guide (NCC 6.0.0)
    url: https://portal.nutanix.com/page/documents/list
tags: [nutanix, foundation, ahv, deployment]
---

Nutanix Foundation 負責將出廠節點映像安裝 Hypervisor（如 AHV）與 AOS，並自動化建立新叢集。以下依 *Field Installation Guide (Foundation 5.11.x)* 整理規劃、映像部署與安裝後檢查流程。

## 適用範圍

- **適用**：全新 Nutanix 節點（或需重新映像的裸機節點）使用 Foundation VM、CVM Foundation 或 Portable Foundation 建立 AHV 叢集。
- **不適用**：已上線運作中的叢集日常擴充（節點擴充請由 Prism Element 的 Expand Cluster 執行），或 Community Edition（見 [安裝 Nutanix Community Edition 2.1](./community-edition.md)）。
- **變更內容**：設定節點 IPMI／Hypervisor／CVM 網路，寫入 Hypervisor 與 AOS 映像，並建立新 Nutanix 叢集。
- **所需權限**：工作站與 Foundation VM 管理權限、節點 IPMI 存取權限（首次登入密碼依原廠文件，登入後立刻變更）。
- **服務影響**：映像過程會**完全清除目標節點本機磁碟資料**，僅可用於全新或已清空之節點。

## 事前準備

1. **網路與 IP 規劃**：
   - 準備既有網路資訊：預設閘道、子網路遮罩、內部 DNS 伺服器、內部 NTP 伺服器（官方建議即使無外網或非正式環境仍應設定 DNS 與 NTP）；若對外需經代理伺服器，另備 Proxy 位址與連接埠。
   - **每顆節點需分配 3 個不重複的靜態 IP**：
     - **IPMI 介面 IP**（例如 `198.51.100.11`–`198.51.100.13`）
     - **Hypervisor（AHV）主機 IP**（例如 `192.0.2.11`–`192.0.2.13`）
     - **Controller VM（CVM）IP**（例如 `192.0.2.21`–`192.0.2.23`）
   - 另可視需要預留 1 個 **叢集虛擬 IP（Cluster VIP）**（例如 `192.0.2.10`；在 AHV／ESXi 叢集為選填，僅 Hyper-V 為必填）；所有 CVM 與 Hypervisor 主機必須位於**同一子網路**。
2. **確認廣播網域或 VLAN**：執行 Foundation 的工作站／Foundation VM 須與目標節點在同一廣播網域；若節點位於切分 VLAN 的網路，先透過節點內建網路設定工具指定 CVM 與主機介面的 VLAN tag。
3. **準備映像檔與 Foundation 環境**：自 Nutanix Support Portal 下載對應版本的 AOS 與 Hypervisor 安裝包，並上傳至 Foundation VM（或準備安裝於工作站的 Portable Foundation／使用節點內建 CVM Foundation）。

## 執行步驟

Foundation 5.11 GUI 精靈依序為：**Start → Nodes → AOS / Hypervisor → Cluster → Security（AOS 6.8 起）→ IPMI（僅 standalone）→ 按 Start**。

### 1. Start 與 Nodes 頁面：設定網路參數並加入節點

1. 開啟 Foundation 介面（例如 Foundation VM 內為 `http://localhost:8000/gui/index.html`，外部瀏覽器為 `http://<foundation-vm-ip>:8000/gui/index.html`）。
2. 在 **Start** 頁面可選擇匯入自 `install.nutanix.com` 建立的設定檔（不含映像檔），或手動設定 **Hardware Platform**、RDMA、LACP、**Host/CVM VLAN**、**Host/CVM Gateway 與 Netmask**，以及 **IPMI Gateway 與 Netmask**，完成後點 **Next**。
3. 在 **Nodes** 頁面選擇節點加入方式：
   - **Discover Nodes**：僅能探索已執行 Nutanix CVM 或 DiscoveryOS 的節點。
   - **Add IPMI Nodes Manually**：用於裸機映像（無須預裝作業系統）；**手動新增節點僅支援於 standalone Foundation**。
4. 在節點清單核對並填入每台節點的 **IPMI IP**、**HOST IP**、**CVM IP** 與 **Hypervisor 主機名稱**（可由 **Tools** 下拉選單使用 **Range Autofill** 批次填入）。

> [!NOTE]
> 與 CVM Foundation 不同，**standalone Foundation 不會驗證 IP 是否重複**，按下一步前務必人工逐一核對所有 IP 位址皆唯一且有效。

### 2. AOS / Hypervisor 與 Cluster 頁面：選取映像並設定叢集參數

1. 在 **AOS / Hypervisor** 頁面：
   - 上傳並選取目標 **AOS** 映像包（視需要調整 CVM 記憶體大小）。
   - 選取 **Hypervisor Type**（如 AHV）、上傳對應 Hypervisor 映像檔與最新版 allowlist `.json`（AHV 且節點具 TPM 時另可選啟 **LUKS** 靜態加密）。
2. 在 **Cluster** 頁面填入：
   - **Cluster Name**、**CVM Timezone**、**Cluster Redundancy Factor**（最新 AOS 顯示為 Cluster Fault Tolerance，三節點以上一般為 RF2）。
   - **Cluster Virtual IP**（在 AHV 與 ESXi 叢集為**選填**，Hyper-V 叢集為必填）。
   - **DNS Servers** 與 **NTP Servers**（多台時以多行輸入；AOS 6.8 起另可選填 Prism Central Registration）。

### 3. Security、IPMI 頁面與啟動安裝

1. 在 **Security** 頁面（**AOS 6.8 起**）設定管理密碼、Cluster Lockdown 與 SSH 驗證方式（官方建議使用 Public Key）。
2. **（僅 standalone Foundation）** 在 **IPMI** 頁面提供各節點的 IPMI 認證（可由 **Tools** 下拉選單使用 Range Autofill 或套用廠商預設認證；部署完成後務必立刻變更密碼）。
3. 確認所有配置無誤後點選 **Start** 開始映像與建置叢集，並於 **Installation in Progress** 畫面追蹤各節點進度與個別 Log。

> [!WARNING]
> 開始映像後會重新格式化節點開機裝置與資料磁碟，並多次重開節點；執行期間切勿中斷電源或網路連線。此外，**僅 standalone Foundation 可取消進行中的安裝，CVM Foundation 不可取消**。

### 4. 等待部署完成並登入 Prism Element

等待 **Installation finished** 畫面出現後，使用瀏覽器開啟 `https://<Cluster-VIP>:9440`（或任一 CVM IP）登入 Prism Element（首次登入密碼依原廠文件，登入後立刻變更並接續執行 [Nutanix 安裝後基礎設定](./post-install.md)）。

## 驗證

1. 使用 SSH 登入任一台 CVM，確認叢集服務皆為 `UP`：

```bash
cluster status
```

預期結果：各節點 CVM 與所有核心服務皆顯示為 `UP`。

2. 執行完整 NCC 健康檢查：

```bash
ncc health_checks run_all
```

預期結果：所有檢查回報 `PASS` 或 `INFO`；若出現 `WARN` 或 `FAIL`，依輸出提示的 KB 排除後再投入使用。

## 復原

若部署參數填錯或中途失敗需重做：

- 在確認節點尚未投入任何正式工作負載的前提下，於結果頁面點選 **Reset** 回到 **Start** 頁面，修正網路／IP／映像設定後重新執行 Foundation 映像流程（會再次清空節點並重建叢集）。

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| Foundation 無法自動探索節點 | 確認工作站與節點在同一個 L2 廣播網域；若網路有切 VLAN，先在節點端設定 VLAN tag，或改用手動輸入 IPMI IP |
| 映像階段卡在 IPMI 掛載虛擬媒體失敗 | 確認 IPMI 網路可達 Foundation 主機、IPMI 認證正確，且防火牆未阻擋 IPMI 與虛擬媒體所需連接埠 |
| 叢集建立完成但部分服務無法啟動 | 檢查所有 CVM 與 AHV 主機是否在同一子網路且時間同步（NTP）正常，再看 `cluster status` 與 `ncc health_checks run_all` |
