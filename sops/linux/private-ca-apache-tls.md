---
title: 建立內部私有 CA 與 Apache TLS
description: 在 RHEL 9 家族主機建立單層內部私有 Root CA，簽發含 SAN 的伺服器憑證並套用至 Apache mod_ssl，以及在 RHEL 與 Windows 用戶端匯入信任。
status: draft
appliesTo: [RHEL 9, Rocky Linux 9, AlmaLinux 9, Apache httpd 2.4, OpenSSL 3]
updated: 2026-12-24
source:
  - title: RHEL 9 Creating and managing TLS keys and certificates
    url: https://docs.redhat.com/en/documentation/red_hat_enterprise_linux/9/html/securing_networks/creating-and-managing-tls-keys-and-certificates_securing-networks
  - title: RHEL 9 Using shared system certificates
    url: https://docs.redhat.com/en/documentation/red_hat_enterprise_linux/9/html/securing_networks/using-shared-system-certificates_securing-networks
  - title: Apache HTTP Server 2.4 mod_ssl
    url: https://httpd.apache.org/docs/2.4/mod/mod_ssl.html
  - title: Microsoft Learn certutil
    url: https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/certutil
tags: [linux, rhel, tls, openssl, apache]
---

這份 SOP 建立單層內部私有 Root CA、簽發伺服器憑證並設定 Apache `mod_ssl`。自簽私有 CA **僅適合內部管理介面或內網服務**；對外公開網站請使用 Let's Encrypt 或公開信任的 CA。

## 適用範圍

- **適用**：RHEL 9 家族主機上的內部 Apache HTTP Server，需要 HTTPS 且用戶端為受管理的內部主機。
- **不適用**：對外公開服務（訪客瀏覽器不會信任私有 CA），或需要多層中繼 CA 與 CRL／OCSP 撤銷機制的企業 PKI。
- **變更內容**：安裝 `httpd` 與 `mod_ssl`，產生私有 CA 與伺服器金鑰／憑證，新增 Apache TLS VirtualHost 設定，開啟防火牆 `https` 服務。
- **所需權限**：伺服器與 RHEL 用戶端需 `root` 或 `sudo`；Windows 用戶端需系統管理員權限。
- **服務影響**：`systemctl reload httpd` 不會中斷現有連線；若原本已有佔用 443 埠的設定檔，載入前需先用 `httpd -t` 排除衝突。

## 事前準備

1. 確認主機時間同步正常（見 [設定 chrony 時間同步](./chrony.md)），否則憑證效期驗證會失敗。
2. 確認網域名稱已可正確解析至本機 IP（見 [架設 BIND 內部 DNS 伺服器](./bind-dns.md)）。
3. 設定變數，把範例名稱換成實際環境的值：

```bash
export CA_DIR="/etc/pki/internal-ca"
export DOMAIN="app.example.com"
export ORG_NAME="Example Org"
export DOC_ROOT="/var/www/html"
```

## 執行步驟

### 1. 安裝套件並建立目錄

```bash
dnf install -y httpd mod_ssl openssl
mkdir -p "${CA_DIR}/private" "${CA_DIR}/certs" "${CA_DIR}/state"
chmod 700 "${CA_DIR}/private"
```

### 2. 建立私有 Root CA 金鑰與根憑證

> [!IMPORTANT]
> 根憑證私鑰（`root-ca.key`）必須以 AES-256 加密並妥善離線保管；執行時會互動要求設定保護密碼，不要將密碼寫進指令或腳本。

```bash
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:4096 -aes-256-cbc \
  -out "${CA_DIR}/private/root-ca.key"
chmod 600 "${CA_DIR}/private/root-ca.key"
```

準備 Root CA 的 X.509v3 擴充設定（必須包含 `CA:TRUE` 與 `keyCertSign`）並簽發自簽根憑證：

```bash
cat <<EOF > "${CA_DIR}/state/root-ca.ext"
[internal_root_ca]
basicConstraints = critical,CA:TRUE,pathlen:0
keyUsage = critical,keyCertSign,cRLSign
subjectKeyIdentifier = hash
EOF

openssl req -x509 -new -sha256 -days 3650 \
  -key "${CA_DIR}/private/root-ca.key" \
  -subj "/C=TW/O=${ORG_NAME}/CN=${ORG_NAME} Internal Root CA" \
  -config <(cat /etc/pki/tls/openssl.cnf "${CA_DIR}/state/root-ca.ext") \
  -extensions internal_root_ca \
  -out "${CA_DIR}/certs/root-ca.crt"
```

### 3. 產生伺服器私鑰、CSR 與含 SAN 的伺服器憑證

> [!NOTE]
> 伺服器私鑰不設密碼以便 `httpd` 能非互動重啟，但權限必須嚴格限制為 `0600`（`root:root`）。現代瀏覽器會忽略 CN，只認 **SAN（`subjectAltName`）**，且 `openssl x509 -req` 預設不會複製 CSR 擴充欄位，必須明確透過 `-extfile` 寫入。

```bash
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 \
  -out "/etc/pki/tls/private/${DOMAIN}.key"
chmod 600 "/etc/pki/tls/private/${DOMAIN}.key"

openssl req -new -sha256 \
  -key "/etc/pki/tls/private/${DOMAIN}.key" \
  -subj "/C=TW/O=${ORG_NAME}/CN=${DOMAIN}" \
  -out "${CA_DIR}/state/${DOMAIN}.csr"

cat <<EOF > "${CA_DIR}/state/${DOMAIN}.ext"
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature,keyEncipherment
extendedKeyUsage = serverAuth
subjectAltName = DNS:${DOMAIN}
EOF

openssl x509 -req -sha256 -days 365 \
  -in "${CA_DIR}/state/${DOMAIN}.csr" \
  -CA "${CA_DIR}/certs/root-ca.crt" \
  -CAkey "${CA_DIR}/private/root-ca.key" \
  -CAserial "${CA_DIR}/state/root-ca.srl" -CAcreateserial \
  -extfile "${CA_DIR}/state/${DOMAIN}.ext" \
  -out "/etc/pki/tls/certs/${DOMAIN}.crt"

restorecon -Rv /etc/pki/tls/private /etc/pki/tls/certs
```

### 4. 設定 Apache TLS VirtualHost

> [!NOTE]
> `SSLCertificateChainFile` 自 Apache 2.4.8 起已過時；單層私有 Root CA 也不應把根憑證放進伺服器憑證鏈（若有中繼 CA，才將葉憑證與中繼憑證依「葉 → 中繼」順序合併於 `SSLCertificateFile`）。此處僅啟用 TLS 1.2 與 1.3，加密套件沿用 RHEL 9 系統加密原則。

```bash
cat <<EOF > "/etc/httpd/conf.d/${DOMAIN}.conf"
<VirtualHost *:80>
    ServerName ${DOMAIN}
    Redirect permanent / https://${DOMAIN}/
</VirtualHost>

<VirtualHost *:443>
    ServerName ${DOMAIN}
    DocumentRoot ${DOC_ROOT}

    SSLEngine on
    SSLProtocol -all +TLSv1.2 +TLSv1.3
    SSLCertificateFile /etc/pki/tls/certs/${DOMAIN}.crt
    SSLCertificateKeyFile /etc/pki/tls/private/${DOMAIN}.key
</VirtualHost>
EOF
```

全新安裝 `mod_ssl` 後，預設 `/etc/httpd/conf.d/ssl.conf` 會指向尚未產生的 `localhost.crt`，直接跑 `httpd -t` 會失敗。先執行 `httpd-init.service` 產生預設檔案，再驗證語法：

```bash
systemctl start httpd-init.service
httpd -t
```

預期結果：`httpd -t` 應輸出 `Syntax OK`。

### 5. 開啟防火牆並啟用 httpd

```bash
firewall-cmd --permanent --add-service=http
firewall-cmd --permanent --add-service=https
firewall-cmd --reload
systemctl enable --now httpd
systemctl reload httpd
```

### 6. 在用戶端匯入信任 Root CA

只分發公開憑證 `${CA_DIR}/certs/root-ca.crt`，**絕不分發 `root-ca.key`**。

- **RHEL 9 家族用戶端**：

```bash
cp root-ca.crt /etc/pki/ca-trust/source/anchors/internal-root-ca.crt
update-ca-trust
```

- **Windows 用戶端（以系統管理員開啟命令提示字元）**：

```powershell
certutil -addstore -f "Root" C:\path\to\root-ca.crt
```

> [!NOTE]
> **Firefox 提醒**：Firefox 預設使用獨立的 NSS 憑證庫，不一定自動信任作業系統憑證存放區。若在 Windows／Linux 上使用 Firefox，需於瀏覽器設定手動匯入 `root-ca.crt`，或於企業原則啟用 `ImportEnterpriseRoots`。

## 驗證

1. 確認憑證擴充欄位（SAN、`CA:FALSE`、`serverAuth`）：

```bash
openssl x509 -in "/etc/pki/tls/certs/${DOMAIN}.crt" -noout -text
```

預期結果：`X509v3 Subject Alternative Name` 應包含 `DNS:${DOMAIN}`，`Basic Constraints` 為 `CA:FALSE`，`Extended Key Usage` 包含 `TLS Web Server Authentication`。

2. 確認 TLS 1.2 握手與憑證鏈驗證通過（因伺服器本機尚未信任私有根憑證，須以 `-CAfile` 指定根憑證）：

```bash
openssl s_client -connect "${DOMAIN}:443" -servername "${DOMAIN}" \
  -CAfile "${CA_DIR}/certs/root-ca.crt" -tls1_2 </dev/null
```

預期結果：輸出結尾應顯示 `Verify return code: 0 (ok)`。

> [!NOTE]
> 在 RHEL 9 本機執行 `openssl s_client -tls1_1` 會先被系統加密原則在用戶端拒絕（`no protocols available`），無法真正測到伺服器是否關閉舊協議。若要實測伺服器是否拒絕 TLS 1.0／1.1，請改用 `nmap --script ssl-enum-ciphers -p 443 "${DOMAIN}"`（需安裝 `nmap`），或從不受 RHEL 9 加密原則限制的用戶端測試。

3. 查詢憑證到期日（本篇簽發效期為 365 天；到期前可用原 CSR 或新金鑰重跑步驟 3 的 `openssl x509 -req` 續簽，再執行 `httpd -t && systemctl reload httpd`）：

```bash
openssl x509 -in "/etc/pki/tls/certs/${DOMAIN}.crt" -noout -enddate
```

4. 在已匯入 Root CA 的 RHEL 用戶端檢查信任與連線：

```bash
trust list --filter=ca-anchors | grep -i "${ORG_NAME}"
curl -I "https://${DOMAIN}/"
```

預期結果：`trust list` 應列出該內部 Root CA，`curl` 不加 `-k` 即可取得 HTTP 回應且無憑證錯誤。

## 復原

> [!WARNING]
> 刪除 `${CA_DIR}` 會一併移除 Root CA 私鑰；**這個 CA 簽過的其他憑證都將無法再續簽**。若仍有其他服務使用此 CA，請只移除 Apache 設定與該站台憑證，保留 `${CA_DIR}`。

移除 Apache 設定、憑證、私有 CA 目錄與防火牆規則：

```bash
rm -f "/etc/httpd/conf.d/${DOMAIN}.conf"
rm -f "/etc/pki/tls/certs/${DOMAIN}.crt" "/etc/pki/tls/private/${DOMAIN}.key"
rm -rf "${CA_DIR}"
httpd -t && systemctl reload httpd
firewall-cmd --permanent --remove-service=http
firewall-cmd --permanent --remove-service=https
firewall-cmd --reload
```

若 `httpd` 是本次全新安裝且不再使用，可接著停用服務：`systemctl disable --now httpd`。

- **RHEL 用戶端**：刪除 `/etc/pki/ca-trust/source/anchors/internal-root-ca.crt` 後重新執行 `update-ca-trust`。
- **Windows 用戶端**：以系統管理員執行 `certutil -delstore "Root" "<Root CA 憑證序號或 CN>"`。

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| 瀏覽器顯示 `ERR_CERT_COMMON_NAME_INVALID` | 伺服器憑證缺少 `subjectAltName` 或 SAN 網域與網址不符，重新簽發並確認 `-extfile` 有帶入 |
| `httpd` 無法啟動且報 `Permission denied` 讀取金鑰 | 確認 `/etc/pki/tls/private/${DOMAIN}.key` 權限為 `0600`（`root:root`），並執行 `restorecon -Rv /etc/pki/tls` 修正 SELinux 脈絡 |
| `curl` 仍報 `unable to get local issuer certificate` | 確認 Root CA 憑證含 `CA:TRUE`，且用戶端已執行 `update-ca-trust` |
| 用戶端使用 Firefox 仍顯示不信任 | Firefox 使用獨立憑證庫，請於瀏覽器憑證管理員匯入 `root-ca.crt` 或啟用企業根憑證政策 |
