---
title: 備份 etcd
description: 在變更 Control Plane 或升級叢集前，取得 etcd 快照並確認可用。
status: draft
appliesTo: [Kubernetes 1.36]
updated: 2026-12-22
source:
  - title: Operating etcd clusters for Kubernetes
    url: https://kubernetes.io/docs/tasks/administer-cluster/configure-upgrade-etcd/
tags: [kubernetes, backup]
---

etcd 保存叢集的所有狀態。升級、變更 Control Plane 或重簽憑證之前都要先備份。

## 適用範圍

- **適用**：用 kubeadm 建立、etcd 跑在 Control Plane 上的叢集。
- **變更內容**：只在本機產生快照檔，不變更叢集。
- **所需權限**：Control Plane 的 `sudo`。
- **服務影響**：無。

> [!WARNING]
> 快照包含叢集裡所有的 Secret。存放位置要限制存取，傳到其他主機前先加密。

## 事前準備

確認主機上有 `etcdctl` 與 `etcdutl`。kubeadm 不會安裝它們，沒有的話從 [etcd releases](https://github.com/etcd-io/etcd/releases) 下載與叢集相同的 minor 版本。

```bash
etcdctl version
etcdutl version
```

## 執行步驟

```bash
BACKUP="/root/etcd-backup-$(date +%Y%m%d%H%M).db"

sudo ETCDCTL_API=3 etcdctl snapshot save "$BACKUP" \
  --endpoints=https://127.0.0.1:2379 \
  --cacert=/etc/kubernetes/pki/etcd/ca.crt \
  --cert=/etc/kubernetes/pki/etcd/server.crt \
  --key=/etc/kubernetes/pki/etcd/server.key
```

憑證不在快照裡，一併備份：

```bash
sudo tar -czf "/root/k8s-pki-$(date +%Y%m%d%H%M).tar.gz" -C /etc/kubernetes pki
```

完成後把兩個檔案複製到叢集以外的地方。

## 驗證

`TOTAL KEYS` 應該大於 0：

```bash
sudo etcdutl snapshot status "$BACKUP" --write-out=table
```

## 復原

備份不變更叢集，不需要復原。要用快照還原整座叢集時，請照[官方的還原程序](https://kubernetes.io/docs/tasks/administer-cluster/configure-upgrade-etcd/#restoring-an-etcd-cluster)，並先在測試環境演練。
