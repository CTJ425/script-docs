---
title: VMware vSAN 8 建置與維運
description: 確認 vSAN 8 的硬體與網路需求、建立叢集、選對維護模式的資料移轉方式、整座關機與開機，以及升級順序。
status: draft
appliesTo: [VMware vSAN 8.0 Update 1 以上, VMware vSphere 8]
updated: 2026-12-24
source:
  - title: VMware vSAN 8.0 documentation
    url: https://techdocs.broadcom.com/us/en/vmware-cis/vsan/vsan/8-0.html
tags: [vmware, vsan, vsphere, storage, hci]
---

vSAN 把各台 ESXi 的本機磁碟組成一個共用 datastore。因為資料就存在主機上，**主機重新開機、關機、升級都會影響儲存**，這是它和外接儲存最大的差別。

## 適用版本

本頁適用 vSAN 8.0 U1 以上。9.x 的內容已併入 VMware Cloud Foundation 9 文件。

vSAN 8 有兩種架構，磁碟的組成方式不同：

| | OSA（原有架構） | ESA（Express） |
| --- | --- | --- |
| 磁碟 | 每個磁碟群組 1 顆快取碟加上容量碟 | 每台主機一個儲存池，不分快取與容量 |
| 需要的裝置 | SAS、SATA 或 PCIe | 經認證的 NVMe TLC |
| 網路 | 混合式專用 1 GbE；全快閃 10 GbE | 最低 10 GbE，建議 25 GbE 以上 |
| 主機記憶體 | 至少 32 GB，依磁碟群組增加 | 至少 128 GB |

## 安裝

### 規劃

- 控制器、磁碟、驅動與**韌體版本**都要在 VMware Compatibility Guide 裡。未認證的組合可能造成資料遺失。
- 至少 3 台主機，**建議 4 台以上**。只有 3 台時不能做完整資料移轉，壞一台也沒有地方重建。兩台主機的叢集要另有一台見證主機。
- 每台主機的硬體與設定要一致。
- OSA 的 RAID 控制器用直通或 RAID 0 模式，並關閉控制器快取。
- 要給 vSAN 用的磁碟不能有 VMFS 或開機分割區。

網路：

- 每台主機都要有一個給 vSAN 流量的 VMkernel 介面，不提供容量的主機也要。
- 單一站台內的主機間延遲不超過 1 ms RTT；延伸叢集兩站之間不超過 5 ms，到見證主機不超過 200 ms。
- 用獨立 VLAN。多張網卡用 NIC teaming 做備援，**不要**在同一網段放兩個 vSAN VMkernel 介面。
- jumbo frame 要全路徑一致才開。

### 建立叢集

新叢集用 vSphere Client 的 **Quickstart** 最省事，它會套用建議值並檢查設定：

1. 建立叢集並啟用 vSAN，HA 先不要開。選好 OSA 或 ESA。
2. 加入主機。各主機的 ESXi 版本與修補層級要相同，而且事先不能有網路或 vSAN 設定。
3. 依精靈設定 Distributed Switch、vSAN 與 vMotion 網路，並認領磁碟。
4. 指派 vSAN 授權，Quickstart 不會代勞。
5. 最後才啟用 vSphere HA。

既有叢集則按 **Skip Quickstart** 改為手動設定。

### 確認

到叢集的 **Monitor > vSAN > Skyline Health**，把警告處理完。也可以在 ESXi 上查，成員數要等於主機數：

```bash
esxcli vsan cluster get
esxcli vsan network list
esxcli vsan health cluster list
```

## 維護

### 主機維護模式

重新開機、關機或斷線前都要先進入維護模式，並選資料移轉方式：

| 選項 | 什麼時候用 |
| --- | --- |
| **Ensure accessibility**（預設） | 短暫維護、升級。速度快，但期間保護力下降 |
| **Full data migration** | 永久移除主機，或維護時間長。需要 4 台以上與足夠空間 |
| **No data migration** | 一般不要用，部分虛擬機可能無法存取 |

> [!CAUTION]
> 用 Ensure accessibility 時，若政策只容許一個故障，維護期間又壞了另一台主機或磁碟，**可能遺失資料**。先確認備份可用，而且一次只維護一台。

1. 確認 Skyline Health 正常，**Monitor > vSAN > Resyncing Objects** 沒有進行中的工作。
2. 在主機按右鍵，選 **Maintenance Mode > Enter Maintenance Mode**。對話框會列出要搬多少資料、有多少物件會不符合政策或無法存取。
3. 維護完成後離開維護模式，**等重新同步完成**，再處理下一台。

vCenter 不能用時，先關閉該主機上的虛擬機，再用指令：

```bash
esxcli system maintenanceMode set --enable 1 --vsanmode=ensureObjectAccessibility
esxcli system maintenanceMode get
```

離開維護模式：

```bash
esxcli system maintenanceMode set --enable 0
```

### 整座叢集關機

用 **Shutdown Cluster** 精靈，它會依正確順序處理 HA、系統虛擬機與主機。

1. 確認 Skyline Health 正常，重新同步已完成。
2. 關閉叢集上的虛擬機。vCenter、vCLS、File Service，以及 vCenter 依賴的 DNS、AD **先不要關**。
3. 有主機開啟 lockdown mode，就把 `root` 加進例外使用者。
4. 在叢集按右鍵，選 **Shutdown cluster**。預檢全綠才能繼續。
5. vCenter 在這個叢集上時，**抄下精靈顯示的 orchestration host IP**，並把 DNS、AD 列為例外虛擬機。
6. 輸入原因，按 **Shutdown**。

不要逐台進維護模式再關機，也不要為了關機而停用 vSAN。需要手動程序時，照原文 [Manually Shut Down and Restart](https://techdocs.broadcom.com/us/en/vmware-cis/vsan/vsan/8-0/vsan-administration/expanding-and-managing-a-vsan-cluster/shutting-down-and-restarting-the-vsan-cluster/shutting-down-the-vsan-cluster.html) 執行，其中的 `reboot_helper.py` 只能在一台主機上跑。

重新開機：

1. 開啟所有主機。vCenter 在叢集上時，等它自動啟動。
2. 在叢集按右鍵，選 **Restart cluster**。
3. 檢查 Skyline Health，再開啟其他虛擬機。

### 更換磁碟

1. 在 **Configure > vSAN > Disk Management** 找到故障裝置，開啟定位燈。
2. 從 vSAN 移除該裝置，選擇資料移轉方式。
3. 換上相容清單內的磁碟，再認領它。
4. 等重新同步完成，確認 Skyline Health。

OSA 的**快取碟**故障會讓整個磁碟群組失效，要重建群組。各種情況的步驟見[更換硬體元件](https://techdocs.broadcom.com/us/en/vmware-cis/vsan/vsan/8-0/vsan-monitoring/handling-failures-and-troubleshooting-virtual-san/handling-failures-in-virtual-san/replacing-existing-hardware-components-in-vsan-cluster.html)。

### 升級

先確認備份、相容清單與韌體，再依序進行：

1. **vCenter Server**
2. **ESXi 主機**，用 vSphere Lifecycle Manager 逐台滾動。它預設用 Ensure accessibility。
3. **磁碟格式**，所有主機都升完才做
4. 驗證 Skyline Health

見證主機的順序依架構不同：

| 架構 | 見證主機 |
| --- | --- |
| 延伸叢集，專用見證 | 比資料主機**先**升 |
| 兩節點叢集，共用見證 | 所有使用它的叢集都升完**之後**才升。在那之前也不要升磁碟格式，否則叢集可能分裂 |

磁碟格式升級在 **Configure > vSAN > Disk Management**，先按 **Pre-check Upgrade** 再按 **Upgrade**。從第 3 版格式起只更新中繼資料，通常幾分鐘。過程中主機不能在維護模式。

> [!WARNING]
> 磁碟格式升級後**不能把主機降回舊版**，也不能再加入某些舊版主機。先讓新版 ESXi 穩定運作一段時間再升。

### 變更 vSAN 網路

啟用 vSAN 後，HA 的心跳走 vSAN 網路。改網路前先停用 HA 的 Host Monitoring，改完後對每台主機執行 **Reconfigure HA**，再重新啟用。

## 常見問題

| 現象 | 檢查方向 |
| --- | --- |
| 叢集分裂（partition） | 用 `esxcli vsan cluster get` 比對各主機的成員數，再查 VLAN、MTU 與 VMkernel 設定。 |
| 新主機加入後容量沒增加 | 新主機的磁碟不會自動加入，要手動認領。 |
| 無法選 Full data migration | 只有 3 台主機或 3 個 fault domain，或剩餘空間不足。 |
| 重新同步很久 | 用 `esxcli vsan debug resync list` 看剩餘量，期間不要再維護其他主機。 |
| 開機後出現 `Cannot find vSphere HA master agent` | 停用 HA，再重新啟用。 |
| 多台主機故障後，虛擬機開不起來 | 最後故障的那台可能有最新的資料，要讓它恢復。 |

不靠 vCenter 檢查物件健康：

```bash
esxcli vsan debug object health summary get
esxcli vsan debug disk summary get
```

## 原廠文件

- [vSAN 8.0 documentation](https://techdocs.broadcom.com/us/en/vmware-cis/vsan/vsan/8-0.html)
- [Planning and Deployment](https://techdocs.broadcom.com/us/en/vmware-cis/vsan/vsan/8-0/planning-and-deployment.html)
- [Maintenance mode](https://techdocs.broadcom.com/us/en/vmware-cis/vsan/vsan/8-0/vsan-administration/expanding-and-managing-a-vsan-cluster/working-with-members-of-vsan-cluster-in-maintenance-mode.html)、[Upgrading the disk format](https://techdocs.broadcom.com/us/en/vmware-cis/vsan/vsan/8-0/vsan-administration/upgrading-the-vsan-cluster/about-the-virtual-san-disk-format/upgrading-vsan-disk-format-using-vsphere-client.html)
- [Using esxcli with vSAN](https://techdocs.broadcom.com/us/en/vmware-cis/vsan/vsan/8-0/vsan-monitoring/handling-failures-and-troubleshooting-virtual-san/using-esxcli-commands-with-vsan.html)
