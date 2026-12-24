---
title: 處理 Ceph OSD Near Full 與 Full 告警
description: 在 Ceph Tentacle（cephadm）叢集中排查 OSD 空間偏斜或容量不足，依序透過平衡、擴充 OSD 或刪資料解除告警，並安全執行緊急調高比例與還原。
status: draft
appliesTo: [Ceph Tentacle 20.2, cephadm]
updated: 2026-12-24
source:
  - title: Ceph Tentacle Health checks (OSD_NEARFULL / OSD_BACKFILLFULL / OSD_FULL)
    url: https://docs.ceph.com/en/tentacle/rados/operations/health-checks/
  - title: Ceph Tentacle Monitor Config Reference (full ratios)
    url: https://docs.ceph.com/en/tentacle/rados/configuration/mon-config-ref/
  - title: Ceph Tentacle Troubleshooting OSDs
    url: https://docs.ceph.com/en/tentacle/rados/troubleshooting/troubleshooting-osd/
  - title: Ceph Tentacle Balancer Module
    url: https://docs.ceph.com/en/tentacle/rados/operations/balancer/
  - title: Ceph Tentacle OSD Service (cephadm)
    url: https://docs.ceph.com/en/tentacle/cephadm/services/osd/
  - title: Ceph Tentacle Control Commands (reweight-by-utilization)
    url: https://docs.ceph.com/en/tentacle/rados/operations/control/
  - title: Ceph Tentacle BlueStore Migration (FileStore removal)
    url: https://docs.ceph.com/en/tentacle/rados/operations/bluestore-migration/
tags: [ceph, osd, storage, troubleshooting, cephadm]
---

Ceph 以三道容量門檻保護 OSD 不被寫爆，預設值分別為 `nearfull`（**0.85**）、`backfillfull`（**0.90**）與 `full`（**0.95**）。單顆 OSD 觸及 `full` 時，相關儲存池會**阻擋寫入（但仍允許讀取）**。處理原則是先判斷「偏斜還是真的滿」，再平衡、擴容或清資料；暫時調高比例只用來緊急解鎖刪資料，事後必須調回原值。

## 適用範圍

- **適用**：由 `cephadm` 管理、使用 BlueStore 的 Ceph Tentacle 20.2 叢集，出現 `OSD_NEARFULL`、`OSD_BACKFILLFULL` 或 `OSD_FULL` 告警。
- **不適用**：已淘汰的 `ceph-deploy` 或 FileStore 環境（FileStore 自 Reef 18.2 起已完全移除，無法在新版啟動）。
- **變更內容**：查詢叢集容量分佈，視根因調整 balancer／reweight、透過 `cephadm` 加入新 OSD、刪除資料，或在緊急狀況下暫時調整 OSDMap 的滿載比例。
- **所需權限**：具備 Ceph 管理金鑰（可執行 `ceph` 管理指令）的維運節點或 `cephadm shell`。
- **服務影響**：資料平衡與加入新 OSD 會觸發 PG backfill，增加叢集 I/O；暫時調高 `full` 比例有讓底層磁碟寫滿（100%）導致 OSD 崩潰的風險。

## 事前準備

1. 登入具備管理權限的節點（若使用容器化管理介面，先進入 `cephadm shell`）。
2. 先確認目前三道門檻設定與各 OSD 既有 `REWEIGHT` 值，記錄原值以便復原：

```bash
ceph osd dump | grep -E 'full_ratio|nearfull_ratio|backfillfull_ratio'
ceph osd tree
```

預設門檻應為 `nearfull_ratio 0.85`、`backfillfull_ratio 0.90`、`full_ratio 0.95`。

## 執行步驟

### 1. 判斷是「少數 OSD 偏斜」還是「整體容量不足」

```bash
ceph health detail
ceph df
ceph osd df tree
```

- 觀察 `ceph osd df tree` 的 `%USE` 與 `VAR`：若僅少數 OSD 超過 85% 但整體平均使用率仍低，屬**資料偏斜**，先做步驟 2。
- 若多數 OSD 皆逼近或超過 85%–90%，屬**整體容量不足**，直接做步驟 3（擴容或清資料）。

### 2. 處理資料偏斜（整體仍有空間時）

優先確認 `ceph-mgr` 的 `balancer` 模組是否啟用（Tentacle 預設為 `upmap` 模式自動平衡）：

```bash
ceph balancer status
```

若 `active` 為 `false`，啟用自動平衡：

```bash
ceph balancer on
```

> [!NOTE]
> `upmap` balancer 與手動 `reweight-by-utilization` 併用可能互相干擾；優先使用 balancer。僅在需要立即將高使用率 OSD 的資料移出時，先以 `test-reweight-by-utilization` 預覽變動，確認無誤再執行：

```bash
ceph osd test-reweight-by-utilization
ceph osd reweight-by-utilization
```

等待 PG 移轉完成後再觀察 `ceph osd df tree`。

### 3. 根本解法：擴充 OSD 或清除資料

- **方案 A：透過 `cephadm` 加入新 OSD（建議長期解法）**

> [!WARNING]
> `ceph orch daemon add osd` 會**佔用並初始化整顆磁碟**，原有資料會全數清除。執行前務必用 `ceph orch device ls --refresh` 確認目標裝置為空碟且路徑代號正確。

加入前請先確認 CRUSH failure domain（常見為 `host` 層級、3 副本）。若叢集以主機分散副本，只把硬碟加到既有的單一滿載主機，無法舒緩其他滿載主機的空間壓力；必要時需同時擴充其他主機的硬碟或新增 OSD 節點。

先列出可用空碟，再加入指定主機與裝置（把 `<host>` 與 `<device-path>` 換成實際值）：

```bash
export TARGET_HOST="osd04.example.com"
export TARGET_DEV="/dev/sdb"

ceph orch device ls --refresh
ceph orch daemon add osd "${TARGET_HOST}:${TARGET_DEV}"
```

- **方案 B：刪除不再需要的資料、快照或回收 RBD 空間**

刪除無用物件、過期 RBD 快照，並在掛載 RBD 的用戶端執行 `fstrim`（見 [回收 Ceph RBD 空間](./rbd-space-reclaim.md)）。

### 4. 緊急處置：僅在「已鎖寫入且無法清資料」時暫時調高比例

> [!CAUTION]
> 切勿把調高比例當成永久解法，也不可使用已淘汰的 `ceph pg set_full_ratio` 或 `ceph tell osd.* injectargs`。比例參數為 **`0.0`–`1.0` 的小數**，且必須嚴格維持遞增順序 **`nearfull < backfillfull < full < failsafe_full`**（否則會觸發 `OSD_OUT_OF_ORDER_FULL`）。若讓實體磁碟接近 100% 滿載，可能造成 OSD 無法啟動甚至資料損毀。

僅微幅上調 `full`（必要時同步調整 `backfillfull` 以符合遞增順序），讓系統暫時解除寫入封鎖以完成刪資料或資料移轉：

```bash
ceph osd set-backfillfull-ratio 0.92
ceph osd set-full-ratio 0.96
```

解除封鎖後**立刻執行步驟 3 清理資料或擴容**。待所有 OSD 使用率降回安全水位（低於 85%）後，**立刻將三道比例調回「事前準備」記錄的原值**（預設如下）：

```bash
ceph osd set-nearfull-ratio 0.85
ceph osd set-backfillfull-ratio 0.90
ceph osd set-full-ratio 0.95
```

## 驗證

1. 確認告警已解除且 PG 皆恢復正常：

```bash
ceph -s
ceph health detail
```

預期結果：不再出現 `OSD_NEARFULL`、`OSD_BACKFILLFULL`、`OSD_FULL` 或 `OSD_OUT_OF_ORDER_FULL`，且所有 PG 回到 `active+clean`。

2. 確認各 OSD 使用率分佈均衡且低於門檻：

```bash
ceph osd df tree
ceph osd dump | grep -E 'full_ratio|nearfull_ratio|backfillfull_ratio'
```

預期結果：所有 OSD 的 `%USE` 低於 `85%`，且比例已還原為預設值（`0.85` / `0.90` / `0.95`）。

## 復原

- **暫時調高過的比例**：若尚未執行步驟 4 結尾的還原指令，務必在所有 OSD 降回 85% 以下後，立刻以步驟 4 的 `ceph osd set-*-ratio` 調回「事前準備」記錄的原值。
- **透過 `cephadm` 新加入的 OSD**：若需撤除剛加入的 OSD（需確保其餘 OSD 有足夠空間承接資料），先執行排程移除並等資料排空：

```bash
ceph orch osd rm <osd_id>
```

- **手動 `reweight` 過的 OSD**：依「事前準備」中 `ceph osd tree` 記錄的原值逐一調回（`ceph osd reweight <id> <原值>`），不要一律設為 `1.0`。
- **刪除資料**：已刪除的物件或快照不可還原。

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| 出現 `OSD_OUT_OF_ORDER_FULL` 告警 | 三道門檻未嚴格遞增（須符合 `nearfull < backfillfull < full < failsafe_full`），依序重設比例 |
| 加了新 OSD 但舊 OSD 的 `%USE` 沒降 | 檢查 `ceph osd crush rule dump` 的 failure domain 與 `backfillfull` 狀態；若其他 OSD 也過 `backfillfull` 或卡在同主機規則，資料無法移轉 |
| 刪掉檔案或 RBD 映像檔後空間沒立刻回來 | 檢查是否仍有未刪除的 RBD 快照，或用戶端尚未執行 `fstrim` |
| 進入 `OSD_FULL` 時用戶端是否還能讀取 | 可以；Ceph 達 `full_ratio` 僅阻擋寫入，讀取不受影響（除非管理者另行執行 `ceph osd pause`） |
