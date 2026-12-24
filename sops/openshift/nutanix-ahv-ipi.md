---
title: 用 IPI 在 Nutanix AHV 安裝 OpenShift（含 Nutanix CSI）
description: 依 Red Hat OpenShift 5.0／4.22 與 Nutanix 官方文件以可連網 IPI 部署 OpenShift 叢集（Manual 憑證模式、CCM ConfigMap），並安裝 Nutanix CSI Driver 與設定內部 Registry。
status: draft
appliesTo: [OpenShift Container Platform 5.0, OpenShift Container Platform 4.22, Nutanix AOS 7.3+, Prism Central 7.3+]
updated: 2026-12-24
source:
  - title: OpenShift 5.0 Installing a cluster on Nutanix (IPI)
    url: https://docs.redhat.com/en/documentation/openshift_container_platform/5.0/install-install_on_nutanix_ipi_intro_install_on_nutanix_ipi
  - title: OpenShift 4.22 Installing a cluster on Nutanix (IPI)
    url: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/install-install_on_nutanix_ipi_intro_install_on_nutanix_ipi
  - title: OpenShift 5.0 Preparing to install on Nutanix (ccoctl)
    url: https://docs.redhat.com/en/documentation/openshift_container_platform/5.0/install-cco_ccoctl_configuring_preparing_to_install_on_nutanix
  - title: OpenShift 5.0 Uninstalling a cluster on Nutanix
    url: https://docs.redhat.com/en/documentation/openshift_container_platform/5.0/install-installation_uninstall_clouds_uninstall_a_cluster_on_nutanix
  - title: OpenShift 5.0 Installing Operators from Software Catalog (Web Console)
    url: https://docs.redhat.com/en/documentation/openshift_container_platform/5.0/extend-olm_installing_from_software_catalog_using_web_console_admin
  - title: Nutanix OpenDocs — OpenShift IPI
    url: https://opendocs.nutanix.com/openshift/install/ipi/
  - title: Nutanix OpenDocs — Nutanix CSI Operator
    url: https://opendocs.nutanix.com/openshift/operators/csi/
  - title: Nutanix OpenDocs — OpenShift Post Install
    url: https://opendocs.nutanix.com/openshift/post-install/
tags: [openshift, nutanix, ahv, ipi, csi, kubernetes]
---

本頁整理在 Nutanix AHV 上以**可連網的 IPI（Installer-Provisioned Infrastructure）**部署 OpenShift Container Platform 5.0／4.22（兩版核心安裝步驟相同），並安裝 Nutanix CSI Driver（Prism Central 模式＋Nutanix Volumes）與設定內部 Image Registry。

- 離線（disconnected）安裝：[Installing a cluster on Nutanix in a disconnected environment](https://docs.redhat.com/en/documentation/openshift_container_platform/5.0/disconnected_environments-installing_nutanix)
- 多故障域（Failure Domains）：[Configuring Nutanix failure domains](https://docs.redhat.com/en/documentation/openshift_container_platform/5.0/install-configure_nutanix_failure_domains_intro_configure_nutanix_failure_domains)
- 三節點精簡叢集：[Installing a three-node cluster on Nutanix](https://docs.redhat.com/en/documentation/openshift_container_platform/5.0/install-install_a_three_node_cluster_on_nutanix_intro_install_a_three_node_cluster_on_nutanix)
- 節點自動擴展（Autoscaling）：[Applying autoscaling to an OpenShift Container Platform cluster](https://docs.redhat.com/en/documentation/openshift_container_platform/5.0/plan-machine_applying_autoscaling)

## 適用範圍

- **適用**：可連網的 Nutanix AOS／AHV 叢集，部署標準 OpenShift 5.0 或 4.22（1 bootstrap＋3 control plane＋3 worker）。
- **不適用**：離線安裝、UPI 或 Assisted Installer（見上方連結）。
- **變更內容**：於 Prism Central 建立 RHCOS 映像、category 與叢集虛擬機；於 OpenShift 部署 Nutanix CCM 憑證與 ConfigMap、Nutanix CSI Operator（Nutanix Volumes）及內部 Image Registry 儲存。
- **所需權限**：具備部署權限的 Prism Central 帳號（建議依官方最小權限建立自訂 Cloud Native 角色）、Red Hat Pull Secret，以及作業主機（Bastion）權限（複製 CA 憑證至系統信任庫需 `root`）。
- **服務影響**：全新叢集部署不影響既有 Nutanix VM；安裝時會使用約 856 GB 儲存空間（完成後會刪除 bootstrap VM）。

## 事前準備

1. **Nutanix 版本與儲存需求**：
   - OpenShift 5.0 與 4.22 官方原始檔皆要求：**Nutanix AOS 7.3 以上**、**Prism Central 7.3 以上**。
   - **Nutanix CSI Operator 版本支援**：依 2026-12-24 查自 Red Hat 目錄 API，`nutanixcsioperator` 的 `stable-3.x` channel 已上架 OpenShift 4.20、4.21、4.22 與 5.0 目錄（4.21／4.22／5.0 最新為 **3.10.0**）。惟**目錄上架不等於 Nutanix 相容性清單已列出**，安裝前仍請至 Red Hat Software Catalog 與 Nutanix Portal 再次確認。
   - 標準叢集最低需要 **800 GB** 儲存空間（安裝期間含暫時 bootstrap 節點會使用 856 GB）。
2. **網路、VIP、DNS、NTP 與防火牆**：
   - 目標子網路須啟用 AHV IPAM 或 DHCP。
   - 預留 **2 個靜態 VIP**（API VIP 與 Ingress VIP，例如 `192.0.2.10` 與 `192.0.2.11`）。（**站主建議**：這兩個 VIP 應排除在 IPAM／DHCP 自動發放範圍外，避免與節點 IP 衝突。）
   - 建立 **2 筆 DNS 紀錄**（叢集內外部皆須可解析）：
     - `api.<cluster_name>.<base_domain>.` → API VIP
     - `*.apps.<cluster_name>.<base_domain>.` → Ingress VIP
   - 確認作業主機與所有 Control Plane 節點可連線至 Prism Central 與 Prism Element 的 **TCP `9440`** 埠。
   - **NTP**：官方建議所有節點透過 DHCP 取得可用的 NTP 伺服器（若預設外部 NTP 連不到，請改用內部 NTP）。
   - **RHCOS 映像下載**：Prism Central 的 Image Service 須可連線 `rhcos.mirror.openshift.com` 下載 RHCOS 映像。
3. **最小權限帳號（避免直接使用 `admin`）**：依官方 *Environment requirements*，建議在 Prism Central 建立自訂 **Cloud Native 角色**並僅授權給目標 Prism Element／子網路與專案：
   - Categories（Create／Delete／View 類別與對應）、Images（Create／Delete／View）、Virtual Machines（Create／Delete／View）、Clusters（`View_Cluster`）、Subnets（`View_Subnet`）、Tasks（`View_Task`）；若有用到 Project 加 `View_Project`，用到 GPU 加 `View_Host`。
4. **TLS 憑證準備**：
   - 若 Prism Central 仍使用預設自簽憑證，必須先更換為由 **CA 簽發**的憑證（官方備註：**2048 位元憑證**規定僅特別標註於 **Prism Central 2022.x** 使用 4096 位元會導致安裝失敗）。
   - **以 `root` 身分**將下載解壓縮後的 **CA 憑證**（`certs/lin/*`）放進作業主機信任庫，**絕對不可複製任何私鑰檔案**：

```bash
cp certs/lin/* /etc/pki/ca-trust/source/anchors/
update-ca-trust extract
```

   - 若使用內部 CA，後續須在 `install-config.yaml` 設定 `additionalTrustBundle`（僅放 CA 憑證）與 `additionalTrustBundlePolicy`：
     - `Proxyonly`（預設值）：僅在有設定 `httpProxy`／`httpsProxy` 時才參照 `user-ca-bundle`。
     - `Always`：即使未設定 Proxy，也一律讓 `Proxy` 物件參照 `user-ca-bundle`（會自動寫入 `manifests/cluster-proxy-01-config.yaml`）。
5. **下載並安裝版本一致的工具、準備 Pull Secret**：
   - 自 `https://console.redhat.com/openshift/install`（或 `mirror.openshift.com`）下載版本完全一致的 `openshift-install-linux.tar.gz` 與 `openshift-client-linux.tar.gz`。
   - 將 Red Hat Pull Secret 存為 `~/.pull-secret` 並設權限 `0600`。
   - 解壓縮並將 `openshift-install`、`oc`（與 `kubectl`）放進 `PATH` 內的目錄（如 `/usr/local/bin`），再驗證版本一致：

```bash
tar xvf openshift-install-linux.tar.gz
tar xvf openshift-client-linux.tar.gz
install -m 0755 openshift-install oc kubectl /usr/local/bin/
openshift-install version
oc version --client
```

6. **產生 SSH 金鑰並載入 `ssh-agent`**（安裝程式需要公開金鑰，安裝失敗時的 `gather bootstrap` 也依賴 `ssh-agent` 已載入私鑰；若啟用 FIPS 模式，請改用 RSA 或 ECDSA）：

```bash
ssh-keygen -t ed25519 -N '' -f ~/.ssh/id_ed25519
cat ~/.ssh/id_ed25519.pub
eval "$(ssh-agent -s)"
ssh-add ~/.ssh/id_ed25519
```

## 執行步驟

> [!IMPORTANT]
> **步驟順序不可調換**：建立 `0700` 目錄與 `umask 077` → 產生並修改 `install-config.yaml`（含 `credentialsMode: Manual` 與內部 CA 設定）→ 備份至安裝目錄以外 → 擷取 `CredentialsRequest` 與 `ccoctl` 產生 Secret → `create manifests` → 複製 Secret 進 `manifests/` 並刪除 `ccoctl-out/` → 建立 CCM `cloud-conf` ConfigMap 與確認 `cluster-infrastructure-02-config.yml` → `create cluster`。
> 此外，Ignition 憑證有效期限為 **24 小時**（且會在安裝後 16–22 小時輪替），官方建議**產生後 12 小時內完成安裝**。

### 1. 建立安裝目錄、產生並備份完整的 `install-config.yaml`

先設定 `umask 077` 確保後續產生的敏感檔案預設僅擁有者可讀寫，再建立權限 `0700` 的安裝目錄（`ocp-nutanix/` 內含敏感資料，必須維持 `0700`）並以互動方式產生 `install-config.yaml`：

```bash
umask 077
mkdir -p -m 700 ocp-nutanix ~/ocp-backups
openshift-install create install-config --dir ocp-nutanix
```

使用編輯器開啟 `ocp-nutanix/install-config.yaml`，一次補齊所有必要修改：
- 加入 `credentialsMode: Manual`。
- 若使用內部 CA，加入 `additionalTrustBundle`（僅放 CA 憑證 PEM）與 `additionalTrustBundlePolicy: Always`。
- 核對 `compute`、`controlPlane`、`subnetUUIDs`、`prismElements` 等欄位。

編輯完成後，**立即備份至安裝目錄以外的位置**（安裝程式在 `create manifests` 時會消耗並刪除原本的 `install-config.yaml`）：

> [!WARNING]
> `install-config.yaml` **含有 Prism Central 密碼與 Red Hat Pull Secret**。備份檔必須放在受保護的私有目錄（權限 `0600`），且切勿提交至版本庫或留在共用目錄。

```bash
cp ocp-nutanix/install-config.yaml ~/ocp-backups/install-config.yaml.bak
chmod 600 ~/ocp-backups/install-config.yaml.bak
```

### 2. 取出 `ccoctl` 與 `CredentialsRequest`

1. 取得 release image 與 CCO 映像，並依作業主機 OS（`rhel8` 或 `rhel9`）取出 `ccoctl`（預設取出後放在當前目錄，須改名為 `ccoctl` 並賦予執行權限）：

```bash
RELEASE_IMAGE=$(openshift-install version | awk '/release image/ {print $3}')
CCO_IMAGE=$(oc adm release info --image-for='cloud-credential-operator' "${RELEASE_IMAGE}" -a ~/.pull-secret)

# rhel9 適用 RHEL 9 家族主機；若為 RHEL 8 家族請改為 rhel8
oc image extract "${CCO_IMAGE}" --file="/usr/bin/ccoctl.rhel9" -a ~/.pull-secret
mv ccoctl.rhel9 ccoctl
chmod 775 ccoctl
./ccoctl
```

2. **擷取 Nutanix 所需的 `CredentialsRequest`**（務必同時帶 `--included` 與 `--install-config`）：

```bash
mkdir -p credreqs
oc adm release extract \
  --from="${RELEASE_IMAGE}" \
  --credentials-requests \
  --included \
  --install-config=ocp-nutanix/install-config.yaml \
  --to=credreqs
```

### 3. 建立憑證檔、產生 Secret 並產生 manifests

> [!WARNING]
> **切勿把真實密碼直接打進 heredoc 指令裡**，否則密碼會留在 shell 歷史紀錄中。請先建立佔位範本檔，再用編輯器填入真實帳密。

1. 建立受限權限（`0600`）的憑證範本檔 `nutanix-credentials.yaml`：

```bash
cat <<'EOF' > nutanix-credentials.yaml
credentials:
- type: basic_auth
  data:
    prismCentral:
      username: <prism_central_username>
      password: <prism_central_password>
    prismElements:
    - name: <prism_element_name>
      username: <prism_element_username>
      password: <prism_element_password>
EOF
```

2. 用編輯器開啟 `nutanix-credentials.yaml` 填入最小權限帳號的真實帳密並儲存，再執行 `ccoctl` 產生共用的憑證 Secret manifest，完成後**立刻刪除含密碼的暫存憑證檔**：

```bash
mkdir -p -m 700 ccoctl-out
./ccoctl nutanix create-shared-secrets \
  --credentials-requests-dir=credreqs \
  --output-dir=ccoctl-out \
  --credentials-source-filepath=nutanix-credentials.yaml
rm -f nutanix-credentials.yaml
```

3. 檢查 `ocp-nutanix/install-config.yaml` 已包含 `credentialsMode: Manual`，產生叢集 manifests，複製憑證 Secret 進去，並**立刻刪除 `ccoctl-out/`**（Secret 檔內的 base64 **不是加密**，不可保留多餘副本）：

```bash
grep credentialsMode ocp-nutanix/install-config.yaml
openshift-install create manifests --dir ocp-nutanix
cp ccoctl-out/manifests/*credentials.yaml ocp-nutanix/manifests/
rm -rf ccoctl-out
ls ocp-nutanix/manifests/
```

預期結果：`ocp-nutanix/manifests/` 內應出現 `openshift-cloud-controller-manager-nutanix-credentials-credentials.yaml` 與 `openshift-machine-api-nutanix-credentials-credentials.yaml`。

### 4. 建立 Nutanix CCM `cloud-conf` ConfigMap 並檢查基礎設施設定

1. 在 `ocp-nutanix/manifests/` 建立 `openshift-cloud-controller-manager-cloud-config.yaml`（將 `<prism_central_FQDN/IP>` 換成實際位址）：

```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: cloud-conf
  namespace: openshift-cloud-controller-manager
data:
  cloud.conf: "{
      \"prismCentral\": {
          \"address\": \"<prism_central_FQDN/IP>\",
          \"port\": 9440,
            \"credentialRef\": {
                \"kind\": \"Secret\",
                \"name\": \"nutanix-credentials\",
                \"namespace\": \"openshift-cloud-controller-manager\"
            }
       },
       \"topologyDiscovery\": {
           \"type\": \"Prism\",
           \"topologyCategories\": null
       },
       \"enableCustomLabeling\": true
     }"
```

2. 檢查 `ocp-nutanix/manifests/cluster-infrastructure-02-config.yml` 是否包含以下設定：

```yaml
spec:
  cloudConfig:
    key: config
    name: cloud-provider-config
```

### 5. 啟動叢集安裝

```bash
openshift-install create cluster --dir ocp-nutanix --log-level info
```

> [!WARNING]
> - 安裝完成後，**`kubeadmin` 密碼會直接顯示在終端機畫面，並寫入 `ocp-nutanix/.openshift_install.log`**，請妥善保存並避免外流日誌。
> - **絕對不要刪除 `openshift-install` 執行檔與 `ocp-nutanix/` 目錄（特別是其中的 `metadata.json`）**，否則日後無法使用安裝程式完整移除叢集。

### 6. 安裝 Nutanix CSI Operator（Prism Central 模式＋Nutanix Volumes）

1. 設定 `KUBECONFIG`：

```bash
export KUBECONFIG="$(pwd)/ocp-nutanix/auth/kubeconfig"
```

2. 登入 OpenShift Web Console，前往 **`Ecosystem > Software Catalog`**（OpenShift 5.0／4.22 介面名稱，已取代舊稱 OperatorHub），搜尋關鍵字 `Nutanix`，選取 **Nutanix CSI Operator**，並進行安裝設定：
   - **Update channel**：選擇 **`stable-3.x`**。
   - **Installed Namespace**：選擇 **`openshift-cluster-csi-drivers`**。
   - **Update approval**：官方文件不建議自動核准更新（以免新版權限變更），建議選 **`Manual`**，安裝後至 **Install Plan** 頁面檢視並核准。
3. 前往 **`Ecosystem > Installed Operators`** → 點選 **Nutanix CSI Operator** → **Create instance**，建立啟用 **Prism Central 模式** 的 `NutanixCsiStorage`：

```yaml
apiVersion: crd.nutanix.com/v1alpha1
kind: NutanixCsiStorage
metadata:
  name: nutanixcsistorage
  namespace: openshift-cluster-csi-drivers
spec:
  ntnxInitConfigMap:
    usePC: true
```

4. 建立 `ntnx-pc-secret`（拆成建立範本 → 用編輯器填入 → 套用並刪除，**避免把佔位文字直接套用或把真實密碼留在 shell 歷史紀錄**）：

   - 先建立範本檔（再次設定 `umask 077`，避免已更換 shell 後權限過寬）：

```bash
umask 077
cat <<'EOF' > ntnx-pc-secret.yaml
apiVersion: v1
kind: Secret
metadata:
  name: ntnx-pc-secret
  namespace: openshift-cluster-csi-drivers
stringData:
  key: <prism_central_ip_or_fqdn>:9440:<username>:<password>
EOF
```

   - 使用編輯器開啟 `ntnx-pc-secret.yaml` 填入實際位址與最小權限帳號密碼並儲存。
   - 確認填妥後套用並立刻刪除暫存檔：

```bash
oc -n openshift-cluster-csi-drivers apply -f ntnx-pc-secret.yaml
rm -f ntnx-pc-secret.yaml
```

5. 建立 Nutanix Volumes `StorageClass`（將 `<storage_container_name>` 換成實際 Storage Container 名稱），存成 `nutanix-volume.yaml` 並套用：

```yaml
kind: StorageClass
apiVersion: storage.k8s.io/v1
metadata:
  name: nutanix-volume
provisioner: csi.nutanix.com
parameters:
  csi.storage.k8s.io/fstype: ext4
  storageContainer: <storage_container_name>
  storageType: NutanixVolumes
allowVolumeExpansion: true
reclaimPolicy: Delete
```

```bash
oc apply -f nutanix-volume.yaml
```

6. **檢查並啟用 Worker 節點的 `iscsid` 服務**：RHCOS 節點預設安裝了 `iscsi-initiator-utils` 但停用 `iscsid`，可能造成 `iscsiadm: can not connect to iSCSI daemon (111)!`。
   - 先檢查 worker 節點是否已啟動 `iscsid`：

```bash
oc debug node/<worker-node> -- chroot /host systemctl is-active iscsid
```

   - 若尚未啟動，將以下 MachineConfig 存成 `99-worker-iscsid.yaml` 並套用，以在所有 worker 啟用 `iscsid.service`（**警告：Machine Config Operator 會依序重新啟動所有 worker 節點，請於維護時段執行**）：

```yaml
apiVersion: machineconfiguration.openshift.io/v1
kind: MachineConfig
metadata:
  labels:
    machineconfiguration.openshift.io/role: worker
  name: 99-worker-iscsid
spec:
  config:
    ignition:
      version: 3.2.0
    systemd:
      units:
        - name: iscsid.service
          enabled: true
```

```bash
oc apply -f 99-worker-iscsid.yaml
oc get mcp worker
```

   等待 `oc get mcp worker` 顯示 `UPDATED=True`、`UPDATING=False`、`DEGRADED=False` 後再繼續。

### 7. 設定內部 Image Registry 儲存（`ReadWriteOnce` 限制）

在 Nutanix 等不提供共用物件儲存的平台上，OpenShift 內部 Image Registry 安裝時預設啟動為 `managementState: Removed`（`storage: {}`），需依序設定儲存並啟用：

> [!NOTE]
> 官方明確提醒：RWO 區塊儲存**不建議用於正式環境的 Image Registry**，因為副本數只能維持 `1`，不具備高可用性；正式環境建議改用 **Nutanix Files（RWX）** 或 **Nutanix Objects（S3）**。若選用 Nutanix Volumes 區塊儲存，必須使用 **filesystem** 模式的 PVC。

1. 建立 `image-registry-storage` PVC（`pvc.yaml`）：

```yaml
kind: PersistentVolumeClaim
apiVersion: v1
metadata:
  name: image-registry-storage
  namespace: openshift-image-registry
spec:
  accessModes:
  - ReadWriteOnce
  resources:
    requests:
      storage: 100Gi
  storageClassName: nutanix-volume
```

```bash
oc create -f pvc.yaml -n openshift-image-registry
```

2. 將 Registry rollout 策略設為 `Recreate` 並固定為單副本：

```bash
oc patch config.imageregistry.operator.openshift.io/cluster --type=merge -p '{"spec":{"rolloutStrategy":"Recreate","replicas":1}}'
```

3. 編輯 `oc edit configs.imageregistry.operator.openshift.io`，將 `managementState` 改為 `Managed`，並在 `spec.storage.pvc.claim` 指定 `image-registry-storage`。
4. 確認 Registry 恢復運作：

```bash
oc get clusteroperator image-registry
```

預期結果：`AVAILABLE` 為 `True`、`PROGRESSING` 為 `False`、`DEGRADED` 為 `False`。

## 驗證

1. 確認節點、版本與所有 ClusterOperator 皆健康：

```bash
oc get nodes
oc get clusterversion
oc get clusteroperators
```

預期結果：所有節點為 `Ready`，`clusterversion` 的 `AVAILABLE` 為 `True`，且無 `DEGRADED` 的 ClusterOperator。

2. 使用 `kubeadmin` 登入 Web Console 確認可正常存取。
3. **驗證 Nutanix CSI 動態配置與讀寫**（建立獨立測試 project，Pod 符合預設 `restricted` 安全限制；以叢集管理者身分建立時，優先權較高的 `anyuid` SCC 不會分配非 root UID，配上預設以 root 執行的 `ubi-minimal` 映像會無法啟動，故須加註 `openshift.io/required-scc: restricted-v2`）：

```bash
oc new-project csi-verify
```

建立 `csi-test.yaml`：

```yaml
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: csi-test-pvc
spec:
  accessModes:
    - ReadWriteOnce
  resources:
    requests:
      storage: 1Gi
  storageClassName: nutanix-volume
---
apiVersion: v1
kind: Pod
metadata:
  name: csi-test-pod
  annotations:
    openshift.io/required-scc: restricted-v2
spec:
  securityContext:
    runAsNonRoot: true
    seccompProfile:
      type: RuntimeDefault
  containers:
    - name: test
      image: registry.access.redhat.com/ubi9/ubi-minimal:latest
      command: ["sh", "-c", "sleep 3600"]
      securityContext:
        allowPrivilegeEscalation: false
        capabilities:
          drop:
            - ALL
      volumeMounts:
        - name: data
          mountPath: /data
  volumes:
    - name: data
      persistentVolumeClaim:
        claimName: csi-test-pvc
```

套用、驗證寫入與讀回，完成後清除測試 project：

```bash
oc apply -f csi-test.yaml
oc get pvc csi-test-pvc
oc wait --for=condition=Ready pod/csi-test-pod --timeout=180s
oc exec csi-test-pod -- sh -c 'echo ok > /data/test.txt && cat /data/test.txt'
oc delete project csi-verify
```

預期結果：PVC 狀態為 `Bound`，讀回輸出為 `ok`，最後 `csi-verify` project 順利刪除。

## 復原

- **安裝中途失敗收集紀錄**：
  - 若在 **bootstrap 完成前失敗**（且 bootstrap 節點仍可透過 SSH 連線、`ssh-agent` 已載入安裝時使用的 SSH 金鑰），於包含安裝目錄的位置執行以下命令收集除錯紀錄（產出 `ocp-nutanix/log-bundle-<timestamp>.tar.gz`；此指令僅用於安裝失敗，已啟動叢集請改用 `oc adm must-gather`）：

```bash
openshift-install gather bootstrap --dir ocp-nutanix
```

  - 亦可查看 `ocp-nutanix/.openshift_install.log`；若安裝逾時，可執行 `openshift-install wait-for install-complete --dir ocp-nutanix --log-level debug`。
  - **若決定重新安裝**：先用原目錄執行下方 `destroy cluster` 清除已建資源，再建立**新的空安裝目錄**，從 `~/ocp-backups/install-config.yaml.bak` 複製回來重新開始。
- **移除整個叢集**：

> [!CAUTION]
> **`openshift-install destroy cluster` 會永久刪除叢集與相關基礎設施資源，資料無法復原。** 執行前必須先備份並處理（刪除）應用程式建立的 PVC，且須保留原 `ocp-nutanix/` 目錄（含 `metadata.json`）。

```bash
openshift-install destroy cluster --dir ocp-nutanix --log-level info
```

- **清理殘留資源**：移除完成後，依官方提醒至 **Prism Central** 手動檢查是否仍有未自動清除的 **VM、RHCOS 映像、Category 與 Volume Group**（例如之前 PVC 建立的卷）。

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| 無法連到 Prism Central API 或 TLS 驗證失敗 | 確認 TCP `9440` 暢通、PC 預設自簽憑證已換為 CA 簽發憑證，且 `additionalTrustBundle` 與 `additionalTrustBundlePolicy: Always` 設定正確 |
| Pod 掛載 Nutanix Volumes 出現 `iscsiadm: can not connect to iSCSI daemon (111)!` | 確認 worker 節點的 `iscsid.service` 已啟用並運行中 |
| 節點時間不同步造成安裝失敗或憑證錯誤 | 確認 DHCP 派發的內部 NTP 伺服器可達 |
| `openshift-install` 找不到 `install-config.yaml` | 檔案在 `create manifests` 時會被消耗，從 `~/ocp-backups/install-config.yaml.bak` 複製回新的空目錄使用 |
| 找不到「OperatorHub」選單 | OpenShift 5.0／4.22 已改名為 **`Ecosystem > Software Catalog`** 與 **`Ecosystem > Installed Operators`** |
