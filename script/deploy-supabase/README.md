# Supabase Self-Hosted 自動化部署與配置腳本

> 最後更新：2026-12-22

在 Linux 伺服器／VM 上快速自動化部署與配置 Supabase Self-Hosted (v0.8.0+) 環境的 Shell 腳本。

本腳本自動整合 Supabase 官方最新 setup 腳本，處理環境變數自動帶入、核心帳密安全配置、Docker 容器名稱衝突排除、對外 Port 衝突檢測與同機多專案 Port 智慧偏移，並支援完整 CLI 參數、非互動式（CI/CD）自動化以及選用擴充模組（Compose Overrides）。

---

## 🚀 下載與執行 (Quick Start)

### 互動模式 (預設)

下載至本地後直接執行，依照終端機提示逐步設定：

```bash
curl -fsSL https://raw.githubusercontent.com/CTJ425/script-docs/main/script/deploy-supabase/deploy-supabase.sh -o deploy-supabase.sh \
  && chmod +x deploy-supabase.sh \
  && ./deploy-supabase.sh
```

### 非互動／自動化模式 (CLI 參數)

支援透過參數直接指定配置，適合自動化腳本或 CI/CD 流程：

```bash
# 全預設值一鍵自動安裝 (專案名稱 supabase-app、網域 ivan.lab)
./deploy-supabase.sh --yes

# 自訂專案名稱、網域、啟用 Caddy 反向代理與 RustFS 儲存
./deploy-supabase.sh \
  --name my-supabase \
  --domain myapp.example.com \
  --overrides rustfs,caddy \
  --yes

# 外網部署 (Cloudflare Tunnel)：只放行 REST 與 Storage API
./deploy-supabase.sh \
  --name my-supabase \
  --domain api.example.com \
  --public --public-apis rest,storage \
  --yes
```

---

## 🛠️ 核心功能與特色

1. **雙模式執行（互動提示 / CLI 參數）**：
   - 支援全互動式問答模式，Enter 即可套用智慧預設值。
   - 支援完整 CLI 參數與 `-y, --yes` 非互動模式，輕鬆納入自動化維運流程。

2. **核心帳號密碼安全自訂**：
   - 支援自訂或自動生成高強度隨機密碼（PostgreSQL 資料庫、Studio Dashboard 管理帳號密碼、MinIO/S3 Root 帳號密碼）。
   - 官方腳本同步自動生成安全的 JWT Secret 與 API Key。

3. **同機多專案 Port 智慧偏移與隔離**：
   - **連號次序偏移**：輸入專案號次 $N$（例如第 2 個專案輸入 $1$），全體對外 Port 自動 $+N$。若誤輸入 Port（如 8001），腳本會智慧算回偏移量。
   - **API Gateway HTTP 基準 Port 偏移**：指定 Gateway HTTP 基準 Port（如 8001），其他 Port 依同樣的差值（此例為 +1）一起偏移。
   - **手動個別 Port 輸入**：針對特殊網路架構逐一指定個別服務 Port。

4. **Port 衝突預先檢測**：
   - 執行部署前自動掃描宿主機 Ports（`ss -tuln`），若發現 Gateway、Postgres、Pooler 等 Port 已被佔用即時發出警告或中斷以防衝突。Kong HTTPS Port 僅在啟用 `kong` 模組時納入檢查。

5. **容器名稱衝突排除 (Multi-Tenant Ready)**：
   - 將 `docker-compose.yml` 及相關 Override 設定檔中寫死的容器名稱由 `supabase-<服務>` 改為 `<專案名稱>-<服務>`（例如 `my-supabase-db`）。
   - 同步更新引用這些名稱的 Envoy / Kong 上游位址與 Vector 日誌過濾條件（Realtime 主機名稱維持 `realtime-dev.` 開頭，其後為專案名稱），改名後路由與日誌不會失效。
   - 自動將 Compose `name` 修訂為自訂專案名稱，徹底避免同機多 Supabase 實例時 Docker Compose 的命名衝突。

6. **擴充模組整合 (Docker Compose Overrides)**：
   - 支援官方擴充模組：`rustfs`（高效能 S3 相容儲存，官方推薦）、`caddy` / `nginx`（HTTPS 反向代理，啟用時自動聯動 `https://` 與 `80`/`443` Port 檢查）、`pgbouncer`（PgBouncer 連線池，取代預設 Supavisor）、`logs`（Logflare 日誌增強），以及已標記即將棄用的舊模組 `kong`、`pg15`、`s3`（MinIO）。
   - 啟用模組後會自動補拉取對應映像檔，避免啟動時才下載。

7. **外網部署模式 (`--public`)**：
   - 一次帶入公開到網際網路所需的設定，詳見下方〈外網部署模式〉。
   - 不更動亂數產生、Port 推算與容器改名等核心流程，只在其上疊加設定。

8. **資料庫密碼安全檢查 (所有模式)**：
   - 自訂的 PostgreSQL 密碼若含 URI 保留字元 (`@ : / ? # % [ ]` 或空白) 會直接中止部署，避免 PostgREST 連不上資料庫。

---

## 📋 預設服務 Port 對照表

| 服務名稱 | 腳本內部變數 | 預設對外 Host Port | 說明 |
| :--- | :--- | :--- | :--- |
| **API Gateway (HTTP)** | `API_GW_HTTP_PORT` | `8000` | Supabase API Gateway / Studio Dashboard / REST API 統一入口 |
| **Kong HTTPS** | `KONG_HTTPS_PORT` | `8443` | Kong SSL 入口（僅啟用 `kong` 模組時有效） |
| **PostgreSQL (Direct)** | `POSTGRES_PORT` | `5432` | 資料庫主服務直連 Port |
| **Supavisor Pooler** | `POOLER_PORT` | `6543` | 連線池 Transaction 代理 Port |

> [!NOTE]
> 在 Supabase v0.8.0+ 架構中，Studio Dashboard 整合於 API Gateway (Port 8000) 背後統一路由，無須額外開放獨立 Port。

---

## 🌐 外網部署模式 (Cloudflare Tunnel)

以 `--public` 或互動模式回答「是否部署於外網」為 `y` 啟用。適用於透過 Cloudflare Tunnel 等反向代理，把 Supabase API 公開到網際網路的情境。

| 項目 | 外網模式行為 |
| :--- | :--- |
| 通訊協定 / 反向代理 | 未指定時預設 `https` 與反向代理 `y`，對外 URL 不帶 Gateway Port |
| 使用者註冊 | `DISABLE_SIGNUP=true`（同時擋下 OAuth 首次登入）；需要開放時加 `--allow-signup` |
| 其他 Auth 設定 | `ENABLE_PHONE_SIGNUP=false`、`ENABLE_ANONYMOUS_USERS=false` |
| Edge Functions | `FUNCTIONS_VERIFY_JWT=true`，呼叫時必須帶 JWT |
| Postgres / Pooler | 產生 `docker-compose.public.yml`，以 `ports: !override` 只綁 `127.0.0.1`（Port 號碼不變，已相容 `pgbouncer` 模組） |
| 密碼 | Studio Dashboard 密碼不可與資料庫密碼相同 |
| Tunnel 設定 | 在專案目錄產生 `cloudflared-ingress.example.yml`，只放行 `--public-apis` 指定的 API 路徑，其餘回 404 |

**不對外的路徑**：Studio (`/`)、pg-meta (`/pg/`)、MCP (`/mcp`、`/api/mcp`) 不在可選清單內，請從內網 `http://<主機 IP>:<Gateway Port>` 或 SSH 轉發（`ssh -L 8000:localhost:8000 root@<主機>`）管理。

**套用 Tunnel 設定**：把範本中的 ingress 規則合併到 cloudflared 實際讀取的設定檔。systemd 安裝的 cloudflared 通常以 `--config /etc/cloudflared/config.yml` 啟動（以 `systemctl cat cloudflared` 的 `ExecStart` 為準），此時 `~/.cloudflared/config.yml` 不會被讀取。

```bash
cloudflared tunnel --config /etc/cloudflared/config.yml ingress validate
systemctl restart cloudflared
```

**之後開放更多 API**（例如 Storage、Realtime）：修改 ingress 的 `path` 括號清單（如 `^/(rest|storage|realtime)/v1(/|$)`）後重啟 cloudflared，Supabase 不需重建。

> [!WARNING]
> 同時啟用 `caddy` / `nginx` 模組時，80/443 會對外開放整個 Gateway（含 Studio），cloudflared 路徑白名單無法限制此入口，請另以防火牆限制。

---

## ⚙️ CLI 參數清單 (CLI Options)

| 參數 | 預設值 | 說明 |
| :--- | :--- | :--- |
| `-n, --name <NAME>` | `supabase-app` | 專案名稱（自動正規化為符合 Docker 規範格式） |
| `-d, --domain <DOMAIN>` | `ivan.lab` | 基礎 Domain（單層如 `ivan.lab` 會自動加上隨機前綴）或目標完整網址 |
| `--base-domain <DOMAIN>` | - | 明確指定基礎 Domain（強制產生 `<random-ref>.<base-domain>`） |
| `-p, --protocol <http\|https>` | `http` | 通訊協定（啟用 `caddy` / `nginx` 時預設為 `https`） |
| `-r, --reverse-proxy <y\|n>` | `n` | 是否預計使用對外反向代理（自動去除對外 URL 特規 Port） |
| `--port-offset <N>` | - | 專案連號次序偏移量（如 `0` 不偏移，`1` 代表所有 Port $+1$） |
| `--gateway-port <PORT>` | `8000` | 指定 API Gateway HTTP 對外 Port |
| `--kong-https-port <PORT>` | `8443` | 指定 Kong HTTPS 對外 Port |
| `--db-port <PORT>` | `5432` | 指定 Postgres Direct 對外 Port |
| `--pooler-port <PORT>` | `6543` | 指定 Pooler Transaction 對外 Port |
| `--overrides <LIST>` | - | 擴充模組逗號分隔清單（如 `rustfs,caddy,pgbouncer`） |
| `--db-password <PASS>` | 自動生成 | 自訂 PostgreSQL 資料庫密碼 |
| `--dashboard-user <USER>` | `supabase` | 自訂 Studio Dashboard 登入帳號 |
| `--dashboard-password <PASS>` | 自動生成 | 自訂 Studio Dashboard 登入密碼 |
| `--minio-user <USER>` | `supa-storage` | 自訂 MinIO/RustFS Root 管理員帳號 |
| `--minio-password <PASS>` | 自動生成 | 自訂 MinIO/RustFS Root 管理員密碼 |
| `--public` | - | 啟用外網部署模式 |
| `--public-apis <LIST>` | 全部 | 外網放行的 API（`rest,auth,storage,realtime,functions,graphql`），指定時自動啟用 `--public` |
| `--allow-signup` | 關閉 | 外網模式下仍允許使用者自行註冊（含 OAuth 首次登入） |
| `--skip-deps` | - | 略過官方 `setup.sh` 的系統套件與 Docker 安裝檢查 |
| `--ref <TAG\|BRANCH>` | 最新 release | 指定官方 `setup.sh` 下載的 Git Tag 或 Branch |
| `-y, --yes, --non-interactive` | - | 非互動模式，自動接受預設值與確認 |
| `-h, --help` | - | 顯示使用說明 |

---

## 📖 部署步驟說明

1. **執行腳本**：啟動 `deploy-supabase.sh`（或帶入 CLI 參數）。
2. **輸入基本資訊**：
   - 專案名稱 (預設: `supabase-app`)
   - 基礎 Domain (預設: `ivan.lab`)
   - 完整 Domain (預設: `<random-ref>.<base-domain>`)
   - 通訊協定 (預設: `http`)
   - 反向代理設定 (`y/N`)
3. **Port 設定**：選擇是否為同機多專案部署並設定偏移量。
4. **帳號密碼設定**：選擇自訂或自動生成高強度隨機密碼。
5. **官方 Setup**：腳本自動拉取官方腳本生成安全的 JWT Secret 與 API 金鑰。
6. **模組選擇**：按需啟用擴充模組 (Overrides)。
7. **啟動服務**：
   腳本完成配置後，切換至生成之專案目錄並啟動：
   ```bash
   cd <專案名稱>
   docker compose up -d
   # 或使用官方工具腳本
   sh run.sh start
   ```

---

## ❓ 疑難排解 (Troubleshooting)

| 症狀 | 排查與修復方向 |
| :--- | :--- |
| **Port 衝突警告** | 檢查是否已有其他服務（例如本地已有 PostgreSQL 佔用 5432 埠）。部署時請選擇開啟 Port 自動偏移或透過 `--port-offset` / `--db-port` 調整。 |
| **無法訪問 Studio 或 API** | 請確認 DNS 解析或測試機 `/etc/hosts` 已將設定的 Domain 指向該 Linux 宿主機 IP。 |
| **PostgREST unhealthy，日誌出現 `PGRST000` 與 `socket "@@db/..."`** | 資料庫密碼含 `@` 等 URI 保留字元，PostgREST 解析連線字串失敗。新版腳本會在部署前擋下；既有環境請以官方 `utils/db-passwd.sh` 改成純英數密碼。 |
| **Docker Compose 衝突** | 腳本已將 `container_name` 改為以專案名稱為前綴。若為手動調整，請確保專案名稱與 `COMPOSE_PROJECT_NAME` 唯一，且專案名稱以英文字母或數字開頭。 |

---

## 📄 授權 (License)

本專案基於 [MIT License](../../LICENSE) 釋出。
