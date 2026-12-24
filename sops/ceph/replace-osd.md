---
title: 更換 Ceph 故障 OSD（cephadm）
description: 在 Ceph Tentacle（cephadm）叢集分辨硬碟與服務故障、核對實體序號、檢查資料安全、使用 ceph orch osd rm --replace 保留 OSD ID 更換新碟與處理共用 DB/WAL。
status: draft
appliesTo: [Ceph Tentacle 20.2, cephadm]
updated: 2026-12-24
source:
  - title: Ceph Tentacle OSD Service (cephadm)
    url: https://docs.ceph.com/en/tentacle/cephadm/services/osd/
  - title: Ceph Tentacle Adding/Removing OSDs
    url: https://docs.ceph.com/en/tentacle/rados/operations/add-or-rm-osds/
  - title: Ceph Tentacle Troubleshooting OSDs
    url: https://docs.ceph.com/en/tentacle/rados/troubleshooting/troubleshooting-osd/
  - title: Ceph Tentacle ceph(8) man page
    url: https://docs.ceph.com/en/tentacle/man/8/ceph/
tags: [ceph, osd, hardware, maintenance, cephadm]
---

在 `cephadm` 管理的 Ceph Tentacle 叢集更換故障 OSD 時，必須先確認確實是硬碟故障而非主機或服務異常、逐一比對主機與序號避免拔錯硬碟，並確認資料安全性後才使用 `--replace` 保留 OSD ID 排空與替換。

## 適用範圍

- **適用**：由 `cephadm` 管理、使用 BlueStore 的 Ceph Tentacle 20.2 叢集，更換單顆確定故障的資料硬碟 OSD。
- **不適用**：已淘汰的 `ceph-deploy` 或 FileStore 環境，或**多個 OSD 共用同一顆 DB／WAL SSD 而該共用 SSD 故障或需單獨抽換**的情境（見下方警告）。
- **變更內容**：確認故障裝置、以 `ceph orch osd rm <id> --replace` 移除舊 OSD 並保留 ID（`destroyed` 標記）、更換同機新碟，再以 `ceph orch apply`（先 `--dry-run`）部署新 OSD。
- **所需權限**：具備 Ceph 管理金鑰的維運節點或 `cephadm shell`，以及目標主機 SSH／硬體管理介面（如 IPMI／BMC）權限。
- **服務影響**：資料排空與新碟加入會觸發 PG recovery／backfill；若叢集已有其他降級 PG，移除 OSD 可能使副本數低於 `min_size` 而中斷 I/O。

## 事前準備

1. **分辨是「硬碟故障」還是「主機或服務問題」**：

```bash
ceph health detail
ceph osd tree
ceph orch ps --daemon-type osd
```

   - 若同一主機多顆 OSD 同時 `down`，先檢查主機連通、電源、網路與 HBA／背板，不要直接當作硬碟故障更換。
   - 若僅單顆 OSD 異常，登入該主機查看核心訊息（`dmesg`、系統日誌）與硬碟 S.M.A.R.T. 資訊（`smartctl`，來自 `smartmontools`）。
2. **將 OSD ID 精確對應到主機、裝置路徑、序號、定位燈與實體槽位**：

> [!CAUTION]
> **拔錯硬碟可能導致額外 PG 降級甚至永久資料遺失。** 務必同時核對主機名稱、裝置路徑、硬碟序號與實體機櫃槽位。

```bash
export OSD_ID="<osd_id>"
export TARGET_HOST="<host>"

ceph osd metadata "${OSD_ID}"
ceph orch device ls --hostname="${TARGET_HOST}" --wide --refresh
ceph device ls-by-daemon "osd.${OSD_ID}"
```

   - 若機櫃與 HBA／SES 支援定位燈，可嘗試點亮故障碟的定位燈協助辨識（官方註明**不一定在所有核心／SES／HBA 環境都能運作**，使用完畢務必關閉）：

```bash
ceph device light on <devid> ident
# 拔換確認完成後關閉：
ceph device light off <devid> ident
```

3. **檢查是否有共用 DB／WAL SSD**：
   - 在目標主機執行 `cephadm ceph-volume lvm list` 檢視該 OSD 的裝置對應（若該 OSD 有獨立 DB 或 WAL 裝置，會分別列出對應的 `db`／`wal` 區塊裝置路徑）：

```bash
cephadm ceph-volume lvm list
```

   - 若多個 OSD 的 DB 或 WAL 指向同一顆共用 SSD，**請先停下來**：Ceph Tentacle 的 `cephadm` OSD 文件未提供單獨替換「資料碟或共用 DB／WAL SSD 而不影響同碟其他 OSD」的自動化單一指令流程，須先盤點所有受影響的 OSD ID 並另行規劃。
4. **依 OSD 目前狀態檢查資料安全（分兩種情況）**：

   - **情況 A：OSD 仍是 `up`**（硬碟告警／準備預防性更換）：先確認目前叢集狀態與 `ok-to-stop`；若存在**不是這顆 OSD 造成**的其他降級 PG，請先停下排查。`ok-to-stop` 檢查能否**暫時停止**該 OSD 而不會立即讓資料無法存取（部分 PG 可能進入降級但仍可讀寫）；通過後即可執行步驟 2，`ceph orch osd rm` 會先排空資料，**排空完成後才需確認 `safe-to-destroy`**。

```bash
ceph -s
ceph osd ok-to-stop "osd.${OSD_ID}"
```

   - **情況 B：OSD 已經 `down`**（硬碟已故障離線）：先確認該 OSD 是否已被標記為 `out`（若仍是 `in`，先執行 `ceph osd out` 讓資料開始重建到其他 OSD），等待所有受影響 PG 重建完成、**`ceph osd safe-to-destroy` 回報安全後**再執行步驟 2 移除（`safe-to-destroy` 檢查能否**永久移除／摧毀**該 OSD 而不會降低整體資料冗餘與耐久性）。

```bash
ceph osd tree
ceph osd out "osd.${OSD_ID}"
ceph -s
ceph osd safe-to-destroy "osd.${OSD_ID}"
```

## 執行步驟

### 1. 檢查既有的 OSD service spec（避免自動重建衝突）

```bash
ceph orch ls --service-type osd
ceph orch ls --service-type osd --export > osd_spec.yaml
```

> [!NOTE]
> `cephadm` 預設會持續調和（reconcile）OSD service spec。若既有 spec **未設 `unmanaged: true`**，一旦硬碟被清空（zap）或插上符合條件的新碟，`cephadm` 就會**自動把它部署成新的 OSD**。若想在抽換完成前暫停自動部署，請編輯匯出的 `osd_spec.yaml` 在對應 spec 加上 `unmanaged: true`，再執行 `ceph orch apply -i osd_spec.yaml`（注意：設為 `unmanaged: true` 期間，後續步驟 4 必須先移除或改回 `false` 才會部署新 OSD）。

### 2. 以 `--replace` 移除故障 OSD（保留 OSD ID）

```bash
ceph orch osd rm "${OSD_ID}" --replace
ceph orch osd rm status
```

- `--replace` 會先排空該 OSD 上的 PG，再將 OSD 標記為 `destroyed` 並保留於 CRUSH 階層中，讓**同一台主機**後續加入的新碟沿用同一個 OSD ID。
- 持續執行 `ceph orch osd rm status` 觀察 `STATE` 與 `PG_COUNT`，直到 PG 歸零並完成移除。

> [!WARNING]
> **關於 `--force`**：不加 `--force` 時，不安全的 OSD 會被 `ceph orch osd rm` 拒絕移除。`--force` 屬於**最後手段**，會跳過安全檢查強制移除，**在資料安全性尚未確認前切勿使用**。

### 3. （選用）若需清空舊碟資料以便退修或重用

> [!CAUTION]
> **`--zap` 與 `ceph orch device zap` 會清除磁碟上所有 LVM 與分割區資料且無法復原。** 執行前再次核對主機名稱、裝置路徑與序號。

```bash
ceph orch device zap "${TARGET_HOST}" <device_path>
```

（亦可於步驟 2 移除時直接加上 `--zap`，讓 orchestrator 在移除後自動清空磁碟。若 spec 未設 `unmanaged: true`，清空後的健康磁碟會被 `cephadm` 自動重新部署為 OSD。）

### 4. 在同一台主機更換新碟並預覽部署

1. 確認舊 OSD 已移除完畢，依核對好的主機與序號拔除故障硬碟、插入**同主機**的新硬碟。
2. 重新掃描裝置清單，確認新硬碟已出現且 `Available` 為 `Yes`：

```bash
ceph orch device ls --hostname="${TARGET_HOST}" --wide --refresh
```

3. **若步驟 1 曾將對應 OSD spec 設為 `unmanaged: true`，請先在 `osd_spec.yaml` 中移除該設定或改回 `unmanaged: false`**（官方明載設為 `unmanaged: true` 時套用新 OSD service 不會有任何動作）。接著**務必先用 `--dry-run` 預覽**，確認 `cephadm` 會以預期的磁碟與設定部署新 OSD（不會動到其他硬碟）；確認無誤後才拿掉 `--dry-run` 套用：

```bash
# 若使用既有 spec YAML 檔案
ceph orch apply -i osd_spec.yaml --dry-run
ceph orch apply -i osd_spec.yaml
```

> [!NOTE]
> 官方提醒：**新 OSD 必須建立在與舊 OSD 相同的 `host` 上**，才能沿用先前 `--replace` 保留下來的 `destroyed` OSD ID。

## 驗證

1. 確認新 OSD 已處於 `up` 且 `in` 狀態，並確認沿用的 OSD ID 正確：

```bash
ceph osd tree
ceph orch ps --daemon-type osd
```

2. 觀察 backfill／recovery 完成，確認叢集回到健康狀態：

```bash
ceph -s
ceph health detail
```

預期結果：所有 PG 皆回到 `active+clean`，新 OSD 顯示為 `up`／`in`，無新增告警。

3. 若步驟 1 曾暫時將 OSD service spec 改為 `unmanaged: true`，確認 `ceph orch ls --service-type osd` 已恢復管理狀態（步驟 4 套用前已改回 `false` 或移除）。

## 復原

- **排隊移除尚未完成時取消**：可用 `ceph orch osd rm stop` 取消仍在佇列中的移除作業並重設狀態：

```bash
ceph orch osd rm stop "${OSD_ID}"
```

  （已進入 purge 階段或已完成移除的 OSD 無法以 `stop` 復原。）
- **已清空（zap）的磁碟無法還原**：透過 `--zap` 或 `ceph orch device zap` 清除的 LVM／分割區與資料**不可復原**。

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| `ceph orch osd rm` 回報 OSD 不安全被拒絕 | 檢查 `ceph health detail` 與 `ceph osd safe-to-destroy osd.<id>`；確認叢集無其他降級 PG，等待資料恢復後再試，勿輕易加 `--force` |
| 清空硬碟後馬上自動出現新 OSD | 既有的 OSD service spec 未設 `unmanaged: true`；`cephadm` 會自動調和符合條件的可用裝置 |
| 新碟沒沿用舊 OSD ID | 確認新碟是否裝在**同一台主機**且符合原 OSDSpec，以及舊 OSD 是否有加 `--replace`（CRUSH 內應曾有 `destroyed` 標記） |
| 無法判斷 `ceph orch osd rm` 進度 | 執行 `ceph orch osd rm status` 檢視 `STATE` 與剩餘 `PG_COUNT` |
