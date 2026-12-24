---
title: NetApp 7-Mode 線上新增磁碟擴充櫃（Hot-Add）
description: 歷史紀錄：在 Data ONTAP 8.2 7-Mode 環境規劃 Shelf ID、單路徑輪流接線新增 SAS 磁碟櫃、指派硬碟並擴充 aggregate。
status: deprecated
appliesTo: [NetApp Data ONTAP 8.2 7-Mode, SAS Disk Shelf]
updated: 2026-12-24
source:
  - title: Data ONTAP 8.2 Storage Management Guide for 7-Mode
    url: https://docs.netapp.com/a/ontap/7-mode/8.2.4/Storage-Management-Guide-For-7-Mode.pdf
  - title: NetApp ONTAP 9 Disks and local tiers（現行版本替代文件）
    url: https://docs.netapp.com/us-en/ontap/disks-aggregates/index.html
tags: [netapp, ontap, 7-mode, storage, disk-shelf]
---

> [!WARNING]
> 本頁為 2016 年舊環境的歷史紀錄。NetApp Data ONTAP 7-Mode 已停止支援，不再提供更新。現行環境請參考 [NetApp ONTAP 9 Disks and local tiers](https://docs.netapp.com/us-en/ontap/disks-aggregates/index.html)。

在運行中的 Data ONTAP 7-Mode HA 雙控制器線上擴充 SAS 磁碟櫃（hot-add）時，核心原則是**一次只動一條 SAS 路徑**，每次拔線前都要確認另一條路徑處於正常連線狀態，避免儲存中斷。

## 適用範圍

- **適用**：Data ONTAP 8.2 7-Mode 雙控制器 HA 系統，線上串接新的 SAS 磁碟擴充櫃（例如 DS2246）並將新硬碟加入既有 aggregate。
- **不適用**：非多路徑（單路徑）環境、ONTAP 9 叢集模式，或需離線冷安裝的機櫃佈線變更。
- **變更內容**：設定新機櫃 Shelf ID、在雙路徑保護下串接 SAS 與 ACP 纜線、暫時關閉並還原 `disk.auto_assign`、指派新硬碟並加入目標 aggregate。
- **所需權限**：Data ONTAP 7-Mode 管理員權限，以及機房現場硬體接線權限。
- **服務影響**：正確依單路徑順序操作可維持 I/O 不中斷；若同時拔除兩條 SAS 路徑會直接導致該串鏈所有磁碟離線。**硬碟一旦加入 aggregate 的 RAID group 就無法再移除**。

## 事前準備

1. 確認目標新磁碟櫃的 Shelf ID 在同一串鏈（stack）中唯一（不可與既有磁碟櫃重複），上架通電前先設定完成；完成後先通電確認無硬體故障燈。
2. 在 HA **兩台控制器各自執行**以下指令，確認雙路徑健康，並記錄 `disk.auto_assign` 原值與目標 aggregate 的 `raidsize` 原值（供復原用）：

```text
storage show disk -p
options disk.auto_assign
aggr status -v
```

預期結果：兩台控制器各自執行 `storage show disk -p` 時，每顆既有硬碟的 `PRIMARY` 與 `SECONDARY` 欄位都應有值。

3. 確認目標 aggregate 預期的 RAID 群組大小（若計畫調整 `raidsize`，請在加入硬碟前先確認規劃）。

## 執行步驟

### 1. 發送開始通知並於雙控制器關閉自動指派

在 HA 兩個控制器皆執行：

```text
options autosupport.doit "SHELF HOT-ADD"
options disk.auto_assign off
```

### 2. 逐路徑串接 SAS 纜線（一次只動一條路徑）

> [!CAUTION]
> **嚴禁同時拔除 A、B 兩條 SAS 路徑的纜線。** 每次只中斷單一 IOM 路徑，接妥並用 `storage show disk -p` 確認該路徑恢復後，才能操作另一條路徑。

1. **串接第一條路徑（IOM A 側）**：
   - 先於雙控制器確認雙路徑皆在線上。
   - 找出既有串鏈末端磁碟櫃上連回對端控制器（形成雙路徑環路）的 IOM A 側 `circle` 埠 SAS 線並拔除。
   - 在兩台控制器各自執行 `storage show disk -p` 確認僅一條路徑暫時消失、另一條路徑仍維持有效。
   - 將剛拔下來的纜線改接到新磁碟櫃 IOM A 的 `circle` 埠，再拿一條新的 SAS 線連接「原本空出來的舊末端櫃 `circle` 埠」與「新磁碟櫃 IOM A 的 `square` 埠」。
   - 在兩台控制器各自執行 `storage show disk -p` 與 `sasadmin expander_map`，確認每顆既有硬碟的 `PRIMARY` 與 `SECONDARY` 都恢復有值，且系統已辨識新磁碟櫃。

2. **串接第二條路徑（IOM B 側）**：
   - 確認上一步 IOM A 路徑已恢復正常後，對 IOM B 側重複相同接法：將舊末端櫃 IOM B 連回控制器的 `circle` 埠線移接到新磁碟櫃 IOM B 的 `circle` 埠，再用新線把舊末端櫃空的 `circle` 埠接到新磁碟櫃 IOM B 的 `square` 埠。
   - 在兩台控制器各自執行 `storage show disk -p`，確認所有既有與新磁碟櫃硬碟的 `PRIMARY` 與 `SECONDARY` 欄位皆有值。

### 3. 串接 ACP 纜線（若有啟用 ACP）

比照串鏈末端延伸方式，將舊末端櫃 ACP `circle` 埠的線改接到新磁碟櫃 ACP `circle` 埠，再用一條新線連接舊末端櫃 ACP `circle` 埠與新磁碟櫃 ACP `square` 埠，並檢查 ACP 狀態：

```text
storage show acp
acpadmin list_all
```

### 4. 指派新硬碟給目標控制器

> [!IMPORTANT]
> `disk assign` 的對象是**硬碟名稱**（或搭配 `-n <數量> -o <owner>` 批次指派），**不可填 aggregate 名稱**。

列出未指派硬碟並指派給目標控制器（以下為單顆與批次兩種寫法範例，依實際需求擇一）：

```text
disk show -n
disk assign 0a.10.0
disk assign -n 12 -o controllerA
```

指派完成後，若事前準備記錄到 `disk.auto_assign` 原本為 `on`，於兩台控制器將其還原，並發送完成通知：

```text
options disk.auto_assign on
options autosupport.doit "SHELF HOT-ADD DONE"
```

### 5. 將新硬碟加入既有 aggregate（選用）

> [!WARNING]
> **硬碟加入 aggregate 的 RAID group 後就無法再移除。** 執行 `aggr add` 前務必再三確認目標 aggregate 名稱、硬碟清單、硬碟型別與預期的 RAID 群組大小。

必要時先調整目標 aggregate 的最大 RAID 群組大小（`<大小>` 依磁碟型別與規劃填入），再將新指派的 spare 硬碟加入目標 aggregate（以下為指定新增 RAID 群組的範例）：

```text
aggr status -v
aggr options aggr_data raidsize <大小>
aggr add aggr_data -g new -d 0a.10.0 0a.10.1 0a.10.2
```

## 驗證

1. 在兩台控制器各自確認所有硬碟的雙路徑與指派狀態：

```text
storage show disk -p
disk show -n
sasadmin expander_map
```

預期結果：兩台控制器各自輸出中，每顆新舊硬碟的 `PRIMARY` 與 `SECONDARY` 皆有值、無 `Not Owned` 硬碟，且 `expander_map` 列出新增的 Shelf ID。

2. 確認硬碟與 aggregate 狀態及韌體版本：

```text
sysconfig -r
aggr status -v
storage show disk -a
```

預期結果：新硬碟已正確歸屬為 spare 或納入目標 aggregate，且無故障告警。

## 復原

- **尚未執行 `aggr add` 前**：只要硬碟仍為 spare，可關閉 `disk.auto_assign` 後執行 `disk remove_ownership <disk_name>` 解除擁有權，再比照單路徑方式逐條復原 SAS 接線。
- **已執行 `aggr add` 後**：**無法將已加入 RAID group 的硬碟單獨移出 aggregate**；要回收該批硬碟只能先遷移走 aggregate 內所有 volume 並摧毀整個 aggregate。
- **已調整過的 `raidsize`**：若步驟 5 曾修改過最大 RAID 群組大小且需改回原值，可執行 `aggr options aggr_data raidsize <原值>` 還原（不影響既有已建立的 RAID group，僅套用於後續新增）。
- 最後務必確認 HA 雙節點的 `options disk.auto_assign` 已還原為事前準備記錄的原值。

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| 新磁碟櫃通電後系統看不到新硬碟 | 檢查 Shelf ID 是否與既有櫃重複（修改 Shelf ID 後需對磁碟櫃斷電重啟才會生效），並用 `sasadmin expander_map` 查拓撲 |
| `storage show disk -p` 顯示僅剩單路徑 | 確認對應 IOM 側的 `circle` → `square` SAS 纜線是否接穩，並檢查接頭鎖扣與線材狀態 |
| 執行 `aggr add` 報硬碟規格不符 | 確認新硬碟的轉速、介面型別與容量符合既有 aggregate 規則，或檢查是否誤把不應混用的硬碟放入清單 |
