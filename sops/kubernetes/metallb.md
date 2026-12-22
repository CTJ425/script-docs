---
title: 部署 MetalLB（Layer2）
description: 讓地端 Kubernetes 的 LoadBalancer Service 取得同網段的 IP，不需要雲端負載平衡器或 BGP 路由器。
status: draft
appliesTo: [Kubernetes 1.36, MetalLB v0.16.1]
updated: 2026-12-22
source:
  - title: MetalLB Installation
    url: https://metallb.io/installation/
  - title: MetalLB Layer 2 Configuration
    url: https://metallb.io/configuration/_advanced_l2_configuration/
  - title: MetalLB Requirements
    url: https://metallb.io/#requirements
tags: [kubernetes, network]
---

地端叢集沒有雲端 LB 控制器，`Service type: LoadBalancer` 會一直停在 `<pending>`。MetalLB 負責分配 IP，並用 ARP／NDP 在同一個 L2 網段宣告。

## 適用範圍

- **適用**：已完成建置、CNI 正常的地端叢集，例如用 [k8s_install](../../container/k8s_install/README.md) 建立的叢集。
- **不適用**：已經有其他 LoadBalancer 控制器的叢集。兩者會互搶 IP，除非用 `loadBalancerClass` 區隔。
- **變更內容**：建立 `metallb-system` namespace、MetalLB 的 CRD、controller 與每個節點上的 speaker。
- **所需權限**：`cluster-admin` 的 `kubeconfig`。
- **服務影響**：安裝不影響現有服務。只有 IPVS 模式的叢集需要重啟 `kube-proxy`（見步驟 1）。

## 事前準備

1. 向網路管理者取得一段**沒有人使用、與節點同網段**的 IP，並從 DHCP 範圍排除。
2. 節點之間要能互通 TCP 與 UDP 7946，speaker 用它選出負責宣告的節點。
3. 設定變數，把範例網段換成實際的值：

```bash
export METALLB_VERSION="v0.16.1"
export LB_RANGE="192.0.2.200-192.0.2.220"
```

確認叢集中沒有等待處理的 LoadBalancer Service，否則安裝後會立刻分到 IP：

```bash
kubectl get svc -A | grep LoadBalancer
```

## 執行步驟

### 1. 確認 kube-proxy 模式

```bash
kubectl get configmap kube-proxy -n kube-system -o yaml | grep -E '^ +(mode|strictARP):'
```

`mode` 是空字串或 `iptables` 時跳到步驟 2，kubeadm 預設就是這樣。只有 `ipvs` 需要啟用 strict ARP：

```bash
kubectl get configmap kube-proxy -n kube-system -o yaml | \
  sed -e "s/strictARP: false/strictARP: true/" | kubectl apply -f - -n kube-system
kubectl rollout restart daemonset kube-proxy -n kube-system
```

### 2. 安裝 MetalLB

```bash
kubectl apply -f "https://raw.githubusercontent.com/metallb/metallb/${METALLB_VERSION}/config/manifests/metallb-native.yaml"

kubectl wait --namespace metallb-system --for=condition=ready pod \
  --selector=app=metallb --timeout=120s
```

### 3. 設定 IP 池與 L2 宣告

```bash
cat <<EOF | kubectl apply -f -
apiVersion: metallb.io/v1beta1
kind: IPAddressPool
metadata:
  name: default-pool
  namespace: metallb-system
spec:
  addresses:
  - ${LB_RANGE}
---
apiVersion: metallb.io/v1beta1
kind: L2Advertisement
metadata:
  name: default-l2
  namespace: metallb-system
spec:
  ipAddressPools:
  - default-pool
EOF
```

## 驗證

建立測試用的 Service，等 `EXTERNAL-IP` 從 `<pending>` 變成 IP 後按 `Ctrl+C`：

```bash
kubectl create deployment nginx-demo --image=nginx --port=80
kubectl expose deployment nginx-demo --port=80 --type=LoadBalancer --name=nginx-lb
kubectl get svc nginx-lb -w
```

從叢集外、同網段的機器連線，應該看到 nginx 歡迎頁：

```bash
curl "http://<EXTERNAL-IP>"
```

完成後刪除測試資源：

```bash
kubectl delete svc nginx-lb
kubectl delete deployment nginx-demo
```

## 復原

> [!WARNING]
> 移除後，所有 LoadBalancer Service 都會失去對外 IP。先用 `kubectl get svc -A | grep LoadBalancer` 確認沒有服務在使用。

```bash
kubectl delete l2advertisement default-l2 -n metallb-system
kubectl delete ipaddresspool default-pool -n metallb-system
kubectl delete -f "https://raw.githubusercontent.com/metallb/metallb/${METALLB_VERSION}/config/manifests/metallb-native.yaml"
```

步驟 1 若改過 `strictARP`，把同一條指令的 `true` 與 `false` 對調後再執行一次即可還原。

## 疑難排解

| 症狀 | 排查方向 |
| :--- | :--- |
| `EXTERNAL-IP` 一直是 `<pending>` | 執行 `kubectl describe ipaddresspool default-pool -n metallb-system`，確認池裡還有未分配的 IP |
| 拿到 IP 但連不到 | 確認該 IP 與節點在同一個 L2 網段，再看 `kubectl logs -n metallb-system -l component=speaker` |
| 多個控制器搶同一個 Service | 移除其他 LB 控制器，或用 `loadBalancerClass` 區隔 |
