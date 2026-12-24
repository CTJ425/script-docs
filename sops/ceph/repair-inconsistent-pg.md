---
title: 修復 Ceph inconsistent PG
description: 在 Ceph Tentacle 叢集排查 active+clean+inconsistent 狀態、查詢異常物件與 OSD 硬碟健康後判斷是否執行 ceph pg repair，並重新 deep scrub 驗證。
status: draft
appliesTo: [Ceph Tentacle 20.2, cephadm]
updated: 2026-12-24
source:
  - title: Ceph Tentacle Troubleshooting PGs
    url: https://docs.ceph.com/en/tentacle/rados/troubleshooting/troubleshooting-pg/
  - title: Ceph Tentacle Health checks
    url: https://docs.ceph.com/en/tentacle/rados/operations/health-checks/
  - title: Ceph Tentacle Troubleshooting OSDs
    url: https://docs.ceph.com/en/tentacle/rados/troubleshooting/troubleshooting-osd/
tags: [ceph, pg, scrub, troubleshooting, cephadm]
---

當 `ceph health detail` 出現 `inconsistent` PG 或 `scrub errors` 時，代表 scrub 或 deep scrub 比對出物件資料或中繼資料不一致。**切勿看到告警就直接執行 `ceph pg repair`**，必須先追查出錯的 OSD 與硬碟健康，確認原因與可信副本後才決定修復或尋求進階協助。

## 適用範圍

- **適用**：由 `cephadm` 管理、使用 BlueStore 的 Ceph Tentacle 20.2 叢集，出現 `active+clean+inconsistent` 或 scrub 錯誤告警。
- **不適用**：已同時伴隨多個 OSD 離線、遺失過多副本或 `unfound` 物件的嚴重毀損情境（須停手並依進階救援流程處理）。
- **變更內容**：查詢不一致 PG 與物件詳情、檢查主 OSD 與出錯 OSD 的日誌與磁碟健康，判斷安全後執行 `ceph pg repair` 並重新 deep scrub。
- **所需權限**：具備 Ceph 管理金鑰的維運節點或 `cephadm shell`，以及涉事 OSD 所在主機的 SSH 權限。
- **服務影響**：修復與 deep scrub 會增加磁碟讀取與叢集 I/O；錯誤的修復決定可能以損壞副本覆蓋正常資料。

## 事前準備

1. 確認目前叢集沒有其他 `down` OSD 或大規模降級／recovery：

```bash
ceph -s
ceph health detail
```

2. 記錄出現 `inconsistent` 狀態的 PG ID、所屬儲存池名稱以及 `acting` 清單中的 OSD ID（清單第一位為主 OSD）。

## 執行步驟

### 1. 列出不一致的 PG 與物件詳情

將 `<pool_name>` 與 `<pg_id>` 換成實際儲存池名稱與 PG ID：

```bash
rados list-inconsistent-pg <pool_name>
rados list-inconsistent-obj <pg_id> --format=json-pretty
```

重點判讀 `shards` 陣列中每個 OSD 的：
- `errors`：例如 `data_digest_mismatch`、`size_mismatch`、`read_error` 等。
- `data_digest`、`omap_digest` 與 `size`：比較主 OSD 與各副本／分片的數值是否只有單一 OSD 異常，還是多方皆不一致。

### 2. 檢查主 OSD 與出錯 OSD 的硬碟健康與日誌

依序**在主 OSD 與所有出現錯誤的 OSD 所在主機**上執行以下指令（先用 `ceph device ls-by-daemon osd.<id>` 與 `ceph orch device ls --hostname=<host> --wide` 確認對應的實體裝置路徑 `<裝置路徑>`）：

1. **查看 OSD 容器日誌**：確認是否出現 BlueStore checksum 錯誤或其他反覆讀取失敗紀錄：

```bash
# 在目標 OSD 所在主機執行
cephadm logs --name osd.<id>
```

2. **檢查核心訊息與硬碟 S.M.A.R.T. 健康狀態**（`smartctl` 來自 `smartmontools` 套件）：

```bash
# 在目標 OSD 所在主機執行
dmesg -T | grep -iE 'error|reset|i/o|ata|nvme|scsi'
smartctl -a <裝置路徑>
```

> [!NOTE]
> Ceph 預設**不會**自動修復不一致的 PG（`osd_scrub_auto_repair` 預設為 `false`）。若**同一顆 OSD 反覆出現不一致或讀取錯誤**，通常代表底層硬碟或通道即將故障，應規劃更換該 OSD（見 [更換 Ceph 故障 OSD](./replace-osd.md)）。

### 3. 判斷能否執行 `ceph pg repair`（不可見錯就修）

> [!WARNING]
> **官方明確指出：`ceph pg repair` 無法解決所有不一致問題。** 在沒有可用校驗碼的情況下（例如舊版 FileStore），`pg repair` 會傾向以**主 OSD** 的資料為準，但主 OSD 未必是未損壞的那一份。雖然 BlueStore 本身具備內部校驗碼，仍應先人工確認問題範圍。

符合以下條件時，才考慮執行修復：
- **可以執行**：只有單一副本／分片報錯、其餘副本校驗一致、沒有持續惡化的硬體錯誤，或已確認為單次讀寫異常。
- **必須停下來、找進階協助（不要盲修）**：
  - 無法判斷哪一份副本才是權威正確版本（例如缺乏校驗碼或多份副本互相矛盾）。
  - 所有副本皆報錯，或伴隨大量 `read_error`／多顆硬碟同時異常。
  - 執行過一次修復後相同 PG 仍反覆變回 `inconsistent`。
  - 此類情況可能需要使用 `ceph-objectstore-tool` 進行人工物件層級修復，應聯絡熟悉 Ceph 的資深維運或原廠支援處理。

確認安全後執行修復：

```bash
ceph pg repair <pg_id>
```

### 4. 重新執行 deep scrub 驗證

等待修復作業結束後，主動對該 PG 觸發一次 deep scrub：

```bash
ceph pg deep-scrub <pg_id>
```

## 驗證

持續觀察叢集與該 PG 狀態直到 deep scrub 完成：

```bash
ceph health detail
rados list-inconsistent-obj <pg_id> --format=json-pretty
```

預期結果：`ceph health detail` 不再列出該 PG 的 `inconsistent` 與 `scrub errors`，且 PG 回到 `active+clean`。

## 復原

**`ceph pg repair` 不可還原。** 此指令會以權威副本覆寫不一致副本的資料或摘要（在副本池會將不一致副本標記為遺失以觸發重建）；一旦執行完成，原本不一致副本的舊內容即被覆蓋，無法退回修復前狀態。

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| 執行 `ceph pg repair` 後狀態仍是 `inconsistent` | 檢查 `rados list-inconsistent-obj` 確認是否仍有硬碟 `read_error` 或多副本不一致；若仍異常請停手並尋求進階支援 |
| 同一顆 OSD 上有多個 PG 接連出現 `inconsistent` | 高度懷疑該顆實體硬碟、線材或 HBA 異常，先檢查 `smartctl` 與核心日誌，確認故障後依 [更換 Ceph 故障 OSD](./replace-osd.md) 處理 |
| 想知道為何系統沒有自動修復 | 預設 `osd_scrub_auto_repair` 為 `false`，官方刻意保留人工判斷以避免誤覆蓋正確資料 |
