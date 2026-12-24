---
title: HPE VM Essentials（HVM 叢集）
description: 安裝 HVM 主機、部署 Manager、建立叢集，並涵蓋主機維護模式、9.x 升級順序、Manager 備份與故障檢查。
status: draft
appliesTo: [HPE VM Essentials 9.1.2, HPE Morpheus Software 9.1.2, HVM OS 24.04, HVM cluster layout 1.3]
updated: 2026-12-24
source:
  - title: HPE Morpheus Software 9.1.2 documentation
    url: https://docs.morpheusdata.com/en/9.1.2/
tags: [hpe, vme, hvm, kvm, virtualization, morpheus]
---

HPE VM Essentials（VME）用 KVM 主機組成叢集，由一台叫 **Manager** 的虛擬機管理。它和 Morpheus Enterprise 用同一套軟體、不同授權，所以操作步驟寫在 Morpheus 的文件裡。

Manager 停機時，叢集的仲裁與虛擬機故障移轉仍會運作，只是暫時不能從網頁管理。

## 適用版本

| Manager | HVM OS | 叢集 layout |
| --- | --- | --- |
| 9.0.x | 24.04 | 1.2、1.3 |
| 9.1.x | 24.04 | 1.3 |
| 9.1.x | 26.04 | 2.0 |

本頁以 **9.1.2、HVM OS 24.04、layout 1.3** 為主。layout 1.3 與 2.0 是並行的兩條線，原廠沒有提供就地轉換的方法，建叢集前就要選好。

8.0.x 的安裝畫面不同（在主機執行 `hpe-vm` 選單），請看 HPE Support 上對應版本的手冊。

## 安裝

### 規劃

| 項目 | 需求 |
| --- | --- |
| 主機數 | 標準叢集 3 台。使用 GFS2 共用儲存時可以 2 台，但要另有一台見證（witness） |
| CPU | 64 位元 x86，BIOS 開啟 VT-x／AMD-V，以及 VT-d／AMD-Vi |
| 記憶體 | 叢集主機至少 32 GB，正式環境通常 64 GB 以上；用 Ceph 時每顆資料碟再加 4 GB |
| 資料碟（Ceph） | 至少 500 GB，**不要做 RAID** |
| 網路 | 每台主機固定 IP；融合式儲存需要 10 Gbps。整條路徑都設好才開 jumbo frame |
| 容量 | 留一台主機的餘裕（N+1），否則無法進入維護模式 |

防火牆要放行：

| 來源 → 目的 | 埠 |
| --- | --- |
| 主機 → Manager | TCP 443 |
| Manager → 主機 | TCP 22、7443 |
| 主機 ↔ 主機 | TCP 22、7443，UDP 5404–5406 |
| 主機 ↔ 主機（Ceph） | TCP 3300、6789、6800–7300 |
| Manager → 虛擬機 | TCP 22；Windows 為 5985、5986 |

### 安裝每台主機

1. 從 HPE My Software Center 下載 HVM OS ISO，核對檢查碼，再用 iLO 虛擬媒體或 USB 開機。
2. 安裝程式和 Ubuntu Server 相同。設定固定 IP、選對系統碟，並建立有 `sudo` 權限的帳號。
3. 重新開機並移除 ISO，確認能用 SSH 登入，而且 DNS 解析正常。

之後若要改網路，請從 iLO 主控台操作，先備份 `/etc/netplan/` 裡的檔案，再用 `sudo netplan try` 套用；沒有按確認，它會嘗試自動還原。

### 部署 Manager

只需要在**一台**主機上部署。

1. 在自己的 Windows 或 macOS 電腦掛載 HVM ISO，執行裡面的 **HPE Morpheus Manager Installer**。
2. 輸入主機的 SSH 資訊，按 **Test Connection**，核對主機指紋。
3. 填 Manager 虛擬機的 IP、遮罩、閘道、DNS 與 Appliance URL。遮罩要寫成 `255.255.255.0`；寫成 `/24` 不會被擋下，但部署可能失敗。
4. 確認管理網路的 virtSwitch，需要時指定 VLAN 或 Proxy。
5. 選虛擬機大小（最小是 2 vCPU、12 GB）與 QCOW2 映像檔，並填管理者帳號。
6. 預檢全部通過後按 **Deploy**。

映像檔上傳超過 60 分鐘會逾時。網路慢的話，先用 `scp` 把**同檔名**的映像檔放到主機的 `/var/lib/libvirt/images/`，安裝程式看到大小相同就會跳過上傳。

初次設定附的授權是評估用，叢集最多 3 台主機。要建更大的叢集，先加入正式授權。

### 建立叢集

1. **Infrastructure > Clusters > Add Cluster**，類型選 HVM，layout 選 **HVM 1.3**。
2. 填入所有主機的 IP、SSH 帳密，以及管理、儲存、運算網路的介面。使用 Ceph 才填 Data Device。
3. 按 **Complete**。Manager 會自動安裝套件、設定網路與叢集服務。
4. 使用 iSCSI 時，到叢集的 **Storage > iSCSI** 加入目標，再建立 HPE Clustered Datastore（GFS2）。
5. 選一個可靠的 GFS2 datastore，啟用 **Heartbeat Target**。虛擬機自動復原要靠它。

兩台主機的叢集要先建叢集、再指定見證，最後才加 GFS2 datastore。順序與見證的部署方式見 [Two-Node Clusters with a Witness](https://docs.morpheusdata.com/en/9.1.2/infrastructure/clusters/hvm/two_node_clusters.html)。

### 確認叢集健康

在 **Clusters > 叢集 > Summary > Quorum**，應看到狀態 `ACHIEVED`、所有節點 `ONLINE`、Lockspaces `OK`。也可以在主機上查：

```bash
curl -k https://localhost:7443/quorum
corosync-quorumtool -l
sudo dlm_tool status -v
mount | grep gfs2
```

layout 1.3 起由 Agent 決定仲裁，**以 Quorum 面板為準**。`corosync-quorumtool` 只用來看成員，它顯示的 `Quorate` 不代表叢集狀態。

## 維護

### 主機維護模式

關機或重新開機前，一定要先進入維護模式。直接關機會被當成主機故障，約 140 秒後觸發虛擬機故障移轉。

1. 確認叢集健康，其他主機有足夠記憶體（移入後使用率不能超過 95%）。
2. 處理搬不走的虛擬機：釘選（pinned）在這台的先手動移走；開機中且使用本機儲存的，先關機或把磁碟移到共用儲存。
3. **Clusters > 叢集 > Hosts > 主機 > Actions > Enter Maintenance Mode**，等狀態變成 `maintenance`。
4. 維修或重新開機。
5. 選 **Exit Maintenance Mode**，再確認一次 Quorum。

虛擬機不會自動搬回來，要靠 Dynamic Placement 或手動遷移。

### 升級順序

**Manager 永遠先升，再升叢集。** 新版 Manager 才帶有叢集更新的定義。

升到 9.1.2 的最低版本是 **8.0.13**；更舊的版本要先升到 8.0.13。確切路徑以 [Compatibility](https://docs.morpheusdata.com/en/9.1.2/release_notes/compatibility.html) 的表格為準。

### 升級 Manager

升級前先備份（見下一節）。從 My HPE Software Center 下載 `.deb`，放到 Manager 虛擬機後執行：

```bash
df -h /var/opt/morpheus
sudo morpheus-ctl stop morpheus-ui
sudo dpkg -i morpheus-appliance_<版本>-1_amd64.deb
sudo morpheus-ctl reconfigure
```

新的節點套件約需 3.5 GB。空間不夠時，原廠允許在安裝套件之後、執行 `reconfigure` 之前，清掉 `/var/opt/morpheus/package-repos/` 底下的舊套件。

網頁若遲遲沒出現，看紀錄：

```bash
sudo morpheus-ctl tail morpheus-ui
```

完成後確認能登入、所有叢集都在、Quorum 為 `ACHIEVED`，再進行下一步。

### 升級叢集與 Agent

1. 確認 Quorum 正常、datastore 都健康、沒有釘選的虛擬機、沒有其他維護作業。
2. 在叢集的動作選單選擇可用的更新。系統會逐台升級 Agent、進入維護模式、更新、離開維護模式。
3. 從 layout 1.2 升到 1.3 也走這個流程。Pacemaker 會被移除，之後 `pcs` 指令不能再用。
4. 若這次 Manager 更新沒有附叢集更新，就到各主機的 **Actions > Upgrade Agent** 手動升級 Agent。

更新失敗時，系統會還原失敗的主機與先前已更新的主機。先排除原因再重試。

> [!WARNING]
> 不要在 HVM 主機執行 `do-release-upgrade`、更換套件來源，或把 24.04 直接升成 26.04。一般的 `apt upgrade` 原廠文件說法不一：升級指南禁止，生命週期頁則允許透過 HPE 的 Apt 鏡像更新。保守做法是只用叢集更新流程，有需要再向 HPE 確認。

### 備份 Manager

內建的 **Administration > Settings > Backups** 只備份資料庫，不足以完整還原。下列項目要一起保存在 Manager 與它所在主機**以外**的地方：

- 資料庫備份
- `/var/opt/morpheus/morpheus-ui`，包含擁有者與權限
- `/etc/morpheus/morpheus.rb`、`/etc/morpheus/morpheus-secrets.json` 與憑證
- 部署紀錄：版本、主機名稱、IP、DNS、閘道

`morpheus-secrets.json` 是機密，備份要加密並限制存取。還原時，新的 Manager 必須和備份時同版本。

> [!CAUTION]
> Manager 所在主機故障時，先確定舊主機已經隔離，再於別處啟動。兩台相同的 Manager 同時執行可能損壞資料。

## 常見問題

| 現象 | 檢查方向 |
| --- | --- |
| 節點顯示 `OFFLINE` | 檢查主機間的網路、TCP 7443，以及主機上的 Agent。 |
| 節點被隔離（fenced） | 先查出斷線原因並修復網路或儲存路徑，再重新開機讓它加回。**不要手動確認 fence**。 |
| 無法進入維護模式 | 其他主機記憶體不足，或有釘選、使用本機儲存的虛擬機。 |
| Manager 部署失敗 | 先看遮罩格式，再按 **View Logs**；主機端紀錄在 `/var/log/hvmcli/`。 |
| 兩節點叢集顯示 `Quorate: No` | 可能是正常的，以 Quorum 面板的 `ACHIEVED` 為準。 |
| `reconfigure` 卡住 | 執行 `sudo systemctl restart morpheus-runsvdir`，再重跑一次 `reconfigure`。 |

要查 DLM 與 GFS2 的核心訊息：

```bash
sudo journalctl -u dlm --since "1 hour ago"
sudo grep -iE 'gfs2|dlm' /var/log/kern.log | tail -n 50
```

## 原廠文件

- [Preparing HVM Hosts](https://docs.morpheusdata.com/en/9.1.2/getting_started/installation/hvm_host_prep.html)、[HPE Installer](https://docs.morpheusdata.com/en/9.1.2/getting_started/installation/singleNode/hpe_installer.html)
- [Building New HVM Clusters](https://docs.morpheusdata.com/en/9.1.2/infrastructure/clusters/hvm/building_clusters.html)、[Host Maintenance](https://docs.morpheusdata.com/en/9.1.2/infrastructure/clusters/hvm/host_maintenance.html)
- [HVM Deployment Upgrade Guide](https://docs.morpheusdata.com/en/9.1.2/getting_started/guides/hvm_upgrade_guide.html)、[Upgrading Clusters](https://docs.morpheusdata.com/en/9.1.2/infrastructure/clusters/hvm/upgrading.html)
- [Backup and Restore](https://docs.morpheusdata.com/en/9.1.2/getting_started/guides/backup_restore.html)、[Troubleshooting](https://docs.morpheusdata.com/en/9.1.2/infrastructure/clusters/hvm/troubleshooting.html)
