---
title: 架設 RHEL 9 PXE 與 Kickstart 網路安裝伺服器
description: 依 Red Hat Enterprise Linux 9 官方文件架設 UEFI PXE（HTTP 安裝來源＋Kickstart）伺服器，含 UEFI HTTP Boot 建議、BIOS 選用設定、安全防護與官方範例勘誤。
status: draft
appliesTo: [Red Hat Enterprise Linux 9]
updated: 2026-12-24
source:
  - title: RHEL 9 Interactively installing RHEL over the network
    url: https://docs.redhat.com/en/documentation/red_hat_enterprise_linux/9/html/interactively_installing_rhel_over_the_network/index
  - title: RHEL 9 Automatically installing RHEL (Kickstart)
    url: https://docs.redhat.com/en/documentation/red_hat_enterprise_linux/9/html/automatically_installing_rhel/index
tags: [linux, rhel, pxe, kickstart, dhcp, tftp, httpd]
---

本頁依 Red Hat Enterprise Linux 9 官方文件，說明以 **UEFI PXE＋HTTP 安裝樹＋Kickstart** 建立自動化網路安裝伺服器（並補充 BIOS 選用做法）。**若用戶端韌體支援，Red Hat 亦提供並較推薦使用 UEFI HTTP Boot（見 *Interactively installing RHEL over the network* 第 6 章）**，直接透過 HTTP 傳送開機映像，無須依賴效能較低的 TFTP。

## 適用範圍

- **適用**：隔離部署網段內的 RHEL 9 伺服器，透過 HTTP 提供完整 DVD 安裝樹與 Kickstart 檔，並以 DHCP＋TFTP 支援 UEFI PXE 開機安裝（可選加 BIOS 支援）。
- **不適用**：**已存在其他 DHCP 伺服器的正式網段**（直接啟動 `dhcpd` 會造成 rogue DHCP 干擾全網）。
- **變更內容**：安裝與設定 `httpd`、`tftp-server`、`dhcp-server` 與 `pykickstart`，設定防火牆與 SELinux 標籤，放置安裝樹、開機映像與 Kickstart 檔案。
- **所需權限**：安裝伺服器的 `root` 權限。
- **服務影響**：**誤啟 `dhcpd` 會衝擊同網段所有主機取得 IP**；**自動執行的 Kickstart 會清除目標主機磁碟資料**，因此選單預設項目**不可**設為自動清碟安裝。

## 事前準備

1. **確認部署網段隔離狀態**：

> [!CAUTION]
> **如果同一 L2 網段已經有 DHCP 伺服器，切勿在此伺服器直接啟動 `dhcpd`。** 請改在隔離部署 VLAN 操作，或由既有的 DHCP 伺服器設定 `next-server` 與 `filename` 指向本機。

2. **備妥完整 RHEL 9 DVD ISO**（須自行從 Red Hat 下載；本頁不收錄任何訂閱帳號或密碼）並確認本機固定 IP（範例使用 `192.0.2.2/24`、閘道 `192.0.2.1`、位址池 `192.0.2.100`–`192.0.2.200`）。
3. **安裝必要套件並開放防火牆（勿關閉防火牆與 SELinux）**：

```bash
dnf install -y httpd tftp-server dhcp-server pykickstart

firewall-cmd --permanent --add-service=http
firewall-cmd --permanent --add-service=tftp
firewall-cmd --permanent --add-service=dhcp
firewall-cmd --reload
```

（若使用 HTTPS 提供安裝來源，另裝 `mod_ssl` 並開放 `https` 服務；使用自簽憑證時開機參數須加 `inst.noverifyssl`。）

## 執行步驟

### 1. 建立 HTTP 安裝來源（務必保留 `.treeinfo`）

> [!NOTE]
> Red Hat 官方強調：安裝樹根目錄**必須包含隱藏檔 `.treeinfo`**，否則 `inst.repo=` 無法識別 BaseOS 與 AppStream 套件庫。使用 `cp -r /mnt/rhel9-install/ /var/www/html/` 複製整個目錄可正確連帶複製 `.treeinfo`。

```bash
mkdir -p /mnt/rhel9-install
mount -o loop,ro -t iso9660 /path/to/rhel-9-x86_64-dvd.iso /mnt/rhel9-install
cp -r /mnt/rhel9-install/ /var/www/html/
ls -la /var/www/html/rhel9-install/.treeinfo

restorecon -FvvR /var/www/html
systemctl enable --now httpd
```

### 2. 建立並驗證 Kickstart 檔案（注意安全與清碟限制）

> [!WARNING]
> - **透過 HTTP 提供的 Kickstart 檔案可被同網段任何人直接讀取**；切勿在檔案內寫入明文密碼、訂閱帳號、授權金鑰或機敏憑證。
> - **Kickstart 會清除硬碟資料**，務必使用 `ignoredisk --only-use=<目標磁碟>` 限定只允許操作預期的系統碟（如 `sda`），避免誤清資料碟或 SAN 多路徑磁碟。

1. 產生 SHA-512 加密雜湊密碼（依 Red Hat 官方 `rootpw` 文件；**不要把密碼直接寫進指令列**，改以互動隱藏輸入）——或者直接改用 `rootpw --lock` 搭配 `sshkey` 鎖定本機密碼登入：

```bash
python3 -c 'import crypt,getpass; pw=getpass.getpass(); print(crypt.crypt(pw) if (pw==getpass.getpass("Confirm: ")) else exit())'
```

2. 先建立 `kickstarts` 目錄，再建立 `/var/www/html/kickstarts/rhel9.ks`（以下為完整最小可用版本，請依環境調整語系、時區、目標磁碟與帳號）：

```bash
mkdir -p /var/www/html/kickstarts
```

```text
# 完整最小可用 Kickstart（目標磁碟 sda，會清空 sda）
lang en_US.UTF-8
keyboard --xlayouts='us'
timezone Asia/Taipei --utc
network --bootproto=dhcp --device=link --activate

ignoredisk --only-use=sda
clearpart --all --initlabel --drives=sda
autopart --type=lvm

# 選項 A：使用上一步產生的 SHA-512 雜湊（切勿使用 --plaintext）
rootpw --iscrypted <貼上SHA-512雜湊值>
# 選項 B（建議）：鎖定 root 密碼，改建立具 wheel 群組的管理員帳號與 SSH 公鑰
# rootpw --lock
# user --name=opsadmin --groups=wheel --iscrypted --password=<貼上SHA-512雜湊值>
# sshkey --username=opsadmin "<貼上SSH公鑰>"

selinux --enforcing
url --url="http://192.0.2.2/rhel9-install/"
reboot

%packages
@^minimal-environment
%end
```

（使用選項 B 時，若同時不想為 `opsadmin` 設定密碼，安裝後無密碼的 `wheel` 帳號執行 `sudo` 會要求輸入密碼，需透過主控台或額外設定 `/etc/sudoers.d/` 規則處理；較簡單的做法是為 `opsadmin` 設定獨立的 SHA-512 雜湊密碼並僅允許金鑰登入。）

3. 使用 `pykickstart` 提供的 `ksvalidator` 驗證語法並修復 SELinux 標籤（官方提醒：`ksvalidator` **不驗證** `%pre`、`%post` 與 `%packages` 區塊）：

```bash
ksvalidator -v RHEL9 /var/www/html/kickstarts/rhel9.ks
restorecon -FvvR /var/www/html/kickstarts
```

### 3. 設定 TFTP 伺服器與 UEFI `grub.cfg`（修正官方範例兩處勘誤）

> [!IMPORTANT]
> Red Hat 第 7.5 節官方範例有兩處筆誤，**照貼會失敗**，本頁已修正：
> 1. 官方範例在複製 `images/pxeboot/{vmlinuz,initrd.img}` **之前**就先執行了 `umount`——必須**先完成全部複製再卸載**。
> 2. 官方 DHCP 範例給的是大寫 `redhat/EFI/BOOT/BOOTX64.EFI`，但 TFTP 範例寫成小寫 `/redhat/efi/boot/grub.cfg`——TFTP 區分大小寫，請保持與 `BOOTX64.EFI` 一致的 **`EFI/BOOT/grub.cfg`**（MAC 專屬設定檔名則為小寫，如 `grub.cfg-01-aa-bb-cc-dd-ee-ff`）。

```bash
mkdir -p /var/lib/tftpboot/redhat /var/lib/tftpboot/images/RHEL-9
cp -r /mnt/rhel9-install/EFI /var/lib/tftpboot/redhat/
cp /mnt/rhel9-install/images/pxeboot/{vmlinuz,initrd.img} /var/lib/tftpboot/images/RHEL-9/
umount /mnt/rhel9-install

chmod -R 755 /var/lib/tftpboot/redhat/
restorecon -Rv /var/lib/tftpboot
```

編輯 `/var/lib/tftpboot/redhat/EFI/BOOT/grub.cfg`，**將預設選項（`set default="0"`）設為互動安裝或本機開機，不可把自動清碟的 Kickstart 設為預設**：

```text
set default="0"
set timeout=60

menuentry 'Install RHEL 9 (Interactive)' {
    linuxefi images/RHEL-9/vmlinuz ip=dhcp inst.repo=http://192.0.2.2/rhel9-install/
    initrdefi images/RHEL-9/initrd.img
}

menuentry 'Install RHEL 9 (Kickstart - WIPES sda)' {
    linuxefi images/RHEL-9/vmlinuz ip=dhcp inst.repo=http://192.0.2.2/rhel9-install/ inst.ks=http://192.0.2.2/kickstarts/rhel9.ks
    initrdefi images/RHEL-9/initrd.img
}
```

啟動並啟用 TFTP socket：

```bash
systemctl enable --now tftp.socket
```

### 4. 設定 DHCPv4 伺服器（僅限隔離部署網段）

編輯 `/etc/dhcp/dhcpd.conf`（僅設定 UEFI PXE／BIOS PXE；若要同時啟用 `HTTPClient` UEFI HTTP Boot，請先完成下方「選用：UEFI HTTP Boot」再解除註解）：

```text
option architecture-type code 93 = unsigned integer 16;

subnet 192.0.2.0 netmask 255.255.255.0 {
    option routers 192.0.2.1;
    option domain-name-servers 192.0.2.1;
    range 192.0.2.100 192.0.2.200;

    class "pxeclients" {
        match if substring (option vendor-class-identifier, 0, 9) = "PXEClient";
        next-server 192.0.2.2;
        if option architecture-type = 00:07 {
            filename "redhat/EFI/BOOT/BOOTX64.EFI";
        } else {
            filename "pxelinux/pxelinux.0";
        }
    }

    # 若要啟用 UEFI HTTP Boot，請先完成步驟 5 的 HTTP 開機檔案佈署再取消註解：
    # class "httpclients" {
    #     match if substring (option vendor-class-identifier, 0, 10) = "HTTPClient";
    #     option vendor-class-identifier "HTTPClient";
    #     filename "http://192.0.2.2/redhat/EFI/BOOT/BOOTX64.EFI";
    # }
}
```

啟動前先用 `dhcpd -t` 檢查設定檔語法，通過後再啟動 `dhcpd`：

```bash
dhcpd -t -cf /etc/dhcp/dhcpd.conf
systemctl enable --now dhcpd
```

### 5. （選用）補充 UEFI HTTP Boot 與舊版 BIOS 支援

- **UEFI HTTP Boot**（依 Red Hat 第 6.4 節）：將開機檔複製至 `/var/www/html/redhat/` 並準備其專屬 `grub.cfg` 後，再取消步驟 4 中 `class "httpclients"` 的註解並重啟 `dhcpd`：

```bash
mkdir -p /var/www/html/redhat
mount -o loop,ro -t iso9660 /path/to/rhel-9-x86_64-dvd.iso /mnt/rhel9-install
cp -r /mnt/rhel9-install/images /var/www/html/redhat/
cp -r /mnt/rhel9-install/EFI /var/www/html/redhat/
umount /mnt/rhel9-install
chmod 644 /var/www/html/redhat/EFI/BOOT/grub.cfg
chmod 755 /var/www/html/redhat/EFI/BOOT/BOOTX64.EFI
restorecon -FvvR /var/www/html/redhat
```

  編輯 `/var/www/html/redhat/EFI/BOOT/grub.cfg`，使用 `linuxefi ../../images/pxeboot/vmlinuz inst.repo=http://192.0.2.2/rhel9-install/ quiet` 與 `initrdefi ../../images/pxeboot/initrd.img`（預設項目同樣不可設為自動清碟 Kickstart）。

- **舊版 BIOS 用戶端**（依 Red Hat 第 7.4 節）：從 DVD 的 `AppStream/Packages/syslinux-tftpboot-*.rpm` 以 `rpm2cpio` 解開並將內容放進 `/var/lib/tftpboot/pxelinux/`，同時複製開機映像至 `/var/lib/tftpboot/pxelinux/images/RHEL-9/`：

```bash
mkdir -p /var/lib/tftpboot/pxelinux/images/RHEL-9
mount -o loop,ro -t iso9660 /path/to/rhel-9-x86_64-dvd.iso /mnt/rhel9-install
cp /mnt/rhel9-install/images/pxeboot/{vmlinuz,initrd.img} /var/lib/tftpboot/pxelinux/images/RHEL-9/
umount /mnt/rhel9-install
restorecon -Rv /var/lib/tftpboot/pxelinux
```

  再於 `/var/lib/tftpboot/pxelinux/pxelinux.cfg/default` 建立開機選單（`menu default` 同樣設為互動項目，自動 Kickstart 項目加上 `inst.ks=http://192.0.2.2/kickstarts/rhel9.ks`）。

## 驗證

1. 確認三個服務皆在運行中且防火牆已放行：

```bash
systemctl is-active httpd tftp.socket dhcpd
firewall-cmd --list-services
```

2. 從部署網段確認 HTTP 安裝樹的 `.treeinfo` 與 Kickstart 檔均可正常讀取：

```bash
curl -fsS http://192.0.2.2/rhel9-install/.treeinfo | head -n 5
curl -fsS -o /dev/null -w "%{http_code}\n" http://192.0.2.2/kickstarts/rhel9.ks
```

預期結果：顯示 `.treeinfo` 內容且 Kickstart 回傳 HTTP `200`。

3. 以一台**測試虛擬機**（UEFI 網路開機）確認能顯示 GRUB 選單、預設不會自動清碟，手動選擇 Kickstart 項目後可正常完成安裝。

## 復原

部署作業結束後，建議立刻停用 DHCP 與 TFTP 並刪除含有密碼雜湊的 Kickstart 檔案（**若 `httpd` 原本就在提供其他服務，請勿停用 `httpd` 也不要移除 `http` 防火牆規則**）：

```bash
rm -f /var/www/html/kickstarts/rhel9.ks
systemctl disable --now dhcpd tftp.socket
firewall-cmd --permanent --remove-service=dhcp --remove-service=tftp
firewall-cmd --reload
```

（若本機 `httpd` 僅供本次部署使用，才額外停用 `httpd` 並移除 `http` 規則。已經由 Kickstart 清空並安裝完成的目標主機磁碟資料無法還原。）

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| UEFI PXE 載入 `BOOTX64.EFI` 後出現 `grub>` 提示列沒顯示選單 | 檢查 `grub.cfg` 路徑大小寫是否為 `/var/lib/tftpboot/redhat/EFI/BOOT/grub.cfg`（與 DHCP `filename` 一致），以及檔案權限與 `restorecon` |
| 安裝程式找不到套件庫或 `.treeinfo` | 檢查 `/var/www/html/rhel9-install/.treeinfo` 是否存在，以及 `httpd` 錯誤日誌與 SELinux 標籤（`ls -Z`） |
| 無法讀取 Kickstart 檔案 | 先用 `curl` 測 HTTP 200；確認防火牆已放行 `http` 且 SELinux 標籤正確（勿關閉 SELinux） |
| `ksvalidator` 通過但安裝時 `%post` 或套件區段出錯 | `ksvalidator` 不驗證 `%pre`、`%post` 與 `%packages`，須檢視 Anaconda 安裝日誌排查 |
