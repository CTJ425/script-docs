---
title: NetApp Trident（ONTAP 的 Kubernetes CSI）
description: 用 Helm 安裝 Trident 26.10、準備節點、設定 ONTAP NAS 或 iSCSI backend 與 StorageClass，並涵蓋升級、匯入既有磁碟區與移除。
status: draft
appliesTo: [NetApp Trident 26.10.2, Kubernetes 1.27 至 1.37, 'OpenShift 4.12、4.14 至 4.22、5.0', NetApp ONTAP 9]
updated: 2026-12-24
source:
  - title: NetApp Trident documentation
    url: https://docs.netapp.com/us-en/trident/
tags: [netapp, trident, ontap, kubernetes, csi, storage]
---

Trident 讓 Kubernetes 的 PVC 直接在 ONTAP 上建立磁碟區。整個設定分三層：**backend** 告訴它連到哪台儲存、**StorageClass** 決定用哪個 backend，最後才是應用程式的 **PVC**。

> [!CAUTION]
> 不要安裝或升級到 **26.10.0**。它的節點 Pod 啟動時可能卸下還在使用的磁碟區，造成 Pod 出現 `volume ... is not staged`。26.10.1 已修正，本頁使用 26.10.2。

## 適用版本

| 項目 | 範圍 |
| --- | --- |
| Trident | 26.10.2 |
| Kubernetes | 1.27 到 1.37 |
| OpenShift | 4.12、4.14 到 4.22、5.0 |
| 節點 OS | RHCOS、RHEL 8 以上、Ubuntu 22.04 以上、SLES 15 以上；NVMe/TCP 需要 RHEL 9 以上 |
| 儲存 | 仍在 NetApp 支援期內的 ONTAP（AFF、FAS、ASA）、FSx for ONTAP、Cloud Volumes ONTAP 等 |

常用的 ONTAP driver：

| Driver | 協定 | 選擇時機 |
| --- | --- | --- |
| `ontap-nas` | NFS、SMB | 需要多個 Pod 同時讀寫（RWX）時的首選，一個 PVC 一個 FlexVol |
| `ontap-san` | iSCSI、FC、NVMe/TCP | 資料庫等區塊儲存。檔案系統模式只支援 RWO／RWOP，RWX 必須用 `volumeMode: Block` |
| `ontap-nas-economy`、`ontap-san-economy` | NFS；iSCSI | PVC 數量會超過 ONTAP 的磁碟區上限時才用；前者不適合需要資料保護或災難復原的環境 |

## 安裝

### 準備節點

每個 worker 都要能掛載儲存。新版 RHCOS 通常已經內建工具。

**NFS**：安裝後，原廠建議重新開機，避免掛載失敗。

| 節點 OS | 指令 |
| --- | --- |
| RHEL 家族 | `sudo dnf install -y nfs-utils` |
| Ubuntu | `sudo apt-get install -y nfs-common` |

**iSCSI**：每個節點的 IQN 必須不同，而且**一定要設定 multipath**，`find_multipaths` 必須是 `no`，設成 `yes` 或 `smart` 會掛載失敗。RHEL 家族：

```bash
sudo dnf install -y lsscsi iscsi-initiator-utils device-mapper-multipath
sudo sed -i 's/^\(node.session.scan\).*/\1 = manual/' /etc/iscsi/iscsid.conf
sudo mpathconf --enable --with_multipathd y --find_multipaths n
sudo systemctl enable --now iscsid multipathd iscsi
```

Ubuntu 的套件名稱與步驟不同，請看 [Prepare the worker node](https://docs.netapp.com/us-en/trident/trident-use/worker-node-prep.html)。如果節點已有其他儲存用到 multipath，先備份 `/etc/multipath.conf` 並評估影響。

### 安裝前確認

```bash
kubectl version
kubectl auth can-i '*' '*' --all-namespaces
kubectl run -i --tty ping --image=busybox --restart=Never --rm -- ping -c 4 <SVM 管理 IP>
```

ONTAP 端要先有一個 SVM，而且至少指派一個 aggregate 給它。Trident 需要 SVM 管理者權限，建議用內建的 `vsadmin` 角色；自訂更小的權限，之後升級容易缺 API。

### 用 Helm 安裝

一個叢集只能有一套 Trident。chart 版本 `100.2610.2` 對應 26.10.2。**原廠頁面的範例寫 `100.2610.0`，那就是有問題的 26.10.0，不要照抄**：

```bash
helm repo add netapp-trident https://netapp.github.io/trident-helm-chart
helm repo update
helm install trident netapp-trident/trident-operator --version 100.2610.2 --create-namespace --namespace trident
```

確認狀態是 `Installed`，且每個節點都有一個 `trident-node` Pod：

```bash
kubectl get pods -n trident
kubectl describe torc trident
```

不能連外網的環境，要先把映像檔放進私有 registry，清單在 [Trident requirements](https://docs.netapp.com/us-en/trident/trident-get-started/requirements.html)。

### 建立 ONTAP backend

先把帳密存成 Secret。用互動輸入，避免密碼留在指令紀錄：

```bash
read -rp 'SVM user: ' TRIDENT_USER
read -rsp 'SVM password: ' TRIDENT_PASS; echo
kubectl create secret generic backend-ontap-secret -n trident --from-file=username=<(printf %s "$TRIDENT_USER") --from-file=password=<(printf %s "$TRIDENT_PASS")
unset TRIDENT_USER TRIDENT_PASS
```

存成 `backend-ontap-nas.yaml`，把 IP 與 SVM 名稱換成自己的：

```yaml
apiVersion: trident.netapp.io/v1
kind: TridentBackendConfig
metadata:
  name: backend-ontap-nas
  namespace: trident
spec:
  version: 1
  backendName: ontap-nas
  storageDriverName: ontap-nas
  managementLIF: 192.0.2.10
  dataLIF: 192.0.2.11
  svm: svm_k8s
  credentials:
    name: backend-ontap-secret
```

iSCSI 則把 `storageDriverName` 改成 `ontap-san`，並拿掉 `dataLIF`，讓 Trident 自己探索所有路徑供 multipath 使用。

NFS 要讓節點通過 ONTAP 的 export policy。可以自己維護規則，或加上 `autoExportPolicy: true` 與 `autoExportCIDRs` 交給 Trident 管理。後者一定要限制成節點所在的網段，預設值是全部位址。

```bash
kubectl apply -f backend-ontap-nas.yaml
kubectl get tbc -n trident
```

`PHASE` 是 `Bound`、`STATUS` 是 `Success` 才算成功。

### 建立 StorageClass 並測試

```yaml
apiVersion: storage.k8s.io/v1
kind: StorageClass
metadata:
  name: ontap-nas
provisioner: csi.trident.netapp.io
parameters:
  backendType: "ontap-nas"
allowVolumeExpansion: true
---
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: trident-test
  namespace: default
spec:
  accessModes:
    - ReadWriteMany
  storageClassName: ontap-nas
  resources:
    requests:
      storage: 1Gi
```

iSCSI 的 StorageClass 要另外加上參數 `fsType`，例如 `fsType: "ext4"`。存成 `trident-sc.yaml` 後套用，PVC 應變成 `Bound`，再把它刪掉：

```bash
kubectl apply -f trident-sc.yaml
kubectl get pvc trident-test
kubectl delete pvc trident-test
```

> [!WARNING]
> StorageClass 沒寫 `reclaimPolicy` 時預設是 `Delete`，刪除 PVC 會連 ONTAP 上的磁碟區一起刪。重要資料請另外建立 `reclaimPolicy: Retain` 的 StorageClass。

## 維護

### 擴充磁碟區

StorageClass 有 `allowVolumeExpansion: true` 時，直接改大 PVC 的容量，只能變大不能縮小：

```bash
kubectl patch pvc <PVC 名稱> -p '{"spec":{"resources":{"requests":{"storage":"20Gi"}}}}'
```

### 更換 ONTAP 密碼

更新 Secret 即可，Trident 會自動套用到 backend。漏掉這一步，backend 會變成 `failed`。

### 匯入既有磁碟區

只能匯入可讀寫的磁碟區，SnapMirror 目的端要先中斷關係。

> [!CAUTION]
> 匯入前先停止其他主機的連線，特別是 LUN：Kubernetes 不知道有人在用，可能重複掛載而損壞資料。匯入後磁碟區預設會被改名並由 Trident 管理，StorageClass 若是 `Delete`，刪 PVC 就會刪掉它。

只想掛載、不讓 Trident 管理的話，加上 `--no-manage`：

```bash
tridentctl import volume <backend 名稱> <磁碟區名稱> -f pvc.yaml --no-manage -n trident
```

### 升級

一次最多跨三個版本，例如 25.10 可以直接升到 26.06；從 25.06 到 26.10，要先升到 26.02。舊的 StorageClass 若沒有 `fsType`，SAN 使用者要先補上（刪除重建 StorageClass 不影響既有磁碟區）。

先確認目前版本與當初的安裝方式，**用同一種方式升級**：

```bash
kubectl get pods -n trident
helm list -n trident
```

當初用 Helm 裝的，先存下自訂的設定值，再升級。不帶回去的設定會變回預設值：

```bash
helm get values trident -n trident -o yaml > trident-values.yaml
helm repo update
helm upgrade trident netapp-trident/trident-operator --version <chart 版本> -n trident -f trident-values.yaml
kubectl describe torc trident
```

有 operator Pod 但 Helm 查不到，代表是手動安裝；沒有 operator Pod，代表是 `tridentctl` 安裝。兩者的步驟見 [Upgrade Trident](https://docs.netapp.com/us-en/trident/trident-managing-k8s/upgrade-trident.html)。

升級 Kubernetes 之前，也要先確認目前的 Trident 支援新版本。

### 降版與移除

降版的唯一建議做法是移除後重裝舊版。移除會保留 CRD 與設定，既有磁碟區不受影響：

```bash
helm uninstall trident -n trident
```

整個叢集要除役時，先刪掉所有用到 Trident 磁碟區的應用程式再移除。原文的 `wipeout` 選項會連 CRD 一起清掉而且無法復原，一般情況不要用。

## 常見問題

| 現象 | 檢查方向 |
| --- | --- |
| PVC 一直是 `Pending` | `kubectl describe pvc <名稱>` 看事件；確認 StorageClass 的 `backendType` 與 backend 一致。 |
| backend 變成 `failed` | 多半是 ONTAP 密碼改了，或指定的 aggregate 被改名、移出 SVM。用 `kubectl describe tbc -n trident` 看原因。 |
| Pod 掛載 NFS 失敗 | 節點沒裝 NFS 工具、`rpcbind` 沒執行，或 export policy 沒放行節點 IP。 |
| iSCSI 掛載失敗 | 檢查 `find_multipaths no`、`multipathd` 是否執行，以及 IQN 是否重複。 |
| Trident Pod 是 `ImagePullBackOff` | 節點拉不到映像檔，離線環境要設定私有 registry。 |
| `TridentOrchestrator` 狀態為 `Error` | 叢集裡已經有另一個，一個叢集只能有一個。 |
| 要開 NetApp 支援案件 | `tridentctl logs -a -n trident` 產生支援檔。寄出前先檢查內容。 |

## 原廠文件

- [Trident documentation](https://docs.netapp.com/us-en/trident/)、[What's new](https://docs.netapp.com/us-en/trident/trident-rn.html)
- [Requirements](https://docs.netapp.com/us-en/trident/trident-get-started/requirements.html)、[Deploy with Helm](https://docs.netapp.com/us-en/trident/trident-install/kubernetes-deploy-helm.html)
- [ONTAP NAS configuration options](https://docs.netapp.com/us-en/trident/trident-use/ontap-nas-examples.html)、[ONTAP SAN driver overview](https://docs.netapp.com/us-en/trident/trident-use/ontap-san.html)
- [Snapshots](https://docs.netapp.com/us-en/trident/trident-use/vol-snapshots.html)、[Import volumes](https://docs.netapp.com/us-en/trident/trident-use/vol-import.html)、[Troubleshooting](https://docs.netapp.com/us-en/trident/troubleshooting.html)
