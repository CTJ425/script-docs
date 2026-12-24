---
title: Veeam Backup & Replication 9.5 安裝與 Linux 備份存放庫設定
description: 歷史紀錄：在 Windows Server 2012 R2 安裝 Veeam Backup & Replication 9.5，並以 SSH 與 Perl 設定 Linux 備份存放庫（Backup Repository）。
status: deprecated
appliesTo: [Veeam Backup & Replication 9.5, Windows Server 2012 R2, CentOS 7]
updated: 2026-12-24
source:
  - title: Veeam Product Lifecycle
    url: https://www.veeam.com/product-lifecycle.html
  - title: Veeam 9.5 Installing Veeam Backup & Replication（Archived）
    url: https://helpcenter.veeam.com/archive/backup/95/vsphere/install_vbr.html
  - title: Veeam 9.5 System Requirements（Archived）
    url: https://helpcenter.veeam.com/archive/backup/95/vsphere/system_requirements.html
  - title: Veeam 9.5 Adding Linux Servers（Archived）
    url: https://helpcenter.veeam.com/archive/backup/95/vsphere/add_linux_server.html
  - title: Veeam Backup & Replication Current User Guide（現行版本替代文件）
    url: https://helpcenter.veeam.com/docs/vbr/userguide/overview.html
  - title: Veeam Current Linux Server（現行版本替代文件）
    url: https://helpcenter.veeam.com/docs/vbr/userguide/linux_server.html
tags: [veeam, backup, windows, linux]
---

> [!WARNING]
> 本頁為約 2017 年實驗環境的歷史紀錄。Veeam Backup & Replication 9.5 與 Windows Server 2012 R2（延伸支援於 2023-10-10 結束）均已停止支援。現行環境請參考 [Veeam Backup & Replication User Guide](https://helpcenter.veeam.com/docs/vbr/userguide/overview.html) 與 [Linux Server](https://helpcenter.veeam.com/docs/vbr/userguide/linux_server.html)。

這份紀錄記錄在 Windows Server 2012 R2（`veeam95`，`192.0.2.235`）安裝 Veeam Backup & Replication 9.5，並將一台 Linux 主機（`192.0.2.230`）加入為 **Linux 備份存放庫（Backup Repository）**。注意正確名詞是「備份存放庫（Repository）」，而非「複寫伺服器（Replication Server）」。

## 適用範圍

- **適用**：Windows Server 2012 R2 安裝 Veeam Backup & Replication 9.5，搭配 Linux 主機作為本機磁碟型備份存放庫。
- **不適用**：Veeam v12／v13 現行環境（新版支援 Hardened Repository、單次憑證與新版架構），或透過 NFS 掛載外部共享給所有網段寫入的不安全做法。
- **變更內容**：於 Windows 主機安裝 Veeam 9.5 與其相依元件，於 Linux 主機安裝 SSH／Perl 與備份目錄，並在 Veeam 註冊為 Linux Backup Repository。
- **所需權限**：Windows 主機需本機系統管理員權限；Linux 主機需 `root` 或具 `sudo` 權限的帳號。
- **服務影響**：全新安裝不影響既有服務。

## 事前準備

1. 準備 Veeam Backup & Replication 9.5 安裝媒體（ISO），並決定是否要安裝授權檔（若未提供 License，會以 Free 版運作，排程備份等進階功能會受限）。
2. 若要指定既有外部 SQL Server 存放組態資料庫（而非安裝程式內建的 SQL Express），先建立專屬的 SQL 資料庫與最小權限帳號（**正式環境避免直接使用 `sa`**）。
3. 確認 Linux 主機（`192.0.2.230`）與 Veeam 主機間 SSH（TCP 22）及 Veeam Data Mover 傳輸埠可互通。

## 執行步驟

### 1. 安裝 Veeam Backup & Replication 9.5（於 `veeam95` 執行）

1. 掛載 Veeam 9.5 ISO 並執行 `Setup.exe`，點選 **Install**（Veeam Backup & Replication）。
2. 接受授權條款，於 **Provide License** 頁匯入 `.lic` 授權檔（實驗環境可留空以 Free 模式繼續）。
3. **Program Features** 與 **System Configuration Check**：若檢查到缺少必要元件（如 .NET／SQL 元件），點選 **Install** 自動補裝後再下一步。
4. **Ready to Install**：如需自訂服務帳戶或指定既有 SQL Server，勾選 **Let me specify different settings**：
   - **Service Account**：指定服務帳戶（建議專用帳戶）。
   - **SQL Server Instance**：選擇內建 SQL Express 或既有 SQL Server 執行個體與認證方式（實驗原稿選 SQL 驗證，正式環境建議改用 Windows 驗證或專用低權限帳號）。
   - **Data Locations** 與 **Port Configuration**：沿用預設值或依容量規劃調整。
5. 確認摘要後點選 **Install**，等待安裝完成並開啟 Veeam Backup & Replication Console。

### 2. 準備 Linux 備份存放庫主機（於 `192.0.2.230` 執行）

> [!NOTE]
> Veeam 9.5 的 **Linux Backup Repository** 是透過 **SSH、Perl 與部署在該主機上的 Veeam Data Mover** 直接存取 Linux 本機目錄，**並不需要設定 NFS 共享**。切勿如舊原稿般在 `/etc/exports` 寫入 `/NFS_Share *(rw)` 對所有主機開放無限制寫入。

依 Veeam 9.5 系統需求，Linux 存放庫需具備 `bash`、SSH、Perl（含 `Data::Dumper` 等模組），且 64 位元系統須支援執行 32 位元程式（詳見官方 KB2007）。於 CentOS 7 安裝必要套件、建立專屬備份目錄並將目錄擁有者改為 Veeam 連線用的存放庫帳號（把 `<repo-user>` 換成實際帳號）：

```bash
yum install -y openssh-server perl perl-Data-Dumper
systemctl enable --now sshd
mkdir -p /var/veeam-repo
chown <repo-user>:<repo-user> /var/veeam-repo
chmod 750 /var/veeam-repo
```

確認防火牆已放行 SSH（TCP 22）及 Veeam Data Mover 預設動態埠範圍（TCP 2500–5000）。

### 3. 在 Veeam Console 新增 Linux Backup Repository

1. 開啟 Veeam Console，切換至 **Backup Infrastructure** → **Backup Repositories**，點選 **Add Repository**。
2. 輸入存放庫名稱（例如 `Linux-Repo-01`），類型選擇 **Linux**。
3. 在 **Server** 頁點選 **Add New** 新增 Linux 主機：
   - 輸入主機 IP（`192.0.2.230`）或 FQDN。
   - 設定 SSH 認證帳號與密碼（或 SSH 金鑰），確認 SSH 連接埠為 `22`。
   - 依精靈完成 SSH 指紋確認與 Veeam 傳輸元件部署。
4. 在 **Repository** 頁輸入路徑 `/var/veeam-repo`，點選 **Populate** 確認系統讀到正確的磁碟容量與可用空間。
5. **Mount Server** 與 **Review** 頁確認無誤後點選 **Apply** → **Finish**。

## 驗證

1. 在 Veeam Console 的 **Backup Infrastructure** → **Backup Repositories** 中，確認新建立的 `Linux-Repo-01` 顯示正常的總容量（Capacity）與可用空間（Free Space），且無連線告警。
2. 於 Linux 主機確認 `sshd` 正常運作且 `/var/veeam-repo` 目錄權限與掛載空間足夠。

## 復原

1. 在 Veeam Console 移除 `Linux-Repo-01`（先確認沒有任何 Backup Job 指向該存放庫），再於 **Managed Servers** 移除對應的 Linux 主機。
2. 於 Linux 主機確認已無需要保留的備份檔後，刪除 `/var/veeam-repo`。
3. 如要移除 Veeam 主程式，於 Windows 的 **控制台** → **程式和功能** 解除安裝 Veeam Backup & Replication 9.5 與其相關元件。

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| 新增 Linux 存放庫時報缺少 Perl 模組或無法啟動 Data Mover | 確認已安裝 `perl` 與 `perl-Data-Dumper`，且 64 位元 Linux 系統具備執行 32 位元程式庫（Veeam 9.5 需求） |
| `Populate` 失敗或無法連線至 Linux 主機 | 確認 `sshd` 已啟動、登入帳號對 `/var/veeam-repo` 具讀寫權限，且防火牆放行 SSH 與 Data Mover 傳輸埠 |
| 安裝完成後無法建立排程備份工作 | 未匯入有效授權檔時 Veeam 9.5 會以 Free 模式運作，需補匯入授權檔才可使用完整排程與進階功能 |
