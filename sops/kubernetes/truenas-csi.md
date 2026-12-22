---
title: 部署 TrueNAS CSI
description: 讓 Kubernetes 透過 TrueNAS 動態建立 NFS 或 iSCSI 持久化儲存，支援擴充、快照與 Clone。
status: draft
appliesTo: [Kubernetes 1.26 以上, TrueNAS SCALE 25.10.0 以上]
updated: 2026-12-22
source:
  - title: truenas-csi
    url: https://github.com/truenas/truenas-csi
  - title: external-snapshotter
    url: https://github.com/kubernetes-csi/external-snapshotter
tags: [kubernetes, storage]
---

[truenas-csi](https://github.com/truenas/truenas-csi) 透過 TrueNAS 的 WebSocket API 動態建立 NFS（RWX）或 iSCSI（RWO）儲存。以下以 NFS 為主。

## 適用範圍

- **適用**：能從所有節點連到 TrueNAS 的叢集。
- **變更內容**：建立 `truenas-csi` namespace、CSI 驅動與 StorageClass；使用後會在 TrueNAS 的 pool 建立 dataset。
- **所需權限**：`cluster-admin` 的 `kubeconfig`，以及 TrueNAS 的 API Key。
- **服務影響**：不影響現有的 PV 與 StorageClass。

> [!NOTE]
> 驅動與 snapshotter 都從 `master` 分支下載，內容會隨時間改變。正式環境請改用固定的版本或 commit。

## 事前準備

1. 在 TrueNAS 確認已開啟 API 存取，且至少有一個 ZFS pool。
2. 在 TrueNAS 網頁介面右上角的個人資料 → API Keys 建立一把 API Key。
3. 要用 iSCSI 時，在全部 Worker 安裝 initiator（NFS 不需要）：

```bash
sudo dnf install -y iscsi-initiator-utils
sudo systemctl enable --now iscsid
```

4. 要用快照時，先安裝 external-snapshotter：

```bash
BASE=https://raw.githubusercontent.com/kubernetes-csi/external-snapshotter/master
kubectl apply -f $BASE/client/config/crd/snapshot.storage.k8s.io_volumesnapshotclasses.yaml
kubectl apply -f $BASE/client/config/crd/snapshot.storage.k8s.io_volumesnapshotcontents.yaml
kubectl apply -f $BASE/client/config/crd/snapshot.storage.k8s.io_volumesnapshots.yaml
kubectl apply -f $BASE/deploy/kubernetes/snapshot-controller/rbac-snapshot-controller.yaml
kubectl apply -f $BASE/deploy/kubernetes/snapshot-controller/setup-snapshot-controller.yaml
```

## 執行步驟

### 1. 下載並設定驅動

```bash
curl -O https://raw.githubusercontent.com/truenas/truenas-csi/master/deploy/truenas-csi-driver.yaml
```

編輯檔案裡的 ConfigMap，並把 API Key 填進 Secret：

```yaml
truenasURL: "wss://<TRUENAS_IP>/api/current"
truenasInsecure: "true"           # TrueNAS 用自簽憑證時
defaultPool: "tank"
nfsServer: "<TRUENAS_IP>"
iscsiPortal: "<TRUENAS_IP>:3260"  # 只有要用 iSCSI 才需要
iscsiIQNBase: "iqn.2005-10.org.freenas.ctl"
```

> [!WARNING]
> 要把設定納入 Git 版控時，先把含 API Key 的 Secret 從 manifest 拆出來，改用 `kubectl create secret` 或 Sealed Secrets、External Secrets 管理。

### 2. 部署驅動

```bash
kubectl apply -f truenas-csi-driver.yaml
kubectl get pods -n truenas-csi
kubectl get csidrivers
```

### 3. 建立 StorageClass

```bash
cat <<EOF | kubectl apply -f -
apiVersion: storage.k8s.io/v1
kind: StorageClass
metadata:
  name: truenas-nfs
provisioner: csi.truenas.io
parameters:
  protocol: nfs
  pool: tank
  compression: "lz4"
  sync: "standard"
reclaimPolicy: Delete
allowVolumeExpansion: true
volumeBindingMode: Immediate
EOF
```

要用 iSCSI 時改成 `protocol: iscsi` 並加上 `volblocksize: "4K"`，PVC 的 `accessModes` 則用 `ReadWriteOnce`。

## 驗證

建立測試 PVC，狀態應該變成 `Bound`：

```bash
cat <<EOF | kubectl apply -f -
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: demo-nfs-pvc
  namespace: default
spec:
  accessModes:
    - ReadWriteMany
  storageClassName: truenas-nfs
  resources:
    requests:
      storage: 5Gi
EOF

kubectl get pvc demo-nfs-pvc
```

有安裝 external-snapshotter 時，再測試快照：

```bash
cat <<EOF | kubectl apply -f -
apiVersion: snapshot.storage.k8s.io/v1
kind: VolumeSnapshotClass
metadata:
  name: truenas-snapshot-class
driver: csi.truenas.io
deletionPolicy: Delete
---
apiVersion: snapshot.storage.k8s.io/v1
kind: VolumeSnapshot
metadata:
  name: demo-nfs-snapshot
  namespace: default
spec:
  volumeSnapshotClassName: truenas-snapshot-class
  source:
    persistentVolumeClaimName: demo-nfs-pvc
EOF
```

`READYTOUSE` 應該是 `true`：

```bash
kubectl get volumesnapshot demo-nfs-snapshot
```

要把快照還原成新的 PVC，在 PVC 的 `spec` 加上：

```yaml
dataSource:
  name: demo-nfs-snapshot
  kind: VolumeSnapshot
  apiGroup: snapshot.storage.k8s.io
```

完成後刪除測試資源：

```bash
kubectl delete volumesnapshot demo-nfs-snapshot --ignore-not-found
kubectl delete pvc demo-nfs-pvc
```

## 復原

> [!CAUTION]
> StorageClass 的 `reclaimPolicy` 是 `Delete`，刪除 PVC 會連同 TrueNAS 上的資料一起刪除。先用 `kubectl get pv` 確認沒有還在使用的磁碟區。

```bash
kubectl delete storageclass truenas-nfs
kubectl delete -f truenas-csi-driver.yaml
```

## 疑難排解

| 症狀 | 排查方向 |
| :--- | :--- |
| PVC 一直 `Pending` | `kubectl describe pvc <name>`；確認 controller pod Running、ConfigMap 的 `truenasURL` 與 API Key 正確 |
| iSCSI 卷連不上 | Worker 是否 `systemctl status iscsid`；TrueNAS 的 Portal/Target 與 `iscsiPortal` 是否一致 |
| VolumeSnapshot 沒有 `readyToUse` | 是否已裝 external-snapshotter CRD 與 controller |
| TLS 憑證錯誤 | 自簽憑證需 `truenasInsecure: "true"`；正式環境建議換正式憑證 |
