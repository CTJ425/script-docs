# Kubernetes 1.36 叢集部署（CRI-O + Calico / Rocky Linux 9）

> 最後更新：2026-12-22

在 RHEL 家族主機上建立 Kubernetes 叢集，容器執行環境用 CRI-O，CNI 用 Calico。
叢集建好之後的 MetalLB、儲存、擴充節點與備份，見[後續作業](#後續作業)。

---

## 一鍵建立叢集

先在**每個節點**跑前置設定（[k8s_env_init](../k8s_env_init)），重開機後再建叢集：

```bash
# 0. 全部節點：前置環境（swap / SELinux / 核心模組 / sysctl）後重開機
curl -fsSL https://raw.githubusercontent.com/CTJ425/script-docs/main/container/k8s_env_init/k8s_env_initialization.sh | sudo bash -s -- --yes

# 1. Control Plane：安裝 CRI-O + kubeadm 並初始化，含 Calico
curl -fsSL https://raw.githubusercontent.com/CTJ425/script-docs/main/container/k8s_install/k8s_cluster_install.sh | sudo bash -s -- \
  --role cp --apiserver-advertise-address 10.0.1.10 --yes

# 2. 每個 Worker：貼上 CP 最後印出的 join 指令
curl -fsSL https://raw.githubusercontent.com/CTJ425/script-docs/main/container/k8s_install/k8s_cluster_install.sh | sudo bash -s -- \
  --role worker --yes \
  --join "kubeadm join 10.0.1.10:6443 --token <TOKEN> --discovery-token-ca-cert-hash sha256:<HASH>"
```

第一次使用建議先加 `--dry-run`，腳本會印出每一條會執行的指令而不動系統。

| 參數 | 預設 | 說明 |
| :--- | :--- | :--- |
| `--role cp\|worker` | （必填） | 這台節點的角色。 |
| `--join "<cmd>"` | — | Worker 必填，CP 執行 `kubeadm token create --print-join-command` 取得。缺少 `--cri-socket` 會自動補上。 |
| `--k8s-version` | `v1.36` | 套件庫的 minor 版本。 |
| `--k8s-patch` | `v1.36.5` | `kubeadm init` 鎖定的確切版本，kubelet / kubeadm / kubectl 套件也裝這個版本。必須屬於 `--k8s-version` 那個 minor。 |
| `--crio-version` | 同 `--k8s-version` | CRI-O 版本，必須對齊 K8s minor。 |
| `--calico-version` | `v3.32.2` | Calico 版本。 |
| `--pod-cidr` | `10.244.0.0/16` | Pod 網段，會自動同步到 Calico 設定。 |
| `--apiserver-advertise-address` | 主要網卡 IP | API Server 對外位址。 |
| `--skip-calico` | — | CP 不安裝 CNI（想自己裝別的 CNI 時用）。 |
| `-n`, `--dry-run` | — | 只印指令，不執行。 |
| `-y`, `--yes` | — | 不詢問確認。 |

腳本會先檢查 swap、核心模組、sysctl 等前置條件，缺少時警告並讓你決定是否繼續。

完成後驗證：

```bash
kubectl get nodes -o wide
kubectl get pods -A
kubectl get tigerastatus
```

> [!NOTE]
> 要做多 Control Plane 的高可用架構，**必須在第一次 `kubeadm init` 就指定 `--control-plane-endpoint`**。
> 這支腳本目前只建立單 CP，HA 見[建立多 Control Plane](../../sops/kubernetes/control-plane-ha.md)。

---

## 環境規格

| 項目 | 版本 |
| :--- | :--- |
| OS | Rocky Linux 9.8（RHEL / AlmaLinux 同適用） |
| Kubernetes | v1.36.5（EOL 2027-06-28） |
| 容器執行環境 | CRI-O v1.36 |
| CNI | Calico v3.32.2（Tigera Operator） |
| Pod CIDR | `10.244.0.0/16` |

主機規劃範例：

| 角色 | Hostname | IP | 規格 |
| :--- | :--- | :--- | :--- |
| Control Plane | k8s-cp01 | 10.0.1.10 | 2C / 4G |
| Worker | k8s-wk01 | 10.0.1.11 | 2C / 4G |
| Worker | k8s-wk02 | 10.0.1.12 | 2C / 4G |

---

## 手動安裝步驟

一鍵腳本做的就是以下 1–6 節。想自己一步步跑或需要客製時參考。

### 1. 系統前置準備（全部節點）

主機名稱與 hosts：

```bash
sudo hostnamectl set-hostname k8s-cp01     # 依節點調整

cat <<EOF | sudo tee -a /etc/hosts
10.0.1.10 k8s-cp01
10.0.1.11 k8s-wk01
10.0.1.12 k8s-wk02
EOF
```

其餘（swap、SELinux、核心模組、sysctl、防火牆）交給 [k8s_env_init](../k8s_env_init)，或手動：

```bash
# swap
sudo swapoff -a
sudo sed -r -i '/\s+swap\s+/s/^#*/#/' /etc/fstab

# SELinux（permissive 或用 selinux=0 核心參數）
sudo setenforce 0
sudo sed -i 's/^SELINUX=enforcing/SELINUX=permissive/' /etc/selinux/config

# 核心模組
cat <<EOF | sudo tee /etc/modules-load.d/crio.conf
overlay
br_netfilter
EOF
sudo modprobe overlay && sudo modprobe br_netfilter

# sysctl
cat <<EOF | sudo tee /etc/sysctl.d/99-kubernetes-cri.conf
net.bridge.bridge-nf-call-iptables  = 1
net.ipv4.ip_forward                 = 1
net.bridge.bridge-nf-call-ip6tables = 1
EOF
sudo sysctl --system

# 時間同步
sudo dnf install -y chrony && sudo systemctl enable --now chronyd
```

防火牆若保留啟用，需開放：

```bash
# Control Plane
sudo firewall-cmd --permanent --add-port={6443,2379-2380,10250-10259}/tcp
# Worker
sudo firewall-cmd --permanent --add-port={10250,10256}/tcp --add-port=30000-32767/tcp
# 全部節點（Calico VXLAN）
sudo firewall-cmd --permanent --add-port=4789/udp
sudo firewall-cmd --reload
```

### 2. 安裝 CRI-O（全部節點）

CRI-O 已從 `pkgs.k8s.io` 移到 openSUSE Build Service，版本需對齊 Kubernetes minor 版本。

```bash
export CRIO_VERSION=v1.36

cat <<EOF | sudo tee /etc/yum.repos.d/cri-o.repo
[cri-o]
name=CRI-O
baseurl=https://download.opensuse.org/repositories/isv:/cri-o:/stable:/$CRIO_VERSION/rpm/
enabled=1
gpgcheck=1
gpgkey=https://download.opensuse.org/repositories/isv:/cri-o:/stable:/$CRIO_VERSION/rpm/repodata/repomd.xml.key
EOF

sudo dnf install -y cri-o
```

cgroup driver 必須與 kubelet 一致（都用 `systemd`）：

```bash
sudo mkdir -p /etc/crio/crio.conf.d
cat <<EOF | sudo tee /etc/crio/crio.conf.d/02-cgroup-manager.conf
[crio.runtime]
cgroup_manager = "systemd"
conmon_cgroup = "pod"
EOF

sudo systemctl daemon-reload
sudo systemctl enable --now crio
```

### 3. 安裝 kubeadm / kubelet / kubectl（全部節點）

```bash
export KUBERNETES_VERSION=v1.36

cat <<EOF | sudo tee /etc/yum.repos.d/kubernetes.repo
[kubernetes]
name=Kubernetes
baseurl=https://pkgs.k8s.io/core:/stable:/$KUBERNETES_VERSION/rpm/
enabled=1
gpgcheck=1
gpgkey=https://pkgs.k8s.io/core:/stable:/$KUBERNETES_VERSION/rpm/repodata/repomd.xml.key
exclude=kubelet kubeadm kubectl cri-tools kubernetes-cni
EOF

# 鎖定和下面 kubeadm init 相同的 patch 版本
sudo dnf install -y kubelet-1.36.5 kubeadm-1.36.5 kubectl-1.36.5 --disableexcludes=kubernetes
sudo systemctl enable --now kubelet
```

`exclude=` 可避免 `dnf update` 意外跳到下一個 minor 版本；要升級時才加 `--disableexcludes=kubernetes`。

套件版本要和 `kubeadm init --kubernetes-version` 一致：不指定版本時 dnf 會裝這個 minor 最新的 patch，kubelet 比 control plane 新會讓 kubeadm 的 preflight 檢查（`KubeletVersion`）失敗。

確認版本（CRI-O 是獨立套件，要另外查）：

```bash
kubeadm version && kubectl version --client && crictl --version && crio --version
```

### 4. 初始化 Control Plane

Calico 搭配 kube-proxy 運作，所以不需要 `--skip-phases=addon/kube-proxy`。

```bash
sudo kubeadm init \
  --pod-network-cidr=10.244.0.0/16 \
  --apiserver-advertise-address=10.0.1.10 \
  --cri-socket=unix:///var/run/crio/crio.sock \
  --kubernetes-version=v1.36.5

mkdir -p $HOME/.kube
sudo cp -i /etc/kubernetes/admin.conf $HOME/.kube/config
sudo chown $(id -u):$(id -g) $HOME/.kube/config
```

記下輸出的 `kubeadm join` 指令。Token 預設 24 小時過期，之後可重新產生：

```bash
kubeadm token create --print-join-command
```

### 5. Worker 加入叢集

```bash
sudo kubeadm join 10.0.1.10:6443 \
  --token <TOKEN> \
  --discovery-token-ca-cert-hash sha256:<HASH> \
  --cri-socket=unix:///var/run/crio/crio.sock
```

此時節點是 `NotReady`，因為還沒裝 CNI。

### 6. 安裝 Calico CNI（在 CP 執行）

用官方推薦的 Tigera Operator 安裝（而非舊式單一 manifest），Operator 會處理 Typha 擴展與升級。

```bash
CALICO_VERSION=v3.32.2

kubectl create -f https://raw.githubusercontent.com/projectcalico/calico/${CALICO_VERSION}/manifests/v1_crd_projectcalico_org.yaml
kubectl create -f https://raw.githubusercontent.com/projectcalico/calico/${CALICO_VERSION}/manifests/tigera-operator.yaml

kubectl wait --for=condition=Available deployment/tigera-operator -n tigera-operator --timeout=120s
```

> [!IMPORTANT]
> 官方 `custom-resources.yaml` 預設 CIDR 是 `192.168.0.0/16`，**必須改成與 `kubeadm init` 的 `--pod-network-cidr` 一致**，否則 `calico-node` 永遠不會就緒。

```bash
curl -O https://raw.githubusercontent.com/projectcalico/calico/${CALICO_VERSION}/manifests/custom-resources.yaml
sed -i 's#cidr: 192\.168\.0\.0/16#cidr: 10.244.0.0/16#' custom-resources.yaml
kubectl create -f custom-resources.yaml

kubectl wait --for=condition=Available tigerastatus/calico --timeout=300s
kubectl get pods -n calico-system
```

預設封裝是 VXLAN（`VXLANCrossSubnet`），適合大多數私有環境。節點間已能直接路由時可改 `encapsulation: None` 提升效能。

查 Calico 版本（不需要另外裝 calicoctl）：

```bash
kubectl get installation default -o jsonpath='{.status.calicoVersion}'; echo
```

需要 `calicoctl` CLI 的話得手動下載，它不隨 Operator 安裝：

```bash
curl -L https://github.com/projectcalico/calico/releases/download/${CALICO_VERSION}/calicoctl-linux-amd64 -o calicoctl
chmod +x calicoctl && sudo mv calicoctl /usr/local/bin/
```

---

## 後續作業

| 作業 | SOP |
| :--- | :--- |
| 提供 `LoadBalancer` Service | [部署 MetalLB（Layer2）](../../sops/kubernetes/metallb.md) |
| 提供 HTTP 入口 | [啟用 Gateway API](../../sops/kubernetes/gateway-api.md) |
| 動態建立儲存空間 | [部署 TrueNAS CSI](../../sops/kubernetes/truenas-csi.md) |
| 在叢集上跑虛擬機 | [安裝 KubeVirt](../../sops/kubernetes/kubevirt.md) |
| 加入 Worker | [加入 Worker 節點](../../sops/kubernetes/add-worker.md) |
| 高可用 Control Plane | [建立多 Control Plane（HA）](../../sops/kubernetes/control-plane-ha.md) |
| 變更前備份 | [備份 etcd](../../sops/kubernetes/etcd-backup.md) |

---

## 常見問題排查

| 症狀 | 排查方向 |
|---|---|
| 節點長時間 `NotReady` | `kubectl -n calico-system logs ds/calico-node`；確認 br_netfilter 與 sysctl 生效 |
| `crictl` 連不到 runtime | 確認 `crio` 服務狀態，以及 `/etc/crictl.yaml` 的 `runtime-endpoint` 指向 `unix:///var/run/crio/crio.sock` |
| join token 過期 | 在 CP 執行 `kubeadm token create --print-join-command` |
| SELinux 導致 Pod 起不來 | 先 `setenforce 0` 測試是否為 SELinux 阻擋，再決定要不要寫 policy |
| 跨節點 Pod 不通 | 確認全部節點開放 `4789/udp`（VXLAN），且 firewalld zone 沒擋掉 `vxlan.calico` 網卡 |
| `tigerastatus/calico` 一直未 Available | `kubectl get tigerastatus calico -o yaml`；最常見是 `custom-resources.yaml` 的 CIDR 與 `--pod-network-cidr` 不一致 |

---

## 版本備查

| 元件 | 版本 | 備註 |
| :--- | :--- | :--- |
| Kubernetes | v1.36.5 | 1.36 系列 2026-09 的 patch，EOL 2027-06-28；v1.37 已於 2026-08-26 釋出，本文仍以 1.36 為準 |
| CRI-O | v1.36 | 需對齊 K8s minor 版本 |
| Calico | v3.32.2 | Tigera Operator；K8s 1.36 的 `MutatingAdmissionPolicy` 已 GA，不需另開 feature gate |

正式環境套用前建議再到各官方頁面確認當下的 patch 版本與相容性。

---

## 授權

MIT License。
