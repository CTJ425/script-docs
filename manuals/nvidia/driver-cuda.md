---
title: NVIDIA 驅動程式與 CUDA Toolkit（Linux）
description: 用套件庫在 Ubuntu、Debian、RHEL 家族安裝 NVIDIA 驅動與 CUDA Toolkit，並涵蓋鎖定版本、升級、移除與常見問題。
status: draft
appliesTo: [NVIDIA Driver 590 以上, CUDA Toolkit 13.5, 'Ubuntu 22.04 / 24.04 / 26.04', Debian 12 / 13, 'RHEL、Rocky Linux、AlmaLinux 8 / 9 / 10']
updated: 2026-12-24
source:
  - title: NVIDIA Driver Installation Guide
    url: https://docs.nvidia.com/datacenter/tesla/driver-installation-guide/latest/
  - title: CUDA Installation Guide for Linux
    url: https://docs.nvidia.com/cuda/cuda-installation-guide-linux/
tags: [nvidia, gpu, cuda, driver, linux]
---

從 CUDA 13.4 開始，**CUDA Toolkit 與驅動程式分開安裝、各自升級**，裝 `cuda-toolkit` 不會帶入驅動。另外，專有（proprietary）核心模組已經移除，現在只有開源核心模組，套件名稱是 `nvidia-open`。網路上的舊教學多半沒反映這兩點。

DGX 主機不要照這一頁裝，它的驅動與 CUDA 由 BaseOS 版本決定，請看 [DGX OS 8](./dgx-os.md)。

## 適用版本

| 項目 | 範圍 |
| --- | --- |
| 驅動 | 590 以上的套件命名（Ubuntu 套件名稱不再帶分支號碼） |
| CUDA Toolkit | 13.5 |
| 本頁涵蓋 | Ubuntu 22.04／24.04／26.04、Debian 12／13、RHEL／Rocky／AlmaLinux 8／9／10，x86_64 與 arm64 伺服器（SBSA） |
| 原廠另有支援 | SUSE、Fedora、Amazon Linux、Azure Linux、KylinOS、Windows，指令請看原文 |

RHEL 相容的發行版可以用，但問題要能在 RHEL 上重現，NVIDIA 才會受理。

後面的指令會用到兩個代號：

| 發行版 | `DIST` | 套件庫的 `REPO_ARCH`（x86_64／arm64） |
| --- | --- | --- |
| Ubuntu 22.04、24.04、26.04 | `ubuntu2204`、`ubuntu2404`、`ubuntu2604` | `x86_64`／`sbsa` |
| Debian 12、13 | `debian12`、`debian13` | `x86_64`／`sbsa` |
| RHEL 家族 8、9、10 | `rhel8`、`rhel9`、`rhel10` | `x86_64`／`sbsa` |

## 安裝

### 安裝前確認

```bash
lspci | grep -i nvidia
hostnamectl
uname -r
```

- 核心標頭檔的版本必須和**正在執行的核心**一致。套件只會自動裝最新版標頭檔，兩者不一定相同，所以下面都明確指定。
- 不要混用安裝方式。同一版 CUDA 若先前用 runfile 裝過，要先執行 `/usr/local/cuda-X.Y/bin/cuda-uninstaller` 移除，再改用套件。
- 資料中心用的驅動分支與發行說明，在 [Data Center Drivers](https://docs.nvidia.com/datacenter/tesla/) 查。

### Ubuntu 與 Debian：加入套件庫

Debian 要先啟用 `contrib`：

```bash
sudo add-apt-repository contrib
```

兩者接著執行（`DIST` 與 `REPO_ARCH` 換成上表的值）：

```bash
DIST=ubuntu2404
REPO_ARCH=x86_64
sudo apt install "linux-headers-$(uname -r)"
wget "https://developer.download.nvidia.com/compute/cuda/repos/${DIST}/${REPO_ARCH}/cuda-keyring_1.1-1_all.deb"
sudo dpkg -i cuda-keyring_1.1-1_all.deb
sudo apt update
```

### Ubuntu 與 Debian：安裝驅動

想固定在某個分支，**先裝鎖定套件，再裝驅動**。不鎖定的話，之後 `apt` 升級會一路跟到最新分支。

```bash
sudo apt install nvidia-driver-pinning-590
```

安裝完整驅動：

```bash
sudo apt install nvidia-open
```

只跑運算、不接螢幕的主機，可以改裝精簡組合，少掉桌面相關的相依套件：

| 發行版 | 只裝運算元件 |
| --- | --- |
| Ubuntu | `sudo apt -V install libnvidia-compute nvidia-dkms-open` |
| Debian | `sudo apt -V install nvidia-driver-cuda nvidia-kernel-open-dkms` |

### RHEL 家族：加入套件庫

先裝核心開發套件。版本 9 與 10：

```bash
sudo dnf install kernel-devel-matched kernel-headers
```

版本 8：

```bash
sudo dnf install "kernel-devel-$(uname -r)" kernel-headers
```

再啟用相依套件庫。以 Rocky Linux 為例，版本 8 把 `crb` 換成 `powertools`；RHEL 本身要用 `subscription-manager` 啟用 CodeReady Builder，指令見原文：

```bash
sudo dnf config-manager --set-enabled crb
sudo dnf install epel-release
```

加入 NVIDIA 套件庫：

```bash
DIST=rhel9
REPO_ARCH=x86_64
sudo dnf config-manager --add-repo "https://developer.download.nvidia.com/compute/cuda/repos/${DIST}/${REPO_ARCH}/cuda-${DIST}.repo"
sudo dnf clean expire-cache
```

### RHEL 家族：安裝驅動

版本 8 與 9 用 DNF module 選分支。`open-dkms` 會跟著最新版走，要固定分支就改成 `580-open` 這種名稱：

```bash
sudo dnf module enable nvidia-driver:open-dkms
sudo dnf install nvidia-open
```

版本 10 沒有 module，直接安裝；要固定分支就先用 `dnf versionlock`：

```bash
sudo dnf install nvidia-open
```

只裝運算元件時，把 `nvidia-open` 換成 `nvidia-driver-cuda kmod-nvidia-open-dkms`。

### 重新開機並確認驅動

核心模組與使用者空間的元件必須是同一版，所以安裝或升級驅動後**一定要重新開機**。

```bash
sudo reboot
```

開機後確認：

```bash
cat /proc/driver/nvidia/version
nvidia-smi
```

### 安裝 CUDA Toolkit

Ubuntu 與 Debian：

```bash
sudo apt update
sudo apt install cuda-toolkit
```

RHEL 家族：

```bash
sudo dnf install cuda-toolkit
```

依用途選 meta 套件：

| 套件 | 用途 |
| --- | --- |
| `cuda-toolkit` | 完整工具組，之後會跟著升到新版 |
| `cuda-toolkit-13` | 完整工具組，但停在 13.x |
| `cuda-13-5` | 固定在 13.5 |
| `cuda-runtime-13-5` | 只有執行 CUDA 程式需要的元件，適合運算節點 |

把工具加進 `PATH`，要長期生效就寫進 shell 設定檔：

```bash
export PATH=${PATH}:/usr/local/cuda-13.5/bin
nvcc --version
```

用 runfile 安裝的才需要另外設定 `LD_LIBRARY_PATH`。要驗證 GPU 真的能運算，編譯並執行 [cuda-samples](https://github.com/nvidia/cuda-samples) 裡的 `deviceQuery`，結尾應顯示測試通過。

### 選用元件

下列元件不會自動安裝，且跟著**驅動**版本走，不是跟 CUDA：

| 套件 | 什麼時候需要 |
| --- | --- |
| `nvidia-fabricmanager`、`libnvidia-nscq` | 有 NVSwitch 的多 GPU 系統 |
| `nvidia-imex` | 跨節點 NVLink 的機櫃級系統 |
| `nvidia-fs` | GPUDirect Storage；只有網路套件庫提供 |

## 維護

### 升級驅動

| 發行版 | 指令 |
| --- | --- |
| Ubuntu、Debian | `sudo apt update`，再 `sudo apt dist-upgrade` |
| RHEL 家族，同一分支 | `sudo dnf update` |
| RHEL 家族 8／9，換分支 | 見下方 |

Ubuntu 與 Debian 能升到哪個分支由鎖定套件決定，要換分支就換裝另一個 `nvidia-driver-pinning-<分支>`。這些指令也會升級系統的其他套件，正式環境先看清單再同意。

RHEL 家族 8／9 換分支（`<stream>` 例如 `590-open`）：

```bash
sudo dnf module reset nvidia-driver
sudo dnf module enable nvidia-driver:<stream>
sudo dnf update --allowerasing
```

升級後重新開機。RHEL 家族可以用 `dnf-plugins-core` 提供的指令判斷是否需要重新開機，離開碼 1 代表需要：

```bash
sudo dnf needs-restarting -r
```

### 多版本 CUDA 並存

不同版本可以同時安裝。切換 `/usr/local/cuda` 指向哪一版：

```bash
update-alternatives --display cuda
sudo update-alternatives --config cuda
```

### 移除 CUDA，保留驅動

> [!WARNING]
> 如果驅動是當初裝 `cuda`（13.3 以前）時順便帶進來的，升級到 13.4 以後它會變成「沒有人需要的套件」，`autoremove` 可能把驅動一起刪掉。先把驅動標記為手動安裝。

Ubuntu 與 Debian，先標記並模擬一次：

```bash
dpkg -l nvidia-open cuda-drivers
sudo apt-mark manual nvidia-open
sudo apt autoremove --dry-run
```

清單裡沒有驅動套件，才依 [Removing CUDA Toolkit](https://docs.nvidia.com/cuda/cuda-installation-guide-linux/#removing-cuda-toolkit) 執行移除。RHEL 家族對應的標記指令是 `sudo dnf mark install nvidia-open`；使用 dnf5 的系統則是 `sudo dnf mark user nvidia-open`。

### 移除驅動

RHEL 家族 8／9：

```bash
sudo dnf module remove --all nvidia-driver
sudo dnf module reset nvidia-driver
```

RHEL 家族 10：

```bash
sudo dnf remove nvidia-driver\*
```

Ubuntu 與 Debian 要列出的套件很多，兩者也不同，請直接複製 [Removing the Driver](https://docs.nvidia.com/datacenter/tesla/driver-installation-guide/latest/removing-the-driver.html) 的指令。

## 常見問題

| 現象 | 原因與處理 |
| --- | --- |
| `nvidia-smi` 顯示 `Driver/library version mismatch` | 升級後還沒重新開機，舊的核心模組仍在記憶體裡。重新開機。 |
| 裝了 `cuda-toolkit` 卻沒有 `nvidia-smi` | 13.4 以後不會附帶驅動，要另外安裝 `nvidia-open`。 |
| 只裝了下載的 `cuda-repo-*.deb` 或 `.rpm`，找不到 CUDA | 那只是套件庫設定檔，還要再安裝 `cuda-toolkit`。 |
| 找不到 `nvidia-open-580` 這類套件 | 590 起 Ubuntu 套件名稱拿掉分支號碼，改裝 `nvidia-open`，用鎖定套件指定分支。 |
| 換核心後驅動沒載入 | 通常是缺少新核心的標頭檔，DKMS 無法重建。補裝對應版本後重新開機。 |
| `deviceQuery` 找不到裝置 | 檢查 `/dev/nvidia*` 是否存在、權限是否正確；有 SELinux 的系統也要確認是否被擋。 |

## 原廠文件

- [NVIDIA Driver Installation Guide](https://docs.nvidia.com/datacenter/tesla/driver-installation-guide/latest/)：各發行版完整指令、鎖定版本、離線安裝
- [CUDA Installation Guide for Linux](https://docs.nvidia.com/cuda/cuda-installation-guide-linux/)：系統需求、編譯器對照、runfile 與 Conda 安裝
- [CUDA Compatibility](https://docs.nvidia.com/deploy/cuda-compatibility/)：CUDA 版本需要的最低驅動版本
