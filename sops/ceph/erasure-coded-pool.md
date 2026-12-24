---
title: 建立 Ceph Erasure-Coded Pool（給 RBD 與 CephFS）
description: 在 Ceph Tentacle 叢集建立 k=4 m=2 EC pool、說明主機需求與容量公式、設定 allow_ec_overwrites 與選用 Tentacle allow_ec_optimizations，並配置 RBD 與 CephFS 使用。
status: draft
appliesTo: [Ceph Tentacle 20.2, cephadm]
updated: 2026-12-24
source:
  - title: Ceph Tentacle Erasure Code
    url: https://docs.ceph.com/en/tentacle/rados/operations/erasure-code/
  - title: Ceph Tentacle Erasure Code Profiles
    url: https://docs.ceph.com/en/tentacle/rados/operations/erasure-code-profile/
  - title: Ceph Tentacle Pools
    url: https://docs.ceph.com/en/tentacle/rados/operations/pools/
  - title: Ceph Tentacle Create a Ceph File System
    url: https://docs.ceph.com/en/tentacle/cephfs/createfs/
  - title: Ceph Tentacle File Layouts
    url: https://docs.ceph.com/en/tentacle/cephfs/file-layouts/
tags: [ceph, erasure-coding, rbd, cephfs, storage]
---

糾刪碼（Erasure Coding，EC）是透過資料分片 `k` 與校驗分片 `m` **提升空間利用率並提供容錯的儲存機制（並非加密）**。相較於 3 副本（3 倍原始空間），常用的 `k=4 m=2` 僅需 **1.5 倍原始空間**，**在 `min_size=5` 的設定下可確保最多兩台主機同時失效時「不掉資料」**；但若壞兩台只剩 4 片（低於 `min_size`），**讀和寫都會暫停直到重建完成**（且剛好只有 6 台主機時沒有多餘主機可重建），故要**「不中斷服務」**須配合至少 `k+m+1 = 7` 台主機並僅承受單台故障。因 EC pool 不支援 omap，搭配 **RBD 或 CephFS** 時必須把中繼資料放在**副本 pool**。

## 適用範圍

- **適用**：由 `cephadm` 管理、使用 BlueStore 的 Ceph Tentacle 20.2 叢集，建立 `k=4 m=2` EC pool 供 RBD 映像檔或 CephFS 資料目錄使用。
- **不適用**：FileStore OSD（官方文件標註 FileStore 已棄用／deprecated，且 `allow_ec_overwrites` 僅支援 BlueStore），或將 EC pool 直接當作 RBD／CephFS 中繼資料 pool（不支援 omap）。
- **變更內容**：建立 EC profile 與 EC pool、設定 `min_size` 與 `allow_ec_overwrites`（選用 Tentacle `allow_ec_optimizations`），並將 EC pool 掛接至 RBD 映像檔或 CephFS 檔案佈局。
- **所需權限**：具備 Ceph 管理金鑰的維運節點或 `cephadm shell`（CephFS 設定目錄 layout 另需掛載端具備對應權限）。
- **服務影響**：建立新 pool 不影響既有服務；但 **EC profile 建立後不可修改**，且 `allow_ec_optimizations` 開啟後**不可關閉**。

## 事前準備

1. **規劃 `k`、`m` 與主機數量（CRUSH failure domain = `host`）**：
   - 主線建議 **`k=4 m=2`、`crush-failure-domain=host`**。
   - **最低主機數**：至少需要 **`k+m = 6` 台主機**；官方建議額外多預留一台，即至少 **`k+m+1 = 7` 台主機**，以利單台主機故障時能立即完成自我修復。
   - **容量公式**：原始空間倍率為 **`(k+m)/k`**（`k=4 m=2` 為 `(4+2)/4 = 1.5` 倍，可用率約 66.7%；**不可誤算為反比**）。
   - **主機數不足 6 台時怎麼選**：
     - 4 台主機可改選 `k=2 m=2`（仍具容忍 2 故障域能力，原始倍率 2 倍）。
     - **不建議使用 `m=1`**（例如舊常見的 `k=2 m=1`）：僅能容忍單一故障，重建期間完全沒有額外容錯保護。
     - 若僅 3 台主機且追求主機級容錯，建議維持 3 副本 pool，不要硬改 `crush-failure-domain=osd`（除非明確接受失去主機失效保護）。
2. **確認 OSD 皆為 BlueStore** 且預備好給 RBD／CephFS 存放中繼資料的**副本 pool**（如 `rbd_meta`、`cephfs_data`／`cephfs_metadata`）。
3. 確認 Tentacle 預設 EC plugin：Tentacle 的 `osd erasure-code-profile set` 預設 `plugin` 為 `isa`（`jerasure` 與 `isa` 均支援 `reed_sol_van`）。

## 執行步驟

### 1. 建立 Erasure Code Profile 與 EC Pool

> [!IMPORTANT]
> **EC profile 一旦套用到已建立的 pool 即不可修改。** 日後若想調整 `k`、`m`、`crush-failure-domain` 或 `stripe_unit`，只能建立新 pool 並搬遷所有物件。請在建立 profile 時就決定是否啟用步驟 3 的 Tentacle `allow_ec_optimizations`：

- **方案 A（打算啟用步驟 3 `allow_ec_optimizations`）**：官方建議建立 profile 時就加上 `stripe_unit=16K`（通用負載建議 `16K`，偏重讀取最高可設 `256K`；建後不可改）：

```bash
export EC_PROFILE="ec-4-2-host"
export EC_POOL="ec_data_pool"

ceph osd erasure-code-profile set "${EC_PROFILE}" \
  k=4 \
  m=2 \
  crush-failure-domain=host \
  stripe_unit=16K

ceph osd pool create "${EC_POOL}" erasure "${EC_PROFILE}"
```

- **方案 B（不啟用 `allow_ec_optimizations`，維持預設 `stripe_unit=4K`）**：

```bash
export EC_PROFILE="ec-4-2-host"
export EC_POOL="ec_data_pool"

ceph osd erasure-code-profile set "${EC_PROFILE}" \
  k=4 \
  m=2 \
  crush-failure-domain=host

ceph osd pool create "${EC_POOL}" erasure "${EC_PROFILE}"
```

### 2. 設定 `min_size` 與 `allow_ec_overwrites`

- **`min_size` 建議設為 `k+1`**（`k=4 m=2` 即 `5`），避免少於預期分片數時仍繼續接收寫入造成資料風險。
- **`allow_ec_overwrites true`**：允許部分物件覆寫，是使用 RBD 與 CephFS 的必要條件，**且只能啟用於 BlueStore OSD 的 pool**。

```bash
ceph osd pool set "${EC_POOL}" min_size 5
ceph osd pool set "${EC_POOL}" allow_ec_overwrites true
```

### 3. （選用）啟用 Tentacle `allow_ec_optimizations`

> [!CAUTION]
> **`allow_ec_optimizations` 一旦開啟即不可關閉**（會改變新寫入資料的儲存方式）。開啟前須同時滿足：
> - **所有 Monitor 與 OSD 皆已升級至 Tentacle 20.2 或以上**（閘道與用戶端不需升級）。
> - 使用 **Jerasure** 或 **ISA-L** plugin 搭配 **`reed_sol_van`** technique（不支援的組合會被系統阻擋）。
> - 此最佳化可改善小型 I/O 效能並消除填充（padding）以節省空間，主要利好 RBD、CephFS 與大量小物件／小範圍隨機讀取的 RGW 負載。

```bash
ceph osd pool set "${EC_POOL}" allow_ec_optimizations true
```

### 4. 配置 RBD 或 CephFS 使用該 EC Pool

- **供 RBD 使用**（先啟用 application 標籤，建立映像檔時以 `--data-pool` 指向 EC pool；中繼資料仍存放於副本 pool `rbd_meta`）：

```bash
ceph osd pool application enable "${EC_POOL}" rbd
rbd create --size 1G --data-pool "${EC_POOL}" rbd_meta/example-img
```

- **供 CephFS 使用**（官方建議將 CephFS 預設 data pool 保留為副本 pool 以加速 inode backtrace 小寫入，再將 EC pool 加入額外 data pool 並透過目錄 file layout 指定；**執行 `setfattr` 設定 layout 的用戶端 CephX 金鑰必須具備 `p` 權限旗標**，且**既有檔案不會自動搬移至新 pool**，僅影響之後新建的檔案）：

```bash
ceph fs add_data_pool <fs_name> "${EC_POOL}"
# 於已掛載 CephFS 的目錄設定（需具 CephX p 權限；僅對之後新建的檔案生效）
setfattr -n ceph.dir.layout.pool -v "${EC_POOL}" /mnt/cephfs/<ec_dir>
```

## 驗證

1. 檢查 pool 設定、profile 與 PG 狀態：

```bash
ceph osd erasure-code-profile get "${EC_PROFILE}"
ceph osd pool get "${EC_POOL}" min_size
ceph osd pool get "${EC_POOL}" allow_ec_overwrites
ceph -s
```

預期結果：profile 顯示 `k=4`、`m=2`、`crush-failure-domain=host`，`min_size` 為 `5`，`allow_ec_overwrites` 為 `true`，且新 pool 所有 PG 皆為 `active+clean`。

2. 若為 RBD，執行 `rbd info rbd_meta/example-img` 確認 `data_pool` 為 `${EC_POOL}`；若為 CephFS，執行 `getfattr -n ceph.dir.layout /mnt/cephfs/<ec_dir>` 確認 `pool=${EC_POOL}`。

## 復原

> [!CAUTION]
> **刪除 pool 會永久清除該 pool 內所有資料且無法復原。** 若 pool 仍被 RBD 或 CephFS 使用則不能直接刪除；刪除完成後**務必立刻將 `mon_allow_pool_delete` 關回 `false`**。

1. **先解除相依參照**：
   - **RBD**：先刪除所有以 `--data-pool "${EC_POOL}"` 建立的映像檔。
   - **CephFS**：先將所有位於該 pool 的檔案搬走或刪除，清除目錄 layout，再將 data pool 從檔案系統移除：

```bash
setfattr -x ceph.dir.layout /mnt/cephfs/<ec_dir>
ceph fs rm_data_pool <fs_name> "${EC_POOL}"
```

2. **刪除 EC pool 並關閉刪除旗標**：

```bash
ceph config set mon mon_allow_pool_delete true
ceph osd pool delete "${EC_POOL}" "${EC_POOL}" --yes-i-really-really-mean-it
ceph config set mon mon_allow_pool_delete false
```

3. **清理未再使用的 profile 與對應 CRUSH rule**：官方警告 `erasure-code-profile rm` **不會自動刪除關聯的 CRUSH rule**，須先確認該 rule 無其他 pool 使用後再手動移除：

```bash
ceph osd erasure-code-profile rm "${EC_PROFILE}"
ceph osd crush rule remove <crush_rule_name>
```

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| EC pool 的 PG 一直卡在無法 `active+clean`（出現 `2147483647`） | 主機數或 OSD 數不足 `k+m`，或 `crush-failure-domain=host` 條件無法滿足；檢查 `ceph osd crush rule dump` 與實際可用主機數 |
| `allow_ec_optimizations` 被阻擋無法開啟 | 確認所有 MON 與 OSD 均已升至 Tentacle 20.2 以上，且 profile 使用支援的 `jerasure`／`isa` 搭配 `reed_sol_van` |
| RBD 或 CephFS 寫入 EC pool 失敗 | 確認已開啟 `allow_ec_overwrites true`，且中繼資料 pool 為副本 pool（CephFS 須先執行 `ceph fs add_data_pool`） |
| `ceph osd pool delete` 被拒絕 | 須先將 `mon_allow_pool_delete` 暫設為 `true`；刪除完成後記得立刻改回 `false` |
