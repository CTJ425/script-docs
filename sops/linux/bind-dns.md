---
title: 架設 BIND 內部 DNS 伺服器
description: 在 RHEL 9 家族主機以 named 架設內網遞迴兼內部權威 DNS 伺服器，並以 named-checkconf 與 dig 驗證。
status: draft
appliesTo: [RHEL 9, Rocky Linux 9, AlmaLinux 9, BIND 9]
updated: 2026-12-24
source:
  - title: RHEL 9 Configuring a BIND DNS server
    url: https://docs.redhat.com/en/documentation/red_hat_enterprise_linux/9/html/managing_networking_infrastructure_services/assembly_setting-up-and-configuring-a-bind-dns-server_networking-infrastructure-services
  - title: BIND 9 Configuration Reference (stable)
    url: https://bind9.readthedocs.io/en/stable/reference.html
  - title: BIND 9 Configurations and Zone Files (stable)
    url: https://bind9.readthedocs.io/en/stable/chapter3.html
  - title: RHEL 9 Manually configuring /etc/resolv.conf
    url: https://docs.redhat.com/en/documentation/red_hat_enterprise_linux/9/html/configuring_and_managing_networking/manually-configuring-the-etc-resolv-conf-file_configuring-and-managing-networking
tags: [linux, rhel, dns, bind]
---

這份 SOP 在 RHEL 9 上使用標準 `named` 服務（搭配 SELinux，不用 `named-chroot`）建立一台「內網遞迴＋單一內部權威區域」的 DNS 伺服器，並將查詢與遞迴都限制在內網網段。

## 適用範圍

- **適用**：RHEL 9 家族主機，作為內網環境的主要 DNS（負責解析一個內部網域，並替內網用戶端遞迴查詢外部網域）。
- **不適用**：對外網公開提供服務的權威 DNS（公網權威伺服器應關閉遞迴 `recursion no;` 以防 DNS 放大攻擊），或需要反向區域（PTR）與主從同步（Secondary）的進階架構。
- **變更內容**：安裝 `bind` 與 `bind-utils`，修改 `/etc/named.conf`，於 `/var/named/` 建立區域檔，開啟防火牆 `dns` 服務並啟用 `named.service`。
- **所需權限**：`root` 或具 `sudo` 權限的帳號。
- **服務影響**：全新安裝不影響既有服務；若主機原本有其他程式佔用 TCP/UDP 53，啟動 `named` 會失敗。

## 事前準備

1. 確認本機已設定固定 IP，且時間同步正常（可參考 [設定 chrony 時間同步](./chrony.md)）。
2. 設定變數，把範例網域與位址換成實際環境的值：

```bash
export DNS_IP="192.0.2.10"
export INTERNAL_NET="192.0.2.0/24"
export ZONE_NAME="example.com"
export ZONE_FILE="/var/named/${ZONE_NAME}.zone"
export HOST_WEB_IP="192.0.2.20"
```

3. 確認 `named-chroot` 未啟用（`named` 與 `named-chroot` 不可同時啟用）：

```bash
systemctl is-enabled named-chroot 2>/dev/null || true
```

## 執行步驟

### 1. 安裝 BIND 套件並備份預設設定

```bash
dnf install -y bind bind-utils
cp -a /etc/named.conf /etc/named.conf.bak
```

### 2. 設定 `/etc/named.conf`

> [!WARNING]
> 務必將 `allow-query` 與 `allow-recursion` 限制在 `localhost` 與內網網段，不可對外網設為 `any`，否則會變成開放式遞迴解析器（Open Resolver）。

在 `options` 區塊設定監聽位址與存取控制，並於檔尾宣告內部權威區域（BIND 9 建議使用 `type primary;`，`master` 僅為相容同義詞）：

```bash
cat <<EOF > /etc/named.conf
options {
    listen-on port 53 { 127.0.0.1; ${DNS_IP}; };
    listen-on-v6 port 53 { ::1; };
    directory       "/var/named";
    dump-file       "/var/named/data/cache_dump.db";
    statistics-file "/var/named/data/named_stats.txt";
    memstatistics-file "/var/named/data/named_mem_stats.txt";

    allow-query     { localhost; ${INTERNAL_NET}; };
    recursion yes;
    allow-recursion { localhost; ${INTERNAL_NET}; };

    dnssec-validation auto;
    managed-keys-directory "/var/named/dynamic";
    pid-file "/run/named/named.pid";
    session-keyfile "/run/named/session.key";
    include "/etc/crypto-policies/back-ends/bind.config";
};

logging {
    channel default_debug {
        file "data/named.run";
        severity dynamic;
    };
};

zone "." IN {
    type hint;
    file "named.ca";
};

include "/etc/named.rfc1912.zones";
include "/etc/named.root.key";

zone "${ZONE_NAME}" IN {
    type primary;
    file "${ZONE_NAME}.zone";
    allow-update { none; };
};
EOF
```

### 3. 建立區域檔並設定權限

> [!IMPORTANT]
> 區域檔中凡是寫成完整網域名稱（FQDN）的欄位，**結尾一定要加點（`.`）**。若漏寫結尾點（例如寫成 `web.example.com`），BIND 會自動補上 `$ORIGIN`，變成 `web.example.com.example.com.` 而解析不到預期名稱。另外，SOA 的 `Retry` 應短於 `Refresh`，`$TTL` 不應設為 `10` 秒以免造成查詢負載過高。

將區域檔放在預設目錄 `/var/named/`（可自動套用正確的 SELinux 脈絡 `named_zone_t`），並設為 `root:named`、`0640`：

```bash
cat <<EOF > "${ZONE_FILE}"
\$TTL 1D
@   IN SOA  ns1.${ZONE_NAME}. hostmaster.${ZONE_NAME}. (
            2026122401 ; Serial (YYYYMMDDnn)
            12H        ; Refresh
            15M        ; Retry
            1W         ; Expire
            1H )       ; Negative Cache TTL

@   IN NS   ns1.${ZONE_NAME}.
@   IN A    ${DNS_IP}
ns1 IN A    ${DNS_IP}
web IN A    ${HOST_WEB_IP}
EOF

chown root:named "${ZONE_FILE}"
chmod 640 "${ZONE_FILE}"
restorecon -v "${ZONE_FILE}"
```

### 4. 檢查設定與區域檔語法

```bash
named-checkconf
named-checkzone "${ZONE_NAME}" "${ZONE_FILE}"
```

預期結果：`named-checkconf` 無任何輸出代表語法正確；`named-checkzone` 應回報載入該序號並顯示 `OK`。

### 5. 開啟防火牆並啟動 named

```bash
firewall-cmd --permanent --add-service=dns
firewall-cmd --reload
systemctl enable --now named
```

### 6. 讓用戶端指向此 DNS（選用）

RHEL 9 的 `/etc/resolv.conf` 由 NetworkManager 管理，直接手改會在重啟或續租時被覆寫。請在用戶端（或本機）改用 `nmcli` 指定 DNS（把 `<con-name>` 換成實際連線名稱）：

```bash
nmcli connection modify <con-name> ipv4.dns "${DNS_IP}" ipv4.ignore-auto-dns yes
nmcli connection up <con-name>
```

## 驗證

1. 測試內部權威區域解析：

```bash
dig "@${DNS_IP}" "${ZONE_NAME}" SOA
dig "@${DNS_IP}" "web.${ZONE_NAME}" A
```

預期結果：兩次查詢的 `status` 皆為 `NOERROR`、`flags` 包含 `aa`（權威回應），且 `web.${ZONE_NAME}.` 回傳 `${HOST_WEB_IP}`。

2. 測試內網遞迴解析（需伺服器本身可連外網 DNS）：

```bash
dig "@${DNS_IP}" iana.org A
```

預期結果：`status` 為 `NOERROR`、`flags` 包含 `ra`，且回傳有效的 A 紀錄。

3. 驗證存取限制（從不在 `${INTERNAL_NET}` 範圍內的主機執行）：

```bash
dig "@${DNS_IP}" iana.org A
```

預期結果：應回傳 `status: REFUSED`，確認未對非授權網段開放遞迴查詢。

## 復原

停用服務、關閉防火牆規則、移除自訂區域檔並還原設定：

```bash
systemctl disable --now named
firewall-cmd --permanent --remove-service=dns
firewall-cmd --reload
rm -f "${ZONE_FILE}"
cp -a /etc/named.conf.bak /etc/named.conf
```

若步驟 6 修改過本機或用戶端的 `nmcli` DNS 設定，將 `ipv4.dns` 改回原值並重新 `nmcli connection up <con-name>`。

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| `named` 無法啟動且報權限不足 | 檢查區域檔是否位於 `/var/named/`、權限為 `root:named` `0640`，並執行 `restorecon -v /var/named/*` |
| 主機名稱查不到，卻查得到 `host.example.com.example.com.` | 區域檔中完整名稱漏了結尾的點（`.`），修正後將 SOA Serial 加 1 並執行 `systemctl reload named` |
| 用戶端查得到內部網域，但查不到外部網域 | 確認 `allow-recursion` 包含用戶端網段，且 DNS 主機對外 UDP/TCP 53 暢通 |
| 同時安裝了 `bind-chroot` | 只能啟用 `named.service` 或 `named-chroot.service` 其中之一；確認另一個處於 `disabled` 與 `inactive` |
