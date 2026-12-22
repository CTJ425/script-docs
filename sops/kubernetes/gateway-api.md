---
title: 啟用 Gateway API（Calico Ingress Gateway）
description: 用 Calico 內建的 Envoy Gateway 提供叢集入口，不需要另外安裝 Istio 或其他控制器。
status: draft
appliesTo: [Kubernetes 1.36, Gateway API v1.6.0, Calico v3.32.2]
updated: 2026-12-22
source:
  - title: Calico Ingress Gateway
    url: https://docs.tigera.io/calico/latest/networking/ingress-gateway/create-ingress-gateway
  - title: Gateway API
    url: https://gateway-api.sigs.k8s.io/
tags: [kubernetes, network]
---

Gateway API 是 Ingress 的後繼者，Ingress-NGINX 已於 2026-03 進入僅維護模式。這裡用 **Calico 內建的 Ingress Gateway**，也就是由 Tigera Operator 管理的上游 Envoy Gateway 發行版。

## 適用範圍

- **適用**：用 Tigera Operator 安裝 Calico 的叢集，例如用 [k8s_install](../../container/k8s_install/README.md) 建立的叢集。
- **變更內容**：安裝 Gateway API 的 CRD，建立 `GatewayAPI` 資源與 `tigera-gateway-class`。
- **所需權限**：`cluster-admin` 的 `kubeconfig`。
- **服務影響**：不影響現有的 Service 與 Ingress。

## 事前準備

Gateway 會建立 `type: LoadBalancer` 的 Service，地端叢集要先[部署 MetalLB](./metallb.md)，否則拿不到對外 IP。

```bash
export GATEWAY_API_VERSION="v1.6.0"
```

## 執行步驟

### 1. 安裝 Gateway API CRD

```bash
kubectl apply --server-side -f "https://github.com/kubernetes-sigs/gateway-api/releases/download/${GATEWAY_API_VERSION}/standard-install.yaml"
kubectl get crd | grep gateway.networking.k8s.io
```

### 2. 啟用 Calico Ingress Gateway

Operator 會自動建立 `tigera-gateway-class`，約需 1～2 分鐘：

```bash
cat <<EOF | kubectl apply -f -
apiVersion: operator.tigera.io/v1
kind: GatewayAPI
metadata:
  name: default
EOF

kubectl wait --for=condition=Available tigerastatus/gateway-api-connectivity --timeout=300s
kubectl get gatewayclass
```

## 驗證

建立測試服務、Gateway 與 HTTPRoute：

```bash
kubectl create deployment web-demo --image=nginx --port=80
kubectl expose deployment web-demo --port=80

cat <<EOF | kubectl apply -f -
apiVersion: gateway.networking.k8s.io/v1
kind: Gateway
metadata:
  name: demo-gateway
  namespace: default
spec:
  gatewayClassName: tigera-gateway-class
  listeners:
  - name: http
    port: 80
    protocol: HTTP
    allowedRoutes:
      namespaces:
        from: Same
---
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: web-demo-route
  namespace: default
spec:
  parentRefs:
  - name: demo-gateway
  rules:
  - matches:
    - path:
        type: PathPrefix
        value: /
    backendRefs:
    - name: web-demo
      port: 80
EOF
```

取得對外 IP，應該是 MetalLB 分配的位址：

```bash
kubectl wait --for=condition=Programmed gateway/demo-gateway --timeout=120s
kubectl get gateway demo-gateway -o jsonpath='{.status.addresses[0].value}'; echo
```

從叢集外連線，應該看到 nginx 歡迎頁：

```bash
curl "http://<GATEWAY-IP>/"
```

完成後刪除測試資源：

```bash
kubectl delete httproute web-demo-route
kubectl delete gateway demo-gateway
kubectl delete service web-demo
kubectl delete deployment web-demo
```

## 復原

> [!WARNING]
> 移除前先用 `kubectl get gateway,httproute -A` 確認沒有服務在使用。刪除 CRD 會連同所有 Gateway 與 HTTPRoute 一起刪掉。

```bash
kubectl delete gatewayapi default
kubectl delete -f "https://github.com/kubernetes-sigs/gateway-api/releases/download/${GATEWAY_API_VERSION}/standard-install.yaml"
```

## 疑難排解

| 症狀 | 排查方向 |
| :--- | :--- |
| 沒有 `tigera-gateway-class` | 確認 `GatewayAPI` CR 已建立、`tigerastatus gateway-api-connectivity` 是否 Available；能否連外拉映像 |
| Gateway 沒有 `status.addresses` | [MetalLB](./metallb.md) 是否安裝且池裡有可用 IP；`kubectl describe gateway demo-gateway` |
| HTTPRoute 建了但 404 | `parentRefs` 名稱要與 Gateway 一致、後端 Service/port 存在；跨 namespace 需 `ReferenceGrant` |
