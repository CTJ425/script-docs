---
title: ONTAP 9 不中斷升級
description: 規劃 ONTAP 升級路徑、做升級前檢查、用 System Manager 或 CLI 執行自動不中斷升級，以及升級後的確認項目。
status: draft
appliesTo: [NetApp ONTAP 9.14.1 至 9.20.1]
updated: 2026-12-24
source:
  - title: ONTAP 9 documentation - Upgrade ONTAP
    url: https://docs.netapp.com/us-en/ontap/upgrade/index.html
tags: [netapp, ontap, storage, upgrade]
---

自動不中斷升級（ANDU）會逐台接管、更新、交還，整個 HA pair 輪流完成。**單節點叢集做不到不中斷**，必須安排停機。

## 適用版本

常見起點的升級路徑：

| 目前版本 | 目標 | 路徑 |
| --- | --- | --- |
| 9.16.1 到 9.19.1 | 9.20.1 | 直接升級 |
| 9.15.1 | 9.19.1 | 直接升級 |
| 9.15.1 | 9.20.1 | 先到 9.19.1 |
| 9.14.1 | 9.18.1 | 直接升級 |
| 9.14.1 | 9.19.1、9.20.1 | 先到 9.18.1 |

更舊的版本與 MetroCluster，以[升級路徑表](https://docs.netapp.com/us-en/ontap/upgrade/concept_upgrade_paths.html)為準。先更新到目前版本的最新修補版，再往上升。

路徑分三種：「直接」只需要目標映像；「direct multi-hop」要同時載入中間版與目標版，系統連續完成；「multi-stage」則是分次做完整的升級。

## 維護

### 規劃與檢查

時間抓法：準備 30 分鐘、每個 HA pair 60 分鐘、升級後確認 30 分鐘。

1. 用 **Upgrade Advisor**（需要 SupportEdge 合約）或 **Upgrade Health Checker** 產生升級計畫。用了其中一種，就不必手動做完整的準備清單。
2. 讀目標版本 Release Notes 的「Upgrade cautions」。
3. 在 Hardware Universe 與 Interoperability Matrix 確認控制器、交換器與 SAN 主機支援目標版本。
4. 有 SnapMirror 的話，確認升級後**兩端版本仍相容**，見[相容表](https://docs.netapp.com/us-en/ontap/data-protection/compatible-ontap-versions-snapmirror-concept.html)。SVM DR 的限制更嚴。
5. 有 iSCSI、FC 主機時，確認每台主機到兩個節點都有路徑；CIFS 等有連線狀態的協定可能短暫中斷，要先通知使用者。

確認叢集健康，且沒有正在進行的工作：

```text
cluster show
storage failover show
storage disk show -broken
storage aggregate show -state !online
volume show -state !online
job show
```

確認資料 LIF 能移到別的節點。每個 LIF 的 Failover Targets 都要包含其他節點的埠：

```text
network interface show -service-policy *data* -failover
```

原廠建議升級前先重開管理處理器（SP／BMC），一次一台，不影響資料服務：

```text
system service-processor reboot-sp -node <節點>
```

### 用 System Manager 升級

1. **Cluster > Overview**，右上角選單選 **ONTAP Update**。
2. 在 **Cluster Update** 分頁上傳映像檔，或從 HTTP 伺服器加入。
3. 選映像檔，按 **Validate**。錯誤一定要修正，警告也建議先處理。
4. 按 **Next**、**Update**。節點重新開機時，網頁會斷線再回到登入頁。

### 用 CLI 升級

從叢集管理 LIF 登入。先刪掉套件庫裡的舊套件，再載入目標映像：

```text
cluster image package show-repository
cluster image package delete -version <舊版本>
cluster image package get -url http://web.example.com/ontap/image.tgz
```

direct multi-hop 要再載入中間版本的映像，但檢查只針對目標版本做：

```text
cluster image validate -version <目標版本>
cluster image update -version <目標版本> -estimate-only
```

沒有錯誤後開始升級，並查看進度：

```text
cluster image update -version <目標版本>
cluster image show-update-progress
```

8 個節點以上預設用批次方式。要一次只升一個 HA pair，加上 `-force-rolling`。

遇到錯誤會暫停。先排除原因，再繼續：

```text
cluster image resume-update
```

> [!WARNING]
> 升級途中叢集是混合版本，不要長時間停在這個狀態，也不要做設定變更。無法排除就聯絡 NetApp 支援，不要自行降版。

### 升級後確認

所有節點都要是目標版本：

```text
set -privilege advanced
system node image show -version
system node upgrade-revert show
```

確認叢集的四個資料庫環。每個環各自看，所有節點的 epoch 與主節點要一致：

```text
cluster show
cluster ring show -unitname vldb
cluster ring show -unitname mgmt
cluster ring show -unitname vifmgr
cluster ring show -unitname bcomd
set -privilege admin
```

把 LIF 移回原本的埠：

```text
network interface show -fields home-port,curr-port
network interface revert *
```

最後：

- 更新磁碟認證套件（DQP）。它**不會**隨 ONTAP 升級更新。
- 確認 SnapMirror、備份與主機多路徑正常。
- 送出一次 AutoSupport，記錄升級完成：

```text
autosupport invoke -node * -type all -message "Finishing_NDU"
```

## 常見問題

| 現象 | 檢查方向 |
| --- | --- |
| 檢查出現警告 | 清單裡有些是要人工確認的項目。逐項確認，不要直接略過。 |
| 升級暫停在 LIF 移轉 | 目標節點的同一個 broadcast domain 沒有可用埠，修正後 `resume-update`。 |
| 節點版本不一致 | 升級尚未完成，看 `cluster image show-update-progress`。 |
| 使用外部 KMIP 金鑰伺服器 | 每個 HA pair 會超過一小時，把時間抓長。 |
| 升級後效能差 | 先確認 LIF 是否都回到 home port。 |

## 原廠文件

- [Upgrade ONTAP](https://docs.netapp.com/us-en/ontap/upgrade/index.html)、[Prepare for an upgrade](https://docs.netapp.com/us-en/ontap/upgrade/prepare.html)
- [Supported upgrade paths](https://docs.netapp.com/us-en/ontap/upgrade/concept_upgrade_paths.html)、[Automated upgrade](https://docs.netapp.com/us-en/ontap/upgrade/automated-upgrade-task.html)
- [Verify the cluster after an upgrade](https://docs.netapp.com/us-en/ontap/upgrade/task_verify_cluster_after_upgrade.html)
