---
title: 為 VMware vSphere 虛擬機新增虛擬磁碟
description: 依 VMware vSphere 8.0 與 9.1 官方文件新增虛擬硬碟（確認空間、Thin/Thick、控制器與快照模式），並於 Linux（UUID＋findmnt --verify）與 Windows（PowerShell）安全初始化。
status: draft
appliesTo: [VMware vSphere 8.0, VMware vSphere 9.x]
updated: 2026-12-24
source:
  - title: Broadcom VMware vSphere 9.1 Add a New Hard Disk to a Virtual Machine
    url: https://techdocs.broadcom.com/us/en/vmware-cis/vsphere/vsphere/9-1/vsphere-virtual-machine-administration/configuring-virtual-machine-hardware/virtual-disk-configuration/add-a-hard-disk-to-a-virtual-machine/add-a-new-hard-disk-to-a-virtual-machine.html
  - title: Broadcom VMware vSphere 9.1 Large Capacity Virtual Disk Conditions and Limitations
    url: https://techdocs.broadcom.com/us/en/vmware-cis/vsphere/vsphere/9-1/vsphere-virtual-machine-administration/configuring-virtual-machine-hardware/virtual-disk-configuration/large-capacity-virtual-disk-conditions-and-limitations.html
  - title: Broadcom VMware vSphere 8.0 Add a Hard Disk to a Virtual Machine (zh-CN)
    url: https://techdocs.broadcom.com/cn/zh-cn/vmware-cis/vsphere/vsphere/8-0/vsphere-virtual-machine-administration/configuring-virtual-machine-hardwarevsphere-vm-admin/virtual-disk-configurationvsphere-vm-admin/add-a-hard-disk-to-a-virtual-machinevsphere-vm-admin.html
  - title: RHEL 9 Mounting file systems
    url: https://docs.redhat.com/en/documentation/red_hat_enterprise_linux/9/html/managing_file_systems/mounting-file-systems_managing-file-systems
  - title: Microsoft Learn Initialize-Disk / New-Partition / Format-Volume
    url: https://learn.microsoft.com/en-us/powershell/module/storage/initialize-disk?view=windowsserver2025-ps
tags: [vmware, vsphere, storage, linux, windows]
---

在 VMware vSphere 8.0 與 9.x 為虛擬機新增虛擬硬碟時，應先確認資料存放區可用空間、決定佈建格式（Thin／Thick）與磁碟模式（快照影響），並於客體作業系統內**用容量與控制器位置確認認對新碟**後再進行格式化。

## 適用範圍

- **適用**：VMware vSphere 8.0 與 9.x 虛擬機新增新的虛擬硬碟（VMDK），並於 Linux（RHEL 9 家族）或 Windows Server 初始化掛載。
- **不適用**：RDM（Raw Device Mapping）實體磁碟對應或既有 VMDK 掛載／跨 VM 共用叢集磁碟。
- **變更內容**：於 vSphere Client 新增虛擬硬碟至目標 VM，並在客體系統建立 GPT 分割區、檔案系統與開機自動掛載。
- **所需權限**：vSphere 須具備 **`Virtual machine > Change Configuration > Add new disk`** 與 **`Datastore > Allocate space`** 權限；客體系統需 `root`／`sudo` 或系統管理員 PowerShell 權限。
- **服務影響**：一般新增磁碟支援熱新增（不需關機）；若新增超過 2 TB 的磁碟或變更控制器類型，須留意下方限制與重新開機需求。

## 事前準備

1. **確認資料存放區（Datastore）空間**：確認目標 Datastore 具備足夠剩餘空間（尤其是使用 Thick 佈建或預期 Thin 磁碟日後會寫滿、以及留存快照增量空間）。
2. **規劃磁碟佈建格式（Disk Provisioning）**：

| 選項 | 空間配置與行為 | 適用情境 |
| --- | --- | --- |
| **Thin Provision** | 依實際寫入量動態成長至上限 | 空間彈性優先，但須持續監控 Datastore 以免超配寫爆 |
| **Thick Provision Lazy Zeroed** | 建立時立即配置全額空間，既有實體區塊於首次寫入時歸零 | 一般預設 Thick 格式 |
| **Thick Provision Eager Zeroed** | 建立時即配置全額空間並完成歸零（耗時較長） | 支援 Fault Tolerance 等叢集／高 I/O 寫入一致性需求 |

3. **規劃容量限制（超過 2 TB 時與單碟上限）**：依官方 *Large Capacity Virtual Disk Conditions and Limitations*，大型虛擬硬碟上限為 **62 TB**，且應為快照、linked clone 等作業預留空間（不要直接配滿）；超過 2 TB 的虛擬磁碟須位於 **VMFS5 以上、NFS 或 vSAN** Datastore，**不支援 BusLogic Parallel 控制器與 Fault Tolerance**，且於客體系統內應使用 **GPT** 分割表。
4. **確認快照影響與磁碟模式（Disk Mode）**：

| 磁碟模式 | 快照行為 |
| --- | --- |
| **Dependent**（預設） | **包含在快照內**；還原快照時該磁碟也會退回快照當下狀態 |
| **Independent - Persistent** | **不包含在快照內**；還原快照後，該磁碟上所有已寫入資料仍永久保留 |
| **Independent - Nonpersistent** | 行為類似唯讀，關機或重置時所有變更會被捨棄 |

## 執行步驟

### 1. 在 vSphere Client 為虛擬機新增硬碟

1. 在 vSphere Client 對目標虛擬機按右鍵 → **Edit Settings**。
2. 切換至 **Virtual Hardware** 分頁 → 點選 **Add New Device** → 選擇 **Hard Disk**。
3. 展開 **New hard disk** 並依事前規劃設定：
   - **Size**：輸入容量大小與單位。
   - **Location**：選擇目標 Datastore。
   - **Disk Provisioning**：選擇 `Thin Provision`、`Thick Provision Lazy Zeroed` 或 `Thick Provision Eager Zeroed`。
   - **Disk Mode**：依快照需求選擇 `Dependent` 或 `Independent - Persistent`。
   - **Virtual Device Node**：預設會配給第一個可用節點（例如 `(0:1)`）；若 VM 有多顆高負載資料碟，可分配至額外 SCSI／NVMe 控制器（如 `(1:0)`、`(1:1)`）以分散 I/O。
4. 記錄新磁碟的**容量大小**與**控制器／Virtual Device Node 編號**（例如 SCSI `(0:1)`），點選 **OK** 套用。

### 2. 在客體系統初始化並掛載（擇一執行）

> [!CAUTION]
> **格式化前務必先用「容量大小」與「控制器位置」核對認對新磁碟**，並確認該磁碟**沒有任何既有分割區或檔案系統**。切勿僅憑 `/dev/sdb` 等可能變動的裝置代號就直接格式化。

#### Linux（RHEL 9 家族）：使用 UUID 寫入 `/etc/fstab`

1. 掃描並核對新磁碟（確認 `SIZE`、`HCTL` 控制器位置與無既有分割區／`FSTYPE`）：

```bash
lsblk -o NAME,SIZE,TYPE,HCTL,FSTYPE,MOUNTPOINT,MODEL
```

2. 以實際確認的新磁碟裝置建立 GPT 分割區與 XFS 檔案系統，並取得 UUID（**注意命名規則差異**：SCSI 裝置第一個分割區為 `/dev/sdb1`，**NVMe 裝置第一個分割區為 `/dev/nvme0n1p1`**，以下請以獨立變數 `<new_part>` 填入實際分割區路徑）：

```bash
parted -s <new_disk> mklabel gpt mkpart primary xfs 0% 100%
mkfs.xfs <new_part>
blkid <new_part>
```

3. 建立掛載點，將 **`UUID=<實際UUID>`**（不要寫易變動的 `/dev/sdX1`）寫入 `/etc/fstab`，並**依序以 `findmnt --verify` 與 `mount -a` 驗證**：

```bash
mkdir -p /mnt/data
echo 'UUID=<實際UUID> /mnt/data xfs defaults 0 0' | tee -a /etc/fstab
findmnt --verify --verbose
mount -a
```

預期結果：`findmnt --verify` 未回報錯誤，且 `mount -a` 成功掛載無誤（避免重開機因 `fstab` 語法錯誤卡住）。

#### Windows Server：使用 PowerShell

1. 以系統管理員身分開啟 PowerShell，依容量與控制器位置（`Location`）核對新磁碟的 `Number`（確認 `PartitionStyle` 為 `RAW`）：

```powershell
Get-Disk | Select-Object Number,Size,PartitionStyle,OperationalStatus,Location
```

2. 若新磁碟顯示為 `Offline` 或唯讀狀態，依 Microsoft `Initialize-Disk` 文件先解除離線與唯讀（`Initialize-Disk` 要求磁碟須為 read-write）：

```powershell
Set-Disk -Number <N> -IsOffline $false
Set-Disk -Number <N> -IsReadOnly $false
```

3. 將 `<N>` 換成核對好的新磁碟編號、`<L>` 換成未使用的磁碟機代號（如 `E`），建立 GPT 初始化、分割區並快速格式化：

```powershell
Initialize-Disk -Number <N> -PartitionStyle GPT
New-Partition -DiskNumber <N> -UseMaximumSize -DriveLetter <L>
Format-Volume -DriveLetter <L> -FileSystem NTFS -Confirm:$false
```

## 驗證

- **Linux**：確認掛載點容量與 UUID 正確：

```bash
df -h /mnt/data
findmnt /mnt/data
```

- **Windows**：確認新磁碟機代號與檔案系統狀態正常：

```powershell
Get-Volume -DriveLetter <L>
```

預期結果：顯示預期容量與正確檔案系統類型，且可正常寫入並讀取測試檔。

## 復原

> [!CAUTION]
> 在 vSphere Client 移除虛擬硬碟時，**若勾選「Delete files from datastore（從磁碟刪除檔案）」，VMDK 檔案將被永久刪除且無法還原**。若只是要卸離或保留資料，請不要勾選該選項。

依序在客體系統**先停用磁碟**，最後才回 vSphere 移除虛擬硬碟：

1. **Linux**：停止使用該掛載點的服務 → `umount /mnt/data` → 從 `/etc/fstab` 移除對應 `UUID=` 行 → 執行 `findmnt --verify`。
2. **Windows**：確認無程式使用該磁碟機後，於磁碟管理或 PowerShell 將磁碟離線（`Set-Disk -Number <N> -IsOffline $true`）。
3. **vSphere Client**：編輯 VM 設定（**Edit Settings**）→ 找到該虛擬硬碟並點選移除（確認保留或確實不再需要後再決定是否刪除 Datastore 檔案）。

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| 新增後客體系統內 `lsblk` 或 `Get-Disk` 看不到新磁碟 | 確認 vSphere 任務已完成；Windows 可執行 `Update-HostStorageCache` 或在磁碟管理重新掃描，Linux 可重掃 SCSI host（`for h in /sys/class/scsi_host/host*/scan; do echo "- - -" > "$h"; done`） |
| 無法新增超過 2 TB 的磁碟 | 檢查 Datastore 是否為 VMFS5 以上／NFS／vSAN，且未選用 BusLogic Parallel 控制器或啟用 Fault Tolerance |
| 還原 VM 快照後新磁碟資料消失（或沒退回） | 檢查該磁碟的 **Disk Mode**：`Dependent` 會隨快照還原，`Independent - Persistent` 不包含於快照內 |
| Linux 重開機卡在 emergency mode | 多因 `/etc/fstab` 寫錯 UUID 或誤用 `/dev/sdX`；每次修改後務必先跑 `findmnt --verify` 與 `mount -a` |
