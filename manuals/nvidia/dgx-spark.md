---
title: DGX Spark 首次設定、更新與復原
description: DGX Spark Founders Edition 的首次開機、系統與韌體更新、開不了機的修復、還原出廠，以及兩台以上互連的連接埠對照。
status: draft
appliesTo: [NVIDIA DGX Spark Founders Edition, DGX OS 7.6.0]
updated: 2026-12-24
source:
  - title: NVIDIA DGX Spark User Guide
    url: https://docs.nvidia.com/dgx/dgx-spark/
tags: [nvidia, dgx-spark, dgx-os, gpu, arm64]
---

DGX Spark 是 ARM64 架構的桌上型 AI 主機，跑的是 DGX OS 7 系列，和伺服器版的 [DGX OS 8](./dgx-os.md) 是不同的更新路線。CPU 與 GPU 共用同一份記憶體，這也是它最常讓人誤會的地方。

## 適用版本

| 項目 | 內容 |
| --- | --- |
| 機型 | 更新與還原出廠的步驟只適用 **Founders Edition**。其他品牌的 GB10 機型要用該廠商的映像檔與程序；「開不了機」的修復則兩者通用。 |
| 目前軟體 | DGX OS 7.6.0、GPU 驅動 580.178.04、CUDA Toolkit 13.0.3 |
| 電源 | 必須用隨附的 240 W 變壓器。換別的可能降速、開不了機或突然關機。 |
| 環境 | 5 到 30°C，水平放置，前後通風口淨空 |

## 安裝

### 首次開機

> [!IMPORTANT]
> 一接上電源就會開機。先接好螢幕、鍵盤、滑鼠和網路線，最後才接電源。

選一種方式完成設定，之後兩種都能用：

- **接螢幕**：依畫面操作。USB-C 沒有畫面時改用 HDMI。
- **透過網路**：用另一台電腦連上 Spark 的 Wi-Fi 熱點，名稱與密碼印在快速入門卡的貼紙上，再由瀏覽器完成設定。

精靈會依序設定語言、時區、使用者帳號與網路，接著下載並安裝軟體，中間可能重新開機好幾次。

> [!CAUTION]
> 開始下載更新後，不要關機或重新開機，中斷可能損壞系統。

要用穩定的網路，不要用飯店 Wi-Fi 或手機熱點。用網路方式設定時，Spark 加入 Wi-Fi 後熱點會消失。如果電腦找不到它，常見原因是無線網路開了裝置隔離，或公司網路擋掉 mDNS，這時就得接螢幕和鍵盤繼續。

### 確認狀態

```bash
cat /etc/dgx-release
nvidia-smi
```

`nvidia-smi` 的記憶體欄位顯示 `Not Supported` 是正常的，因為沒有獨立的顯示記憶體。

### 兩台以上互連

背面有兩個 QSFP 埠，每個上限 200 Gb/s，只支援乙太網路。每個埠在 Linux 會出現**兩個**網路介面，兩個都要設定才能用到完整頻寬：

| 埠（從背面看） | 乙太網路介面 | RoCE 裝置 |
| --- | --- | --- |
| 左（靠近 RJ-45） | `enp1s0f0np0`、`enP2p1s0f0np0` | `rocep1s0f0`、`roceP2p1s0f0` |
| 右 | `enp1s0f1np1`、`enP2p1s0f1np1` | `rocep1s0f1`、`roceP2p1s0f1` |

用這個指令看哪些介面已連線：

```bash
ibdev2netdev
```

插線時拉環朝上，插不順就停下來檢查方向，不要硬推。最省事的設定方式是 NVIDIA Sync 的 Cluster Assistant，它會設定網路和 SSH 並檢查速度：直接用線互連最多 3 台，經由交換器最多 4 台。

## 維護

### 更新系統與韌體

原廠建議用 **DGX Dashboard** 更新，它會一起處理套件、驅動和韌體。更新前先備份、接穩電源並關閉程式。

Dashboard 不能用時，才手動執行：

```bash
sudo apt update
sudo apt dist-upgrade
sudo fwupdmgr refresh
sudo fwupdmgr upgrade
sudo reboot
```

要用 `dist-upgrade`，不要用 `apt upgrade`。後者可能只升級一半，造成開不了機。

### 開不了機：先試舊核心

這個方法不會清除 SSD。

1. 關機，重新開機時同時按住 `Shift` 和 `Insert`，進入 GRUB 選單。
2. 選 `Advanced options for DGX OS GNU/Linux`，再選較舊的核心。需要 root shell 就選該核心的 recovery mode。
3. 以 root 完成沒做完的升級：

```bash
dpkg --configure -a
apt update
apt -f install
apt dist-upgrade
reboot
```

initramfs 損壞時，改成重建：

```bash
dpkg --configure -a
update-initramfs -u -k all
update-grub
reboot
```

進不了 GRUB 的話，用 ARM64 版 Ubuntu Desktop 的 USB 開機，選 **Try Ubuntu**，掛載 `/dev/nvme0n1p2` 先把檔案備份出來。chroot 修復步驟見原文 System Repair。

### 還原出廠

> [!CAUTION]
> 會清除整顆內建 SSD。先試上一節的修復，並確認資料已備份。

1. 從 NVIDIA 下載復原映像（`tar.gz`），解壓縮後用裡面的程式製作 USB。隨身碟至少 16 GB，內容會被清除：
   - Windows：`CreateUSBKey.cmd`
   - Linux：`CreateUSBKey.sh`
   - macOS：`CreateUSBKeyMacOS.sh`
2. 拔掉其他外接儲存裝置，接上 USB 隨身碟和**有線 USB 鍵盤**。
3. 開機後立刻按住 `Esc` 或 `Del` 進入 UEFI，在 Save & Exit 頁選 Restore Defaults，再選 Save Changes and Reset。
4. 重新開機時再次進入 UEFI，在 Boot Override 選 USB。
5. 選 `[START RECOVERY]`，完成後按 Enter 重新開機。

選了 USB 卻還是進入原本的系統時，到 Security → Secure Boot 暫時停用再試。復原完成後會自動重新啟用。

## 常見問題

| 現象 | 說明與處理 |
| --- | --- |
| 記憶體明明夠，程式卻說不足 | CPU 和 GPU 共用記憶體，檔案快取也算在內。除錯時可以清快取再重啟程式：`sudo sh -c 'sync; echo 3 > /proc/sys/vm/drop_caches'` |
| GPU 變慢，想知道是不是過熱 | 在變慢的當下執行 `nvidia-smi -q -d PERFORMANCE`，看 SW／HW Thermal Slowdown 是否為 Active。 |
| 自己裝的 `nvidia-dkms-*` 驅動無法載入 | Secure Boot 預設開啟，而這些模組沒有簽章。改裝對應核心的 `linux-modules-nvidia` 簽章套件。 |
| HDMI 螢幕久置後叫不醒 | 已知問題，按螢幕上的實體按鍵。 |
| SSD 被 TCG 密碼鎖住 | 可以用 SSD 標籤上的 PSID 重設，但會清除全部資料。步驟見原文 System Recovery。 |

## 原廠文件

- [DGX Spark User Guide](https://docs.nvidia.com/dgx/dgx-spark/)
- [First Boot](https://docs.nvidia.com/dgx/dgx-spark/first-boot.html)、[OS and Component Update](https://docs.nvidia.com/dgx/dgx-spark/os-and-component-update.html)
- [System Repair](https://docs.nvidia.com/dgx/dgx-spark/boot-repair.html)、[System Recovery](https://docs.nvidia.com/dgx/dgx-spark/system-recovery.html)
- [ConnectX-7 Networking](https://docs.nvidia.com/dgx/dgx-spark/spark-clustering.html)、[Known Issues](https://docs.nvidia.com/dgx/dgx-spark/known-issues.html)
