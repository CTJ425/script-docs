---
title: NetApp 7-Mode 設定 Volume SnapMirror 與 DR 演練
description: 歷史紀錄：在 Data ONTAP 8.2 7-Mode 建立 Volume SnapMirror 同步關係，並執行 quiesce、break 與 resync 災難復原演練。
status: deprecated
appliesTo: [NetApp Data ONTAP 8.2 7-Mode]
updated: 2026-12-24
source:
  - title: Data ONTAP 8.2 Data Protection Online Backup and Recovery Guide for 7-Mode
    url: https://docs.netapp.com/a/ontap/7-mode/8.2.4/Data-Protection-Online-Backup-And-Recovery-Guide-For-7-Mode.pdf
  - title: Data ONTAP 8.2 System Administration Guide for 7-Mode
    url: https://docs.netapp.com/a/ontap/7-mode/8.2.4/System-Administration-Guide-For-7-Mode.pdf
  - title: NetApp ONTAP 9 SnapMirror disaster recovery（現行版本替代文件）
    url: https://docs.netapp.com/us-en/ontap/data-protection/snapmirror-disaster-recovery-concept.html
tags: [netapp, ontap, 7-mode, snapmirror, dr]
---

> [!WARNING]
> 本頁為約 2017 年舊環境的歷史紀錄。NetApp Data ONTAP 7-Mode 已停止支援，不再提供更新。現行環境請參考 [NetApp ONTAP 9 SnapMirror disaster recovery](https://docs.netapp.com/us-en/ontap/data-protection/snapmirror-disaster-recovery-concept.html)。

Volume SnapMirror 在 7-Mode 下以「目的端向來源端拉取」運作：存取白名單設在**來源端**，同步關係與排程（`/etc/snapmirror.conf`）設在**目的端**。本頁記錄基本建置與 DR 演練的 `quiesce` → `break` → `resync` 流程。

## 適用範圍

- **適用**：兩台 Data ONTAP 8.2 7-Mode 儲存控制器（以下稱來源端 `src7m`、目的端 `dst7m`），已安裝 SnapMirror 授權，需建立 Volume SnapMirror 同步與 DR 切換演練。
- **不適用**：Qtree SnapMirror（不得對目的端 volume 執行 `vol restrict`），或 ONTAP 9 叢集模式（改用 `snapmirror create` 等叢集指令）。
- **變更內容**：設定雙方 `/etc/hosts`、來源端授權（`snapmirror.access` 或 `/etc/snapmirror.allow`）、目的端 `/etc/snapmirror.conf`、限制目的端 volume 並初始化同步；演練時會短暫中斷同步並將目的端轉為可寫入。
- **所需權限**：來源端與目的端皆需 Data ONTAP 7-Mode 管理員權限。
- **服務影響**：初始化同步會佔用雙方網路與磁碟 I/O；**DR 演練結束執行 `snapmirror resync` 時，目的端在 `break` 之後寫入的所有資料都會被來源端覆寫清除**。

## 事前準備

1. **版本限制**：用於**災難復原（DR）**時，來源端與目的端的 Data ONTAP 版本**必須完全相同**（一般複寫才允許目的端比來源端更新，最多跨兩個 release family）。
2. **目的端 Volume 規格**：在 `dst7m` 建立好與來源端相同安全樣式、且**容量大於或等於來源端**的 FlexVol（例如 `vol_target`）。
3. 確認兩台控制器網路互通，並於雙方啟用 SnapMirror：

```text
options snapmirror.enable on
```

4. 若計畫透過 OnCommand System Manager 圖形介面管理，確認雙方已啟用 TLS（`options tls.enable on`）並產生金鑰長度大於 1024 bits（建議 2048 bits）的 SSL 憑證。

## 執行步驟

### 1. 設定雙方主機名稱解析（`/etc/hosts`）

使用 `wrfile -a` **附加**寫入（避免不加 `-a` 直接覆寫整個 `/etc/hosts`）：

- 在來源端 `src7m`：

```text
wrfile -a /etc/hosts "192.0.2.12 dst7m"
ping dst7m
```

- 在目的端 `dst7m`：

```text
wrfile -a /etc/hosts "192.0.2.11 src7m"
ping src7m
```

預期結果：雙方 `ping` 皆回報對方主機為 alive。

### 2. 在來源端（`src7m`）設定允許的目的端

依官方建議，優先使用 `options snapmirror.access` 指定允許連線的目的端（僅在**來源端**設定，不需在目的端重複設定）：

```text
options snapmirror.access host=dst7m
```

若環境沿用預設值 `options snapmirror.access legacy`，則改在來源端附加寫入 `/etc/snapmirror.allow`：

```text
wrfile -a /etc/snapmirror.allow "dst7m"
```

### 3. 在目的端（`dst7m`）設定 `/etc/snapmirror.conf`

> [!WARNING]
> `/etc/snapmirror.conf` 只需放在**目的端**。切勿在正式環境把排程設成 `* * * *`（每分鐘同步一次），否則會造成極高的傳輸負載與 Snapshot 切換壓力；實務上應依 RPO 設合理間隔（例如每 15 分鐘或每小時），或設為 `-` 改用手動更新。

在目的端 `dst7m` 寫入關係與排程（以下範例為每小時整點同步）：

```text
wrfile -a /etc/snapmirror.conf "src7m:vol_source dst7m:vol_target - 0 * * *"
```

### 4. 將目的端 Volume 設為 `restricted` 並初始化同步（目的端 `dst7m`）

```text
vol restrict vol_target
snapmirror initialize -S src7m:vol_source dst7m:vol_target
```

預期結果：系統回應傳輸已開始，提示可透過 `snapmirror status` 監控進度。

### 5. DR 演練：停止同步、切換可寫與事後重新同步（目的端 `dst7m`）

> [!CAUTION]
> 以下 `snapmirror break` 會使目的端變成獨立可讀寫的 volume（供掛載驗證 LUN 或資料庫）；**演練完畢執行 `snapmirror resync` 時，系統會以來源端共同 Snapshot 為基準，覆寫並丟棄目的端在 `break` 後產生的所有新資料**。

1. 先讓正在進行的傳輸平穩結束並暫停後續排程傳輸：

```text
snapmirror quiesce vol_target
```

等待 `snapmirror status` 顯示該關係為 `Quiesced` 後，再解除同步關係讓目的端可讀寫：

```text
snapmirror break vol_target
```

2. 此時可將目的端 volume（或其上的 iSCSI LUN）掛載至 DR 測試主機驗證資料完整性（例如掛載資料庫並查詢資料表）。
3. 演練完畢後，先從測試主機卸載該 LUN／volume，再用 `-n` 預檢並執行 `resync` 恢復鏡像關係：

```text
snapmirror resync -n -S src7m:vol_source dst7m:vol_target
snapmirror resync -S src7m:vol_source dst7m:vol_target
```

## 驗證

於目的端 `dst7m` 檢查同步狀態與延遲時間：

```text
snapmirror status
```

預期結果：

- 建置完成或 `resync` 完成後：`State` 為 `Snapmirrored`、`Status` 為 `Idle`，且 `Lag` 時間維持在排程週期附近。
- DR 演練 `break` 期間：`State` 為 `Broken-off`。

## 復原

若要完全解除此 SnapMirror 關係（保留兩端現有資料，不再同步）：

1. 在目的端 `dst7m` 執行 `snapmirror quiesce vol_target` 與 `snapmirror break vol_target`，並從 `/etc/snapmirror.conf` 移除該筆關係設定。
2. 在來源端 `src7m` 釋放關係紀錄（讓舊基準 Snapshot 不再被鎖定），並移除目的端授權：

```text
snapmirror release vol_source dst7m:vol_target
```

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| `snapmirror initialize` 報權限拒絕（access denied） | 檢查來源端 `options snapmirror.access`；若為 `legacy` 則檢查來源端 `/etc/snapmirror.allow`，並確認主機名稱能解析為正確 IP |
| 無法將目的端 volume 設為同步目標 | 確認目的端為 FlexVol 且已執行 `vol restrict`，同時檢查目的端容量是否大於或等於來源端 |
| 同步傳輸失敗並報版本不相容 | DR 用途須確認兩端 Data ONTAP 版本完全相同；一般複寫亦須確認目的端版本與來源端相同或更新 |
| `snapmirror resync` 找不到共同 Snapshot | 若 `break` 後人為刪除了共同基準 Snapshot，無法增量 `resync`，需重新 `vol restrict` 並執行完整 `snapmirror initialize` |
