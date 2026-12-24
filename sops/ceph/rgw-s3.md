---
title: 部署 Ceph RGW 與建立 S3 使用者（cephadm）
description: 在 Ceph Tentacle（cephadm）部署單站台 RGW（含 TLS YAML spec 與選用 ingress VIP）、安全建立 S3 使用者與 quota，並以 S3 用戶端驗證上傳下載雜湊。
status: draft
appliesTo: [Ceph Tentacle 20.2, cephadm]
updated: 2026-12-24
source:
  - title: Ceph Tentacle RGW Service (cephadm)
    url: https://docs.ceph.com/en/tentacle/cephadm/services/rgw/
  - title: Ceph Tentacle Object Gateway Admin Guide
    url: https://docs.ceph.com/en/tentacle/radosgw/admin/
  - title: Ceph Tentacle radosgw-admin(8) man page
    url: https://docs.ceph.com/en/tentacle/man/8/radosgw-admin/
  - title: AWS CLI s3 Command Reference
    url: https://docs.aws.amazon.com/cli/latest/reference/s3/index.html
tags: [ceph, rgw, s3, tls, cephadm]
---

Ceph Object Gateway（RGW）提供相容 S3 的物件儲存介面。在 `cephadm` 管理的 Ceph Tentacle 叢集，應使用 `ceph orch apply` 部署 RGW（預設前端為 Beast，取代舊版 civetweb）並以 YAML spec 設定 TLS；本頁涵蓋**單站台**部署、使用者建立與配額設定（不含 multisite）。

## 適用範圍

- **適用**：由 `cephadm` 管理的 Ceph Tentacle 20.2 單站台叢集，部署 RGW 並建立 S3 使用者與配額。
- **不適用**：跨站台 Multisite（realm／zonegroup／zone 抄寫）架構。
- **變更內容**：透過 `cephadm` 部署 RGW 服務（啟用 TLS、選用 HA ingress VIP）、建立 S3 使用者與設定 quota，並執行讀寫雜湊驗證。
- **所需權限**：具備 Ceph 管理金鑰的維運節點或 `cephadm shell`。
- **服務影響**：部署新 RGW 服務不影響既有 RBD／CephFS 服務；**移除 RGW 服務不會自動刪除資料 pool**，而 `radosgw-admin user rm --purge-data` 會永久刪除該使用者的全部物件資料。

## 事前準備

1. 選定要承載 RGW 的節點並加上標籤（例如 `rgw`）：

```bash
ceph orch host label add <host1> rgw
ceph orch host label add <host2> rgw
```

2. 備妥 TLS 私鑰與憑證鏈（PEM 格式，簽發給 S3 網域名稱，若需 virtual-host 模式存取 bucket 應含 `*.s3.example.com` wildcard SAN），並決定對外服務連接埠（未設定時 `cephadm` 部署的 `radosgw` **預設監聽連接埠為 `80`**）。
3. **（選用）** 若要使用 HA ingress VIP，另預留 1 個未被佔用的虛擬 IP（如 `192.0.2.120/24`）。

## 執行步驟

### 1. 部署 RGW 服務（啟用 TLS）

- **快速測試（HTTP，以下範例指定 `8080`；不指定 `--port` 時預設為 `80`）**：

```bash
ceph orch apply rgw myrgw '--placement=label:rgw count-per-host:1' --port=8080
```

- **正式環境（建議使用 YAML spec 啟用 HTTPS／TLS）**：將私鑰與憑證鏈內容填入 `rgw_frontend_ssl_certificate`（保留換行符號，檔名 `rgw.yaml`；**檔案權限設為 `0600`，用完移除或妥善保存，切勿提交至版本庫**）：

```yaml
service_type: rgw
service_id: myrgw
placement:
  label: rgw
  count_per_host: 1
spec:
  rgw_frontend_port: 8443
  ssl: true
  rgw_frontend_ssl_certificate: |
    -----BEGIN PRIVATE KEY-----
    <在此貼上 TLS 私鑰內容>
    -----END PRIVATE KEY-----
    -----BEGIN CERTIFICATE-----
    <在此貼上 TLS 憑證鏈內容>
    -----END CERTIFICATE-----
```

  （若僅供內部測試需自動產生含 wildcard SAN 的自簽憑證，亦可改設 `ssl: true`、`generate_cert: true`、`wildcard_enabled: true` 並指定 `zonegroup_hostnames: [s3.example.com]`。）

限縮權限、套用規格並確認服務啟動：

```bash
chmod 600 rgw.yaml
ceph orch apply -i rgw.yaml
ceph orch ls --service_name=rgw.myrgw
```

### 2. （選用）部署 Ingress 浮動 VIP（含前端 TLS）

建立 `rgw-ingress.yaml`（權限設為 `0600`；由 `cephadm` 自動部署 HAProxy＋keepalived）。**若要讓前端 `443` 支援 HTTPS，必須在 spec 加上 `ssl_cert`**（未設定則前端不會啟用 SSL）。後端 RGW 已啟用 SSL 時，ingress 會自動使用 `ssl` 與 `verify none` 連線後端：

```yaml
service_type: ingress
service_id: rgw.myrgw
placement:
  hosts:
    - <host1>
    - <host2>
    - <host3>
spec:
  backend_service: rgw.myrgw
  virtual_ip: 192.0.2.120/24
  frontend_port: 443
  monitor_port: 1967
  ssl_cert: |
    -----BEGIN CERTIFICATE-----
    <在此貼上 TLS 憑證鏈內容>
    -----END CERTIFICATE-----
    -----BEGIN PRIVATE KEY-----
    <在此貼上 TLS 私鑰內容>
    -----END PRIVATE KEY-----
```

```bash
chmod 600 rgw-ingress.yaml
ceph orch apply -i rgw-ingress.yaml
ceph orch ls --service_name=ingress.rgw.myrgw
```

### 3. 建立 S3 使用者與設定 Quota

> [!WARNING]
> **`radosgw-admin user create` 與 `user info` 會直接把 `access_key` 與 `secret_key` 印在標準輸出（stdout）。** 若直接跑在終端機上，金鑰會留在螢幕緩衝、終端機錄影或操作日誌中；**也切勿把金鑰直接寫在指令列參數裡**（會留在 shell history 與行程列表）。另外官方提醒：輸出 JSON 偶爾含跳脫字元（`\`），匯入用戶端前須留意檢查。

建議使用 `mktemp` 建立受限權限（`0600`）的暫存檔接收輸出，取出金鑰存入密碼管理工具後立刻執行 `rm -f "${USER_JSON}"` 刪除暫存檔（**若在 `cephadm shell` 內執行，該暫存檔位於容器內部，退出前務必先處理完畢並刪除**）：

```bash
umask 077
USER_JSON=$(mktemp)
radosgw-admin user create \
  --uid=appuser \
  --display-name="App S3 User" \
  --email=appuser@example.com > "${USER_JSON}"
```

設定並**啟用**使用者配額（**`quota set` 後必須執行 `quota enable` 才會生效**；查詢時用 `jq` **只輸出配額欄位**，避免把金鑰印到畫面）：

```bash
radosgw-admin quota set --quota-scope=user --uid=appuser --max-size=10G --max-objects=10000
radosgw-admin quota enable --quota-scope=user --uid=appuser
radosgw-admin user info --uid=appuser | jq '{user_quota, bucket_quota}'
```

（若需限制單一 bucket，將 `--quota-scope` 改為 `bucket` 並視需要加上 `--bucket=<bucket_name>`。配額統計為非同步更新，查詢最新用量可執行 `radosgw-admin user stats --uid=appuser --sync-stats`。）

## 驗證

在用戶端透過設定檔（`~/.aws/credentials` 權限 `0600`）或受保護環境變數載入 `access_key` 與 `secret_key`（**不要把金鑰寫在指令列參數**），並以 `aws s3` 測試建 bucket、上傳、下載、比對雜湊與清理（**未部署 ingress 時用 RGW 主機與 `8443`；有部署 ingress 時改用 VIP 對應的網域名稱與 `443`**）：

```bash
# 無 ingress 時範例：https://s3.example.com:8443
# 有 ingress 時範例：https://s3.example.com:443
export S3_ENDPOINT="https://s3.example.com:443"
echo "ceph-rgw-test" > test.txt
sha256sum test.txt

aws --endpoint-url "${S3_ENDPOINT}" s3 mb s3://verify-bucket
aws --endpoint-url "${S3_ENDPOINT}" s3 cp test.txt s3://verify-bucket/test.txt
aws --endpoint-url "${S3_ENDPOINT}" s3 cp s3://verify-bucket/test.txt downloaded.txt
sha256sum downloaded.txt

aws --endpoint-url "${S3_ENDPOINT}" s3 rm s3://verify-bucket/test.txt
aws --endpoint-url "${S3_ENDPOINT}" s3 rb s3://verify-bucket
rm -f test.txt downloaded.txt
```

預期結果：`test.txt` 與 `downloaded.txt` 的 SHA-256 雜湊值完全相同，且暫存測試物件與 bucket 已順利刪除。確認金鑰已存進密碼管理工具後，立刻刪除暫存檔 `${USER_JSON}`，並移除或妥善保管含私鑰的 `rgw.yaml`（與 `rgw-ingress.yaml`）：

```bash
# 確認金鑰已存進密碼管理工具後再執行
rm -f "${USER_JSON}"
```

## 復原

- **移除 S3 使用者**：

> [!CAUTION]
> 加上 `--purge-data` 會**永久清除該使用者的所有 bucket 與物件資料且無法復原**。

```bash
# 僅移除使用者帳號
radosgw-admin user rm --uid=appuser
# 若確定要一併永久刪除該使用者所有物件資料：
radosgw-admin user rm --uid=appuser --purge-data
```

- **移除 RGW（與選用 Ingress）服務**：

```bash
ceph orch rm ingress.rgw.myrgw
ceph orch rm rgw.myrgw
```

> [!NOTE]
> 執行 `ceph orch rm rgw.myrgw` **只會移除 RGW daemon，不會刪除底層的 RGW 資料 pool**（如 `.rgw.root`、`default.rgw.*`）。

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| 認證失敗（`SignatureDoesNotMatch`） | 檢查 `radosgw-admin user create` 輸出的 `secret_key` 是否包含 JSON 跳脫反斜線（`\`），移除跳脫字元或重產金鑰 |
| 設了 quota 但超過限制仍可上傳 | 確認是否忘了執行 `radosgw-admin quota enable`；另因統計為非同步更新，可用 `radosgw-admin user stats --uid=<uid> --sync-stats` 強制更新 |
| `ceph orch apply rgw` 後連不上 `8443`／`443` | 未指定連接埠時 `cephadm` 預設監聽 **80**；檢查 `ceph orch ls --service_name=rgw.myrgw` 與 YAML 的 `rgw_frontend_port` |
| 刪掉 RGW 服務後叢集空間沒釋放 | `ceph orch rm` 不會刪除 RGW 資料 pool；確認完全無需保留物件後才依池刪除流程處理 |
