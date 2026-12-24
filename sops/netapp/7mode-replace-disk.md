---
title: NetApp 7-Mode 更換故障硬碟
description: 歷史紀錄：在 Data ONTAP 8.2 7-Mode 確認故障硬碟、亮燈定位、關閉自動指派、更換並手動指派新硬碟，最後確認 RAID 重建與還原設定。
status: deprecated
appliesTo: [NetApp Data ONTAP 8.2 7-Mode]
updated: 2026-12-24
source:
  - title: Data ONTAP 8.2 Storage Management Guide for 7-Mode
    url: https://docs.netapp.com/a/ontap/7-mode/8.2.4/Storage-Management-Guide-For-7-Mode.pdf
  - title: NetApp ONTAP 9 Disks and local tiers（現行版本替代文件）
    url: https://docs.netapp.com/us-en/ontap/disks-aggregates/index.html
tags: [netapp, ontap, 7-mode, storage, hardware]
---

> [!WARNING]
> 本頁為約 2016–2017 年舊環境的歷史紀錄。NetApp Data ONTAP 7-Mode 已停止支援，不再提供更新。現行環境請參考 [NetApp ONTAP 9 Disks and local tiers](https://docs.netapp.com/us-en/ontap/disks-aggregates/index.html)。

更換 Data ONTAP 7-Mode 故障硬碟時，必須先確認硬碟已完全標記為 failed（而非仍在進行 Rapid RAID Recovery），再停用自動指派、抽換硬碟、手動指派所有權，最後確認系統恢復並把自動指派改回原值。

## 適用範圍

- **適用**：Data ONTAP 8.2 7-Mode 儲存控制器出現硬碟故障，需要現場抽換並補回備援碟（spare）。
- **不適用**：ONTAP 9 叢集模式（Clustered Data ONTAP），或需額外執行加密重配的自加密硬碟（SED）更換流程。
- **變更內容**：暫時關閉 `disk.auto_assign`，抽換實體硬碟，將新硬碟指派給目標控制器，最後還原 `disk.auto_assign`。
- **所需權限**：Data ONTAP 7-Mode 管理員權限（`admin`；使用 `led_on` 亮燈定位前須先進入 `priv set advanced`，完成後切回 `priv set`）。
- **服務影響**：更換已完全 failed 的硬碟不中斷服務；但若在部分故障的硬碟完成 Rapid RAID Recovery 之前拔除，可能造成 RAID 重建時間拉長或降級風險。

## 事前準備

1. 準備同規格（介面、容量、轉速相容）的替換硬碟。
2. 記錄 HA 雙節點目前的 `disk.auto_assign` 原值（供換完還原）：

```text
options disk.auto_assign
```

3. 設定本作業要參考的故障硬碟 ID（以 `aggr status -f` 查出的實際 ID 為準，例如 `0a.00.10`）。

## 執行步驟

### 1. 確認故障硬碟已完全標記為 failed 並定位實體位置

> [!WARNING]
> 若硬碟尚未出現在 `aggr status -f` 清單中，可能只是部分故障並正在執行 Rapid RAID Recovery。務必等硬碟進入 failed 清單後再拔除，不可提前熱抽換。

```text
aggr status -f
sysconfig -r
```

從輸出記下故障硬碟的 `HA`、`SHELF`、`BAY` 欄位（對應機櫃與槽位），並確認是否已有熱備援碟接手重建。若機櫃旁有多顆硬碟，可先進入進階權限點亮該槽位故障燈確認實體位置，完成後立刻切回一般權限（`priv set`）：

```text
priv set advanced
led_on 0a.00.10
priv set
```

### 2. 暫時關閉自動指派並發送 AutoSupport 通知

在執行更換的控制器**及其 HA 夥伴節點**上，若原本為 `on`，先暫時關閉自動指派，避免新硬碟插入後被錯誤節點搶先認領：

```text
options disk.auto_assign off
options autosupport.doit "Change Disk Start"
```

### 3. 實體更換硬碟並確認系統偵測到未指派硬碟

比對機櫃編號、槽位編號與故障燈後，拔除故障硬碟並插入新硬碟（故障硬碟不應再重複用於其他系統）。等待系統辨識後，檢查未指派硬碟清單：

```text
disk show -n
```

預期結果：清單中應出現剛插入的硬碟（例如 `0a.00.10`），狀態為 `Not Owned`。

### 4. 手動指派新硬碟給目標控制器

`disk assign` 的對象是**硬碟名稱**（非 aggregate 名稱）。於需要持有該硬碟的控制器執行：

```text
disk assign 0a.00.10
```

### 5. 還原 `disk.auto_assign` 並發送完成通知

若事前準備記錄到 `disk.auto_assign` 原本為 `on`，於 HA 雙節點將其恢復，最後發送 AutoSupport 完成事件：

```text
options disk.auto_assign on
options autosupport.doit "Change Disk Done"
```

## 驗證

1. 確認已無未指派硬碟：

```text
disk show -n
```

預期結果：回報沒有符合 `-n` 條件的未指派硬碟。

2. 確認新硬碟已成為可用 spare 且 RAID 重建狀態正常：

```text
sysconfig -r
aggr status -r
```

預期結果：新硬碟應出現在對應控制器的 `Spare disks` 區段；若先前熱備援碟正在重建資料，`aggr status -r` 會顯示重建中的硬碟狀態為 `Reconstructing`，待重建完成後所有 aggregate 回到正常狀態且 `aggr status -f` 不再列出故障硬碟。

## 復原

實體硬碟抽換本身不可逆；若更換過程中尚未插入新硬碟或需要取消操作，僅需將 HA 雙節點的 `options disk.auto_assign` 還原為事前準備記錄的原值。

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| 新硬碟插入後 `disk show -n` 看不到 | 確認硬碟已完全推入背板、槽位電源燈正常，或檢查另一台 HA 控制器是否因未關 `disk.auto_assign` 而先認領了該硬碟 |
| `aggr status -f` 還沒列出故障硬碟 | 硬碟可能處於部分故障並正在執行 Rapid RAID Recovery，需等該流程結束進入 failed 清單後再拔除 |
| 更換後容量仍不足或重建未啟動 | 用 `sysconfig -r` 確認新硬碟的介面型別、轉速與可用容量是否符合該 aggregate 的 RAID 群組規格 |
