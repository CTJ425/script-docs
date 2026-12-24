---
title: 用 Kolla Ansible 部署 OpenStack
description: 用 Kolla Ansible 部署 OpenStack 2026.2（單機評估或多節點），並涵蓋設定變更、版本升級與資料庫復原。
status: draft
appliesTo: [OpenStack 2026.2 Hibiscus, 'Rocky Linux 10、Ubuntu 24.04、Debian 13']
updated: 2026-12-24
source:
  - title: Kolla Ansible 2026.2 documentation
    url: https://docs.openstack.org/kolla-ansible/2026.2/
tags: [openstack, kolla, ansible, cloud, virtualization]
---

OpenStack 官方的 Install Guide 是一個服務一個服務手動安裝，適合學習元件之間的關係。實際部署用 Kolla Ansible 比較容易重現：每個服務都是容器，設定集中在一個目錄，升級也是一個指令。

## 適用版本

| 版本 | 狀態（2026-12） |
| --- | --- |
| 2026.2 Hibiscus | 維護中，預計 2028-04 終止 |
| 2026.1 Gazpacho（SLURP） | 維護中 |
| 2025.2 Flamingo | 維護中，預計 2027-04 終止 |

版本每半年一個。**SLURP** 版本可以跳過中間那版，直接升到下一個 SLURP；想一年只升一次，就一直停在 SLURP 版本。

主機 OS 支援 Rocky Linux 10、Ubuntu 24.04、Debian 13。容器映像的發行版最好和主機相同。

## 安裝

### 規劃

- 每台主機至少 2 張網卡、8 GB 記憶體、40 GB 磁碟。這是評估用的下限。
- 第一張網卡走管理流量；第二張給外部網路，要啟用但**不要設定 IP**。
- 在管理網段保留一個沒人用的 IP 當 VIP。
- 多節點時，所有主機名稱都要能互相解析，RabbitMQ 不能只靠 IP。
- 正式環境的控制節點用奇數台，至少 3 台。

以下都在**部署主機**上執行，它要能用 SSH 登入所有節點。

### 安裝 Kolla Ansible

Ubuntu 與 Debian 的相依套件：

```bash
sudo apt update
sudo apt install git python3-dev libffi-dev gcc libssl-dev libdbus-glib-1-dev python3-venv
```

Rocky Linux：

```bash
sudo dnf install git python3-devel libffi-devel gcc openssl-devel python3-libselinux
```

安裝到虛擬環境。之後每次開新的終端機都要先啟用它：

```bash
python3 -m venv ~/kolla-venv
source ~/kolla-venv/bin/activate
pip install -U pip
pip install git+https://opendev.org/openstack/kolla-ansible@stable/2026.2
kolla-ansible install-deps
```

準備設定目錄與 inventory：

```bash
sudo mkdir -p /etc/kolla
sudo chown "$USER:$USER" /etc/kolla
cp -r ~/kolla-venv/share/kolla-ansible/etc_examples/kolla/* /etc/kolla
cp ~/kolla-venv/share/kolla-ansible/ansible/inventory/{all-in-one,multinode} .
```

### 設定

產生密碼。**重複執行只會補空白的欄位**，但這個檔案遺失就很難維護叢集，要加密備份：

```bash
kolla-genpwd
chmod 600 /etc/kolla/passwords.yml
```

編輯 `/etc/kolla/globals.yml`，至少設定這幾項：

```yaml
kolla_base_distro: "ubuntu"
network_interface: "eth0"
neutron_external_interface: "eth1"
kolla_internal_vip_address: "192.0.2.250"
```

其他服務用 `enable_<服務>: true` 打開，例如 `enable_cinder: true`。同一個二層網路上有多套 keepalived 時，`keepalived_virtual_router_id` 要設成不同的值。

多節點則編輯 `multinode`，把主機填進 `control`、`network`、`compute`、`monitoring`、`storage` 五個群組。各主機網卡名稱不同時，可以在主機那一行用變數覆寫。

### 部署

以下用 `multinode`，單機評估改成 `all-in-one`：

```bash
kolla-ansible bootstrap-servers -i ./multinode
kolla-ansible prechecks -i ./multinode
kolla-ansible deploy -i ./multinode
```

> [!WARNING]
> `bootstrap-servers` 會在目標主機安裝容器引擎並修改系統設定。請用專用主機，不要指向還在跑其他服務的機器。

`prechecks` 沒過就先修正，不要直接部署。

### 確認

```bash
kolla-ansible post-deploy -i ./multinode
pip install python-openstackclient -c https://releases.openstack.org/constraints/upper/2026.2
export OS_CLIENT_CONFIG_FILE=/etc/kolla/clouds.yaml
export OS_CLOUD=kolla-admin
openstack service list
openstack compute service list
openstack network agent list
```

所有服務應為 `up`。`clouds.yaml` 內含管理者密碼，不要複製給一般使用者。

原廠附的 `init-runonce` 會建立示範用的網路與映像，可能和正式設定衝突，只在測試環境使用。

## 維護

### 變更設定

改完 `globals.yml` 後套用，會重新啟動受影響的容器：

```bash
kolla-ansible prechecks -i ./multinode
kolla-ansible reconfigure -i ./multinode
```

想先看產生的設定而不套用，用 `genconfig`。同一版本內的小更新，則是更新 `kolla-ansible` 套件、`pull` 映像，再執行一次 `deploy`。

### 升級到下一版

1. 讀目標版本 Release Notes 的 Upgrade Notes。
2. 備份 `/etc/kolla`、inventory 與資料庫。
3. 更新工具，`<版本>` 例如 `2027.1`：

   ```bash
   pip install --upgrade git+https://opendev.org/openstack/kolla-ansible@stable/<版本>
   kolla-ansible install-deps
   ```

4. 用 `diff` 比對新舊的 inventory 範例與 `globals.yml`，補上變更。
5. 合併新版新增的密碼：

   ```bash
   cp /etc/kolla/passwords.yml passwords.yml.old
   cp ~/kolla-venv/share/kolla-ansible/etc_examples/kolla/passwords.yml passwords.yml.new
   kolla-genpwd -p passwords.yml.new
   kolla-mergepwd --old passwords.yml.old --new passwords.yml.new --final /etc/kolla/passwords.yml
   ```

6. 先下載映像並檢查，再於維護時段升級：

   ```bash
   kolla-ansible pull -i ./multinode
   kolla-ansible prechecks -i ./multinode
   kolla-ansible upgrade -i ./multinode
   ```

7. 重做一次上面的「確認」，並刪除 `passwords.yml.old` 與 `passwords.yml.new`。

跳版升級（SLURP）前，要先把 RabbitMQ 升到中間版本，`ansible-core` 也要符合目標版本。原廠不建議用 `--limit` 分批升級，已知會出問題。

### 整座停電後的資料庫

所有控制節點同時停機後，MariaDB 叢集不會自己恢復：

```bash
kolla-ansible mariadb-recovery -i ./multinode
```

> [!CAUTION]
> `kolla-ansible destroy` 會刪除容器**與磁碟區**，包含資料庫。它不是重新啟動用的指令。

## 常見問題

| 現象 | 檢查方向 |
| --- | --- |
| `prechecks` 說 VIP 已被使用 | 換一個 IP，或查同網段是否已有另一套 keepalived。 |
| 虛擬機連不到外部網路 | 第二張網卡是否啟用、沒有 IP，交換器是否放行 VLAN。 |
| RabbitMQ 無法組成叢集 | 主機名稱要能解析到管理介面的 IP。 |
| 某個服務一直重新啟動 | 看該主機 `/var/log/kolla/<服務>/` 的紀錄，再查容器狀態。 |
| 下載映像很慢或被限流 | 多節點建議架本地 registry，設定 `docker_registry`。 |

## 原廠文件

- [Quick Start](https://docs.openstack.org/kolla-ansible/2026.2/user/quickstart.html)、[Multinode Deployment](https://docs.openstack.org/kolla-ansible/2026.2/user/multinode.html)、[Support Matrix](https://docs.openstack.org/kolla-ansible/2026.2/user/support-matrix.html)
- [Operating Kolla](https://docs.openstack.org/kolla-ansible/2026.2/user/operating-kolla.html)：升級與其他指令
- [OpenStack Releases](https://releases.openstack.org/)：版本與終止支援日期
- [OpenStack Install Guide](https://docs.openstack.org/install-guide/)：逐一手動安裝，適合學習架構
