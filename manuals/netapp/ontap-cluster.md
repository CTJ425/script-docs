---
title: ONTAP 9 叢集初始設定與磁碟維護
description: 用 System Manager 或主控台建立 ONTAP 叢集、確認時間同步與設定，並涵蓋故障磁碟更換、熱備與加碟。
status: draft
appliesTo: [NetApp ONTAP 9, 'AFF、FAS、ASA（不含 ASA r2）']
updated: 2026-12-24
source:
  - title: ONTAP 9 documentation - Create an ONTAP cluster
    url: https://docs.netapp.com/us-en/ontap/software_setup/setup-cluster.html
  - title: ONTAP 9 documentation - Remove a failed disk
    url: https://docs.netapp.com/us-en/ontap/disks-aggregates/remove-failed-disk-task.html
tags: [netapp, ontap, storage, cluster]
---

這一頁涵蓋硬體上架接線完成之後的叢集設定，以及日常會遇到的換碟與加碟。硬體安裝依機型不同，請看 NetApp 的硬體文件。

## 適用版本

- ONTAP 9.8 以上的 AFF、FAS、ASA。查核時最新版為 9.20.1。
- **ASA r2**（A1K、A90、A70、A50、A30、A20、C30）另有一套文件，不適用本頁。
- System Manager 裡的「local tier」就是 CLI 的「aggregate」。

## 安裝

### 事前準備

準備好這些資料：叢集名稱、管理者密碼、叢集管理 IP、每個節點的管理 IP、遮罩、閘道、DNS、NTP。所有節點都要接好叢集網路並**先開機**，才找得到彼此。

### 用 System Manager 建立（建議）

1. 給第一個節點管理 IP，兩種做法擇一：
   - Windows 電腦接到同一個網段，在「網路」裡找到節點並點選，會自動指派 IP。
   - 接上第一個節點的主控台，依精靈設定管理 IP。
2. 瀏覽器開 `https://<節點管理 IP>`，它會自動找到其他節點。
3. 填叢集名稱、密碼、叢集管理 IP，並勾選 DNS 與 NTP。
4. 按 **Submit**。完成後改用叢集管理 IP 登入。

### 用主控台建立

需要設定 IPv6-only 等特殊情況才用。在第一個節點的精靈選 `create`；確認它健康後，再到其他節點**一次一台**選 `join`。

精靈會預設啟用 AutoSupport，它會把系統診斷資訊送給 NetApp。不能對外傳送的環境，要先確認公司的規定。

### 確認叢集

`Health` 與 `Eligibility` 都要是 `true`：

```text
cluster show
network interface show
storage failover show
```

節點時間不同步會造成驗證與叢集問題。確認時間並加入 NTP 伺服器：

```text
cluster date show
cluster time-service ntp server create -server ntp1.example.com
cluster time-service ntp server show
```

最後用 Active IQ Config Advisor 檢查接線與設定（要登入 NetApp Support 下載）。

## 維護

### 更換故障磁碟

1. 找出故障磁碟，記下磁碟 ID 與型號：

   ```text
   storage disk show -broken
   ```

   有告警但**不在清單裡**，可能是部分故障，ONTAP 正在搶救資料（Rapid RAID Recovery）。等它出現在清單後再拔。

2. 點亮故障燈，確認位置：

   ```text
   storage disk set-led -action on -disk <磁碟名稱> 2
   ```

3. 依磁碟櫃的硬體文件拔出舊碟、裝上同型號的新碟。
4. 確認新碟已有擁有者，並成為熱備：

   ```text
   storage disk show -container-type unassigned
   storage aggregate show-spare-disks
   ```

> [!CAUTION]
> 拔碟前核對燈號與磁碟 ID，拔錯正常的磁碟可能讓 RAID 群組失去保護。拔下來的故障碟不要再裝回任何系統。

### 維持熱備數量

一般至少保留 2 顆熱備；多碟載體至少 2 顆，建議 4 顆。熱備不足時，磁碟故障後無法立即重建。

### 擴充 local tier

> [!WARNING]
> 磁碟加進 local tier 後**不能移除**。先用 `-simulate true` 看結果，並確認加完後仍有足夠熱備。

加入同類型、同容量的磁碟，HDD 至少一次 6 顆，SSD 至少 3 顆：

```text
storage aggregate show-spare-disks -original-owner <節點>
storage aggregate show-status -aggregate <名稱>
storage aggregate add-disks -aggregate <名稱> -diskcount <數量> -simulate true
```

模擬結果符合預期後，拿掉 `-simulate true` 再執行一次。要放進新的 RAID 群組，就加上 `-raidgroup new`。

也可以在 System Manager 的 **Storage > Tiers**，從該 local tier 的選單選 **Add Capacity**。

加新磁碟之前，先把磁碟認證套件（Disk Qualification Package，DQP）更新到最新，ONTAP 才認得新型號。

## 常見問題

| 現象 | 檢查方向 |
| --- | --- |
| System Manager 找不到其他節點 | 節點是否都已開機、叢集網路接線與交換器設定是否正確。 |
| `join` 失敗 | 前一台必須先完成加入；逐台進行。 |
| 新磁碟沒有變成熱備 | 可能沒有自動指派擁有者，用 `storage disk assign` 指定。 |
| 沒有 **Add Capacity** 選項 | 沒有可用的熱備磁碟。 |

## 原廠文件

- [Create an ONTAP cluster](https://docs.netapp.com/us-en/ontap/software_setup/setup-cluster.html)、[Synchronize the system time](https://docs.netapp.com/us-en/ontap/software_setup/task_synchronize_the_system_time_across_the_cluster.html)
- [Remove a failed disk](https://docs.netapp.com/us-en/ontap/disks-aggregates/remove-failed-disk-task.html)、[How hot spare disks work](https://docs.netapp.com/us-en/ontap/disks-aggregates/hot-spare-disks-work-concept.html)
- [Add capacity to a local tier](https://docs.netapp.com/us-en/ontap/disks-aggregates/add-disks-local-tier-aggr-task.html)
