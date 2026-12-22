---
title: 建立多 Control Plane（HA）
description: 用 VIP 或負載平衡器建立高可用的 Control Plane，以及單一 Control Plane 事後改造的方法。
status: draft
appliesTo: [Kubernetes 1.36, CRI-O 1.36]
updated: 2026-12-22
source:
  - title: Creating Highly Available Clusters with kubeadm
    url: https://kubernetes.io/docs/setup/production-environment/tools/kubeadm/high-availability/
tags: [kubernetes, ha]
---

> [!IMPORTANT]
> 高可用**必須在規劃階段就用 `--control-plane-endpoint`** 指定穩定入口。若已用單一 IP 建好叢集，所有 kubeconfig 都指向第一台 Control Plane，那台一旦故障，整座叢集就連不上。

## 適用範圍

- **適用**：要新建高可用叢集，或把單一 Control Plane 的叢集改造成高可用。
- **變更內容**：Control Plane 的入口位址、API Server 憑證與 etcd 成員。
- **所需權限**：所有 Control Plane 的 `sudo`。
- **服務影響**：新建叢集沒有影響。改造現有叢集時，API Server 會短暫中斷。

這份流程還沒有實際建置過。條件允許時，重建一座新叢集再遷移工作負載，會比改造現有叢集穩妥。

## 事前準備

1. 準備奇數台 Control Plane（3 或 5 台），以符合 etcd 的多數決。不要停在 2 台。
2. 準備 VIP 或負載平衡器，例如 keepalived 加 HAProxy，把 TCP 6443 導向所有 Control Plane。
3. 在每台主機執行[節點前置環境](../../container/k8s_env_init/README.md)，並安裝 CRI-O 與 kubeadm。
4. 改造現有叢集時，先[備份 etcd](./etcd-backup.md)。

```bash
export CP_ENDPOINT="192.0.2.100:6443"
```

## 執行步驟

新建叢集從步驟 1 開始。改造現有叢集時，先做「改造現有叢集」，再從步驟 2 繼續。

### 1. 初始化第一台 Control Plane

```bash
sudo kubeadm init \
  --pod-network-cidr=10.244.0.0/16 \
  --control-plane-endpoint="${CP_ENDPOINT}" \
  --upload-certs \
  --cri-socket=unix:///var/run/crio/crio.sock \
  --kubernetes-version=v1.36.5
```

完成後照 [k8s_install 的步驟](../../container/k8s_install/README.md#6-安裝-calico-cni在-cp-執行)安裝 Calico。

### 2. 加入其他 Control Plane

上一步會印出兩種 join 指令，Control Plane 要用含 `--certificate-key` 的那個，預設 2 小時內有效：

```bash
sudo kubeadm join "${CP_ENDPOINT}" \
  --token <TOKEN> \
  --discovery-token-ca-cert-hash sha256:<HASH> \
  --control-plane \
  --certificate-key <CERTIFICATE_KEY> \
  --cri-socket=unix:///var/run/crio/crio.sock
```

過期後在既有的 Control Plane 重新產生：

```bash
sudo kubeadm init phase upload-certs --upload-certs
```

### 改造現有叢集

把 `ClusterConfiguration.controlPlaneEndpoint` 設為新的入口位址：

```bash
kubectl -n kube-system edit cm kubeadm-config
```

重新簽發含新位址的 API Server 憑證：

```bash
sudo cp -a /etc/kubernetes/pki "/etc/kubernetes/pki.backup.$(date +%Y%m%d%H%M%S)"
sudo mv /etc/kubernetes/pki/apiserver.crt /etc/kubernetes/pki/apiserver.crt.bak
sudo mv /etc/kubernetes/pki/apiserver.key /etc/kubernetes/pki/apiserver.key.bak
sudo kubeadm init phase certs apiserver --control-plane-endpoint "${CP_ENDPOINT}"
sudo systemctl restart kubelet
```

把所有節點的 kubeconfig 改指向新位址，再執行步驟 2。

## 驗證

所有 Control Plane 都應該是 `Ready`，且每台各有一個 etcd Pod：

```bash
kubectl get nodes -l node-role.kubernetes.io/control-plane
kubectl -n kube-system get pods -l component=etcd -o wide
```

透過入口位址連線，應該回傳 `ok`：

```bash
curl -k "https://${CP_ENDPOINT}/readyz"
```

關閉其中一台 Control Plane，確認 `kubectl get nodes` 仍能回應。

## 復原

- **新加入的 Control Plane**：先執行 `kubectl drain`，在該主機執行 `sudo kubeadm reset`（會一併退出 etcd 成員），最後執行 `kubectl delete node`。
- **改造現有叢集**：把 `apiserver.crt.bak` 與 `apiserver.key.bak` 還原成原檔名，將 `controlPlaneEndpoint` 與 kubeconfig 改回原值，再重啟 kubelet。
- **etcd 損毀**：用[備份的快照](./etcd-backup.md)還原。
