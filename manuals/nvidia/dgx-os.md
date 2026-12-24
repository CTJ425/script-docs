---
title: DGX OS 8 安裝、升級與重灌
description: DGX 伺服器首次開機、從 DGX OS 7 升級到 8、日常套件更新、用 ISO 重灌，以及原廠列出的升級失敗處理。
status: draft
appliesTo: [NVIDIA DGX OS 8.1.1, NVIDIA BaseOS 10.1, DGX A100, DGX H100 / H200, DGX B200 / B300]
updated: 2026-12-24
source:
  - title: NVIDIA DGX OS 8 User Guide
    url: https://docs.nvidia.com/baseos/dgx-os-8-user-guide/
  - title: NVIDIA BaseOS 10 User Guide
    url: https://docs.nvidia.com/baseos/baseos-10-user-guide/
  - title: NVIDIA DGX OS 7 User Guide
    url: https://docs.nvidia.com/dgx/dgx-os-7-user-guide/
tags: [nvidia, dgx, dgx-os, ubuntu, gpu]
---

DGX OS 是 NVIDIA 調校過的 Ubuntu，出廠就裝好了。平常只需要首次設定和更新，重灌只用在系統損壞、換系統碟或要加密根目錄的時候。GPU 驅動、CUDA 與 DOCA 是一組驗證過的版本，**不要單獨用 `apt install <套件>` 升級其中一個**。

桌上型的 DGX Spark 流程不同，請看 [DGX Spark](./dgx-spark.md)。

## 適用版本

| DGX OS | Ubuntu | 可以直接升到 |
| --- | --- | --- |
| 6 | 22.04 | 最新的 DGX OS 7 |
| 7 | 24.04 | DGX OS 8（要先更新到最新的 7） |
| 8 | 26.04 | 目前版本，8.1.1 於 2026-12-03 發行 |

DGX OS 8.1.1 對應 BaseOS 10.1：GPU 驅動 620.70.10、CUDA Toolkit 13.5.0、DOCA-OFED 3.6.0（LTS）。x86_64 的驗證核心是 `7.0.0-1025-nvidia`。

查目前版本：

```bash
cat /etc/dgx-release
```

`DGX_SWBUILD_VERSION` 是當初 ISO 安裝的版本，`DGX_OTA_VERSION` 是之後線上更新到的版本。這個檔案也有機器序號，貼給別人前先遮掉。

## 安裝

### 首次開機

首次設定只會顯示在螢幕或 BMC 的虛擬 KVM，**序列主控台看不到**。依畫面完成：

1. 接受 EULA，選語言、鍵盤、時區。
2. 建立管理者帳號。名稱要全部小寫，而且不能用 `sysadmin`，因為它同時是 BMC 與 GRUB 的帳號。
3. 設定 BMC 密碼（13 到 20 個字元）。完成後，BMC 預設的管理帳號會停用。
4. 設定 GRUB 密碼（至少 8 個字元）。留空會關掉 GRUB 保護。
5. 選擇主要網路介面：A100 是 `enp226s0`，H100／H200／B200 是 `eno3`，B300 是 `eno1`。**不要選 `bmc_redfish0` 或 `enp37s0f3u1u3c2`**，那是給頻外管理用的。
6. 設定主機名稱。沒有 DHCP 時，在這裡手動輸入 IP。

> [!WARNING]
> 進入系統後，先等 RAID 設定完成再重新開機，大約要 10 分鐘。下面的狀態要出現 `Finished NVIDIA RAID Configuration`：

```bash
sudo systemctl status nvidia-raid-config
```

### 首次更新

ISO 裡的套件通常已經過時，原廠要求首次設定後立刻更新。先更新 DOCA 套件庫的位置，再升級全部套件：

```bash
sudo apt update
sudo apt install -y doca-repo
sudo apt update
sudo apt full-upgrade -y
sudo reboot
```

重新開機後，`/etc/dgx-release` 會多出兩行 `DGX_OTA_` 開頭的資訊。

### 用 ISO 重灌

> [!CAUTION]
> 預設的安裝選項會清除系統碟和資料碟，包含 `/raid`。先把資料備份到別台機器。

1. 用有效的 NVIDIA Enterprise Support 帳號下載 ISO，並用 `md5sum` 和公告上的值比對。
2. 掛載 ISO：
   - **BMC**：Remote Control → Launch KVM → Browse File 選 ISO → Start Media，再執行 Power → Hard Reset。
   - **USB**：隨身碟至少 16 GB，用 `dd` 或 Rufus 的 DD 模式寫入。單純複製檔案可能無法開機。開機時按 `F11` 選 USB。
3. 在 GRUB 選單選擇安裝方式：

| 選項 | 效果 |
| --- | --- |
| `Install DGX OS <version>` | 清除並重建系統碟與資料 RAID |
| `Without Reformatting Data RAID` | 保留資料 RAID，但安裝後不會自動掛載 `/raid` |
| `With Encrypted Root` | 加密根目錄。每次開機都要在主控台輸入密碼，而且**之後不能改，只能重灌** |

用 Linux 製作 USB 時，先用 `lsblk` 確認裝置名稱。`dd` 會清掉 `of=` 指定的整顆磁碟：

```bash
lsblk
sudo dd if=<ISO 路徑> bs=2048 of=/dev/<USB 裝置>
```

安裝約 15 到 60 分鐘，過程會一併更新 ConnectX 網卡韌體，其他韌體不會動。

選了保留資料 RAID，安裝後要自己接回去：取消 `/etc/fstab` 裡 `/raid` 那一行的註解並確認裝置名稱，再執行：

```bash
sudo mount /raid
sudo systemctl daemon-reload
```

若要把它當快取使用，另外取消 `/etc/default/cachefilesd` 裡 `#RUN=yes` 的註解，然後啟動 `cachefilesd`。

## 維護

### 日常套件更新

更新會累積：每次都升到套件庫裡最新的版本，可能比目前的 DGX OS 版本還新，也包含自己安裝的軟體。先模擬，再更新 DOCA-OFED，最後升級全部：

```bash
sudo apt update
sudo apt full-upgrade -s
sudo apt install doca-ofed mlnx-nfsrdma-dkms mlnx-nvme-dkms
sudo apt full-upgrade
sudo reboot
```

先單獨更新 DOCA-OFED，是為了避開已知問題：核心、OFED 與 GPU 驅動一起升級時，驅動模組可能搶先編譯而失敗。過程中若詢問 GRUB 設定，選目前系統上的版本。

### 升級 BaseOS 小版本

GPU 驅動、CUDA 與 DOCA 要換到下一個 BaseOS 版本時，用 `baseos` 工具。先更新現有套件並檢查：

```bash
sudo apt update
sudo apt upgrade
sudo baseos upgrade --dry-run
```

檢查沒有錯誤才繼續：

```bash
sudo baseos upgrade
sudo apt update
sudo apt full-upgrade
sudo reboot
```

### 從 DGX OS 7 升級到 8

先挑少數幾台升級，確認應用程式正常再擴大。開始前：

- 備份資料，並安排可以停機數小時的時段。下載完成後就**不能取消**。
- 用 BMC 主控台操作。SSH 可以用，但重新開機後 DHCP 位址可能改變。
- 主機若位在 `172.17.0.0/16`，會和 Docker 預設網段衝突，必須從主控台操作，升級後再改 Docker 網段。
- 確認能連到 Ubuntu、NVIDIA 與 Mellanox 套件庫。原文列了六個可以用 `wget` 測試的網址。

1. 把 DGX OS 7 更新到最新版。若提示重新開機，先重新開機：

```bash
sudo apt update
sudo apt -y full-upgrade
```

2. 開始升級。需要經過 proxy 時，把 `sudo` 改成 `sudo -E`：

```bash
sudo apt install -y nvidia-release-upgrade
sudo nvidia-release-upgrade --baseos 10
```

3. 回答提示：
   - `/etc/ssh/sshd_config` 與 `/etc/gdm3/custom.conf` 有衝突時，可以保留目前版本。
   - 第三方套件庫會被停用，升級後再自己啟用。
   - 移除過時套件前先看清單，只有確定都不需要才輸入 `y`。
   - 用 SSH 時，工具會在 1022 埠多開一個 sshd 備援；有防火牆就要暫時開放，結束後關閉。
4. 完成後依提示重新開機。開機後還會花幾分鐘做最後的設定。

確認結果：

```bash
uname -r
nvidia-smi
cat /etc/dgx-release
```

### 升級中斷後恢復

斷電或斷線後，如果還進得了命令列，先修復套件：

```bash
sudo dpkg --configure -a
sudo apt -f install -y
```

接著依原文 [Recovering from an Interrupted or Failed Update](https://docs.nvidia.com/baseos/dgx-os-8-user-guide/upgrading-the-os) 重新執行升級程式，**在它完成前不要重新開機**。若開機時發生 kernel panic，就不能再線上升級，要用 ISO 重灌。

## 常見問題

| 現象 | 處理 |
| --- | --- |
| `full-upgrade` 以離開碼 100 結束，`nvidia-dkms-open` 編譯失敗 | 等 OFED 套件設定完，執行 `sudo apt install -f`，再用 `sudo dpkg --audit` 確認沒有輸出。 |
| `linux-headers-*-gke` 設定失敗 | DOCA 套件誤拉進 GKE 核心。用 `apt purge` 移除該版本的 `linux-headers-<版本>-gke` 與 `linux-gke-headers-<版本>`。 |
| 換核心後 MST 服務無法啟動 | `sudo apt install --reinstall kernel-mft-dkms` |
| `nvidia-smi` 顯示 `Driver/library version mismatch` | 升級驅動後還沒重新開機。 |
| GB200／GB300 升級後 `nvidia-imex.service` 開機失敗 | 有用 IMEX 就補上節點設定檔；沒用就停用該服務。 |
| 沒看到 `/dev/rshim*` | RShim 可能被 DPU 的 BMC 占用。先在 DPU BMC 停用，再於主機重啟 `rshim`。 |
| B200 接 1920x1080 螢幕，過了 GRUB 就黑畫面 | 在 GRUB 按 `e`，於 `linux` 那行加上 `video=1920x1080`，再按 `Ctrl`+`X`。 |

有 BlueField-3 的機器，裝好 DGX OS 8 後要更換 DPU BMC 的出廠預設密碼，步驟在原文 Managing Firmware。

## 原廠文件

- [DGX OS 8 User Guide](https://docs.nvidia.com/baseos/dgx-os-8-user-guide/)
- [Upgrading the OS](https://docs.nvidia.com/baseos/dgx-os-8-user-guide/upgrading-the-os)、[Reimaging the System](https://docs.nvidia.com/baseos/dgx-os-8-user-guide/reimaging-the-system)、[Known Issues](https://docs.nvidia.com/baseos/dgx-os-8-user-guide/known-issues)
- [Managing Firmware](https://docs.nvidia.com/baseos/dgx-os-8-user-guide/managing-firmware)
- [Upgrading the BaseOS Software](https://docs.nvidia.com/baseos/baseos-10-user-guide/upgrading-base-os-software)
- [DGX OS 7 User Guide](https://docs.nvidia.com/dgx/dgx-os-7-user-guide/)：還在用 6 或 7 的機器
