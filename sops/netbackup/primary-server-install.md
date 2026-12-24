---
title: 在 RHEL 安裝 NetBackup 11.3 Primary Server
description: 依 Cohesity NetBackup 11.3 Installation Guide 與 Network Ports Reference Guide 在 RHEL 完成主機名稱、服務帳號、系統限制、防火牆連接埠、安裝與 Catalog 備份規劃。
status: draft
appliesTo: [NetBackup 11.3, Red Hat Enterprise Linux (依 11.3 SCL)]
updated: 2026-12-24
source:
  - title: NetBackup 11.3 Installation Guide
    url: https://docs.cohesity.com/docs/netbackup/11.3/27801100-174078332-0
  - title: NetBackup 11.3 Network Ports Reference Guide
    url: https://docs.cohesity.com/docs/netbackup/11.3/80731497-174078359-0
tags: [netbackup, cohesity, linux, rhel, backup]
---

NetBackup 11.3 Primary Server（舊稱 Master Server）負責統籌政策、排程、憑證核發與存放整個備份網域的 Catalog 資料庫。**不可為了圖方便而直接關閉防火牆或 SELinux**，應依官方 *Network Ports Reference Guide* 僅開啟必要的 TCP 連接埠。

## 適用範圍

- **適用**：全新安裝 NetBackup 11.3 Primary Server 於官方軟體相容清單（SCL）支援的 RHEL 主機。
- **不適用**：既有舊版 NetBackup 升級（須依 *NetBackup Upgrade Guide*）或高可用叢集版 Primary Server（須確保所有叢集節點本地服務帳號 UID 一致）。
- **變更內容**：設定主機名稱解析、建立 Web 與資料庫非 root 服務帳號、調整系統資源上限、於 `firewalld` 開放必要 TCP 連接埠、執行官方安裝程式與建立 Catalog 備份。
- **所需權限**：RHEL `root` 權限。
- **服務影響**：全新安裝不影響既有服務；官方明載安裝前須先移除同一主機上的其他廠商備份軟體，避免衝突。

## 事前準備

1. **確認相容性與必要工具**：依 Cohesity SORT 與 NetBackup 11.3 SCL 確認 RHEL 版本、記憶體與磁碟空間（Catalog 隨備份檔數與保留期持續成長，`/usr/openv` 所在檔案系統須預留充裕空間）；確認 `gzip` 與 `gunzip` 已安裝且在 `root` 的 `PATH` 內。
2. **確認主機名稱解析**：設定本機固定 IP（例如 `192.0.2.60`）與完整網域名稱（例如 `nbu-primary.example.com`），確認 DNS 正反解或 `/etc/hosts` 可正確解析，且所有後續要加入的 Media Server 與 Client 皆能解析此主機名稱（NetBackup 憑證與主機識別依賴正確的主機名稱解析）。
3. **下載 ESD 映像與授權檔**：自 `my.cohesity.com` 下載 NetBackup 11.3 Linux ESD 安裝包並備妥有效授權檔。
4. **確認系統資源限制（`ulimit`）**：依 *NetBackup Backup Planning and Performance Tuning Guide* 與 SORT 檢查檔案描述元（`ulimit -n`）等核心／PAM 限制（`/etc/security/limits.conf`），避免高併發備份或內部 PostgreSQL 資料庫觸頂。

## 執行步驟

### 1. 建立 Web Services 帳號與非 root 服務帳號

> [!IMPORTANT]
> **務必妥善記錄 `nbwebsvc`、專用服務帳號與 `nbwebgrp` 的帳號與群組屬性。** 官方安裝指南（*Installing NetBackup primary server software on Linux*）明載：
> - 內建 Web Services 預設使用本機低權限帳號 `nbwebsvc`（群組 `nbwebgrp`，名稱限 20 字元內）；日後執行 Catalog 災難還原時需要相符的帳號設定。
> - 安裝程式會要求指定**服務帳號（Service User）**：**不可使用 `root`**、**不應使用 `nbwebsvc`**，且 **`nbwebgrp` 必須為該服務帳號的次要群組（secondary group）**（安裝過程會將 `/usr/openv` 擁有者改為此服務帳號）。
> - **`DATABASE_USER` 不可為 `root`，也不可具備 `sudo` 權限**；當服務帳號不為 `root`（且不具 `sudo` 權限）時，可於 `NBInstallAnswer.conf` 指定 `DATABASE_USER = SAME_AS_SERVICE_USER`，或另建獨立非 root 無 `sudo` 帳號。

以 `nbservice` 作為專用服務帳號為例（請替換為環境命名規範）：

```bash
groupadd nbwebgrp
useradd -g nbwebgrp -c "NetBackup Web Services account" -d /usr/openv/wmc nbwebsvc
useradd -G nbwebgrp -c "NetBackup service user" nbservice
```

### 2. 僅開啟必要防火牆連接埠（勿關閉防火牆與 SELinux）

依 *NetBackup 11.3 Network Ports Reference Guide*（見官方 [NetBackup primary server ports](https://docs.cohesity.com/docs/netbackup/11.3/80731497-174078359-0/v124789571-174078359) 與 [NetBackup media server ports](https://docs.cohesity.com/docs/netbackup/11.3/80731497-174078359-0/v124789605-174078359)），在 `firewalld` 開放 Primary Server 基本必要 TCP 連接埠：

- **必開連接埠**：
  - `1556/tcp`：`VERITAS_PBX`（Private Branch Exchange，核心通訊必開）
  - `443/tcp`：`NBWMC`（NetBackup Web UI 管理介面 HTTPS）
- **有需要才開（選用）**：
  - `13724/tcp`：`VNETD`（依官方註腳，僅在啟用 **Resilient Network** 或與 **NetBackup 8.0（含）以前舊版**相容通訊時需要）
  - （註：官方埠表中 `NBWMC 5637` 僅供 7.7.x–8.1.2 且設定雲端儲存的舊版 Media Server 使用，全新 11.3 環境**不需要**開啟 `5637`。）

```bash
firewall-cmd --permanent --add-port=1556/tcp
firewall-cmd --permanent --add-port=443/tcp
firewall-cmd --reload
```

若環境有使用 Resilient Network 或需對 NetBackup 8.0（含）以前版本相容通訊，再加開 `13724/tcp`：

```bash
firewall-cmd --permanent --add-port=13724/tcp
firewall-cmd --reload
```

### 3. 解壓縮並執行 NetBackup 11.3 安裝程式

1. 解壓縮下載的 NetBackup 11.3 Linux 伺服器安裝包，切換至解壓縮後的安裝目錄，以 `root` 執行安裝腳本：

```bash
./install
```

2. 依互動精靈逐一回答關鍵提示（若預先撰寫 `/tmp/NBInstallAnswer.conf`，亦可指定 `MACHINE_ROLE=PRIMARY`、`SERVICE_USER`、`DATABASE_USER`、`WEBSVC_USER`、`WEBSVC_GROUP`、`LICENSE` 等參數）：
   - **是否為 Primary Server**（`Is this host a primary server? [y/n] (y)`）：輸入 `y`。
   - **是否正在執行災難復原**（`Are you currently performing a disaster recovery of a primary server? [y/n] (n)`）：全新安裝選預設 `n`。
   - **服務帳號**：輸入步驟 1 建立的非 root 專用服務帳號（例如 `nbservice`，非 `nbwebsvc` 且以 `nbwebgrp` 為次要群組）。
   - **授權檔路徑**：依提示提供已下載的授權檔完整路徑（例如 `/usr/openv/slic.slf`；若尚未取得正式授權亦可選用 60 天評估授權）。
   - **伺服器名稱**：確認設定的 Primary Server 名稱（FQDN／主機名稱，並確認其為 primary server）。
   - 確認無連接埠衝突並等待所有服務安裝與啟動完成（安裝歷程記錄於 `/usr/openv/pack/install.history`）。

### 4. 設定定期 Catalog 備份（上線前必做）

> [!WARNING]
> Catalog 內含所有備份政策、映像檔中繼資料與憑證資訊。官方明載：執行 Catalog 備份時 Primary Server 本身即為用戶端；若透過 Media Server 執行 Catalog 備份，**該 Media Server 的 NetBackup 版本必須與 Primary Server 完全相同**。

1. 以瀏覽器開啟 `https://nbu-primary.example.com/webui` 登入 NetBackup Web UI。
2. 依精靈建立 **NBU-Catalog** 備份政策（指定目標儲存單元、定期排程、災難復原套件 DR Package 的異地保存路徑與加密密碼）。
3. 手動執行一次完整 Catalog 備份並確認成功，將產出的 DR 檔案安全存放在 Primary Server 之外的獨立位置。

## 驗證

1. 檢查安裝歷程與服務啟動狀態：

```bash
cat /usr/openv/pack/install.history
/usr/openv/netbackup/bin/bpps -x
```

預期結果：安裝歷程顯示 NetBackup 11.3 安裝完成，`bpps -x` 列出 PBX、`vnetd`、`nbwmc` 等核心服務皆為運行中。

2. 確認防火牆規則已放行指定連接埠，且可由管理工作站透過瀏覽器正常開啟 `https://nbu-primary.example.com/webui`。
3. 確認首次 Catalog 備份在 Activity Monitor 顯示完成（Status 0）並已產出異地 DR 檔案。

## 復原

若安裝未完成或需於上線前完整移除：

1. 確認沒有正式備份資料需要保留，停止 NetBackup 服務並依 *NetBackup 11.3 Installation Guide* 的 Linux 解除安裝程序移除 NetBackup 與 PBX 套件。
2. 移除步驟 2 新增的 `firewalld` 規則並重載（若有加開 `13724/tcp` 亦一併移除）：

```bash
firewall-cmd --permanent --remove-port=1556/tcp
firewall-cmd --permanent --remove-port=443/tcp
firewall-cmd --reload
```

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| 安裝腳本一開始就失敗或報缺少解壓工具 | 確認 `gzip` 與 `gunzip` 已安裝且位於 `root` 的 `PATH` 中，且無其他廠商備份軟體殘留 |
| Web UI（443）或用戶端無法連線至 Primary Server | 檢查 `firewall-cmd --list-ports` 是否已開放 `1556/tcp`、`443/tcp`（有 Resilient Network 或 8.0（含）以前舊版需求時再查 `13724/tcp`），以及主機名稱 DNS 正反解是否一致 |
| Catalog 備份透過 Media Server 失敗 | 確認該 Media Server 的 NetBackup 版本與 Primary Server 完全相同 |
| 安裝中途提示服務帳號或資料庫帳號權限錯誤 | 確認服務帳號不為 `root` 與 `nbwebsvc` 且以 `nbwebgrp` 為次要群組，且 `DATABASE_USER` 不為 `root` 亦不具 `sudo` 權限 |
