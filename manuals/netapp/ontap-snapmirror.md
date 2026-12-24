---
title: ONTAP SnapMirror 異地複寫與切換
description: 建立叢集與 SVM 對等、設定磁碟區 SnapMirror、災難時切換到目的端，以及原站恢復後切回。
status: draft
appliesTo: [NetApp ONTAP 9.6 以上, 'AFF、FAS、ASA（不含 ASA r2）']
updated: 2026-12-24
source:
  - title: ONTAP 9 documentation - SnapMirror volume replication
    url: https://docs.netapp.com/us-en/ontap/data-protection/snapmirror-replication-workflow-concept.html
tags: [netapp, ontap, snapmirror, replication, disaster-recovery]
---

這一頁的範例固定使用下列名稱，每段指令前都註明要在哪一端執行。

| | 來源端 | 目的端 |
| --- | --- | --- |
| 叢集 | `cluster1` | `cluster2` |
| SVM | `svm1` | `svm_backup` |
| 磁碟區 | `volA` | `volA_dst` |
| Intercluster LIF | `192.0.2.11`、`192.0.2.12` | `198.51.100.11`、`198.51.100.12` |

## 適用版本

- ONTAP 9.6 以上的磁碟區非同步 SnapMirror。
- 兩端版本必須在[相容表](https://docs.netapp.com/us-en/ontap/data-protection/compatible-ontap-versions-snapmirror-concept.html)內，方向不拘。兩端版本差太多會不相容，升級任一端之前都要查。
- SVM DR、SnapMirror synchronous 與 ASA r2 的規則不同，不在本頁範圍。

## 安裝

### 前置需求

- 每個節點都有一個 intercluster LIF，且兩端所有 intercluster LIF 都能互通。
- 防火牆放行 ICMP、TCP 11104、TCP 11105，以及 HTTPS。
- 兩端時間同步。
- 來源與目的磁碟區的語言（language）設定相同。

### 建立 intercluster LIF

兩端的**每個節點**各建一個：

```text
network interface create -vserver cluster1 -lif icl01 -service-policy default-intercluster -home-node cluster1-01 -home-port e0c -address 192.0.2.11 -netmask 255.255.255.0
network interface show -service-policy default-intercluster
```

### 建立叢集對等

在**目的端**產生通行碼。它只顯示一次，請用安全的方式交給來源端：

```text
cluster peer create -generate-passphrase -offer-expiration 2days -peer-addrs 192.0.2.11,192.0.2.12 -initial-allowed-vserver-peers svm_backup
```

在**來源端**加入，依提示輸入通行碼：

```text
cluster peer create -peer-addrs 198.51.100.11,198.51.100.12
```

兩端都確認狀態是 `Available`：

```text
cluster peer show
cluster peer health show
```

### 建立 SVM 對等

在**來源端**執行。目的端已經預先授權 `svm_backup`，不必再手動接受：

```text
vserver peer create -vserver svm1 -peer-vserver svm_backup -peer-cluster cluster2 -application snapmirror
vserver peer show
```

### 建立複寫關係

以下都在**目的端**執行。先建排程，範例是每天 03:00：

```text
job schedule cron create -name daily_0300 -hour 3 -minute 0
```

選一個政策：

| 政策 | 用途 |
| --- | --- |
| `MirrorAllSnapshots` | 災難復原，目的端和來源端相同 |
| `XDPDefault` | 長期保留快照（SnapVault） |
| `MirrorAndVault` | 兩者合一 |

一個指令完成目的磁碟區、關係與初始化。目的磁碟區會自動命名為 `volA_dst`：

```text
snapmirror protect -path-list svm1:volA -destination-vserver svm_backup -policy MirrorAllSnapshots -schedule daily_0300
```

這個指令結束**不代表初始化完成**。等 Mirror State 變成 `Snapmirrored`，Healthy 為 `true`：

```text
snapmirror show -destination-path svm_backup:volA_dst
```

初始化途中若節點重新開機，不會自動接續，要重新執行 `snapmirror initialize`。

> [!NOTE]
> SnapMirror 複寫的是資料。DNS、匯出規則、CIFS 分享、LUN 對應都要在目的端另外準備，否則切換後客戶端還是連不上。

## 維護

### 日常檢查

```text
snapmirror show -fields state,status,healthy,lag-time
snapmirror show -healthy false -instance
```

`lag-time` 是目的端落後的時間，也就是災難時可能損失的資料量。超過排程間隔就要查原因。

### 切換到目的端

> [!CAUTION]
> 切換後，最後一次複寫之後寫入來源端的資料不會在目的端。**計畫性切換**要先停止寫入來源端，再執行一次 `snapmirror update` 並等它完成。

在**目的端**執行：

```text
snapmirror quiesce -source-path svm1:volA -destination-path svm_backup:volA_dst
snapmirror abort -source-path svm1:volA -destination-path svm_backup:volA_dst
snapmirror break -source-path svm1:volA -destination-path svm_backup:volA_dst
snapmirror show -destination-path svm_backup:volA_dst
```

狀態變成 `Broken-off` 後，目的磁碟區可以寫入。再掛載磁碟區、設定分享或 LUN 對應，並把客戶端指到目的端。

### 切回來源端

原站恢復後，先把切換期間的新資料反向同步回去。

> [!CAUTION]
> 反向 `resync` 會**丟棄來源端 `volA` 在共同快照之後的資料**。執行前確認那些資料不要了，或已另外備份。路徑寫反會覆蓋正在使用的資料。

1. 在**來源端**建立反向關係，可在離峰先做：

   ```text
   snapmirror resync -source-path svm_backup:volA_dst -destination-path svm1:volA
   snapmirror show -destination-path svm1:volA
   ```

   兩端沒有共同快照時會失敗，只能重新 `initialize`，等於全部重傳。

2. 停止客戶端存取目的端。`vserver stop` 會停掉**整個** SVM，有其他服務共用時，改用卸載單一磁碟區等方式。
3. 在**來源端**做最後一次同步，每一步都等上一步完成：

   ```text
   snapmirror update -source-path svm_backup:volA_dst -destination-path svm1:volA
   snapmirror quiesce -source-path svm_backup:volA_dst -destination-path svm1:volA
   snapmirror break -source-path svm_backup:volA_dst -destination-path svm1:volA
   snapmirror delete -source-path svm_backup:volA_dst -destination-path svm1:volA
   ```

4. 在**目的端**釋放反向關係，再恢復原本方向：

   ```text
   snapmirror release -source-path svm_backup:volA_dst -destination-path svm1:volA
   snapmirror resync -source-path svm1:volA -destination-path svm_backup:volA_dst
   ```

5. 把客戶端指回來源端，確認 `snapmirror show` 恢復 `Snapmirrored`。若停過目的端 SVM，用 `vserver start` 重新啟動。

### 定期演練

不必中斷複寫就能驗證資料：在目的端用 FlexClone 從最新快照建立可寫的副本，測完刪除。至少每年做一次完整的切換與切回演練。

## 常見問題

| 現象 | 檢查方向 |
| --- | --- |
| 叢集對等不是 `Available` | 防火牆的 11104／11105、路由，以及每一對 intercluster LIF 是否互通。 |
| 通行碼錯誤或過期 | 在目的端重新產生。 |
| `lag-time` 持續增加 | 頻寬不足、排程太密，或前一次傳輸失敗。看 `snapmirror show -instance` 的 Last Transfer Error。 |
| `resync` 失敗，找不到共同快照 | 快照被刪除。確認後重新初始化，並檢查保留政策。 |
| 目的端空間不足 | 目的 local tier 與磁碟區要能容納快照保留量。 |

## 原廠文件

- [SnapMirror replication workflow](https://docs.netapp.com/us-en/ontap/data-protection/snapmirror-replication-workflow-concept.html)、[Create a relationship in one step](https://docs.netapp.com/us-en/ontap/data-protection/create-replication-relationship-one-step-task.html)
- [Cluster peering prerequisites](https://docs.netapp.com/us-en/ontap/peering/prerequisites-cluster-peering-reference.html)、[Create a cluster peer relationship](https://docs.netapp.com/us-en/ontap/peering/create-cluster-relationship-93-later-task.html)
- [Make the destination volume writeable](https://docs.netapp.com/us-en/ontap/data-protection/make-destination-volume-writeable-task.html)、[Reactivate the original source volume](https://docs.netapp.com/us-en/ontap/data-protection/reactivate-original-source-volume-task.html)
