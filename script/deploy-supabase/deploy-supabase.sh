#!/usr/bin/env bash

set -e

log()  { printf "\033[1;34m===> %s\033[0m\n" "$*"; }
warn() { printf "\033[1;33m[警告] %s\033[0m\n" "$*"; }
die()  { printf "\033[1;31m[錯誤] %s\033[0m\n" "$*" >&2; exit 1; }

usage() {
  cat << 'EOF'
使用方式: ./deploy-supabase.sh [OPTIONS]
Supabase Self-Hosted (v0.8.0+) 自動化部署與配置腳本

基本選項 (未指定時將進入互動式問答模式):
  -n, --name <NAME>            專案名稱 (預設: supabase-app)
  -d, --domain <DOMAIN>        基礎 Domain (單層如 ivan.lab 會自動加上隨機子網域) 或目標完整網址
  --base-domain <DOMAIN>       明確指定基礎 Domain (強制產生 <random-ref>.<base-domain>)
  -p, --protocol <http|https>  通訊協定 (預設: http；啟用 caddy/nginx 時預設為 https)
  -r, --reverse-proxy <y|n>    是否預計使用對外反向代理 (預設: n)
  --port-offset <N>            專案連號次序偏移量 (例如 0 代表不偏移，1 代表 Port 全體 +1)
  --gateway-port <PORT>        指定 API Gateway HTTP 對外 Port (預設: 8000)
  --kong-https-port <PORT>     指定 Kong HTTPS 對外 Port (預設: 8443)
  --db-port <PORT>             指定 Postgres Direct 對外 Port (預設: 5432)
  --pooler-port <PORT>         指定 Pooler Transaction 對外 Port (預設: 6543)
  --overrides <LIST>           擴充模組逗號分隔清單 (如: rustfs,caddy,pgbouncer)

核心帳號密碼自訂選項:
  --db-password <PASS>         自訂 PostgreSQL 資料庫密碼 (預設: 自動隨機生成)
  --dashboard-user <USER>      自訂 Studio Dashboard 登入帳號 (預設: supabase)
  --dashboard-password <PASS>  自訂 Studio Dashboard 登入密碼 (預設: 自動隨機生成)
  --minio-user <USER>          自訂 MinIO/RustFS Root 管理員帳號 (預設: supa-storage)
  --minio-password <PASS>      自訂 MinIO/RustFS Root 管理員密碼 (預設: 自動隨機生成)

外網部署選項 (透過 Cloudflare Tunnel 等公開至網際網路):
  --public                     啟用外網部署模式 (預設 https + 反向代理、關閉註冊、DB/Pooler 僅綁 127.0.0.1、
                               產生 cloudflared ingress 路徑白名單範本)
  --public-apis <LIST>         外網放行的 API，逗號分隔 (可選: rest,auth,storage,realtime,functions,graphql；
                               預設: 全部；指定時自動啟用 --public)
  --allow-signup               外網模式下仍允許使用者自行註冊 (含 OAuth 首次登入；預設: 關閉)

執行選項:
  --skip-deps                  略過官方 setup.sh 的系統套件與 Docker 安裝檢查
  --ref <TAG|BRANCH>           指定官方 setup.sh 下載的 Git Tag 或 Branch (預設: 最新 release)
  -y, --yes, --non-interactive 非互動模式，自動接受預設值與確認
  -h, --help                   顯示此說明訊息
EOF
  exit 0
}

# 1. 參數解析 (CLI 參數支援)
CLI_NAME=""
CLI_DOMAIN=""
CLI_BASE_DOMAIN=""
CLI_PROTOCOL=""
CLI_REVERSE_PROXY=""
CLI_PORT_OFFSET=""
CLI_GATEWAY_PORT=""
CLI_KONG_HTTPS_PORT=""
CLI_DB_PORT=""
CLI_POOLER_PORT=""
CLI_OVERRIDES=""

CLI_DB_PASSWORD=""
CLI_DASHBOARD_USER=""
CLI_DASHBOARD_PASSWORD=""
CLI_MINIO_USER=""
CLI_MINIO_PASSWORD=""

CLI_PUBLIC=0
CLI_PUBLIC_APIS=""
CLI_ALLOW_SIGNUP=0

SKIP_DEPS=0
SETUP_REF=""
NON_INTERACTIVE=0

require_arg() {
  if [ "$#" -lt 2 ] || [ -z "${2:-}" ]; then
    die "參數 $1 需要提供數值 (使用 --help 查看使用說明)"
  fi
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)
      usage
      ;;
    -n|--name)
      require_arg "$@"; CLI_NAME="$2"; shift 2
      ;;
    -d|--domain)
      require_arg "$@"; CLI_DOMAIN="$2"; shift 2
      ;;
    --base-domain)
      require_arg "$@"; CLI_BASE_DOMAIN="$2"; shift 2
      ;;
    -p|--protocol)
      require_arg "$@"; CLI_PROTOCOL="$2"; shift 2
      ;;
    -r|--reverse-proxy)
      require_arg "$@"; CLI_REVERSE_PROXY="$2"; shift 2
      ;;
    --port-offset)
      require_arg "$@"; CLI_PORT_OFFSET="$2"; shift 2
      ;;
    --gateway-port)
      require_arg "$@"; CLI_GATEWAY_PORT="$2"; shift 2
      ;;
    --kong-https-port)
      require_arg "$@"; CLI_KONG_HTTPS_PORT="$2"; shift 2
      ;;
    --db-port)
      require_arg "$@"; CLI_DB_PORT="$2"; shift 2
      ;;
    --pooler-port)
      require_arg "$@"; CLI_POOLER_PORT="$2"; shift 2
      ;;
    --overrides)
      require_arg "$@"; CLI_OVERRIDES="$2"; shift 2
      ;;
    --db-password)
      require_arg "$@"; CLI_DB_PASSWORD="$2"; shift 2
      ;;
    --dashboard-user)
      require_arg "$@"; CLI_DASHBOARD_USER="$2"; shift 2
      ;;
    --dashboard-password)
      require_arg "$@"; CLI_DASHBOARD_PASSWORD="$2"; shift 2
      ;;
    --minio-user)
      require_arg "$@"; CLI_MINIO_USER="$2"; shift 2
      ;;
    --minio-password)
      require_arg "$@"; CLI_MINIO_PASSWORD="$2"; shift 2
      ;;
    --public)
      CLI_PUBLIC=1; shift
      ;;
    --public-apis)
      require_arg "$@"; CLI_PUBLIC_APIS="$2"; CLI_PUBLIC=1; shift 2
      ;;
    --allow-signup)
      CLI_ALLOW_SIGNUP=1; shift
      ;;
    --skip-deps)
      SKIP_DEPS=1; shift
      ;;
    --ref)
      require_arg "$@"; SETUP_REF="$2"; shift 2
      ;;
    -y|--yes|--non-interactive)
      NON_INTERACTIVE=1; shift
      ;;
    *)
      die "未知參數: $1 (使用 --help 查看使用說明)"
      ;;
  esac
done

echo "=================================================="
echo "    Supabase Self-Hosted 自動化部署與配置腳本"
echo "=================================================="
echo ""

# 2. 安全的 input 讀取函式 (支援 Enter 預設值與 Pipe 輸入)
read_p_def() {
  local prompt=$1
  local default=$2
  local reply=""
  if [ "$NON_INTERACTIVE" -eq 1 ]; then
    echo "$default"
    return 0
  fi
  read -r -p "${prompt} (預設: ${default}): " reply || true
  echo "${reply:-$default}"
}

# 密碼產生輔助函式
gen_random_secret() {
  local len=${1:-24}
  LC_ALL=C tr -dc 'A-Za-z0-9' < /dev/urandom | head -c "$len"
}

# 驗證整數數字 (1-65535)
validate_port() {
  local port=$1
  local name=$2
  if [[ ! "$port" =~ ^[0-9]+$ ]] || [ "$port" -lt 1 ] || [ "$port" -gt 65535 ]; then
    die "欄位 ${name} 必須為 1 到 65535 之間的有效整數 (您輸入的數值: '$port')"
  fi
}

# 驗證非負整數 (0-65535)
validate_offset() {
  local val=$1
  local name=$2
  if [[ ! "$val" =~ ^[0-9]+$ ]] || [ "$val" -gt 65535 ]; then
    die "欄位 ${name} 必須為 0 到 65535 之間的有效整數 (您輸入的數值: '$val')"
  fi
}

# 3. 專案名稱輸入與正規化
if [ -n "$CLI_NAME" ]; then
  INPUT_PROJECT_NAME="$CLI_NAME"
else
  INPUT_PROJECT_NAME=$(read_p_def "請輸入專案名稱" "supabase-app")
fi
PROJECT_NAME=$(echo "$INPUT_PROJECT_NAME" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9_-]/_/g')
if [ "$PROJECT_NAME" != "$INPUT_PROJECT_NAME" ]; then
  log "已自動將專案名稱正規化為符合 Docker 規範的格式: '${PROJECT_NAME}'"
fi
if [[ ! "$PROJECT_NAME" =~ ^[a-z0-9] ]]; then
  die "專案名稱 '${PROJECT_NAME}' 必須以英文字母或數字開頭 (Docker 容器名稱規範)。"
fi

if [ -d "${PROJECT_NAME}" ]; then
  die "專案目錄 ./${PROJECT_NAME} 已經存在！請更換專案名稱或先移除舊專案。"
fi

# 產生 20 字元亂數 Project Ref 做為預設子網域
PROJECT_REF=$(gen_random_secret 20 | tr '[:upper:]' '[:lower:]')

if [ -n "$CLI_BASE_DOMAIN" ]; then
  INPUT_BASE_DOMAIN="$CLI_BASE_DOMAIN"
elif [ -n "$CLI_DOMAIN" ]; then
  INPUT_BASE_DOMAIN="$CLI_DOMAIN"
else
  INPUT_BASE_DOMAIN=$(read_p_def "請輸入基礎 Domain" "ivan.lab")
fi
BASE_DOMAIN=${INPUT_BASE_DOMAIN}

DEFAULT_DOMAIN="${PROJECT_REF}.${BASE_DOMAIN}"
if [ -n "$CLI_DOMAIN" ]; then
  INPUT_FULL_DOMAIN="$CLI_DOMAIN"
  if [[ "$CLI_DOMAIN" != *"${PROJECT_REF}"* && "$CLI_DOMAIN" != *"."*"."* ]]; then
    INPUT_FULL_DOMAIN="${DEFAULT_DOMAIN}"
  fi
elif [ -n "$CLI_BASE_DOMAIN" ]; then
  INPUT_FULL_DOMAIN="${DEFAULT_DOMAIN}"
else
  INPUT_FULL_DOMAIN=$(read_p_def "請輸入目標完整 Domain/網址" "${DEFAULT_DOMAIN}")
fi
FULL_DOMAIN=$(echo "$INPUT_FULL_DOMAIN" | sed -e 's|^https*://||' -e 's|:[0-9]*.*$||' -e 's|/.*$||')

CLI_OVERRIDES_NORM=",${CLI_OVERRIDES// /},"
HAS_PROXY_OVERRIDE=0
if [[ "$CLI_OVERRIDES_NORM" == *",caddy,"* ]] || [[ "$CLI_OVERRIDES_NORM" == *",nginx,"* ]]; then
  HAS_PROXY_OVERRIDE=1
fi

# 外網部署模式：決定後續通訊協定 / 反向代理的預設值，以及要套用的安全設定
PUBLIC_API_CHOICES="rest auth storage realtime functions graphql"
PUBLIC_API_DEFAULT="rest,auth,storage,realtime,functions,graphql"
IS_PUBLIC="$CLI_PUBLIC"
if [ "$IS_PUBLIC" -eq 0 ] && [ "$NON_INTERACTIVE" -eq 0 ]; then
  echo ""
  ASK_PUBLIC=""
  read -r -p "是否部署於外網 (透過 Cloudflare Tunnel 等公開至網際網路)？(y/N) [N]: " ASK_PUBLIC || true
  [[ "${ASK_PUBLIC:-N}" =~ ^[Yy]$ ]] && IS_PUBLIC=1
fi

ALLOW_SIGNUP="$CLI_ALLOW_SIGNUP"
PUBLIC_APIS=""
PUBLIC_PATH_REGEX=""
if [ "$IS_PUBLIC" -eq 1 ]; then
  if [ -n "$CLI_PUBLIC_APIS" ]; then
    INPUT_PUBLIC_APIS="$CLI_PUBLIC_APIS"
  else
    INPUT_PUBLIC_APIS=$(read_p_def "外網放行的 API (逗號分隔，可選: ${PUBLIC_API_CHOICES// /,})" "${PUBLIC_API_DEFAULT}")
  fi
  # Studio (/)、pg-meta (/pg/)、MCP (/mcp、/api/mcp) 等管理介面一律不在可選清單內
  PUBLIC_API_ALTS=""
  IFS=',' read -ra API_ITEMS <<< "$(echo "$INPUT_PUBLIC_APIS" | tr '[:upper:]' '[:lower:]' | tr -d ' ')"
  for api in "${API_ITEMS[@]}"; do
    [ -z "$api" ] && continue
    [[ " ${PUBLIC_API_CHOICES} " == *" ${api} "* ]] || die "外網放行 API 只能是 ${PUBLIC_API_CHOICES// /, } (您輸入的數值: '${api}')"
    [[ "|${PUBLIC_API_ALTS}|" == *"|${api}|"* ]] && continue
    PUBLIC_API_ALTS="${PUBLIC_API_ALTS:+${PUBLIC_API_ALTS}|}${api}"
  done
  [ -z "$PUBLIC_API_ALTS" ] && die "外網模式至少需要放行一個 API。"
  PUBLIC_APIS="${PUBLIC_API_ALTS//|/,}"
  PUBLIC_PATH_REGEX="^/(${PUBLIC_API_ALTS})/v1(/|\$)"

  if [ "$ALLOW_SIGNUP" -eq 0 ] && [ "$NON_INTERACTIVE" -eq 0 ]; then
    ASK_SIGNUP=""
    read -r -p "是否允許使用者自行註冊 (含 Google/GitHub 等 OAuth 首次登入)？(y/N) [N]: " ASK_SIGNUP || true
    [[ "${ASK_SIGNUP:-N}" =~ ^[Yy]$ ]] && ALLOW_SIGNUP=1
  fi
fi

DEFAULT_PROTOCOL="http"
[ "$IS_PUBLIC" -eq 1 ] && DEFAULT_PROTOCOL="https"

if [ -n "$CLI_PROTOCOL" ]; then
  INPUT_PROTOCOL="$CLI_PROTOCOL"
elif [ "$HAS_PROXY_OVERRIDE" -eq 1 ]; then
  INPUT_PROTOCOL="https"
else
  INPUT_PROTOCOL=$(read_p_def "請選擇通訊協定 (http/https)" "${DEFAULT_PROTOCOL}")
fi
PROTOCOL=$(echo "${INPUT_PROTOCOL}" | tr '[:upper:]' '[:lower:]')
case "$PROTOCOL" in
  http|https) ;;
  *) die "通訊協定只能是 http 或 https (您輸入的數值: '${INPUT_PROTOCOL}')" ;;
esac
if [ "$IS_PUBLIC" -eq 1 ] && [ "$PROTOCOL" != "https" ]; then
  warn "外網部署使用 http，對外 URL 與 Auth 導向網址將不是 https；Cloudflare Tunnel 對外一律為 https，建議改用 --protocol https。"
fi

if [ -n "$CLI_REVERSE_PROXY" ]; then
  USE_REVERSE_PROXY="$CLI_REVERSE_PROXY"
elif [ "$HAS_PROXY_OVERRIDE" -eq 1 ] || [ "$IS_PUBLIC" -eq 1 ]; then
  # Cloudflare Tunnel 等外網入口本身就是反向代理，對外 URL 不帶 Gateway Port
  USE_REVERSE_PROXY="y"
else
  if [ "$NON_INTERACTIVE" -eq 1 ]; then
    USE_REVERSE_PROXY="N"
  else
    echo ""
    read -r -p "是否預計使用對外反向代理 (Reverse Proxy)？(對外 URL 自動去除特規 Port) (y/N) [N]: " USE_REVERSE_PROXY || true
    USE_REVERSE_PROXY=${USE_REVERSE_PROXY:-N}
  fi
fi
# 後面一律用 ^[Yy]$ 判斷，所以先把 yes / no 收斂成 y / n，其他值直接拒絕。
case "$USE_REVERSE_PROXY" in
  [Yy]|[Yy][Ee][Ss]) USE_REVERSE_PROXY="y" ;;
  [Nn]|[Nn][Oo]) USE_REVERSE_PROXY="n" ;;
  *) die "反向代理設定只能是 y 或 n (您輸入的數值: '${USE_REVERSE_PROXY}')" ;;
esac

# Port 基礎預設值 (Envoy Gateway 8000, Supavisor 5432 & 6543)
API_GW_HTTP_PORT=8000
KONG_HTTPS_PORT=8443
POSTGRES_PORT=5432
POOLER_PORT=6543

if [ -n "$CLI_GATEWAY_PORT" ] || [ -n "$CLI_PORT_OFFSET" ] || [ -n "$CLI_KONG_HTTPS_PORT" ] || [ -n "$CLI_DB_PORT" ] || [ -n "$CLI_POOLER_PORT" ]; then
  if [ -n "$CLI_PORT_OFFSET" ]; then
    OFFSET="$CLI_PORT_OFFSET"
    validate_offset "$OFFSET" "專案次序 N"
    if [ "$OFFSET" -ge 1000 ]; then
      OFFSET=$((OFFSET - 8000))
    fi
    API_GW_HTTP_PORT=$((API_GW_HTTP_PORT + OFFSET))
    KONG_HTTPS_PORT=$((KONG_HTTPS_PORT + OFFSET))
    POSTGRES_PORT=$((POSTGRES_PORT + OFFSET))
    POOLER_PORT=$((POOLER_PORT + OFFSET))
  fi
  if [ -n "$CLI_GATEWAY_PORT" ]; then
    validate_port "$CLI_GATEWAY_PORT" "API Gateway HTTP Port"
    API_GW_HTTP_PORT="$CLI_GATEWAY_PORT"
  fi
  if [ -n "$CLI_KONG_HTTPS_PORT" ]; then
    validate_port "$CLI_KONG_HTTPS_PORT" "Kong HTTPS Port"
    KONG_HTTPS_PORT="$CLI_KONG_HTTPS_PORT"
  fi
  if [ -n "$CLI_DB_PORT" ]; then
    validate_port "$CLI_DB_PORT" "Postgres Direct Port"
    POSTGRES_PORT="$CLI_DB_PORT"
  fi
  if [ -n "$CLI_POOLER_PORT" ]; then
    validate_port "$CLI_POOLER_PORT" "Pooler Port"
    POOLER_PORT="$CLI_POOLER_PORT"
  fi
else
  if [ "$NON_INTERACTIVE" -eq 0 ]; then
    echo ""
    echo "--------------------------------------------------"
    echo "            對外 Port (Host Port) 設定與隔離檢測"
    echo "--------------------------------------------------"
    NEED_PORT_OFFSET=""
    read -r -p "是否為同台 VM 的多專案部署？(要自動進行對外 Port 偏移請打 y/N) [N]: " NEED_PORT_OFFSET || true
    NEED_PORT_OFFSET=${NEED_PORT_OFFSET:-N}

    if [[ "$NEED_PORT_OFFSET" =~ ^[Yy]$ ]]; then
      echo ""
      echo "請選擇對外 Port 設定方式:"
      echo "  1) 輸入專案連號次序 (例如第 2 個專案輸入 1 則 Port 全體 +1)"
      echo "  2) 指定 API Gateway HTTP 基準 Port (例如輸入 8001，其餘 Port 自動按比例推算)"
      echo "  3) 手動個別輸入每個 Port (Gateway HTTP, Kong HTTPS, Postgres, Pooler)"
      PORT_MODE=""
      read -r -p "請選擇 [1/2/3] (預設 1): " PORT_MODE || true
      PORT_MODE=${PORT_MODE:-1}

      if [ "$PORT_MODE" = "1" ]; then
        OFFSET=""
        read -r -p "請輸入專案次序 N (例如第 2 個專案請輸入 1): " OFFSET || true
        OFFSET=${OFFSET:-1}
        validate_offset "$OFFSET" "專案次序 N"
        
        if [ "$OFFSET" -ge 1000 ]; then
          TARGET_BASE_PORT=$OFFSET
          OFFSET=$((TARGET_BASE_PORT - 8000))
          log "檢測到您輸入的是目標 Port ${TARGET_BASE_PORT}，自動計算連號偏移量為 N = +${OFFSET}"
        fi

        API_GW_HTTP_PORT=$((API_GW_HTTP_PORT + OFFSET))
        KONG_HTTPS_PORT=$((KONG_HTTPS_PORT + OFFSET))
        POSTGRES_PORT=$((POSTGRES_PORT + OFFSET))
        POOLER_PORT=$((POOLER_PORT + OFFSET))

      elif [ "$PORT_MODE" = "2" ]; then
        NEW_BASE_PORT=""
        read -r -p "請輸入目標 API Gateway HTTP Port (例如 8001): " NEW_BASE_PORT || true
        NEW_BASE_PORT=${NEW_BASE_PORT:-8001}
        validate_port "$NEW_BASE_PORT" "API Gateway HTTP Port"

        OFFSET=$((NEW_BASE_PORT - 8000))
        API_GW_HTTP_PORT=$NEW_BASE_PORT
        KONG_HTTPS_PORT=$((KONG_HTTPS_PORT + OFFSET))
        POSTGRES_PORT=$((POSTGRES_PORT + OFFSET))
        POOLER_PORT=$((POOLER_PORT + OFFSET))
        if [ "$POSTGRES_PORT" -lt 1024 ]; then
          warn "偏移後的 Postgres Port (${POSTGRES_PORT}) 小於 1024，建議改用選項 3 手動指定各 Port。"
        fi

      else
        API_GW_HTTP_PORT=$(read_p_def "請輸入 API Gateway (HTTP) 對外 Port" "8000")
        validate_port "$API_GW_HTTP_PORT" "API Gateway HTTP Port"

        KONG_HTTPS_PORT=$(read_p_def "請輸入 Kong (HTTPS，僅啟用 Kong 模組時有效) 對外 Port" "8443")
        validate_port "$KONG_HTTPS_PORT" "Kong HTTPS Port"

        POSTGRES_PORT=$(read_p_def "請輸入 Postgres Direct 對外 Port" "5432")
        validate_port "$POSTGRES_PORT" "Postgres Port"

        POOLER_PORT=$(read_p_def "請輸入 Supavisor Pooler Transaction 對外 Port" "6543")
        validate_port "$POOLER_PORT" "Pooler Port"
      fi
    fi
  fi
fi

validate_port "$API_GW_HTTP_PORT" "API Gateway HTTP Port"
validate_port "$KONG_HTTPS_PORT" "Kong HTTPS Port"
validate_port "$POSTGRES_PORT" "Postgres Port"
validate_port "$POOLER_PORT" "Pooler Port"

if [[ "$USE_REVERSE_PROXY" =~ ^[Yy]$ ]]; then
  PUBLIC_URL="${PROTOCOL}://${FULL_DOMAIN}"
  API_URL="${PROTOCOL}://${FULL_DOMAIN}/auth/v1"
  SITE_URL_FULL="${PROTOCOL}://${FULL_DOMAIN}"
else
  PUBLIC_URL="${PROTOCOL}://${FULL_DOMAIN}:${API_GW_HTTP_PORT}"
  API_URL="${PROTOCOL}://${FULL_DOMAIN}:${API_GW_HTTP_PORT}/auth/v1"
  SITE_URL_FULL="${PROTOCOL}://${FULL_DOMAIN}:${API_GW_HTTP_PORT}"
fi

# --------------------------------------------------
# 核心帳號與密碼配置 (Credentials Setup)
# --------------------------------------------------
POSTGRES_PASSWORD="${CLI_DB_PASSWORD}"
DASHBOARD_USERNAME="${CLI_DASHBOARD_USER:-supabase}"
DASHBOARD_PASSWORD="${CLI_DASHBOARD_PASSWORD}"
MINIO_ROOT_USER="${CLI_MINIO_USER:-supa-storage}"
MINIO_ROOT_PASSWORD="${CLI_MINIO_PASSWORD}"

if [ "$NON_INTERACTIVE" -eq 0 ]; then
  echo ""
  echo "--------------------------------------------------"
  echo "         核心帳號與密碼安全設定 (Credentials)"
  echo "--------------------------------------------------"
  ASK_CUSTOM_AUTH=""
  read -r -p "是否要自訂核心帳號與密碼？(若選擇 N 將自動為您生成高強度隨機密碼) (y/N) [N]: " ASK_CUSTOM_AUTH || true
  ASK_CUSTOM_AUTH=${ASK_CUSTOM_AUTH:-N}

  if [[ "$ASK_CUSTOM_AUTH" =~ ^[Yy]$ ]]; then
    echo "  (提示: 建議使用純英數字元，避免 '#'、'@'、':' 等 URL 保留字元影響資料庫連線解析)"
    DASHBOARD_USERNAME=$(read_p_def "請輸入 Studio Dashboard 登入帳號" "supabase")
    DASHBOARD_PASSWORD=$(read_p_def "請輸入 Studio Dashboard 登入密碼" "$(gen_random_secret 20)")
    POSTGRES_PASSWORD=$(read_p_def "請輸入 PostgreSQL 資料庫密碼" "$(gen_random_secret 24)")
    MINIO_ROOT_USER=$(read_p_def "請輸入 MinIO/S3 Root 管理員帳號" "supa-storage")
    MINIO_ROOT_PASSWORD=$(read_p_def "請輸入 MinIO/S3 Root 管理員密碼" "$(gen_random_secret 20)")
  fi
fi

# 若使用者未自訂，生成隨機安全密碼備用
[ -z "$POSTGRES_PASSWORD" ] && POSTGRES_PASSWORD=$(gen_random_secret 24)
[ -z "$DASHBOARD_PASSWORD" ] && DASHBOARD_PASSWORD=$(gen_random_secret 20)
[ -z "$MINIO_ROOT_PASSWORD" ] && MINIO_ROOT_PASSWORD=$(gen_random_secret 20)

# 資料庫密碼會直接嵌入各服務的連線 URI (postgres://<user>:<密碼>@db:<port>/...)。
# 含 URI 保留字元時，PostgREST (libpq) 以第一個 @ 切開帳密，會把其餘部分當成主機名稱而無法連線；
# 其他服務 (Go 的 URL 解析取最後一個 @) 卻能正常連線，問題不易察覺，所以部署前直接擋下。
URI_RESERVED_RE='[][@:/?#%[:space:]]'
if [[ "$POSTGRES_PASSWORD" =~ $URI_RESERVED_RE ]]; then
  die "PostgreSQL 資料庫密碼不可包含 URI 保留字元 (@ : / ? # % [ ] 或空白)，否則 PostgREST 等服務會無法連線資料庫。"
fi
if [ "$DASHBOARD_PASSWORD" = "$POSTGRES_PASSWORD" ]; then
  if [ "$IS_PUBLIC" -eq 1 ]; then
    die "外網部署模式下，Studio Dashboard 密碼不可與 PostgreSQL 資料庫密碼相同。"
  fi
  warn "Studio Dashboard 密碼與 PostgreSQL 資料庫密碼相同，任一外洩即等於兩者同時外洩。"
fi

echo ""
echo "--> 正在檢測宿主機對外 Port 是否重複佔用..."
HAS_COLLISION=0
CHECK_PORTS=()
if [ "$HAS_PROXY_OVERRIDE" -eq 1 ]; then
  CHECK_PORTS+=(80 443)
else
  CHECK_PORTS+=("$API_GW_HTTP_PORT")
fi
if [[ "$CLI_OVERRIDES_NORM" != *",pgbouncer,"* ]]; then
  CHECK_PORTS+=("$POSTGRES_PORT")
fi
CHECK_PORTS+=("$POOLER_PORT")
# Kong HTTPS Port 只有啟用 kong 模組才會對外開放；互動模式尚未選模組，仍先提醒
if [ -n "$CLI_OVERRIDES" ]; then
  [[ "$CLI_OVERRIDES_NORM" == *",kong,"* ]] && CHECK_PORTS+=("$KONG_HTTPS_PORT")
elif [ "$NON_INTERACTIVE" -eq 0 ]; then
  CHECK_PORTS+=("$KONG_HTTPS_PORT")
fi
if ! command -v ss >/dev/null 2>&1; then
  warn "系統找不到 ss 指令，已略過對外 Port 佔用檢查。"
else
  for p in "${CHECK_PORTS[@]}"; do
    if ss -tuln | grep -qE "(:|\])${p}\s"; then
      warn "對外 Port ${p} 目前已被主機上的其他程序佔用！請確認是否要更換 Port。"
      HAS_COLLISION=1
    fi
  done
fi

if [ "$HAS_COLLISION" -eq 1 ] && [ "$NON_INTERACTIVE" -eq 1 ]; then
  die "在非互動模式下檢測到 Port 衝突，已安全中斷部署！"
fi

echo ""
echo "--------------------------------------------------"
echo "              即將套用以下配置"
echo "--------------------------------------------------"
echo " 專案名稱 (Project Name) : ${PROJECT_NAME}"
echo " 專案資料夾              : ./${PROJECT_NAME}"
echo " 隨機 Project Ref       : ${PROJECT_REF}"
echo " 完整目標 Domain         : ${FULL_DOMAIN}"
echo " 通訊協定 (Protocol)     : ${PROTOCOL}"
echo " 反向代理 (Reverse Proxy): ${USE_REVERSE_PROXY}"
if [[ "$USE_REVERSE_PROXY" =~ ^[Yy]$ ]]; then
echo " API Gateway Port (內部) : ${API_GW_HTTP_PORT}"
else
echo " API Gateway Port (對外) : ${API_GW_HTTP_PORT}"
fi
echo " Postgres Port (Direct)  : ${POSTGRES_PORT}"
echo " Pooler Port (Transact)  : ${POOLER_PORT}"
echo " Dashboard 登入帳號       : ${DASHBOARD_USERNAME}"
echo " Dashboard 登入密碼       : ${DASHBOARD_PASSWORD}"
echo " Postgres 資料庫密碼     : ${POSTGRES_PASSWORD}"
echo " Public URL / Studio     : ${PUBLIC_URL}"
echo " API External URL        : ${API_URL}"
echo " Site URL                : ${SITE_URL_FULL}"
if [ "$IS_PUBLIC" -eq 1 ]; then
echo " 部署模式                : 外網 (Public)"
echo " 外網放行 API            : ${PUBLIC_APIS}"
echo " 使用者自行註冊          : $([ "$ALLOW_SIGNUP" -eq 1 ] && echo 允許 || echo 關閉)"
echo " Postgres / Pooler 綁定  : 127.0.0.1 (僅本機)"
fi
echo "--------------------------------------------------"

if [ "$NON_INTERACTIVE" -eq 0 ]; then
  CONFIRM=""
  read -r -p "確認開始安裝？ (Y/n): " CONFIRM || true
  CONFIRM=${CONFIRM:-Y}
  if [[ ! "$CONFIRM" =~ ^[Yy]$ ]]; then
    echo "已取消部署。"
    exit 0
  fi
fi

# 4. 下載與執行官方 Setup 腳本
echo ""
echo "--> 正在下載 Supabase 官方 Setup 腳本..."
TMP_SETUP=$(mktemp)
curl -fsSL https://supabase.link/setup.sh -o "$TMP_SETUP" || die "下載 Supabase 官方 setup.sh 腳本失敗！"

echo "--> 正在執行 Supabase 官方 Setup 腳本..."
SETUP_ARGS=(-y -p "${PROJECT_NAME}")
[ "$SKIP_DEPS" -eq 1 ] && SETUP_ARGS+=(--skip-deps)
[ -n "$SETUP_REF" ] && SETUP_ARGS+=(--ref "$SETUP_REF")
sh "$TMP_SETUP" "${SETUP_ARGS[@]}" || die "執行 setup.sh 腳本時發生錯誤！"
rm -f "$TMP_SETUP"

if [ ! -d "${PROJECT_NAME}" ]; then
  die "找不到專案目錄 ./${PROJECT_NAME}！"
fi

cd "${PROJECT_NAME}"

# 確保 .env 檔案存在
if [ ! -f .env ]; then
  if [ -f .env.example ]; then
    cp .env.example .env
  else
    die "在 ${PROJECT_NAME} 目錄下找不到 .env 或是 .env.example 檔案！"
  fi
fi

# 5. 寫入 / 更新 .env 設定檔
echo "--> 正在將自訂設定自動帶入 ${PROJECT_NAME}/.env ..."

set_env_var() {
  local key=$1
  local value=$2
  local env_file=".env"
  local escaped

  if grep -q "^${key}=" "$env_file" 2>/dev/null; then
    # 自訂密碼可能含 & | \ 這些 sed 取代字串的特殊字元：& 會被代換成整行
    # 比對結果、| 會提早結束指令，所以先跳脫再寫入。
    escaped=$(printf '%s' "$value" | sed -e 's/[\\&|]/\\&/g')
    sed -i "s|^${key}=.*|${key}=${escaped}|" "$env_file"
  else
    echo "${key}=${value}" >> "$env_file"
  fi
}

set_env_var "COMPOSE_PROJECT_NAME" "${PROJECT_NAME}"
set_env_var "API_GW_HTTP_PORT" "${API_GW_HTTP_PORT}"
set_env_var "KONG_HTTP_PORT" "${API_GW_HTTP_PORT}"
set_env_var "KONG_HTTPS_PORT" "${KONG_HTTPS_PORT}"
set_env_var "POSTGRES_PORT" "${POSTGRES_PORT}"
set_env_var "POOLER_PROXY_PORT_TRANSACTION" "${POOLER_PORT}"
set_env_var "SUPABASE_PUBLIC_URL" "${PUBLIC_URL}"
set_env_var "API_EXTERNAL_URL" "${API_URL}"
set_env_var "SITE_URL" "${SITE_URL_FULL}"
set_env_var "PROXY_DOMAIN" "${FULL_DOMAIN}"
# nginx 模組申請憑證用的信箱：與官方 setup.sh 相同，取網域最後兩段 (官方預設 admin@example.com 會被 Let's Encrypt 拒絕)
CERTBOT_DOMAIN_ROOT=$(printf '%s' "$FULL_DOMAIN" | awk -F. 'NF>=2 { print $(NF-1)"."$NF; next } { print }')
set_env_var "CERTBOT_EMAIL" "admin@${CERTBOT_DOMAIN_ROOT}"

# 核心帳號與密碼覆蓋
set_env_var "DASHBOARD_USERNAME" "${DASHBOARD_USERNAME}"
set_env_var "DASHBOARD_PASSWORD" "${DASHBOARD_PASSWORD}"
set_env_var "POSTGRES_PASSWORD" "${POSTGRES_PASSWORD}"
set_env_var "MINIO_ROOT_USER" "${MINIO_ROOT_USER}"
set_env_var "MINIO_ROOT_PASSWORD" "${MINIO_ROOT_PASSWORD}"

# 外網部署的安全預設值
if [ "$IS_PUBLIC" -eq 1 ]; then
  echo "--> 正在套用外網部署安全設定..."
  # DISABLE_SIGNUP 同時會擋下 OAuth 首次登入 (對 Supabase 而言也屬於註冊)
  if [ "$ALLOW_SIGNUP" -eq 1 ]; then
    set_env_var "DISABLE_SIGNUP" "false"
  else
    set_env_var "DISABLE_SIGNUP" "true"
  fi
  set_env_var "ENABLE_PHONE_SIGNUP" "false"
  set_env_var "ENABLE_ANONYMOUS_USERS" "false"
  # 不驗 JWT 時，任何部署的 Edge Function 都能被匿名呼叫
  set_env_var "FUNCTIONS_VERIFY_JWT" "true"
fi

# 5.1 將寫死的容器名稱 supabase-<服務> 改為 <專案名稱>-<服務>，避免多專案容器名稱衝突。
# 不能直接刪除 container_name：Envoy / Kong 以 realtime-dev.supabase-realtime 作為 Realtime 上游主機名稱，
# Vector 以 supabase-<服務> 比對日誌來源，所以引用這些名稱的設定必須同步改名。
echo "--> 正在將 docker-compose 設定檔中的容器名稱改為 ${PROJECT_NAME}-<服務>..."
if [ -f docker-compose.yml ]; then
  sed -i "s/^name: .*/name: ${PROJECT_NAME}/" docker-compose.yml

  # Realtime 以主機名稱第一段 (realtime-dev) 作為 tenant ID；底線不適合出現在主機名稱，改用連字號
  REALTIME_HOST="realtime-dev.${PROJECT_NAME//_/-}-realtime"
  CONTAINER_SERVICES="studio|envoy|auth|rest|storage|imgproxy|meta|edge-functions|db|pooler|kong|caddy|nginx|analytics|vector|pgbouncer"
  RENAME_FILES=$(grep -rIlE "supabase-(${CONTAINER_SERVICES})|realtime-dev\.supabase-realtime" docker-compose*.yml volumes 2>/dev/null || true)
  # 刻意不用反斜線續行：腳本被貼上而多出空行時，續行會斷掉，sed 只收到選項而失敗
  RENAME_SED=(-e "s/realtime-dev\.supabase-realtime/${REALTIME_HOST}/g")
  RENAME_SED+=(-e "s/supabase-(${CONTAINER_SERVICES})([^a-z0-9-]|$)/${PROJECT_NAME}-\1\2/g")
  for rf in $RENAME_FILES; do
    sed -i -E "${RENAME_SED[@]}" "$rf"
  done
fi

# 5.5. Docker Compose Overrides (選用擴充模組) 設定
SELECTED_OVERRIDES_LIST=""

apply_override_module() {
  local mod=$1
  if [ -f "./run.sh" ]; then
    echo "   [+] 正在透過 run.sh 啟用模組: ${mod} ..."
    if sh run.sh config add "$mod"; then
      SELECTED_OVERRIDES_LIST="${SELECTED_OVERRIDES_LIST} ${mod}"
    else
      warn "啟用模組 ${mod} 失敗！"
    fi
  else
    local current_compose
    current_compose=$(grep "^COMPOSE_FILE=" .env 2>/dev/null | cut -d= -f2-)
    [ -z "$current_compose" ] && current_compose="docker-compose.yml"
    local override_file="docker-compose.${mod}.yml"
    if [ -f "$override_file" ] && [[ "$current_compose" != *"$override_file"* ]]; then
      current_compose="${current_compose}:${override_file}"
      set_env_var "COMPOSE_FILE" "${current_compose}"
      echo "   [+] 已將 ${override_file} 加入 .env 的 COMPOSE_FILE"
      SELECTED_OVERRIDES_LIST="${SELECTED_OVERRIDES_LIST} ${mod}"
    elif [ ! -f "$override_file" ]; then
      warn "找不到 ${override_file}，略過模組 ${mod}。"
    fi
  fi
}

if [ -n "$CLI_OVERRIDES" ]; then
  IFS=',' read -ra ADDR <<< "$CLI_OVERRIDES"
  for mod in "${ADDR[@]}"; do
    mod_trimmed=$(echo "$mod" | xargs)
    if [ -n "$mod_trimmed" ] && [ "$mod_trimmed" != "none" ]; then
      apply_override_module "$mod_trimmed"
    fi
  done
elif [ "$NON_INTERACTIVE" -eq 0 ]; then
  echo ""
  echo "--------------------------------------------------"
  echo "       Docker Compose Overrides (選用擴充模組)"
  echo "--------------------------------------------------"
  ASK_OVERRIDES=""
  read -r -p "是否要選擇設定擴充模組 (Overrides)？(y/N) [N]: " ASK_OVERRIDES || true
  ASK_OVERRIDES=${ASK_OVERRIDES:-N}

  if [[ "$ASK_OVERRIDES" =~ ^[Yy]$ ]]; then
    echo ""
    echo "請逐一選擇欲啟用的擴充模組 (按 Enter 預設跳過 / 輸入 y 啟用):"
    echo ""

    ask_module() {
      local mod=$1
      local desc=$2
      local choice=""
      read -r -p " -> 是否啟用 ${mod} (${desc})？(y/N) [N]: " choice || true
      choice=${choice:-N}
      if [[ "$choice" =~ ^[Yy]$ ]]; then
        apply_override_module "$mod"
      fi
    }

    ask_module "rustfs"    "RustFS 高效能 S3 儲存後端 (官方推薦)"
    ask_module "caddy"     "Caddy HTTPS 反向代理 (使用 80/443)"
    ask_module "nginx"     "Nginx HTTPS 反向代理 (使用 80/443)"
    ask_module "pgbouncer" "PgBouncer 連線池 (取代預設 Supavisor)"
    ask_module "logs"      "Logflare 日誌增強服務"
    ask_module "kong"      "Kong API Gateway [官方即將棄用，預設已為 Envoy]"
    ask_module "pg15"      "Postgres 15 資料庫引擎 [官方即將棄用，預設已為 PG 17]"
    ask_module "s3"        "MinIO S3 儲存後端 [官方即將棄用，建議改用 rustfs]"
  fi
fi

# 若互動模式才剛啟用 caddy / nginx，同步將對外 URL 調整為 https://<domain> (移除 :8000)
if [[ " ${SELECTED_OVERRIDES_LIST} " == *" caddy "* ]] || [[ " ${SELECTED_OVERRIDES_LIST} " == *" nginx "* ]]; then
  if [ "$PROTOCOL" != "https" ] || [[ ! "$USE_REVERSE_PROXY" =~ ^[Yy]$ ]]; then
    PROTOCOL="https"
    USE_REVERSE_PROXY="y"
    PUBLIC_URL="https://${FULL_DOMAIN}"
    API_URL="https://${FULL_DOMAIN}/auth/v1"
    SITE_URL_FULL="https://${FULL_DOMAIN}"
    set_env_var "SUPABASE_PUBLIC_URL" "${PUBLIC_URL}"
    set_env_var "API_EXTERNAL_URL" "${API_URL}"
    set_env_var "SITE_URL" "${SITE_URL_FULL}"
    log "已啟用 Caddy/Nginx 代理模組，對外 URL 自動調整為 ${PUBLIC_URL} (80/443)"
  fi
fi

# setup.sh 在套用 overrides 前就已先 pull 過基礎映像檔；若有啟用擴充模組，補拉取其映像檔
if [ -n "$SELECTED_OVERRIDES_LIST" ]; then
  echo "--> 正在拉取已啟用擴充模組的 Docker 映像檔..."
  if [ -f "./run.sh" ]; then
    sh run.sh pull || warn "擴充模組映像檔拉取失敗，請稍後手動執行 'sh run.sh pull'。"
  else
    docker compose pull || warn "擴充模組映像檔拉取失敗，請稍後手動執行 'docker compose pull'。"
  fi
fi

# 5.6. 外網部署：DB / Pooler 僅綁 127.0.0.1，並產生 cloudflared ingress 範本
# 必須在所有擴充模組之後加入 COMPOSE_FILE，才能覆蓋 pgbouncer 等模組的 ports 設定。
if [ "$IS_PUBLIC" -eq 1 ]; then
  echo "--> 正在產生外網部署設定 (docker-compose.public.yml)..."
  {
    echo "# 由 deploy-supabase.sh 外網部署模式產生：Postgres / Pooler 只綁 127.0.0.1，Port 號碼沿用 .env。"
    echo "# 需要從其他主機直連資料庫時，改用 SSH 轉發 (ssh -L) 或把 127.0.0.1 改成指定的內網 IP。"
    echo "services:"
    if [[ " ${SELECTED_OVERRIDES_LIST} " == *" pgbouncer "* ]]; then
      # pgbouncer 模組以 supavisor: !reset null 移除 Supavisor，這裡不能再引用 supavisor
      echo "  pgbouncer:"
      echo "    ports: !override"
      echo "      - \"127.0.0.1:\${POOLER_PROXY_PORT_TRANSACTION}:6432\""
    else
      echo "  supavisor:"
      echo "    ports: !override"
      echo "      - \"127.0.0.1:\${POSTGRES_PORT}:5432\""
      echo "      - \"127.0.0.1:\${POOLER_PROXY_PORT_TRANSACTION}:6543\""
    fi
  } > docker-compose.public.yml
  apply_override_module "public"

  if [ "$HAS_PROXY_OVERRIDE" -eq 1 ] || [[ " ${SELECTED_OVERRIDES_LIST} " == *" caddy "* ]] || [[ " ${SELECTED_OVERRIDES_LIST} " == *" nginx "* ]]; then
    warn "已啟用 Caddy/Nginx：80/443 會對外開放整個 Gateway (含 Studio)，cloudflared 路徑白名單無法限制這個入口，請另以防火牆限制。"
  fi

  cat > cloudflared-ingress.example.yml << EOF
# 由 deploy-supabase.sh 外網部署模式產生的 cloudflared ingress 範本 (專案: ${PROJECT_NAME})
#
# 1. 把下方 ingress 規則合併到 cloudflared「實際讀取」的設定檔。
#    systemd 安裝的 cloudflared 通常以 --config /etc/cloudflared/config.yml 啟動，
#    請以 'systemctl cat cloudflared' 的 ExecStart 為準；此時 ~/.cloudflared/config.yml 不會被讀取。
# 2. 驗證與套用:
#      cloudflared tunnel --config /etc/cloudflared/config.yml ingress validate
#      cloudflared tunnel --config /etc/cloudflared/config.yml ingress rule https://${FULL_DOMAIN}/rest/v1/
#      systemctl restart cloudflared
#
# 外網只放行: ${PUBLIC_APIS}
# Studio (/)、pg-meta (/pg/)、MCP (/mcp、/api/mcp) 不對外，請從內網 http://<主機 IP>:${API_GW_HTTP_PORT} 管理。
# 之後要開放其他 API，只需修改下方 path 的括號清單並重啟 cloudflared，Supabase 不需重建。

tunnel: <TUNNEL_UUID>
credentials-file: /root/.cloudflared/<TUNNEL_UUID>.json

ingress:
  - hostname: ${FULL_DOMAIN}
    path: "${PUBLIC_PATH_REGEX}"
    service: http://127.0.0.1:${API_GW_HTTP_PORT}
  - service: http_status:404
EOF
  echo "   [+] 已產生 cloudflared-ingress.example.yml"
fi

# 6. 輸出最終 Summary
echo ""
echo "=================================================="
echo "          Supabase 配置完成 Summary"
echo "=================================================="
echo " 專案目錄                : $(pwd)"
echo " 專案名稱 (Project Name) : ${PROJECT_NAME}"
echo " 隨機 Project Ref       : ${PROJECT_REF}"
echo " 完整目標 Domain         : ${FULL_DOMAIN}"
echo " 反向代理 (Reverse Proxy): ${USE_REVERSE_PROXY}"
if [[ "$USE_REVERSE_PROXY" =~ ^[Yy]$ ]]; then
echo " API Gateway (HTTP 內部) : ${API_GW_HTTP_PORT}"
else
echo " API Gateway (HTTP 對外) : ${API_GW_HTTP_PORT}"
fi
if [[ " ${SELECTED_OVERRIDES_LIST} " == *" pgbouncer "* ]]; then
echo " Postgres Port (內部)    : ${POSTGRES_PORT} (PgBouncer 預設不對外開放 5432)"
else
echo " Postgres Port (Direct)  : ${POSTGRES_PORT}"
fi
echo " Pooler Port (Transact)  : ${POOLER_PORT}"
echo "--------------------------------------------------"
echo " Dashboard 登入帳號       : ${DASHBOARD_USERNAME}"
echo " Dashboard 登入密碼       : ${DASHBOARD_PASSWORD}"
echo " Postgres 資料庫密碼     : ${POSTGRES_PASSWORD}"
if [[ " ${SELECTED_OVERRIDES_LIST} " == *" s3 "* ]] || [[ " ${SELECTED_OVERRIDES_LIST} " == *" rustfs "* ]]; then
echo " Storage S3 管理員帳號   : ${MINIO_ROOT_USER}"
echo " Storage S3 管理員密碼   : ${MINIO_ROOT_PASSWORD}"
fi
if [ -n "$SELECTED_OVERRIDES_LIST" ]; then
echo " 已啟用 Overrides 模組   : ${SELECTED_OVERRIDES_LIST}"
fi
echo "--------------------------------------------------"
echo " Public URL / Studio     : ${PUBLIC_URL}"
echo " API External URL        : ${API_URL}"
echo " Site (Auth Redirect)    : ${SITE_URL_FULL}"
if [ "$IS_PUBLIC" -eq 1 ]; then
echo "--------------------------------------------------"
echo " 部署模式                : 外網 (Public)"
echo " 外網放行 API            : ${PUBLIC_APIS}"
echo " 使用者自行註冊          : $([ "$ALLOW_SIGNUP" -eq 1 ] && echo 允許 || echo 關閉)"
echo " Postgres / Pooler 綁定  : 127.0.0.1 (docker-compose.public.yml)"
echo " Studio 管理入口 (內網)  : http://<主機 IP>:${API_GW_HTTP_PORT}"
echo " Tunnel ingress 範本     : $(pwd)/cloudflared-ingress.example.yml"
fi
echo "=================================================="
echo ""
echo "提示: 官方 Setup 腳本已為您自動生成安全的 JWT_SECRET、PostgreSQL 密碼與 API 金鑰。"
if [ "$IS_PUBLIC" -eq 1 ]; then
echo "外網部署: 請依 cloudflared-ingress.example.yml 更新 Tunnel 設定，並將 ${FULL_DOMAIN} 的 DNS 指向該 Tunnel。"
else
echo "請確保您的 DNS / /etc/hosts 已將 *.${BASE_DOMAIN} 解析至此主機 IP。"
fi
echo "專案位置: $(pwd)"
echo "現在你可以切換到該目錄執行 'docker compose up -d' 或 'sh run.sh start' 來啟動服務。"
