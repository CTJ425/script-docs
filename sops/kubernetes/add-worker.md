---
title: 加入 Worker 節點
description: 把新主機加入現有的 Kubernetes 叢集，並確認網路與節點狀態正常。
status: draft
appliesTo: [Kubernetes 1.36, CRI-O 1.36]
updated: 2026-12-22
source:
  - title: Adding Linux worker nodes
    url: https://kubernetes.io/docs/tasks/administer-cluster/kubeadm/adding-linux-nodes/
tags: [kubernetes]
---

## 適用範圍

- **適用**：用 kubeadm 建立的叢集，例如用 [k8s_install](../../container/k8s_install/README.md) 建立的叢集。
- **變更內容**：在新主機安裝 CRI-O 與 kubelet，並在叢集註冊一個節點。
- **所需權限**：新主機與 Control Plane 的 `sudo`。
- **服務影響**：不影響現有工作負載，新的 Pod 可能會被排到新節點。

## 事前準備

1. 確認新主機的 hostname 與 IP 沒有和現有節點重複。
2. 在新主機執行[節點前置環境](../../container/k8s_env_init/README.md)，然後重開機。

## 執行步驟

### 1. 在 Control Plane 產生 join 指令

Token 預設 24 小時過期：

```bash
kubeadm token create --print-join-command
```

### 2. 在新主機加入叢集

把 `--join` 的內容換成上一步印出的指令：

```bash
curl -fsSL https://raw.githubusercontent.com/CTJ425/script-docs/main/container/k8s_install/k8s_cluster_install.sh | sudo bash -s -- \
  --role worker --yes \
  --join "kubeadm join <CP_IP>:6443 --token <TOKEN> --discovery-token-ca-cert-hash sha256:<HASH>"
```

## 驗證

在 Control Plane 確認。新節點會自動出現 `calico-node` Pod，Running 之後節點會轉為 `Ready`：

```bash
kubectl get nodes -o wide
kubectl -n calico-system get pods -o wide
```

## 復原

在 Control Plane 移除節點：

```bash
kubectl drain <NODE> --ignore-daemonsets --delete-emptydir-data
kubectl delete node <NODE>
```

再到該主機清除 kubeadm 的設定：

```bash
sudo kubeadm reset --cri-socket=unix:///var/run/crio/crio.sock
```

## 疑難排解

| 症狀 | 排查方向 |
| :--- | :--- |
| join token 過期 | 在 Control Plane 重新執行 `kubeadm token create --print-join-command` |
| 節點長時間 `NotReady` | 查看 `kubectl -n calico-system logs ds/calico-node`，並確認 `br_netfilter` 與 sysctl 生效 |
| 跨節點 Pod 不通 | 確認全部節點開放 `4789/udp`（VXLAN） |
