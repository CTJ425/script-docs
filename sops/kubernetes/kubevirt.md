---
title: 安裝 KubeVirt
description: 在 Kubernetes 上用原生資源管理虛擬機，包含節點檢查、Operator 安裝與測試 VM。
status: draft
appliesTo: [Kubernetes 1.36, KubeVirt v1.8.4]
updated: 2026-12-22
source:
  - title: KubeVirt Installation
    url: https://kubevirt.io/user-guide/cluster_admin/installation/
  - title: KubeVirt Support Matrix
    url: https://github.com/kubevirt/sig-release/blob/main/releases/k8s-support-matrix.md
tags: [kubernetes, virtualization]
---

KubeVirt 用 `VirtualMachine` 與 `VirtualMachineInstance` 兩種資源，在 Kubernetes 上管理傳統虛擬機。VM 實際上是包在容器裡的 QEMU/KVM。

## 適用範圍

- **適用**：節點支援硬體虛擬化的叢集，例如用 [k8s_install](../../container/k8s_install/README.md) 建立的叢集。
- **變更內容**：建立 `kubevirt` namespace、CRD、Operator，以及每個節點上的 `virt-handler`。
- **所需權限**：`cluster-admin` 的 `kubeconfig`；節點檢查需要 `sudo`。
- **服務影響**：安裝不影響現有服務。

> [!NOTE]
> KubeVirt v1.8 的官方支援範圍是 Kubernetes v1.34～v1.35，v1.9 才列入 v1.36。在 v1.36 叢集上需要官方支援時，請改用 v1.9。版本對照見 [support matrix](https://github.com/kubevirt/sig-release/blob/main/releases/k8s-support-matrix.md)。

## 事前準備

在每個要跑 VM 的節點確認硬體虛擬化：

```bash
# 確認 CPU 虛擬化擴充（實體機需在 BIOS 開 VT-x/AMD-V；節點本身是 VM 則需開巢狀虛擬化）
lscpu | grep -E 'Virtualization'

# 載入 KVM 模組並確認 /dev/kvm 存在
sudo modprobe kvm
sudo modprobe kvm_intel        # AMD 用 kvm_amd
ls -l /dev/kvm

# （選用）驗證環境
sudo dnf install -y qemu-kvm libvirt virt-host-validate
sudo virt-host-validate qemu
```

沒有 `/dev/kvm` 時 KubeVirt 仍能跑，但會退回軟體模擬模式，效能明顯較差。

設定版本：

```bash
export KUBEVIRT_VERSION="v1.8.4"
```

## 執行步驟

### 1. 安裝 Operator 與 KubeVirt

```bash
kubectl apply -f https://github.com/kubevirt/kubevirt/releases/download/${KUBEVIRT_VERSION}/kubevirt-operator.yaml
kubectl wait --for=condition=Ready pod -l kubevirt.io=virt-operator -n kubevirt --timeout=120s

kubectl apply -f https://github.com/kubevirt/kubevirt/releases/download/${KUBEVIRT_VERSION}/kubevirt-cr.yaml
kubectl -n kubevirt wait kv kubevirt --for condition=Available --timeout=300s

kubectl get pods -n kubevirt
```

### 2. 安裝 virtctl

`virtctl` 不隨 Operator 安裝：

```bash
ARCH=$(uname -m | sed 's/x86_64/amd64/;s/aarch64/arm64/')
curl -L -o virtctl \
  https://github.com/kubevirt/kubevirt/releases/download/${KUBEVIRT_VERSION}/virtctl-${KUBEVIRT_VERSION}-linux-${ARCH}
sudo install -m 0755 virtctl /usr/local/bin/virtctl
virtctl version
```

## 驗證

建立一台測試 VM：

```bash
cat <<EOF | kubectl apply -f -
apiVersion: kubevirt.io/v1
kind: VirtualMachine
metadata:
  name: testvm
  namespace: default
spec:
  running: false
  template:
    metadata:
      labels:
        kubevirt.io/domain: testvm
    spec:
      domain:
        cpu:
          cores: 1
        resources:
          requests:
            memory: 512Mi
        devices:
          disks:
            - name: containerdisk
              disk:
                bus: virtio
            - name: cloudinitdisk
              disk:
                bus: virtio
      volumes:
        - name: containerdisk
          containerDisk:
            image: quay.io/containerdisks/cirros:latest
        - name: cloudinitdisk
          cloudInitNoCloud:
            userData: |
              #cloud-config
              password: kubevirt
              chpasswd: { expire: False }
EOF
```

啟動後連進主控台，按 `Ctrl+]` 離開：

```bash
virtctl start testvm
kubectl get vm,vmi
virtctl console testvm
```

完成後刪除：

```bash
virtctl stop testvm
kubectl delete vm testvm
```

## 復原

> [!WARNING]
> 移除 KubeVirt 會一併刪除叢集裡所有的 VM。先用 `kubectl get vm -A` 確認沒有需要保留的虛擬機。

順序不能顛倒，要先刪除 `KubeVirt` 資源再刪除 Operator，否則資源會卡在 `Terminating`：

```bash
kubectl delete -n kubevirt kubevirt kubevirt --wait=true
kubectl delete apiservices v1.subresources.kubevirt.io
kubectl delete mutatingwebhookconfigurations virt-api-mutator
kubectl delete validatingwebhookconfigurations virt-operator-validator virt-api-validator
kubectl delete -f "https://github.com/kubevirt/kubevirt/releases/download/${KUBEVIRT_VERSION}/kubevirt-operator.yaml" --wait=false
```

## 疑難排解

| 症狀 | 排查方向 |
| :--- | :--- |
| `virt-handler` `Init:Error` / CrashLoop | 節點是否有 `/dev/kvm`；SELinux 是否阻擋（`journalctl -b \| grep -i denied`） |
| VM 卡在 `Scheduling` | `kubectl describe vmi <name>`，常是資源不足或 label/taint |
| 沒有硬體虛擬化 | `kubectl -n kubevirt patch kubevirt kubevirt --type=merge --patch '{"spec":{"configuration":{"developerConfiguration":{"useEmulation":true}}}}'`（僅測試環境） |
| virtctl 版本不符 | `kubectl get kubevirt -n kubevirt -o=jsonpath="{.items[0].status.observedKubeVirtVersion}"` |
