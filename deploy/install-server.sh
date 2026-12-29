#!/usr/bin/env bash
# Rovin (YourRadar) Linux 正式安装与升级脚本
# 原则：
# 1. 不复制整仓库（由 deploy/rovin_deploy.py 过滤出干净服务端源码）。
# 2. 不以 root 运行常驻服务（系统模式使用独立非 root 用户 yourradar；也支持 --user 免 root 安装）。
# 3. 严禁 curl|sh / curl|bash 自动执行未验证远端脚本；仅可按需通过系统包管理器安装基础包。
# 4. 严格隔离代码目录与数据目录（.yourradar / /var/lib/yourradar），升级前自动做 SQLite 一致性备份，失败自动回滚。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
DEPLOY_PY="$SCRIPT_DIR/rovin_deploy.py"

ACTION="install"
USER_MODE=0
NO_SYSTEMD=0
INSTALL_DEPS=0
CHECK_ONLY=0
DRY_RUN=0
ENABLE_TAILSCALE=""

RUN_USER="${YOURRADAR_USER:-yourradar}"
INSTALL_DIR="${YOURRADAR_INSTALL_DIR:-}"
DATA_DIR="${YOURRADAR_HOME:-}"
BACKUP_DIR="${YOURRADAR_BACKUP_DIR:-}"
CACHE_DIR="${YOURRADAR_CACHE_DIR:-}"
ENV_FILE="${YOURRADAR_ENV_FILE:-}"
BIN_DIR="${YOURRADAR_BIN_DIR:-}"
PORT="${YOURRADAR_PORT:-8787}"
HTTPS_PORT="${YOURRADAR_HTTPS_PORT:-8743}"
PYTHON_BIN="${YOURRADAR_PYTHON:-}"

SOURCE_DIR=""
ARCHIVE_PATH=""
VERSION=""
REPO="${YOURRADAR_GITHUB_REPO:-artist123487654/Rovin}"
SHA256_SPEC=""

usage() {
  cat <<'EOF'
用法：
  bash deploy/install-server.sh [install|upgrade|check|backup|restore|rollback] [选项]

来源（install/upgrade 三选一；未指定时默认使用当前干净源码目录）：
  --source DIR         从本地干净源码目录安装/升级
  --archive FILE       复用本地 .tar.gz / .zip 源码或 Release 包
  --version TAG|latest 从固定 GitHub 仓库官方 Release 安装/升级（如 v1.7.0，兼容 rovin-v*）
  --repo OWNER/REPO    指定固定 GitHub 仓库（默认 artist123487654/Rovin）
  --sha256 HEX|FILE    校验归档 SHA-256

目录与运行模式：
  --user               免 root 用户级安装（默认 ~/.local/share/rovin/app 与 ~/.yourradar）
  --install-dir DIR    应用代码安装目录（系统模式默认 /opt/yourradar）
  --data-dir DIR       隔离数据目录 YOURRADAR_HOME（系统模式默认 /var/lib/yourradar）
  --backup-dir DIR     备份目录（系统模式默认 /var/backups/yourradar）
  --cache-dir DIR      Release 源码包缓存目录
  --bin-dir DIR        yourradar-pair 封装命令安装目录
  --run-user USER      systemd 运行用户（系统模式默认 yourradar，严禁 root）
  --port PORT          监听端口（默认 8787）
  --https-port PORT    Tailscale HTTPS 配对端口（默认 8743）
  --tailscale          在 systemd 服务中启用 --tailscale 同账号直连（升级默认沿用旧配置）
  --no-tailscale       在 systemd 服务中显式关闭 --tailscale
  --install-deps       仅通过发行版包管理器安装基础包（python3/ca-certificates/qrencode）
  --no-systemd         不写入或操作 systemd 服务
  --python PATH        显式指定 Python 3.11+ 路径
  --check-only         仅检查前置依赖
  --dry-run            仅校验参数与环境，不改动磁盘
  --backup FILE        restore 命令使用的备份 .tar.gz 路径
  --output FILE        backup 命令输出的 .tar.gz 路径
  --force              restore 覆盖非空数据目录（旧目录自动保留为 .pre-restore-*）
  -h, --help           显示此帮助
EOF
}

BACKUP_FILE=""
OUTPUT_FILE=""
FORCE_RESTORE=0

if [[ $# -gt 0 ]]; then
  case "$1" in
    install|upgrade|check|backup|restore|rollback)
      ACTION="$1"
      shift
      ;;
  esac
fi

while [[ $# -gt 0 ]]; do
  case "$1" in
    --user) USER_MODE=1; shift ;;
    --no-systemd) NO_SYSTEMD=1; shift ;;
    --install-deps) INSTALL_DEPS=1; shift ;;
    --check-only) CHECK_ONLY=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --tailscale) ENABLE_TAILSCALE=1; shift ;;
    --no-tailscale) ENABLE_TAILSCALE=0; shift ;;
    --force) FORCE_RESTORE=1; shift ;;
    --run-user) RUN_USER="$2"; shift 2 ;;
    --install-dir) INSTALL_DIR="$2"; shift 2 ;;
    --data-dir) DATA_DIR="$2"; shift 2 ;;
    --backup-dir) BACKUP_DIR="$2"; shift 2 ;;
    --cache-dir) CACHE_DIR="$2"; shift 2 ;;
    --bin-dir) BIN_DIR="$2"; shift 2 ;;
    --port) PORT="$2"; shift 2 ;;
    --https-port) HTTPS_PORT="$2"; shift 2 ;;
    --python) PYTHON_BIN="$2"; shift 2 ;;
    --source) SOURCE_DIR="$2"; shift 2 ;;
    --archive) ARCHIVE_PATH="$2"; shift 2 ;;
    --version) VERSION="$2"; shift 2 ;;
    --repo) REPO="$2"; shift 2 ;;
    --sha256) SHA256_SPEC="$2"; shift 2 ;;
    --backup) BACKUP_FILE="$2"; shift 2 ;;
    --output) OUTPUT_FILE="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "未知参数：$1" >&2; usage >&2; exit 2 ;;
  esac
done

log() { printf '\n[Rovin] %s\n' "$*"; }

# 默认路径设置
if [[ "$USER_MODE" -eq 1 ]]; then
  NO_SYSTEMD=1
  INSTALL_DIR="${INSTALL_DIR:-$HOME/.local/share/rovin/app}"
  DATA_DIR="${DATA_DIR:-$HOME/.yourradar}"
  BACKUP_DIR="${BACKUP_DIR:-$HOME/.local/share/rovin/backups}"
  CACHE_DIR="${CACHE_DIR:-$HOME/.local/share/rovin/cache}"
  ENV_FILE="${ENV_FILE:-$DATA_DIR/.env}"
  BIN_DIR="${BIN_DIR:-$HOME/.local/bin}"
else
  INSTALL_DIR="${INSTALL_DIR:-/opt/yourradar}"
  DATA_DIR="${DATA_DIR:-/var/lib/yourradar}"
  BACKUP_DIR="${BACKUP_DIR:-/var/backups/yourradar}"
  CACHE_DIR="${CACHE_DIR:-/var/cache/yourradar}"
  ENV_FILE="${ENV_FILE:-/etc/yourradar/env}"
  BIN_DIR="${BIN_DIR:-/usr/local/bin}"
fi

# 路径转原生格式（兼容 Git Bash / MSYS2 本地验证）
native_path() {
  if command -v cygpath >/dev/null 2>&1; then
    cygpath -m "$1"
  else
    printf '%s' "$1"
  fi
}

find_python() {
  if [[ -n "$PYTHON_BIN" ]]; then
    printf '%s' "$PYTHON_BIN"
    return 0
  fi
  for cand in python3 python; do
    if command -v "$cand" >/dev/null 2>&1; then
      if "$cand" -c 'import sys, sqlite3; assert sys.version_info >= (3, 11); sqlite3.connect(":memory:").execute("CREATE VIRTUAL TABLE _t USING fts5(x)")' >/dev/null 2>&1; then
        command -v "$cand"
        return 0
      fi
    fi
  done
  return 1
}

if [[ "$USER_MODE" -eq 0 && "$ACTION" != "check" && "$CHECK_ONLY" -eq 0 ]]; then
  if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
    echo "系统模式需要 root/sudo 权限以创建隔离运行用户 ${RUN_USER} 并配置 systemd；普通用户请加 --user。" >&2
    exit 1
  fi
  if [[ "$RUN_USER" == "root" ]]; then
    echo "安全限制：禁止以 root 作为 Rovin 常驻服务运行用户，请使用 --run-user yourradar。" >&2
    exit 1
  fi
fi

# 仅使用系统受信任包管理器按需安装基础依赖，严禁 curl|sh
if [[ "$INSTALL_DEPS" -eq 1 && "$USER_MODE" -eq 0 ]]; then
  if command -v apt-get >/dev/null 2>&1; then
    log "通过 apt-get 安装基础系统依赖（不执行外部下载脚本）..."
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -qq
    apt-get install -y -qq ca-certificates python3 qrencode tar >/dev/null
  elif command -v dnf >/dev/null 2>&1; then
    log "通过 dnf 安装基础系统依赖..."
    dnf install -y -q ca-certificates python3 qrencode tar >/dev/null
  else
    log "未检测到受支持的系统包管理器（apt-get/dnf），请手动安装 Python 3.11+（含 SQLite FTS5）。"
  fi
fi

if ! PYTHON_BIN="$(find_python)"; then
  echo "错误：未找到带 SQLite FTS5 的 Python 3.11+。请先通过发行版包管理器安装或用 --python 指定路径。" >&2
  exit 1
fi

DEPLOY_PY_NATIVE="$(native_path "$DEPLOY_PY")"

if [[ "$ACTION" == "check" || "$CHECK_ONLY" -eq 1 ]]; then
  "$PYTHON_BIN" -X utf8 "$DEPLOY_PY_NATIVE" check --mode server --python "$(native_path "$PYTHON_BIN")"
  exit $?
fi

if [[ "$ACTION" == "backup" ]]; then
  OUT="${OUTPUT_FILE:-$BACKUP_DIR/rovin-manual-$(date -u +%Y%m%dT%H%M%SZ).tar.gz}"
  "$PYTHON_BIN" -X utf8 "$DEPLOY_PY_NATIVE" backup \
    --data-dir "$(native_path "$DATA_DIR")" \
    --output "$(native_path "$OUT")"
  exit $?
fi

if [[ "$ACTION" == "restore" ]]; then
  if [[ -z "$BACKUP_FILE" ]]; then
    echo "错误：restore 需要指定 --backup FILE。" >&2
    exit 2
  fi
  if [[ "$NO_SYSTEMD" -eq 0 && "$USER_MODE" -eq 0 ]] && command -v systemctl >/dev/null 2>&1; then
    systemctl stop yourradar.service >/dev/null 2>&1 || true
  fi
  RESTORE_ARGS=(restore --backup "$(native_path "$BACKUP_FILE")" --data-dir "$(native_path "$DATA_DIR")")
  [[ -n "$SHA256_SPEC" ]] && RESTORE_ARGS+=(--sha256 "$SHA256_SPEC")
  [[ "$FORCE_RESTORE" -eq 1 ]] && RESTORE_ARGS+=(--force)
  "$PYTHON_BIN" -X utf8 "$DEPLOY_PY_NATIVE" "${RESTORE_ARGS[@]}"
  if [[ "$USER_MODE" -eq 0 ]]; then
    chown -R "$RUN_USER:$RUN_USER" "$DATA_DIR"
    chmod 700 "$DATA_DIR"
  fi
  if [[ "$NO_SYSTEMD" -eq 0 && "$USER_MODE" -eq 0 ]] && command -v systemctl >/dev/null 2>&1; then
    systemctl start yourradar.service || true
  fi
  exit 0
fi

if [[ "$ACTION" == "rollback" ]]; then
  if [[ "$NO_SYSTEMD" -eq 0 && "$USER_MODE" -eq 0 ]] && command -v systemctl >/dev/null 2>&1; then
    systemctl stop yourradar.service >/dev/null 2>&1 || true
  fi
  "$PYTHON_BIN" -X utf8 "$DEPLOY_PY_NATIVE" rollback \
    --install-dir "$(native_path "$INSTALL_DIR")" \
    --data-dir "$(native_path "$DATA_DIR")" \
    --python "$(native_path "$PYTHON_BIN")"
  if [[ "$USER_MODE" -eq 0 ]]; then
    chown -R "root:$RUN_USER" "$INSTALL_DIR"
    chmod -R g+rX,o-w "$INSTALL_DIR"
    chown -R "$RUN_USER:$RUN_USER" "$DATA_DIR"
    chmod 700 "$DATA_DIR"
  fi
  if [[ "$NO_SYSTEMD" -eq 0 && "$USER_MODE" -eq 0 ]] && command -v systemctl >/dev/null 2>&1; then
    systemctl start yourradar.service
  fi
  exit 0
fi

# install / upgrade 流程
if [[ -z "$SOURCE_DIR" && -z "$ARCHIVE_PATH" && -z "$VERSION" ]]; then
  if [[ -f "$REPO_ROOT/yourradar.py" ]]; then
    SOURCE_DIR="$REPO_ROOT"
  else
    echo "错误：请指定 --source、--archive 或 --version。" >&2
    exit 2
  fi
fi

# 创建非 root 系统运行账户
if [[ "$USER_MODE" -eq 0 && "$DRY_RUN" -eq 0 ]]; then
  if ! id -u "$RUN_USER" >/dev/null 2>&1; then
    log "创建专用非 root 运行用户：$RUN_USER"
    NOLOGIN_BIN="$(command -v nologin || echo /usr/sbin/nologin)"
    useradd --system --home-dir "$DATA_DIR" --create-home --shell "$NOLOGIN_BIN" "$RUN_USER"
  fi
fi

SERVICE_WAS_ACTIVE=0
if [[ "$NO_SYSTEMD" -eq 0 && "$USER_MODE" -eq 0 && "$DRY_RUN" -eq 0 ]] && command -v systemctl >/dev/null 2>&1; then
  if systemctl is-active --quiet yourradar.service 2>/dev/null; then
    SERVICE_WAS_ACTIVE=1
    log "升级前暂停 yourradar.service，确保数据库一致性快照..."
    systemctl stop yourradar.service
  fi
fi

DEPLOY_ARGS=(
  "$ACTION"
  --mode server
  --install-dir "$(native_path "$INSTALL_DIR")"
  --data-dir "$(native_path "$DATA_DIR")"
  --backup-dir "$(native_path "$BACKUP_DIR")"
  --cache-dir "$(native_path "$CACHE_DIR")"
  --python "$(native_path "$PYTHON_BIN")"
  --keep-previous
)
if [[ -n "$SOURCE_DIR" ]]; then
  DEPLOY_ARGS+=(--source "$(native_path "$SOURCE_DIR")")
elif [[ -n "$ARCHIVE_PATH" ]]; then
  DEPLOY_ARGS+=(--archive "$(native_path "$ARCHIVE_PATH")")
else
  DEPLOY_ARGS+=(--version "$VERSION" --repo "$REPO")
fi
[[ -n "$SHA256_SPEC" ]] && DEPLOY_ARGS+=(--sha256 "$SHA256_SPEC")
[[ "$DRY_RUN" -eq 1 ]] && DEPLOY_ARGS+=(--dry-run)

# 升级时自动沿用旧 systemd 单元中的 --tailscale 配置（除非显式 --no-tailscale）
if [[ -z "$ENABLE_TAILSCALE" ]]; then
  if [[ -f /etc/systemd/system/yourradar.service ]] && grep -q -- '--tailscale' /etc/systemd/system/yourradar.service 2>/dev/null; then
    ENABLE_TAILSCALE=1
  else
    ENABLE_TAILSCALE=0
  fi
fi

log "执行干净部署（$ACTION -> $INSTALL_DIR，数据目录 $DATA_DIR）..."
if ! "$PYTHON_BIN" -X utf8 "$DEPLOY_PY_NATIVE" "${DEPLOY_ARGS[@]}"; then
  if [[ "$SERVICE_WAS_ACTIVE" -eq 1 && "$NO_SYSTEMD" -eq 0 && "$USER_MODE" -eq 0 ]] && command -v systemctl >/dev/null 2>&1; then
    log "部署未完成，自动恢复先前运行中的 yourradar.service..."
    chown -R "root:$RUN_USER" "$INSTALL_DIR" 2>/dev/null || true
    chown -R "$RUN_USER:$RUN_USER" "$DATA_DIR" 2>/dev/null || true
    systemctl start yourradar.service || true
  fi
  exit 1
fi

if [[ "$DRY_RUN" -eq 1 ]]; then
  exit 0
fi

# 凭据文件（仅首次生成，升级绝不覆盖；绝不改动已存在的非专属父目录权限如 /etc）
ENV_DIR="$(dirname "$ENV_FILE")"
ENV_DIR_CREATED=0
if [[ ! -d "$ENV_DIR" ]]; then
  mkdir -p "$ENV_DIR"
  ENV_DIR_CREATED=1
fi
mkdir -p "$DATA_DIR"
chmod 700 "$DATA_DIR"
if [[ ! -f "$ENV_FILE" ]]; then
  TOKEN="$("$PYTHON_BIN" -c 'import secrets; print(secrets.token_urlsafe(32))')"
  umask 077
  cat >"$ENV_FILE" <<EOF
PYTHONUTF8=1
PYTHONDONTWRITEBYTECODE=1
YOURRADAR_HOME=$(native_path "$DATA_DIR")
YOURRADAR_TOKEN=$TOKEN
EOF
  log "已首次生成访问凭据（升级时保留）：$ENV_FILE"
fi

if [[ "$USER_MODE" -eq 0 ]]; then
  chown -R "root:$RUN_USER" "$INSTALL_DIR"
  chmod -R g+rX,o-w "$INSTALL_DIR"
  chown -R "$RUN_USER:$RUN_USER" "$DATA_DIR"
  chmod 700 "$DATA_DIR"
  if [[ "$ENV_DIR" == "/etc/yourradar" || "$ENV_DIR_CREATED" -eq 1 ]]; then
    chown "root:$RUN_USER" "$ENV_DIR"
    chmod 750 "$ENV_DIR"
  fi
  chown "root:$RUN_USER" "$ENV_FILE"
  chmod 640 "$ENV_FILE"
else
  chmod 600 "$ENV_FILE" 2>/dev/null || true
fi

# 安装便捷配对封装命令
mkdir -p "$BIN_DIR"
cat >"$BIN_DIR/yourradar-pair" <<EOF
#!/usr/bin/env bash
set -euo pipefail
export YOURRADAR_HOME="$(native_path "$DATA_DIR")"
exec "$PYTHON_BIN" -X utf8 "$(native_path "$INSTALL_DIR/yourradar.py")" pair --port "$PORT" --https-port "$HTTPS_PORT" "\$@"
EOF
chmod 755 "$BIN_DIR/yourradar-pair"

# 配置并验证最小权限 systemd 服务
if [[ "$NO_SYSTEMD" -eq 0 && "$USER_MODE" -eq 0 ]] && command -v systemctl >/dev/null 2>&1; then
  PROTECT_HOME="true"
  case "$DATA_DIR:$INSTALL_DIR" in
    /root|/root/*|*:/root|*:/root/*)
      echo "错误：系统模式以非 root 用户 $RUN_USER 运行，不能将安装或数据目录放在 /root 下；请改用 /opt/yourradar 与 /var/lib/yourradar。" >&2
      exit 1
      ;;
    /home|/home/*|*:/home|*:/home/*|/run/user|/run/user/*|*:/run/user|*:/run/user/*)
      PROTECT_HOME="no"
      log "提示：检测到安装或数据目录位于 /home 或 /run/user，systemd 的 ProtectHome=true 会阻塞访问；已自动设为 ProtectHome=no（建议生产环境使用 /opt/yourradar 与 /var/lib/yourradar 以保持 ProtectHome=true）。"
      ;;
  esac
  TS_FLAG=""
  [[ "$ENABLE_TAILSCALE" -eq 1 ]] && TS_FLAG=" --tailscale"
  log "写入非 root systemd 服务（User=$RUN_USER，ProtectHome=$PROTECT_HOME）..."
  cat >/etc/systemd/system/yourradar.service <<EOF
[Unit]
Description=Rovin Personal Intelligence Host
After=network-online.target tailscaled.service
Wants=network-online.target

[Service]
Type=simple
User=$RUN_USER
Group=$RUN_USER
WorkingDirectory=$INSTALL_DIR
EnvironmentFile=$ENV_FILE
ExecStart=$PYTHON_BIN -X utf8 $INSTALL_DIR/yourradar.py start --host 127.0.0.1 --port $PORT$TS_FLAG
Restart=always
RestartSec=5
UMask=0077
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=$PROTECT_HOME
ReadWritePaths=$DATA_DIR

[Install]
WantedBy=multi-user.target
EOF
  systemctl daemon-reload
  systemctl enable --now yourradar.service
  systemctl restart yourradar.service

  HEALTHY=0
  for _ in $(seq 1 20); do
    if ENV_FILE_PATH="$(native_path "$ENV_FILE")" CHECK_PORT="$PORT" "$PYTHON_BIN" -c "
import json, os, urllib.request
tok = ''
with open(os.environ['ENV_FILE_PATH'], encoding='utf-8') as f:
    for line in f:
        if line.startswith('YOURRADAR_TOKEN='):
            tok = line.split('=', 1)[1].strip().strip('\"\'')
            break
req = urllib.request.Request(
    'http://127.0.0.1:' + os.environ['CHECK_PORT'] + '/v1/mobile',
    headers={'Authorization': 'Bearer ' + tok},
)
with urllib.request.urlopen(req, timeout=2) as r:
    assert r.status == 200
    json.loads(r.read().decode('utf-8'))
" >/dev/null 2>&1; then
      HEALTHY=1
      break
    fi
    sleep 0.5
  done

  if [[ "$HEALTHY" -ne 1 ]]; then
    echo "错误：新版本启动后健康检查未通过，自动回滚上一版本..." >&2
    if [[ "$SERVICE_WAS_ACTIVE" -eq 1 && -d "$INSTALL_DIR.previous" ]]; then
      systemctl stop yourradar.service || true
      "$PYTHON_BIN" -X utf8 "$DEPLOY_PY_NATIVE" rollback \
        --install-dir "$(native_path "$INSTALL_DIR")" \
        --data-dir "$(native_path "$DATA_DIR")" \
        --python "$(native_path "$PYTHON_BIN")"
      chown -R "root:$RUN_USER" "$INSTALL_DIR"
      chmod -R g+rX,o-w "$INSTALL_DIR"
      chown -R "$RUN_USER:$RUN_USER" "$DATA_DIR"
      chmod 700 "$DATA_DIR"
      systemctl start yourradar.service || true
    fi
    exit 1
  fi
  log "systemd 服务健康检查通过（GET http://127.0.0.1:$PORT/v1/mobile -> 200）。"
else
  log "已完成非 systemd 安装。手动启动示例："
  echo "  YOURRADAR_HOME=\"$(native_path "$DATA_DIR")\" \"$(native_path "$PYTHON_BIN")\" -X utf8 \"$(native_path "$INSTALL_DIR/yourradar.py")\" start --host 127.0.0.1 --port $PORT"
fi

log "可选前置提醒（不自动执行外部下载脚本）："
echo "  - 原生 Agent 对话需要 Node.js 24+ 及对应 CLI（如 opencode/codex/claude），请按官方签名仓库手动安装。"
echo "  - 如需多设备直连或扫码配对，请手动通过发行版官方仓库安装并登录 Tailscale，然后运行 yourradar-pair。"
