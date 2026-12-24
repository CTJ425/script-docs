---
title: NetApp 7-Mode 不中斷升級（Minor NDU）與降版限制
description: 歷史紀錄：在 Data ONTAP 8.2 7-Mode HA 雙控制器執行同家族小版本不中斷升級（含磁碟韌體更新、takeover／giveback 與事後設定還原）。
status: deprecated
appliesTo: [NetApp Data ONTAP 8.2 7-Mode, HA Pair]
updated: 2026-12-24
source:
  - title: Data ONTAP 8.2 Upgrade and Revert/Downgrade Guide for 7-Mode
    url: https://docs.netapp.com/a/ontap/7-mode/8.2.4/Upgrade-And-Revert-Or-Downgrade-Guide-For-7-Mode.pdf
  - title: NetApp ONTAP 9 Upgrades（現行版本替代文件）
    url: https://docs.netapp.com/us-en/ontap/upgrade/index.html
tags: [netapp, ontap, 7-mode, upgrade, ndu]
---

> [!WARNING]
> 本頁為舊環境的歷史紀錄。NetApp Data ONTAP 7-Mode 已停止支援，不再提供更新。現行環境請參考 [NetApp ONTAP 9 Upgrades](https://docs.netapp.com/us-en/ontap/upgrade/index.html)。

在 Data ONTAP 8.2 7-Mode HA 雙控制器執行同版本家族內的小版本不中斷升級（Minor NDU，例如從 8.2.3P3 升級至 8.2.4P6）時，需先確認無故障硬碟與舊 core 檔、把映像檔下載到兩台控制器，再逐台透過 `cf takeover`／`cf giveback` 輪流重開切換，最後把暫時關閉的設定還原。

## 適用範圍

- **適用**：狀態健康的 Data ONTAP 8.2 7-Mode HA 雙控制器，進行同 8.2 家族內的小版本不中斷升級（Minor NDU）。
- **不適用**：跨大版本升級（Major NDU，例如 8.1 升 8.2，流程與 `cf takeover -n` 參數不同）、單控制器環境，或存在尚未更換的故障硬碟的叢集。
- **變更內容**：更新磁碟韌體（視需求）、暫時關閉 AutoSupport／SNMP 與自動回復接管、部署新 Data ONTAP 映像檔並輪流切換重開控制器，最後還原設定。
- **所需權限**：雙控制器 Data ONTAP 管理員權限、本機 Console 連線（避免 SSH 中斷），以及存放映像檔的內部 HTTP 伺服器。
- **服務影響**：正確操作下對支援多路徑與 NFS hard mount 的用戶端不中斷服務，但每次 `cf takeover`／`cf giveback` 期間仍會有短暫 I/O 停頓；NFS soft mount 可能逾時。

## 事前準備

1. **硬體與系統健康檢查**（兩台控制器皆執行）：

```text
sysconfig -a
vol status -f
storage show disk -p
aggr status
df -Ag
cf status
```

預期結果：HA 雙控制器為健康狀態、`vol status -f` 無任何故障硬碟（官方明載故障硬碟會導致 `cf giveback` 失敗）、`/etc/crash` 無殘留舊 core 檔，且沒有正在執行的 deduplication 作業。

2. 記錄兩台控制器目前的原值以便事後還原：

```text
options cf.giveback.auto.enable
options autosupport.enable
options snmp.enable
```

3. 將目標 Data ONTAP 映像檔（例如 `824P6_q_image.tgz`）放在內部可存取的 HTTP 伺服器，以下步驟以變數 `<WEB_SERVER>` 與 `<IMAGE_FILE>` 代表位址與檔名。

## 執行步驟

### 1. 更新磁碟韌體（選用，升級前執行）

確認背景自動磁碟韌體更新已啟用（預設為 `on`）：

```text
options raid.background_disk_fw_update.enable
```

將對應硬碟型號（例如某型號的 `.LOD` 韌體檔，實際型號以 `storage show disk -x` 查得為準）解壓縮後複製到控制器的 `/etc/disk_fw` 目錄，系統會在數分鐘內自動於背景更新，最後檢查韌體版本：

```text
storage show disk -x
```

### 2. 發送升級通知並暫時關閉告警與自動回復接管

在兩台控制器分別執行：

```text
options autosupport.doit "starting_NDU"
options autosupport.enable off
options snmp.enable off
options cf.giveback.auto.enable off
```

### 3. 下載並安裝新映像檔（兩台控制器皆執行）

> [!NOTE]
> `software update <URL> -r` 中的 `-r` 表示下載並部署完成後**不要自動重開機**（亦為預設行為；大寫 `-R` 才會自動重開）。因 NDU 需由 HA 接管控制重開順序，務必使用 `-r`。

在控制器 A 與控制器 B 分別下載並預載映像檔：

```text
software update http://<WEB_SERVER>/<IMAGE_FILE> -r
```

預期結果：兩台控制器皆回報新映像檔已安裝為下次開機的預設映像檔。

### 4. 逐台執行 Takeover 與 Giveback

> [!WARNING]
> **同版本家族的小版本升級（Minor NDU）不可使用 `cf takeover -n`。** 官方手冊明載 `-n` 僅供跨大版本 NDU 使用，在小版本 NDU 執行 `-n` 會直接報錯中止。另外，每次接管完成後建議等待約 **8 分鐘**讓用戶端多路徑與 I/O 停頓完全穩定，再執行 `cf giveback`。

1. **升級控制器 B**：在**控制器 A 的 Console** 接管控制器 B，讓 B 自動重開載入新版本：

```text
cf takeover
```

待控制器 B 重開完成並顯示 `waiting for giveback`、且已等待約 8 分鐘讓用戶端穩定（同時確認無故障硬碟或阻擋 giveback 的長時作業），在**控制器 A** 執行回復接管：

```text
cf giveback
```

2. **升級控制器 A**：確認雙控制器皆正常回到上線狀態後，改在**控制器 B 的 Console** 重複執行 `cf takeover`，待控制器 A 重開並等待約 8 分鐘後，再於控制器 B 執行 `cf giveback`。

### 5. 還原暫時關閉的設定並發送完成通知

依「事前準備」記錄的原值，在兩台控制器將設定恢復並發送完成通知：

```text
options cf.giveback.auto.enable on
options snmp.enable on
options autosupport.enable on
options autosupport.doit "finishing_NDU"
```

## 驗證

在兩台控制器確認版本與整體狀態：

```text
version -b
cf status
vol status -f
aggr status
storage show disk -p
```

預期結果：`version -b` 顯示兩台皆已開機至目標 Data ONTAP 版本、`cf status` 顯示 HA 啟用且正常、無故障硬碟且所有 aggregate 與雙路徑皆健康。

## 復原

> [!CAUTION]
> **正式環境不可自行降版（Downgrade）或還原大版本（Revert）。** Data ONTAP 8.2 官方升級手冊明文規定：只有在「測試環境」或「尚未上線的新系統」才可自行執行同家族降版；若正式環境升級失敗或升級後異常，**應立即聯絡 NetApp 技術支援處理**，不可直接照升級流程反裝舊版映像檔。

- 若僅是下載完映像檔（步驟 3）尚未執行 `cf takeover`，可重新以 `software update <舊版映像檔 URL> -r` 覆寫下次開機映像，並執行步驟 5 把關閉的選項改回原值。

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| 執行 `cf takeover -n` 報錯中止 | `-n` 僅供跨大版本 NDU 使用；8.2 家族內小版本升級請改用不帶 `-n` 的 `cf takeover` |
| `cf giveback` 被拒絕執行 | 檢查是否有故障硬碟、開啟中的 CIFS 工作階段或不可中斷的長時作業（如磁帶備份、SyncMirror 重同步），排除後再試 |
| 升級過程中同一控制器重開不只一次 | 若系統裝有 Flash Cache／PAM 卡，韌體更新會在最後一次 giveback 前觸發額外重開，屬正常行為 |
| 升級後忘記收告警或自動回復失效 | 檢查雙控制器的 `options autosupport.enable`、`options snmp.enable` 與 `options cf.giveback.auto.enable` 是否已調回原值 |
