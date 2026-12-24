---
title: 使用 NFS 匯出 CephFS（cephadm）
description: 在 Ceph Tentacle（cephadm）透過 ceph nfs cluster create 與 ceph nfs export create cephfs 匯出 subvolume 路徑，限制 --client_addr 與 --squash，並說明 ingress 模式限制。
status: draft
appliesTo: [Ceph Tentacle 20.2, cephadm]
updated: 2026-12-24
source:
  - title: Ceph Tentacle NFS Service (cephadm)
    url: https://docs.ceph.com/en/tentacle/cephadm/services/nfs/
  - title: Ceph Tentacle CephFS & RGW Exports over NFS
    url: https://docs.ceph.com/en/tentacle/mgr/nfs/
  - title: Ceph Tentacle FS Volumes and Subvolumes
    url: https://docs.ceph.com/en/tentacle/cephfs/fs-volumes/
  - title: NFS-Ganesha Export Configuration Sample
    url: https://github.com/nfs-ganesha/nfs-ganesha/blob/next/src/config_samples/export.txt
tags: [ceph, cephfs, nfs, ganesha, cephadm]
---

在 Ceph Tentacle 叢集應使用 `cephadm` 內建的 NFS-Ganesha 服務（`ceph nfs` CLI）匯出 CephFS，取代舊版以 `ceph-fuse` 掛載再透過 kernel NFS／Pacemaker 分享的做法。若需 **SMB** 匯出，Ceph Tentacle 已提供獨立的 [SMB Service](https://docs.ceph.com/en/tentacle/cephadm/services/smb/)，請另依官方文件部署。

## 適用範圍

- **適用**：由 `cephadm` 管理、已啟用 `nfs` manager 模組且已有 CephFS volume 的 Ceph Tentacle 20.2 叢集，對內網指定網段匯出 CephFS subvolume（預設僅啟用 **NFSv4**）。
- **不適用**：透過 Ceph Dashboard 建立的 NFS export（官方明載 `ceph nfs` CLI 與 Dashboard 的 export 格式不同，不支援混管）。
- **變更內容**：部署 NFS-Ganesha 叢集服務、建立／取得 CephFS subvolume 路徑，並建立限定來源網段與權限壓縮（squash）的 NFSv4 export。
- **所需權限**：具備 Ceph 管理金鑰的維運節點或 `cephadm shell`。
- **服務影響**：建立新 NFS 服務與 export 不影響既有 CephFS 用戶端；若未限定 `--client_addr` 與 `--squash`，**官方預設會開放所有用戶端存取且為 `no_root_squash`**，將構成嚴重資安風險。

## 事前準備

1. 確認既有 CephFS 名稱（`<vol_name>`）及 `nfs` mgr 模組已啟用：

```bash
ceph fs ls
ceph mgr module enable nfs
```

2. 確認規劃的參數：
   - NFS 叢集 ID（例如 `mynfs`）與部署節點（`placement`）。
   - 允許存取的來源網段（例如 `192.0.2.0/24`）與 NFS pseudo path（必須為唯一絕對路徑，如 `/app-data`）。
   - **選用**：若規劃搭配 `--ingress` 提供浮動 VIP，先準備好未被使用的虛擬 IP（如 `192.0.2.100`）並確認下方 ingress 模式限制。

## 執行步驟

### 1. 建立或取得 CephFS subvolume 路徑

> [!IMPORTANT]
> subvolume 預設權限為 `755`、擁有者 `0:0`；若 export 啟用 `root_squash`，遠端 root 會被壓縮為匿名使用者，一般使用者亦無寫入權。**建立 subvolume 時就應以 `--uid`、`--gid`、`--mode` 指定應用程式帳號與權限**。

```bash
export FS_NAME="<vol_name>"
export SUBVOL_NAME="nfs_app_data"

ceph fs subvolume create "${FS_NAME}" "${SUBVOL_NAME}" \
  --uid <app_uid> \
  --gid <app_gid> \
  --mode 0750
SUBVOL_PATH=$(ceph fs subvolume getpath "${FS_NAME}" "${SUBVOL_NAME}")
```

（若 subvolume 位於非預設群組，兩個指令皆加上 `--group_name <subvol_group_name>`。）

### 2. 部署 NFS-Ganesha 叢集服務（以下兩方案擇一）

- **方案 A：基本部署（無 ingress，預設僅啟用 NFSv4、監聽 `2049`）**：官方明載每個主機預設僅部署 1 個標準埠 daemon：

```bash
ceph nfs cluster create mynfs "<host1>,<host2>"
```

  （僅在明確需要舊版 NFSv3 用戶端相容時，才另外加上 `--enable-nfsv3`。）

- **方案 B：（選用）啟用 HA Ingress VIP（與方案 A 擇一執行）**：

> [!WARNING]
> 依 Tentacle 官方文件提醒：
> - `mgr/nfs` 頁面仍標註 **ingress 高可用實作尚未完全成熟**（主機失效時，cephadm 未必能在 NFS grace period 逾時前立即補建替代 daemon）。
> - **預設 `--ingress-mode` 為 `haproxy-standard`，此模式下後端 NFS 伺服器看不到真實用戶端 IP，`--client_addr` IP 限制將會失效。** 若需要讓 `--client_addr` 限制生效，必須改用 **`--ingress-mode haproxy-protocol`**（需 NFS-Ganesha 5.0 以上）；`--ingress-mode keepalive-only` 則限制只能部署 **1 台** NFS daemon。
> - 關於 VIP 前綴長度：`cephadm/services/nfs/` 的 ingress YAML spec 明載 `virtual_ip` **必須帶 CIDR 前綴長度（如 `/24`）**，而 `mgr/nfs` CLI 範例未帶 `/24`；部署前建議先確認並依實際網路規劃帶入或驗證 `ceph nfs cluster info`。

```bash
ceph nfs cluster create mynfs "2 <host1>,<host2>" \
  --ingress \
  --virtual_ip 192.0.2.100/24 \
  --ingress-mode haproxy-protocol
```

部署為非同步作業，等待服務完全啟動後再往下一步：

```bash
ceph orch ls --service_name=nfs.mynfs
ceph nfs cluster info mynfs
```

### 3. 建立 CephFS NFS Export（必設 `--client_addr` 與 `--squash`）

> [!CAUTION]
> **`ceph nfs export create cephfs` 的官方預設是允許「所有用戶端」存取，且 `--squash` 預設為 `no_root_squash`。** 正式環境務必明確指定 `--client_addr` 限制網段，並指定 `--squash`（依 NFS-Ganesha 規格可用值包含 `root_squash`、`root_id_squash`、`all_squash`、`no_root_squash`／`none`）。

```bash
ceph nfs export create cephfs \
  --cluster-id mynfs \
  --pseudo-path /app-data \
  --fsname "${FS_NAME}" \
  --path "${SUBVOL_PATH}" \
  --client_addr 192.0.2.0/24 \
  --squash root_squash
```

- `root_squash`：將遠端 root 映射為匿名使用者（uid/gid `-2`），避免遠端 root 直接取得完整權限。
- `all_squash`：將所有遠端使用者映射為匿名使用者（適合公開或唯讀共用目錄）。
- 若僅需唯讀存取，可額外加上 `--readonly`。

## 驗證

1. 在 Ceph 管理端檢查 export 與叢集狀態：

```bash
ceph nfs export ls mynfs --detailed
ceph nfs cluster info mynfs
```

預期結果：列出 `/app-data` export，確認 `clients` 限制為 `192.0.2.0/24` 且 `squash` 為 `root_squash`（非 `no_root_squash`）。

2. 從**允許網段內**的 Linux 用戶端掛載（建議明確指定 NFSv4.1 以上），並以步驟 1 指定的 **應用程式 UID／帳號**測試寫入（勿用 root 測寫入，因已啟用 `root_squash`）：
   - **方案 A（基本部署，無 ingress）**：掛載任一執行 NFS daemon 的主機 `<host1>`。
   - **方案 B（啟用 ingress）**：掛載設定的 VIP `192.0.2.100`。

```bash
# 方案 A（基本部署）
mount -t nfs -o nfsvers=4.1,proto=tcp <host1>:/app-data /mnt/nfs-test
# 方案 B（啟用 ingress VIP）
mount -t nfs -o nfsvers=4.1,proto=tcp 192.0.2.100:/app-data /mnt/nfs-test
```

另從網段外主機確認掛載遭到拒絕。

## 復原

移除指定 export 與（若需整組撤除）NFS-Ganesha 叢集：

```bash
ceph nfs export rm mynfs /app-data
ceph nfs cluster rm mynfs
```

刪除 export 或 NFS 服務**不會刪除**原本的 CephFS subvolume 與其中資料；完成後可用 `ceph orch ls --service_name=nfs.mynfs` 確認非同步移除已結束。

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| 設了 `--client_addr` 但網段外主機仍能掛載 | 檢查是否使用了 `--ingress` 且維持預設 `--ingress-mode haproxy-standard`（會遮蔽真實用戶端 IP）；改用 `haproxy-protocol`（需 NFS-Ganesha 5.0+） |
| 舊版 NFSv3 用戶端無法掛載 | 預設僅啟用 NFSv4；確認是否真的需要舊協定，必要時透過更新服務 spec 啟用 `enable_nfsv3`（或重建時加 `--enable-nfsv3`） |
| `ceph nfs export` 指令看不到在 Dashboard 建的 export | 官方不支援 CLI 與 Dashboard 混管；請統一由 `ceph nfs` CLI 建立與管理 |
| 刪除 NFS 叢集後服務列表仍短暫顯示 | 移除為非同步作業，稍候再以 `ceph orch ls --service_name=nfs.<id>` 確認 |
