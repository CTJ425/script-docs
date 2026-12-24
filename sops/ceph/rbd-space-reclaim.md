---
title: 回收 Ceph RBD 空間（fstrim 與 discard）
description: 使用 rbd du 檢查 Ceph RBD 實際配置用量，並透過手動 fstrim 與 fstrim.timer 定期回收檔案系統已刪除的空間。
status: draft
appliesTo: [Ceph Tentacle 20.2, RHEL 9, Rocky Linux 9, AlmaLinux 9]
updated: 2026-12-24
source:
  - title: Ceph Tentacle rbd man page
    url: https://docs.ceph.com/en/tentacle/man/8/rbd/
  - title: Ceph Tentacle rbdmap man page
    url: https://docs.ceph.com/en/tentacle/man/8/rbdmap/
  - title: Ceph Tentacle Monitoring a Cluster (ceph df)
    url: https://docs.ceph.com/en/tentacle/rados/operations/monitoring/
  - title: RHEL 9 Discarding unused blocks
    url: https://docs.redhat.com/en/documentation/red_hat_enterprise_linux/9/html/managing_file_systems/discarding-unused-blocks_managing-file-systems
tags: [ceph, rbd, storage, linux, fstrim]
---

Ceph RBD 映像檔採精簡配置（thin provisioning）。檔案系統內刪除檔案時，只會釋放上層中繼資料，不會自動通知底層 Ceph 刪除對應物件；必須透過 `fstrim` 或 `discard` 送出回收指令，才能把空間還給儲存池。

## 適用範圍

- **適用**：已透過 `krbd` 掛載在 Linux 主機上的 Ceph RBD 裝置（如 ext4、XFS），需要回收刪除檔案後的閒置空間。
- **不適用**：RBD 映像檔尚存在大量舊快照且不可刪除的情境（快照會鎖住既有區塊，執行 `fstrim` 無法釋放被快照參照的空間）。
- **變更內容**：於掛載該 RBD 的主機執行批次回收（`fstrim`），並啟用 `fstrim.timer` 定期排程；視需要啟用映像檔的 `object-map` 與 `fast-diff` 功能。
- **所需權限**：掛載主機需 `root` 或 `sudo`；查詢／修改 RBD 映像檔需具對應儲存池權限的 Ceph 管理帳號。
- **服務影響**：`fstrim` 屬線上批次作業，會產生短暫 I/O 負載，建議避開業務尖峰執行。

## 事前準備

1. 確認掛載主機與 RBD 映像檔資訊，設定變數：

```bash
export RBD_POOL="rbd"
export RBD_IMAGE="data01"
export RBD_DEV="/dev/rbd0"
export MOUNT_POINT="/mnt/rbd-data"
```

2. 確認 RBD 裝置支援 discard：

```bash
lsblk -D "${RBD_DEV}"
```

預期結果：`DISC-GRAN` 與 `DISC-MAX` 欄位應為非零值。若皆為 `0B`，代表目前裝置路徑未透傳 discard。

3. 檢查映像檔是否已啟用 `fast-diff`（`rbd du` 依賴 `fast-diff` 與 `object-map` 才能快速計算實際用量；若未啟用，查詢會掃描所有潛在物件而非常緩慢）：

```bash
rbd info "${RBD_POOL}/${RBD_IMAGE}"
```

若 `features` 缺少 `object-map` 或 `fast-diff`（兩者依賴 `exclusive-lock`），請先確認目前沒有用戶端正在使用該映像檔，再僅針對 `rbd info` 缺少的功能補開並重建對應表；多個功能以空格分隔，並須依 `exclusive-lock`、`object-map`、`fast-diff` 的順序填寫：

```bash
rbd feature enable "${RBD_POOL}/${RBD_IMAGE}" <缺少的功能名稱>
rbd object-map rebuild "${RBD_POOL}/${RBD_IMAGE}"
```

4. 記錄主機目前 `fstrim.timer` 的啟用狀態（供復原參考）：

```bash
systemctl is-enabled fstrim.timer || true
```

5. 若此 RBD 位於虛擬機內（例如 KVM／Proxmox），請先在虛擬化平台將磁碟匯流排改為支援 discard 的控制器（如 `virtio-scsi`）並開啟該磁碟的 **Discard** 選項，客體作業系統的 `fstrim` 才會往下傳到 Ceph。

## 執行步驟

### 1. 記錄回收前的實際用量

```bash
rbd du "${RBD_POOL}/${RBD_IMAGE}"
ceph df
```

記下 `rbd du` 的 `PROVISIONED`（配置容量）與 `USED`（實際使用量），以及 `ceph df` 叢集總計的 `RAW USED` 與對應儲存池列的 `STORED`（寫入原始量）與 `USED`（含副本或糾刪碼開銷的實際佔用量）。

### 2. 手動執行批次回收（主線做法）

> [!NOTE]
> 相較於 `mount -o discard`（每次刪檔即時送出 discard，容易在頻繁刪檔時拖慢效能），RHEL 9 與 Ceph 實務上通常優先採用**定期批次 `fstrim`**。

```bash
fstrim -v "${MOUNT_POINT}"
```

預期結果：指令結束後回報本次向底層裝置發送回收的位元組數（若近期無新釋放區塊則為 `0 B`）。

### 3. 啟用 `fstrim.timer` 定期自動回收

> [!IMPORTANT]
> `fstrim.timer` 預設每週執行一次，會處理 `/etc/fstab` 中**所有**支援 discard 的檔案系統（不只 RBD）。若要讓 RBD 開機自動掛載，除了在 `/etc/fstab` 加上 `_netdev` 避免開機卡住外，還需在 `/etc/ceph/rbdmap` 設定映像檔並啟用 `rbdmap.service`，讓系統在掛載前先完成 RBD 映射。

確認 `/etc/fstab` 與 `/etc/ceph/rbdmap`（及 `systemctl enable rbdmap.service`）設定無誤後，啟用排程計時器：

```bash
systemctl enable --now fstrim.timer
systemctl status fstrim.timer --no-pager
```

預期結果：`fstrim.timer` 顯示 `active (waiting)` 並列出下次觸發時間。

### 4. 選用：即時回收（`mount -o discard`）或離線回收（`rbd sparsify`）

- 若工作負載刪檔頻率低、且希望刪檔立刻釋放空間，可改用即時 `discard`（以 `remount` 套用，不需先卸載，並同步加進 `/etc/fstab` 掛載選項）：

```bash
mount -o remount,discard "${MOUNT_POINT}"
```

- 若映像檔目前**未掛載**但內部曾寫入大量全零資料（例如舊的 `dd if=/dev/zero`），可直接從 Ceph 端執行 `sparsify` 回收全零區段：

```bash
rbd sparsify "${RBD_POOL}/${RBD_IMAGE}"
```

## 驗證

再次檢查映像檔與儲存池用量：

```bash
rbd du "${RBD_POOL}/${RBD_IMAGE}"
ceph df
```

預期結果：`rbd du` 的 `USED` 應明顯下降至接近檔案系統實際已用容量；`ceph df` 對應儲存池列的 `STORED`、`USED` 與叢集總計的 `RAW USED` 也會隨之下降（BlueStore 空間與統計更新可能有短暫延遲）。

## 復原

已透過 `fstrim` 或 `rbd sparsify` 回收的閒置區塊無法「反回收」，但不影響任何現存檔案。若「事前準備」記錄到 `fstrim.timer` 原本為 `disabled`，可將其停用還原：

```bash
systemctl disable --now fstrim.timer
```

若曾於步驟 4 啟用即時 `discard`，改用 `remount` 關閉並從 `/etc/fstab` 移除 `discard` 選項：

```bash
mount -o remount,nodiscard "${MOUNT_POINT}"
```

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| `fstrim` 執行成功，但 `rbd du` 用量幾乎沒降 | 檢查 `rbd snap ls "${RBD_POOL}/${RBD_IMAGE}"`；既有快照會保留舊資料區塊，刪除不再需要的快照後空間才會釋放 |
| `fstrim` 報錯 `the discard operation is not supported` | 用 `lsblk -D` 確認裝置支援；若是虛擬機磁碟，確認已使用支援 discard 的控制器（如 `virtio-scsi`）並開啟磁碟 discard 選項 |
| `rbd du` 執行極慢並出現提示 | 映像檔未啟用 `fast-diff`／`object-map`，依事前準備步驟 3 補開後重建 object-map |
| `rbd du` 下降但 `ceph df` 數字不同 | `rbd du` 的 `USED` 是單一映像檔實際用量（未乘副本倍數）；`ceph df` 儲存池列的 `USED` 與總計 `RAW USED` 包含副本或糾刪碼開銷及其他映像檔／快照用量 |
