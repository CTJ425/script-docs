# ivan note

> 最後更新：2026-12-24

Ivan 的工程 Wiki：作業 SOP、原廠手冊的精簡版，以及維運過程中寫出來的腳本。

線上版：<https://script-docs.pages.dev>

---

## 這個 repo 是什麼

這個 repo 是 Wiki 的全部原稿。網站沒有另一份內容，每一頁都直接來自這裡的檔案，所以在 GitHub 上直接讀也是完整的：

| 內容 | 放在哪 | 什麼時候放這裡 |
| --- | --- | --- |
| SOP | [`sops/<領域>/`](./sops) | 自己會照著做的程序，有步驟、驗證與復原 |
| 原廠手冊 | [`manuals/<產品>/`](./manuals) | 把原廠的安裝或維護文件濃縮成重點，並連回原文 |
| 腳本 | `AI/`、`container/`、`script/` | 資料夾裡有可以執行的東西，說明寫在 `README.md` |
| 筆記 | [`notes/`](./notes)、[`notes/tools/`](./notes/tools) | 背景、設計決策、踩坑紀錄，以及用過的工具 |

腳本的說明和腳本放在同一個資料夾，用三個約束避免兩邊各走各的：

- **單一來源**：腳本頁的文字只來自 README，不另外維護一份文案。
- **可預演**：會動到主機狀態的腳本盡量支援 `--help` 與 `--dry-run`；不支援的，README 會寫明它會動到哪些東西。
- **CI 守門**：shell 語法與 ShellCheck、Docker Compose 設定，以及文件裡每一條 `raw.githubusercontent.com` 指令是否仍能解析，都在 CI 逐條驗證。

---

## SOP

### Kubernetes

| SOP | 說明 |
| --- | --- |
| [部署 MetalLB（Layer2）](./sops/kubernetes/metallb.md) | 讓地端叢集的 `LoadBalancer` Service 取得 IP |
| [啟用 Gateway API](./sops/kubernetes/gateway-api.md) | 用 Calico 內建的 Envoy Gateway 提供叢集入口 |
| [部署 TrueNAS CSI](./sops/kubernetes/truenas-csi.md) | 動態建立 NFS 或 iSCSI 儲存 |
| [安裝 KubeVirt](./sops/kubernetes/kubevirt.md) | 在叢集上管理虛擬機 |
| [加入 Worker 節點](./sops/kubernetes/add-worker.md) | 擴充現有叢集 |
| [建立多 Control Plane（HA）](./sops/kubernetes/control-plane-ha.md) | 高可用的 Control Plane |
| [備份 etcd](./sops/kubernetes/etcd-backup.md) | 變更叢集前取得快照 |

### Proxmox VE

| SOP | 說明 |
| --- | --- |
| [部署 Apollo 串流主機](./sops/proxmox/apollo-windows-vm.md) | 把 Windows VM 的串流主機換成 Apollo，並自動設定 DPI |

### Linux

| SOP | 說明 |
| --- | --- |
| [設定 chrony 時間同步](./sops/linux/chrony.md) | 設定 RHEL 9 家族 chrony 用戶端指向內部 NTP 伺服器 |
| [設定 Linux NIC Bonding（nmcli）](./sops/linux/nic-bonding.md) | 使用 `nmcli` 建立 `active-backup` 或 `802.3ad` 網路介面彙總 |
| [架設 BIND 內部 DNS 伺服器](./sops/linux/bind-dns.md) | 以 `named` 架設限內網使用的遞迴兼內部權威 DNS |
| [建立內部私有 CA 與 Apache TLS](./sops/linux/private-ca-apache-tls.md) | 建立單層內部 Root CA、簽發含 SAN 的憑證並設定 Apache `mod_ssl` |
| [建置 Pacemaker 雙節點 VIP 高可用叢集](./sops/linux/pacemaker-vip.md) | 以 `pcs` 建立含 IPMI fencing 的雙節點 VIP 高可用叢集 |
| [架設 RHEL 9 PXE 與 Kickstart 網路安裝伺服器](./sops/linux/rhel-pxe-kickstart.md) | 以 UEFI PXE＋HTTP＋Kickstart 建立自動化安裝伺服器（含官方範例勘誤） |

### Ceph

| SOP | 說明 |
| --- | --- |
| [回收 Ceph RBD 空間（fstrim 與 discard）](./sops/ceph/rbd-space-reclaim.md) | 使用 `rbd du`、`fstrim` 與 `fstrim.timer` 回收 RBD 閒置空間 |
| [處理 Ceph OSD Near Full 與 Full 告警](./sops/ceph/osd-near-full.md) | 排查 OSD 偏斜或容量不足，安全調整並還原滿載比例 |
| [更換 Ceph 故障 OSD（cephadm）](./sops/ceph/replace-osd.md) | 分辨故障、確認資料安全、以 `ceph orch osd rm --replace` 保留 ID 更換新碟 |
| [修復 Ceph inconsistent PG](./sops/ceph/repair-inconsistent-pg.md) | 先查不一致物件與硬碟健康再決定修復，並重新 deep scrub 驗證 |
| [建立 Ceph Erasure-Coded Pool（給 RBD 與 CephFS）](./sops/ceph/erasure-coded-pool.md) | 建立 `k=4 m=2` EC pool、`allow_ec_overwrites` 與選用 Tentacle 最佳化 |
| [使用 NFS 匯出 CephFS（cephadm）](./sops/ceph/cephfs-nfs-export.md) | 以 `ceph nfs` 匯出 subvolume、限制 `--client_addr` 與 `--squash` |
| [部署 Ceph RGW 與建立 S3 使用者（cephadm）](./sops/ceph/rgw-s3.md) | 部署單站台 RGW（TLS／選用 ingress VIP）、安全建立 S3 使用者與 quota |

### NetApp

| SOP | 說明 |
| --- | --- |
| [NetApp 7-Mode 更換故障硬碟](./sops/netapp/7mode-replace-disk.md) | 歷史紀錄（Data ONTAP 8.2 7-Mode）：確認故障硬碟、亮燈定位、更換與指派 |
| [NetApp 7-Mode 線上新增磁碟擴充櫃（Hot-Add）](./sops/netapp/7mode-add-disk-shelf.md) | 歷史紀錄（Data ONTAP 8.2 7-Mode）：單路徑輪流接線、指派硬碟與擴充 aggregate |
| [NetApp 7-Mode 設定 Volume SnapMirror 與 DR 演練](./sops/netapp/7mode-snapmirror.md) | 歷史紀錄（Data ONTAP 8.2 7-Mode）：建立 Volume SnapMirror 與 quiesce／break／resync 演練 |
| [NetApp 7-Mode 不中斷升級（Minor NDU）與降版限制](./sops/netapp/7mode-ndu-upgrade.md) | 歷史紀錄（Data ONTAP 8.2 7-Mode）：HA 雙控制器小版本不中斷升級與事後還原 |

### Windows

| SOP | 說明 |
| --- | --- |
| [Windows Server 2012 R2 建立 Active Directory 網域控制站](./sops/windows/ad-ds-2012r2.md) | 歷史紀錄（Windows Server 2012 R2）：安裝 AD DS／DNS 與建立新樹系 |
| [Windows Server 2012 R2 設定 DFS 命名空間與複寫](./sops/windows/dfs-2012r2.md) | 歷史紀錄（Windows Server 2012 R2）：建立網域型命名空間與雙節點 DFS 複寫 |
| [Windows Server 2012 R2 安裝 SQL Server 2014 單機版](./sops/windows/mssql-2014-standalone.md) | 歷史紀錄（SQL Server 2014）：補裝 .NET Framework 3.5 與單機預設執行個體安裝 |
| [Windows Server 2012 R2 建置 SQL Server 2014 容錯移轉叢集（FCI）](./sops/windows/mssql-2014-failover-cluster.md) | 歷史紀錄（SQL Server 2014）：實驗用 iSCSI 共用儲存、WSFC、MSDTC 與雙節點 FCI |

### Veeam

| SOP | 說明 |
| --- | --- |
| [Veeam Backup & Replication 9.5 安裝與 Linux 備份存放庫設定](./sops/veeam/veeam-95-install.md) | 歷史紀錄（Veeam 9.5）：安裝主程式並以 SSH／Perl 建立 Linux Backup Repository |
| [Veeam 9.5 備份與還原 Exchange 2013 信箱項目](./sops/veeam/veeam-95-exchange-restore.md) | 歷史紀錄（Veeam 9.5）：Exchange 2013 虛擬機備份與 Veeam Explorer 郵件還原 |
| [Veeam 9.5 備份與還原 Hyper-V 虛擬機](./sops/veeam/veeam-95-hyperv.md) | 歷史紀錄（Veeam 9.5）：Hyper-V 獨立主機整機備份與還原（含實驗巢狀虛擬化註記） |
| [Veeam 9.5 備份與還原 SQL Server 2014 資料庫](./sops/veeam/veeam-95-mssql.md) | 歷史紀錄（Veeam 9.5）：應用程式感知、交易記錄截斷與時間點資料庫還原 |
| [Veeam Backup & Replication 9.5 升級與組態備份還原](./sops/veeam/veeam-95-upgrade.md) | 歷史紀錄（Veeam 9.5）：組態備份、8.0 U3／9.0 升級至 9.5 與元件更新 |

### Nutanix

| SOP | 說明 |
| --- | --- |
| [使用 Foundation 部署 Nutanix 新叢集](./sops/nutanix/foundation-install.md) | 規劃 IP 與 IPMI、以 Foundation 5.11 映像建立叢集並跑 NCC 檢查 |
| [Nutanix 叢集安裝後基礎設定](./sops/nutanix/post-install.md) | 設定密碼、DNS、NTP、儲存容器、Rebuild Capacity、SMTP、Pulse、NCC 與 LCM Inventory |
| [Nutanix 單節點維護模式與整座叢集關機／開機](./sops/nutanix/maintenance-and-shutdown.md) | Web／CLI 擇一進出維護模式，以及整座 AHV 叢集安全關機與開機順序 |
| [變更 Nutanix AHV 主機與 Prism Central IP 位址](./sops/nutanix/change-ip.md) | 以 `nmcli` 改 AHV IP、以 `external_ip_reconfig` 改 Prism Central IP（不含 CVM IP） |
| [使用 LCM 進行 Nutanix 軟體與韌體升級](./sops/nutanix/lcm-upgrade.md) | 升級前 NCC、LCM Inventory、連網與 Dark Site 升級順序 |
| [使用 Nutanix Move 從 VMware ESXi 遷移虛擬機至 AHV](./sops/nutanix/move-migration.md) | 前置條件、VirtIO、CBT／快照注意事項、Cutover 切換與回復 |
| [安裝 Nutanix Community Edition 2.1（僅限實驗環境）](./sops/nutanix/community-edition.md) | 實驗用 CE 2.1 硬體規格、裸機安裝與叢集建立 |

### Arcfra

| SOP | 說明 |
| --- | --- |
| [部署 Arcfra ACOS 叢集與 AOC（AECP 6.3）](./sops/arcfra/aecp-install.md) | 規劃硬體與 10 Gbps 網路、安裝 ACOS 6.3.0 與部署 AOC |
| [Arcfra AECP 6.3 安裝後基礎設定](./sops/arcfra/post-install.md) | 更新授權、VM 網路、CPU 相容性、VirtIO／VMTools、巡檢與 SMTP 告警 |

### F5

| SOP | 說明 |
| --- | --- |
| [F5 BIG-IP HA 雙機系統軟體升級](./sops/f5/bigip-ha-upgrade.md) | 核對升級路徑與 Service Check Date、備份 UCS、先升 Standby 磁區切換與退回 |

### NetBackup

| SOP | 說明 |
| --- | --- |
| [在 RHEL 安裝 NetBackup 11.3 Primary Server](./sops/netbackup/primary-server-install.md) | 設定主機名稱、`nbwebsvc`、必要 TCP 連接埠、安裝與 Catalog 備份 |
| [NetBackup 11.3 VMware 與 SQL Server 備份還原](./sops/netbackup/vmware-and-mssql-backup.md) | VMware 保護計畫／還原，以及 SQL Server 智慧政策與 `WITH RECOVERY` 處理 |

### VMware vSphere

| SOP | 說明 |
| --- | --- |
| [為 VMware vSphere 虛擬機新增虛擬磁碟](./sops/vmware/add-virtual-disk.md) | vSphere 8.0／9.x 新增虛擬硬碟與 Linux（UUID）／Windows（PowerShell）初始化 |

### OpenShift

| SOP | 說明 |
| --- | --- |
| [用 IPI 在 Nutanix AHV 安裝 OpenShift（含 Nutanix CSI）](./sops/openshift/nutanix-ahv-ipi.md) | OpenShift 5.0／4.22 可連網 IPI（`ccoctl` Manual 憑證、CCM ConfigMap）與 Nutanix CSI |

### Cisco

| SOP | 說明 |
| --- | --- |
| [設定 Cisco Catalyst 9500 StackWise Virtual（SVL）](./sops/cisco/c9500-stackwise-virtual.md) | 兩台 C9500／HP 事前檢查、預先 renumber、SVL／Fast Hello DAD、驗證與解除 |

---

## 原廠手冊

### NVIDIA

| 手冊 | 說明 |
| --- | --- |
| [NVIDIA 驅動程式與 CUDA Toolkit（Linux）](./manuals/nvidia/driver-cuda.md) | Ubuntu、Debian、RHEL 家族的安裝、鎖定版本、升級與移除 |
| [DGX OS 8 安裝、升級與重灌](./manuals/nvidia/dgx-os.md) | DGX 主機的首次開機、更新、重灌與大版本升級 |
| [DGX Spark 首次設定、更新與復原](./manuals/nvidia/dgx-spark.md) | 首次設定、雙機互連、更新與還原出廠 |

### NetApp

| 手冊 | 說明 |
| --- | --- |
| [ONTAP 9 叢集初始設定與磁碟維護](./manuals/netapp/ontap-cluster.md) | 建立叢集、更換故障磁碟、熱備與加碟 |
| [ONTAP 9 不中斷升級](./manuals/netapp/ontap-upgrade.md) | 升級路徑、升級前檢查、執行與確認 |
| [ONTAP SnapMirror 異地複寫與切換](./manuals/netapp/ontap-snapmirror.md) | 叢集對等、複寫、災難切換與切回 |
| [NetApp Trident（ONTAP 的 Kubernetes CSI）](./manuals/netapp/trident.md) | Kubernetes 使用 ONTAP 儲存的 CSI 安裝、設定與升級 |

### HPE

| 手冊 | 說明 |
| --- | --- |
| [HPE VM Essentials（HVM 叢集）](./manuals/hpe/vm-essentials.md) | 主機安裝、Manager 部署、叢集維護與升級 |

### VMware vSphere

| 手冊 | 說明 |
| --- | --- |
| [VMware vSAN 8 建置與維運](./manuals/vmware/vsan.md) | 需求、建立叢集、維護模式、整座關機與升級 |
| [VMware Live Site Recovery 9 災難復原](./manuals/vmware/live-site-recovery.md) | 站台配對、保護群組、演練、切換與切回（原 Site Recovery Manager） |

### OpenStack

| 手冊 | 說明 |
| --- | --- |
| [用 Kolla Ansible 部署 OpenStack](./manuals/openstack/kolla-ansible.md) | 單機評估或多節點部署、設定變更、版本升級 |

### Palo Alto Networks

| 手冊 | 說明 |
| --- | --- |
| [PAN-OS 升級與降版](./manuals/paloalto/pan-os-upgrade.md) | 升級路徑、設定備份、單機與 HA 升級、降版 |

### Fortinet

| 手冊 | 說明 |
| --- | --- |
| [FortiGate 設定備份與 FortiOS 升級](./manuals/fortinet/fortios-upgrade.md) | 備份還原、升級路徑、HA 升級、自動更新 |

---

## 腳本

子專案依用途分成三類，資料夾結構就是分類本身 —— 網站上的分組也是從第一層資料夾名稱自動長出來的。

### 🤖 [`AI/`](./AI) —— AI CLI 與 agent

把用量配額顯示在 AI CLI 的提示列旁，以及給 Claude Code 用的全域設定與發布流程 skill。用量列解析失敗一律降級顯示，不會崩潰。

| 專案 | 說明 |
| --- | --- |
| [AGY Usage HUD](./AI/agy_usage_hud) | Antigravity CLI (`agy`) 狀態列：模型名稱、Context Window 用量、5h 與每週配額用量、重置倒數 |
| [Claude Code Usage HUD](./AI/claudecode_usage_hub) | Claude Code plugin（mod），在輸入框下方顯示一行：模型與 effort、5h 用量與重置倒數、每週用量、context window，各 session 共用最新用量 |
| [Global CLAUDE.md](./AI/md) | 給 Claude Code 用的全域指令檔，套用在所有專案 |
| [Release Skills](./AI/skill) | 給 Claude Code 用的版號（`versioning`）與發布管線（`ship`）skill，路徑寫在各專案的設定檔裡（不在網站上顯示，只在 GitHub） |

### ☸️ [`container/`](./container) —— 容器與 Kubernetes

叢集與容器環境的建置作業，把手動流程收斂成可重跑的腳本與 compose 設定。

| 專案 | 說明 |
| --- | --- |
| [k8s_env_init](./container/k8s_env_init) | Kubernetes 節點前置環境（swap、SELinux、核心模組、sysctl），自動判斷 RHEL 或 Debian 家族並逐項驗證 |
| [k8s_install](./container/k8s_install) | Kubernetes 1.36 叢集部署（CRI-O + Calico）；建好之後的作業見上面的 SOP |
| [ollama](./container/ollama) | Ollama + Open WebUI 本地 LLM，預設 NVIDIA GPU 加速，另附 CPU-only override |

### 🔧 [`script/`](./script) —— 單純的維運腳本

不依賴容器或叢集，直接在主機上跑完就結束的一次性作業。

| 專案 | 說明 |
| --- | --- |
| [RHEL-Family-Temp](./script/RHEL-Family-Temp) | 把已裝好的 RHEL/Rocky/Alma 虛擬機清理成乾淨範本，並裝上首次開機的互動式網路設定精靈 |
| [deploy-supabase](./script/deploy-supabase) | Supabase Self-Hosted 自動化部署，支援多專案同機部署、Port 智慧偏移與擴充模組 |
| [pve-antivm](./script/pve-antivm) | Proxmox VE 客製化 CPU（`cpu-models.conf`）與反偵測 Windows 11 虛擬機一鍵建立腳本（相容 Intel SR-IOV iGPU VF） |
| [pve_link_iso](./script/pve_link_iso) | 用 symbolic link 把 NAS 上的 ISO 掛進 Proxmox VE 的 ISO 目錄，PVE 看得到但不必複製檔案 |
| [setup-en-cli-zh-tw-desktop](./script/setup-en-cli-zh-tw-desktop) | 終端機輸出英文訊息、桌面環境維持繁體中文 |
| [setup-windows-terminal](./script/setup-windows-terminal) | Windows 11 終端機一鍵設定：安裝或升級 Oh My Posh、PowerShell 7、Coreutils 與 Nerd Font，並設定 Windows Terminal |

---

## 一行指令執行

| 用途 | 指令 |
| --- | --- |
| **AGY Usage HUD** | `curl -fsSL https://raw.githubusercontent.com/CTJ425/script-docs/main/AI/agy_usage_hud/setup.sh \| bash` |
| **Claude Code Usage HUD** | `claude plugin marketplace add CTJ425/script-docs && claude plugin install usage-hud@script-docs` |
| **RHEL/Rocky VM 封裝成範本**<br>清理機器識別碼並裝上開機設定精靈 | `curl -fsSL https://raw.githubusercontent.com/CTJ425/script-docs/main/script/RHEL-Family-Temp/seal-rhel-template.sh \| sudo bash -s -- --yes --poweroff` |
| **Supabase Self-Hosted 自動化部署** | `curl -fsSL https://raw.githubusercontent.com/CTJ425/script-docs/main/script/deploy-supabase/deploy-supabase.sh -o deploy-supabase.sh \<br>  && chmod +x deploy-supabase.sh \<br>  && ./deploy-supabase.sh` |
| **Kubernetes 節點前置環境**<br>關閉 swap、載入核心模組、設定 sysctl | `curl -fsSL https://raw.githubusercontent.com/CTJ425/script-docs/main/container/k8s_env_init/k8s_env_initialization.sh \| sudo bash -s -- --yes` |
| **建立 Kubernetes Control Plane**<br>CRI-O + kubeadm + Calico | `curl -fsSL https://raw.githubusercontent.com/CTJ425/script-docs/main/container/k8s_install/k8s_cluster_install.sh \| sudo bash -s -- --role cp --yes` |
| **Proxmox VE ISO 軟連結同步** | `curl -fsSL https://raw.githubusercontent.com/CTJ425/script-docs/main/script/pve_link_iso/pve_link_iso.sh \| sudo bash -s -- -s /mnt/pve/ISO -t /mnt/pve/ISO/template/iso` |
| **Proxmox VE 反偵測 Win11 VM 建立**<br>含客製化 CPU 與硬體偽裝 | `curl -fsSL https://raw.githubusercontent.com/CTJ425/script-docs/main/script/pve-antivm/pve_antivm_create.sh -o /root/pve_antivm_create.sh && chmod +x /root/pve_antivm_create.sh` |
| **Windows 11 終端機設定**<br>在 Windows PowerShell 執行 | `powershell -NoProfile -ExecutionPolicy Bypass -Command "irm https://raw.githubusercontent.com/CTJ425/script-docs/main/script/setup-windows-terminal/setup-windows-terminal.ps1 \| iex"` |
| **Ollama + Open WebUI** | `git clone https://github.com/CTJ425/script-docs.git && cd script-docs/container/ollama && docker compose up -d` |

> [!TIP]
> 第一次在一台機器上使用時，先跑 `--dry-run` 看它會做什麼，確認無誤再拿掉（支援的有 RHEL 範本封裝、Kubernetes 兩支、PVE ISO 同步與 PVE 反偵測 VM 建立）：
> ```bash
> curl -fsSL <上面的網址> | sudo bash -s -- --dry-run
> ```

---

## 新增內容

**一份 SOP**：在 `sops/<領域>/` 放一個 `<slug>.md`，檔名用小寫英文、數字與連字號。新的領域直接開新資料夾，網站會自動多出一組。

```markdown
---
title: 部署 MetalLB（Layer2）
description: 一句話說明，會出現在列表與搜尋結果。
status: draft                # draft、verified（步驟已在實機跑過）、deprecated
appliesTo: [Kubernetes 1.36, MetalLB 0.16]
updated: 2026-12-22          # 內容最後修改的日期
verified: 2026-12-20         # 最後實機驗證的日期，status 是 verified 時必填
source:
  - title: MetalLB Installation
    url: https://metallb.io/installation/
tags: [kubernetes, network]
---

## 適用範圍
## 事前準備
## 執行步驟
## 驗證
## 復原
```

五個標題的順序固定，其他章節接在後面。可以從 [`metallb.md`](./sops/kubernetes/metallb.md) 複製一份來改。

**一份原廠手冊**：放在 `manuals/<產品>/<slug>.md`，frontmatter 相同，但 `source` 必填。標題依序是 `適用版本`、`安裝` 或 `維護`（可以都有）、`常見問題`、`原廠文件`。用自己的話摘要並連回原文，不要貼整段原文。

**一篇筆記**：放在 `notes/<slug>.md`，frontmatter 有 `title`、`description`、`updated` 與 `tags`。工具放在 `notes/tools/`，另外加上 `usage`：`using`（使用中）、`tried`（試過）或 `dropped`（已淘汰）。

圖片放在同一層的 `img/` 資料夾，圖片與連結都用相對路徑，GitHub 和網站兩邊都會正確。

> [!IMPORTANT]
> 這個 repo 是公開的，推上來的內容會一直留在 git 歷史裡。發佈前先移除內部 IP、主機名稱、帳號、客戶名稱、序號、授權碼與密碼，截圖也要檢查。

**一支腳本**：建立 `<分類>/<專案>/README.md`，標題寫在第一個 `#`，標題正下方放一行 `> 最後更新：YYYY-MM-DD`。要加標籤時，在同一個資料夾放 `docs.json`：`{ "tags": ["kubernetes"] }`。

放哪一類？**看「主題是什麼」，不是看用什麼語言寫的** —— 用 bash 寫的 Kubernetes 叢集部署屬於 `container/`，因為主題是叢集；`script/` 留給在主機上跑完就結束的一次性作業。三類都不合適時，直接開第四個資料夾即可，它會自動成為新的分組。

路徑深度固定是 `<分類>/<專案>/README.md`。放在根目錄或多包一層，建置會直接失敗並指出該怎麼移。

---

## 網站

網站用 [Astro](https://astro.build) 與 [Starlight](https://starlight.astro.build) 產生，原始碼在 [`site/`](./site)，設計與建置說明見 [`site/README.md`](./site/README.md)。

```bash
cd site
npm ci
npm run dev       # 開發伺服器
npm run verify    # 型別檢查 + 內容檢查 + build + 產出檢查（CI 跑的同一道關卡）
```

---

## 授權

MIT License，詳見各資料夾中的 `LICENSE`。
