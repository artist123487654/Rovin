#!/usr/bin/env bash
# Rovin (YourRadar) Linux 正式安装与升级脚本
# 原则：
# 1. 不复制整仓库（由 deploy/rovin_deploy.py 过滤出干净服务端源码）。
# 2. 不以 root 运行常驻服务（系统模式使用独立非 root 用户 yourradar；也支持 --user 免 root 安装）。
# 3. 严禁管道执行未验证远端脚本；缺失运行环境（Python 3.11+ 含 FTS5 / Node.js 24+ / ACP 兼容 OpenCode 1.x）
#    仅从官方受信任发行源下载并校验 SHA-256，安装至独立隔离目录，不覆盖系统 Python/Node。
# 4. 严格隔离代码目录与数据目录（.yourradar / /var/lib/yourradar），升级前自动做 SQLite 一致性备份，失败自动回滚。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
DEPLOY_PY="$SCRIPT_DIR/rovin_deploy.py"

# 固定受信任官方运行时版本与校验和（仅缺失时自动装到隔离目录，绝不覆盖系统环境）
PINNED_PYTHON_RELEASE="20261215"
PINNED_PYTHON_VERSION="3.12.16"
PINNED_NODE_VERSION="v24.24.0"
# OpenCode 1.19.6 对应 npm 包 opencode-ai@1.19.6（v1 ACP 协议，已验证兼容 Rovin 现有 acp.ts 与 OPENCODE_CONFIG_CONTENT；
# 注意：npm 包名不是 opencode，@opencode/cli 为 v2 架构）
PINNED_OPENCODE_VERSION="v1.19.6"

ACTION="install"
USER_MODE=0
NO_SYSTEMD=0
INSTALL_DEPS=0
AUTO_RUNTIME=1
CHECK_ONLY=0
DRY_RUN=0
ENABLE_TAILSCALE=""

RUN_USER="${YOURRADAR_USER:-yourradar}"
INSTALL_DIR="${YOURRADAR_INSTALL_DIR:-}"
DATA_DIR="${YOURRADAR_HOME:-}"
RUNTIME_DIR="${YOURRADAR_RUNTIME_DIR:-}"
BACKUP_DIR="${YOURRADAR_BACKUP_DIR:-}"
CACHE_DIR="${YOURRADAR_CACHE_DIR:-}"
ENV_FILE="${YOURRADAR_ENV_FILE:-}"
BIN_DIR="${YOURRADAR_BIN_DIR:-}"
PORT="${YOURRADAR_PORT:-8787}"
HTTPS_PORT="${YOURRADAR_HTTPS_PORT:-8743}"
PYTHON_BIN="${YOURRADAR_PYTHON:-}"
NODE_BIN="${YOURRADAR_NODE:-}"
OPENCODE_BIN="${YOURRADAR_OPENCODE:-}"

SOURCE_DIR=""
ARCHIVE_PATH=""
VERSION=""
ALLOW_PRERELEASE=0
REF=""
REPO="${YOURRADAR_GITHUB_REPO:-artist123487654/Rovin}"
SHA256_SPEC=""

# Keep the bootstrap standalone when passed to bash on stdin.
install_locale="${LC_ALL:-${LC_MESSAGES:-${LANG:-en}}}"
choose_text() {
  case "$install_locale" in
    zh*|ZH*) printf '%s' "$2" ;;
    *) printf '%s' "$1" ;;
  esac
}
say() { choose_text "$1" "$2"; printf '\n'; }

usage() {
  if [[ "$install_locale" != zh* && "$install_locale" != ZH* ]]; then
    cat <<'EOF'
  bash deploy/install-server.sh [install|upgrade|check|backup|restore|rollback] [options]

Choose one source for install or upgrade (defaults to the local checkout or main).
  --source DIR         Local source tree
  --archive FILE       Local source or release archive (.tar.gz or .zip)
  --ref REF            GitHub branch, tag or commit
  --allow-prerelease   Permit the selected pre-release
  --version TAG|latest GitHub release
  --repo OWNER/REPO    GitHub repository (default artist123487654/Rovin)
  --sha256 HEX|FILE    Expected archive hash or checksum file

Installation and runtime
  --user               Install for this user under ~/.local/share/rovin and ~/.yourradar
  --install-dir DIR    Application directory (system default /opt/yourradar)
  --data-dir DIR       Separate YOURRADAR_HOME (system default /var/lib/yourradar)
  --runtime-dir DIR    Private runtimes (system default /opt/yourradar-runtime)
  --backup-dir DIR     Backups (system default /var/backups/yourradar)
  --cache-dir DIR      Source and runtime cache
  --bin-dir DIR        Wrapper directory for yourradar-pair and rovin-host
  --run-user USER      Non-root service account (default yourradar)
  --port PORT          Host port (default 8787)
  --https-port PORT    Tailscale HTTPS pairing port (default 8743)
  --tailscale          Enable same-account direct access (install Tailscale separately)
  --no-tailscale       Disable direct access
  --install-deps       Install ca-certificates, tar, curl and qrencode via the OS
  --no-auto-runtime    Only use existing runtimes
  --no-systemd         Skip systemd service configuration
  --python PATH        Python 3.11+ with FTS5
  --node PATH          Node.js 24+
  --opencode PATH      ACP-compatible OpenCode
  --check-only         Check prerequisites
  --dry-run            Check arguments and prerequisites without installing
  --backup FILE        Input .tar.gz for restore
  --output FILE        Output .tar.gz for backup
  --force              Restore into a nonempty directory, keeping the old one as .pre-restore-*
  -h, --help           Show help
EOF
    return
  fi
  cat <<'EOF'
用法：
  bash deploy/install-server.sh [install|upgrade|check|backup|restore|rollback] [选项]

来源（install/upgrade 四选一；未指定时在仓库内默认当前源码，否则默认从 GitHub main 拉取）：
  --source DIR         从本地干净源码目录安装/升级
  --archive FILE       复用本地 .tar.gz / .zip 源码或 Release 包
  --ref REF            直接从固定 GitHub 仓库分支/标签/提交拉取（如 main，无需 Release）
  --allow-prerelease   允许安装指定的 GitHub 预发布版本
  --version TAG|latest 从固定 GitHub 仓库官方 Release 安装/升级（如 v1.7.0，兼容 rovin-v*）
  --repo OWNER/REPO    指定固定 GitHub 仓库（默认 artist123487654/Rovin）
  --sha256 HEX|FILE    校验归档 SHA-256

目录与运行模式：
  --user               免 root 用户级安装（默认 ~/.local/share/rovin/app 与 ~/.yourradar）
  --install-dir DIR    应用代码安装目录（系统模式默认 /opt/yourradar）
  --data-dir DIR       隔离数据目录 YOURRADAR_HOME（系统模式默认 /var/lib/yourradar）
  --runtime-dir DIR    隔离运行时目录（系统模式默认 /opt/yourradar-runtime，不覆盖系统工具）
  --backup-dir DIR     备份目录（系统模式默认 /var/backups/yourradar）
  --cache-dir DIR      源码与运行时归档缓存目录
  --bin-dir DIR        yourradar-pair / rovin-host 封装命令安装目录
  --run-user USER      systemd 运行用户（系统模式默认 yourradar，严禁 root）
  --port PORT          监听端口（默认 8787）
  --https-port PORT    Tailscale HTTPS 配对端口（默认 8743）
  --tailscale          启用 --tailscale 同账号直连（不安装也不强制 Tailscale）
  --no-tailscale       显式关闭 --tailscale
  --install-deps       仅通过发行版包管理器安装基础系统包（ca-certificates/tar/curl/qrencode）
  --no-auto-runtime    禁止自动下载缺失的隔离运行时（仅复用现有环境）
  --no-systemd         不写入或操作 systemd 服务
  --python PATH        显式指定 Python 3.11+（含 FTS5）路径
  --node PATH          显式指定 Node.js 24+ 路径
  --opencode PATH      显式指定兼容 ACP 的 OpenCode 路径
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
    --no-auto-runtime) AUTO_RUNTIME=0; shift ;;
    --check-only) CHECK_ONLY=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --tailscale) ENABLE_TAILSCALE=1; shift ;;
    --no-tailscale) ENABLE_TAILSCALE=0; shift ;;
    --force) FORCE_RESTORE=1; shift ;;
    --run-user) RUN_USER="$2"; shift 2 ;;
    --install-dir) INSTALL_DIR="$2"; shift 2 ;;
    --data-dir) DATA_DIR="$2"; shift 2 ;;
    --runtime-dir) RUNTIME_DIR="$2"; shift 2 ;;
    --backup-dir) BACKUP_DIR="$2"; shift 2 ;;
    --cache-dir) CACHE_DIR="$2"; shift 2 ;;
    --bin-dir) BIN_DIR="$2"; shift 2 ;;
    --port) PORT="$2"; shift 2 ;;
    --https-port) HTTPS_PORT="$2"; shift 2 ;;
    --python) PYTHON_BIN="$2"; shift 2 ;;
    --node) NODE_BIN="$2"; shift 2 ;;
    --opencode) OPENCODE_BIN="$2"; shift 2 ;;
    --source) SOURCE_DIR="$2"; shift 2 ;;
    --archive) ARCHIVE_PATH="$2"; shift 2 ;;
    --allow-prerelease) ALLOW_PRERELEASE=1; shift ;;
    --version) VERSION="$2"; shift 2 ;;
    --ref) REF="$2"; shift 2 ;;
    --repo) REPO="$2"; shift 2 ;;
    --sha256) SHA256_SPEC="$2"; shift 2 ;;
    --backup) BACKUP_FILE="$2"; shift 2 ;;
    --output) OUTPUT_FILE="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) say "Unknown option $1" "未知参数：$1" >&2; usage >&2; exit 2 ;;
  esac
done

log() { printf '\n[Rovin] '; say "$1" "${2:-$1}"; }

# 默认路径设置
if [[ "$USER_MODE" -eq 1 ]]; then
  NO_SYSTEMD=1
  INSTALL_DIR="${INSTALL_DIR:-$HOME/.local/share/rovin/app}"
  DATA_DIR="${DATA_DIR:-$HOME/.yourradar}"
  RUNTIME_DIR="${RUNTIME_DIR:-$HOME/.local/share/rovin/runtime}"
  BACKUP_DIR="${BACKUP_DIR:-$HOME/.local/share/rovin/backups}"
  CACHE_DIR="${CACHE_DIR:-$HOME/.local/share/rovin/cache}"
  ENV_FILE="${ENV_FILE:-$DATA_DIR/.env}"
  BIN_DIR="${BIN_DIR:-$HOME/.local/bin}"
else
  INSTALL_DIR="${INSTALL_DIR:-/opt/yourradar}"
  DATA_DIR="${DATA_DIR:-/var/lib/yourradar}"
  if [[ -z "$RUNTIME_DIR" ]]; then
    if [[ "$INSTALL_DIR" == "/opt/yourradar" ]]; then
      RUNTIME_DIR="/opt/yourradar-runtime"
    else
      RUNTIME_DIR="${INSTALL_DIR}-runtime"
    fi
  fi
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

# 运行架构与 libc 检测
detect_linux_platform() {
  local os_name="${ROVIN_FORCE_OS:-$(uname -s)}"
  if [[ "$os_name" != "Linux" ]]; then
    return 1
  fi
  local arch_raw="${ROVIN_FORCE_ARCH:-$(uname -m)}"
  case "$arch_raw" in
    x86_64|amd64|x64) LINUX_ARCH="x64" ;;
    aarch64|arm64) LINUX_ARCH="arm64" ;;
    *)
      say "Automatic runtime setup supports x86_64 and arm64 only. Detected $arch_raw." "错误：暂不支持自动安装此 CPU 架构的隔离运行时：$arch_raw（仅支持 x86_64/arm64）。" >&2
      LINUX_ARCH=""
      ;;
  esac
  if [[ -n "${ROVIN_FORCE_LIBC:-}" ]]; then
    LINUX_LIBC="$ROVIN_FORCE_LIBC"
  elif ls /lib/ld-musl-*.so* >/dev/null 2>&1 || (ldd --version 2>&1 | grep -qi musl); then
    LINUX_LIBC="musl"
  else
    LINUX_LIBC="gnu"
  fi
  if [[ -n "${ROVIN_FORCE_AVX2:-}" ]]; then
    CPU_HAS_AVX2="$ROVIN_FORCE_AVX2"
  elif [[ "$LINUX_ARCH" == "x64" && -r /proc/cpuinfo ]] && ! grep -qiE '\bavx2\b' /proc/cpuinfo; then
    CPU_HAS_AVX2=0
  else
    CPU_HAS_AVX2=1
  fi
  [[ -n "$LINUX_ARCH" ]]
}

# 系统模式禁止复用位于 /root（或被 ProtectHome 屏蔽的 /home、/run/user）下的个人工具，以免服务账号无权执行
path_accessible_for_service() {
  local bin_path="$1"
  [[ -n "$bin_path" && -e "$bin_path" ]] || return 1
  if [[ "$USER_MODE" -eq 1 ]]; then
    return 0
  fi
  local resolved="$bin_path"
  if command -v readlink >/dev/null 2>&1; then
    resolved="$(readlink -f "$bin_path" 2>/dev/null || printf '%s' "$bin_path")"
  fi
  case "$bin_path:$resolved" in
    /root|/root/*|*:/root|*:/root/*)
      return 1
      ;;
    /home|/home/*|*:/home|*:/home/*|/run/user|/run/user/*|*:/run/user|*:/run/user/*)
      # 仅当用户显式把目录设在 /home 下（从而放宽 ProtectHome）时才允许复用 /home
      case "$DATA_DIR:$INSTALL_DIR:$RUNTIME_DIR" in
        /home|/home/*|*:/home|*:/home/*|/run/user|/run/user/*|*:/run/user|*:/run/user/*) return 0 ;;
        *) return 1 ;;
      esac
      ;;
  esac
  return 0
}

# 严格 HTTPS 下载受信任归档（不管道给 shell）
download_trusted_archive() {
  local url="$1"
  local dest="$2"
  case "$url" in
    https://github.com/*|https://objects.githubusercontent.com/*|https://release-assets.githubusercontent.com/*|https://nodejs.org/*)
      ;;
    *)
      say "Untrusted runtime download URL $url" "错误：拒绝访问非受信任运行时下载地址：$url" >&2
      return 1
      ;;
  esac
  if command -v curl >/dev/null 2>&1; then
    curl --proto '=https' --tlsv1.2 -fL --silent --show-error --retry 2 --connect-timeout 15 --max-time 300 \
      -H "User-Agent: Rovin-Deploy/1.0" -o "$dest" "$url"
  elif command -v wget >/dev/null 2>&1; then
    wget --https-only --secure-protocol=TLSv1_2 -q --tries=2 --timeout=30 \
      --user-agent="Rovin-Deploy/1.0" -O "$dest" "$url"
  else
    say "Install curl or wget to download runtimes." "错误：自动准备运行时需要 curl 或 wget。" >&2
    return 1
  fi
}

verify_file_sha256() {
  local file="$1"
  local expected="$2"
  local actual=""
  if command -v sha256sum >/dev/null 2>&1; then
    actual="$(sha256sum "$file" | awk '{print tolower($1)}')"
  elif command -v shasum >/dev/null 2>&1; then
    actual="$(shasum -a 256 "$file" | awk '{print tolower($1)}')"
  elif [[ -n "${PYTHON_BIN:-}" && -x "${PYTHON_BIN:-}" ]]; then
    actual="$("$PYTHON_BIN" -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$file")"
  else
    say "Install sha256sum or shasum for runtime verification." "错误：缺少 sha256sum/shasum，无法校验运行时归档 SHA-256。" >&2
    return 1
  fi
  if [[ "$actual" != "$expected" ]]; then
    say "Archive SHA-256 mismatch (file=$(basename "$file") expected=$expected actual=$actual)." "错误：归档 SHA-256 校验失败（file=$(basename "$file") expected=$expected actual=$actual）。" >&2
    return 1
  fi
}

check_tar_safe() {
  local archive="$1"
  local entry=""
  while IFS= read -r entry; do
    if [[ "$entry" == /* || "$entry" == ".." || "$entry" == ../* || "$entry" == */../* || "$entry" == */.. ]]; then
      say "Unsafe archive entry $entry" "错误：拒绝包含非法路径的归档条目：$entry" >&2
      return 1
    fi
  done < <(tar -tzf "$archive")
}

# 以非 root 服务账号执行（仅在系统模式且运行用户已存在时切换）
run_probe() {
  if [[ "$USER_MODE" -eq 0 && "$DRY_RUN" -eq 0 && "$ACTION" != "check" && "$CHECK_ONLY" -eq 0 ]] && id -u "$RUN_USER" >/dev/null 2>&1; then
    run_as_service_user "$@"
  else
    "$@"
  fi
}

# 校验 Python 3.11+ 含 SQLite FTS5
check_python_bin() {
  local cand="$1"
  [[ -n "$cand" ]] || return 1
  run_probe "$cand" -c 'import sys, sqlite3; assert sys.version_info >= (3, 11); sqlite3.connect(":memory:").execute("CREATE VIRTUAL TABLE _t USING fts5(x)")' >/dev/null 2>&1
}

# 校验 Node.js 24+ 及原生 TypeScript 执行能力
check_node_bin() {
  local cand="$1"
  [[ -n "$cand" ]] || return 1
  run_probe "$cand" -e 'const major = Number(process.versions.node.split(".")[0]); const ok: boolean = major >= 24; if (!ok) process.exit(1);' >/dev/null 2>&1
}

# 校验兼容现有 ACP 的 OpenCode（1.x + opencode acp --help 可通过）
check_opencode_bin() {
  local cand="$1"
  local allow_any_major="${2:-0}"
  [[ -n "$cand" ]] || return 1
  local ver=""
  ver="$(run_probe "$cand" --version 2>/dev/null | head -n 1 || true)"
  if [[ "$allow_any_major" -eq 0 && -n "$ver" ]]; then
    local major=""
    major="$(printf '%s' "$ver" | sed -nE 's/^v?([0-9]+)\.[0-9]+.*/\1/p')"
    if [[ -n "$major" && "$major" != "1" ]]; then
      return 1
    fi
  fi
  run_probe "$cand" acp --help >/dev/null 2>&1
}

# 隔离运行时通用下载与缓存（仅下载+校验，不执行任何远端安装脚本）
fetch_verified_runtime_tarball() {
  local url="$1"
  local expected_sha="$2"
  local cache_name="$3"
  mkdir -p "$CACHE_DIR/runtime"
  local cached="$CACHE_DIR/runtime/$cache_name"
  if [[ -f "$cached" ]] && verify_file_sha256 "$cached" "$expected_sha" 2>/dev/null; then
    printf '%s' "$cached"
    return 0
  fi
  local tmp_dl="$CACHE_DIR/runtime/.dl-${cache_name}.$$.tmp"
  rm -f "$tmp_dl"
  download_trusted_archive "$url" "$tmp_dl"
  if ! verify_file_sha256 "$tmp_dl" "$expected_sha"; then
    rm -f "$tmp_dl"
    return 1
  fi
  mv -f "$tmp_dl" "$cached"
  printf '%s' "$cached"
}

find_python() {
  if [[ -n "$PYTHON_BIN" ]]; then
    if check_python_bin "$PYTHON_BIN"; then
      printf '%s' "$PYTHON_BIN"
      return 0
    fi
    return 1
  fi
  if [[ -x "$RUNTIME_DIR/python/bin/python3" ]] && check_python_bin "$RUNTIME_DIR/python/bin/python3"; then
    printf '%s' "$RUNTIME_DIR/python/bin/python3"
    return 0
  fi
  for cand in python3 python3.13 python3.12 python3.11 python; do
    local p=""
    if p="$(command -v "$cand" 2>/dev/null)"; then
      if path_accessible_for_service "$p" && check_python_bin "$p"; then
        printf '%s' "$p"
        return 0
      fi
    fi
  done
  return 1
}

install_isolated_python() {
  detect_linux_platform || return 1
  local target_triple="" expected_sha=""
  case "${LINUX_ARCH}-${LINUX_LIBC}" in
    x64-gnu)
      target_triple="x86_64-unknown-linux-gnu"
      expected_sha="482ab7e324d42b0701f9ae88a8a86e9591b84a9a89d69e91d760796474609aad"
      ;;
    arm64-gnu)
      target_triple="aarch64-unknown-linux-gnu"
      expected_sha="377068f63325422b75679c9c1b3f9a73d5630ea545b289cfe4bc6b969dfd1c20"
      ;;
    x64-musl)
      target_triple="x86_64-unknown-linux-musl"
      expected_sha="0bc65be3823c51ce2d078b2c78dde841df212459401ce25a693ae7a61e1256ce"
      ;;
    arm64-musl)
      target_triple="aarch64-unknown-linux-musl"
      expected_sha="0525034afb43d2d55d1b56c6b8067c3d9a56f66998d16112f9063ca44e220a4c"
      ;;
    *)
      say "Install Python 3.11+ with FTS5 on ${LINUX_ARCH}-${LINUX_LIBC} and specify --python." "错误：暂不支持自动下载此架构的独立 Python（${LINUX_ARCH}-${LINUX_LIBC}），请手动安装 Python 3.11+（含 FTS5）并用 --python 指定。" >&2
      return 1
      ;;
  esac

  local fname="cpython-${PINNED_PYTHON_VERSION}+${PINNED_PYTHON_RELEASE}-${target_triple}-install_only_stripped.tar.gz"
  local url="https://github.com/astral-sh/python-build-standalone/releases/download/${PINNED_PYTHON_RELEASE}/cpython-${PINNED_PYTHON_VERSION}%2B${PINNED_PYTHON_RELEASE}-${target_triple}-install_only_stripped.tar.gz"
  log "Preparing isolated Python ${PINNED_PYTHON_VERSION} with SQLite FTS5..." "未检测到可用的 Python 3.11+（含 FTS5），正在准备隔离 Python ${PINNED_PYTHON_VERSION}（不覆盖系统 Python）..." >&2
  local tarball=""
  tarball="$(fetch_verified_runtime_tarball "$url" "$expected_sha" "$fname")"
  check_tar_safe "$tarball"

  mkdir -p "$RUNTIME_DIR/bin"
  local stage="$RUNTIME_DIR/.tmp-python-$$"
  rm -rf "$stage"
  mkdir -p "$stage"
  tar -xzf "$tarball" -C "$stage"
  if [[ ! -x "$stage/python/bin/python3" ]]; then
    rm -rf "$stage"
    say "Invalid Python archive layout." "错误：隔离 Python 归档结构异常。" >&2
    return 1
  fi
  rm -rf "$RUNTIME_DIR/python"
  mv "$stage/python" "$RUNTIME_DIR/python"
  rm -rf "$stage"
  ln -sfn ../python/bin/python3 "$RUNTIME_DIR/bin/python3"
  printf '%s' "$RUNTIME_DIR/python/bin/python3"
}

find_node() {
  if [[ -n "$NODE_BIN" ]]; then
    if check_node_bin "$NODE_BIN"; then
      printf '%s' "$NODE_BIN"
      return 0
    fi
    return 1
  fi
  if [[ -x "$RUNTIME_DIR/node/bin/node" ]] && check_node_bin "$RUNTIME_DIR/node/bin/node"; then
    printf '%s' "$RUNTIME_DIR/node/bin/node"
    return 0
  fi
  local p=""
  if p="$(command -v node 2>/dev/null)"; then
    if path_accessible_for_service "$p" && check_node_bin "$p"; then
      printf '%s' "$p"
      return 0
    fi
  fi
  return 1
}

install_isolated_node() {
  detect_linux_platform || return 1
  if [[ "$LINUX_LIBC" != "gnu" ]]; then
    say "Node.js binaries require glibc. On musl, install Node.js 24+ via the package manager and specify --node." "提示：官方 Node.js 预编译包仅面向 glibc；musl 系统请通过包管理器安装 Node.js 24+ 并用 --node 指定。" >&2
    return 1
  fi
  local expected_sha=""
  case "$LINUX_ARCH" in
    x64) expected_sha="dde10a3a9dc4b3a942ecd0aef322dd9ed3ad869eebe7988cfba8101efd6ea937" ;;
    arm64) expected_sha="b6f6681e3560e4d61ffbcd6686e25640624276f4b6b28015647bbeee0fb9a5a8" ;;
    *)
      say "Automatic Node.js 24+ installation is unavailable for $LINUX_ARCH." "错误：暂不支持自动下载此架构的 Node.js 24+（$LINUX_ARCH）。" >&2
      return 1
      ;;
  esac

  local fname="node-${PINNED_NODE_VERSION}-linux-${LINUX_ARCH}.tar.gz"
  local url="https://nodejs.org/dist/${PINNED_NODE_VERSION}/${fname}"
  log "Preparing isolated Node.js ${PINNED_NODE_VERSION}..." "未检测到可用的 Node.js 24+，正在准备隔离 Node.js ${PINNED_NODE_VERSION}（不覆盖系统 Node）..." >&2
  local tarball=""
  tarball="$(fetch_verified_runtime_tarball "$url" "$expected_sha" "$fname")"
  check_tar_safe "$tarball"

  mkdir -p "$RUNTIME_DIR/bin"
  local stage="$RUNTIME_DIR/.tmp-node-$$"
  rm -rf "$stage"
  mkdir -p "$stage"
  tar -xzf "$tarball" -C "$stage"
  local extracted="$stage/node-${PINNED_NODE_VERSION}-linux-${LINUX_ARCH}"
  if [[ ! -x "$extracted/bin/node" ]]; then
    rm -rf "$stage"
    say "Invalid Node.js archive layout." "错误：隔离 Node.js 归档结构异常。" >&2
    return 1
  fi
  rm -rf "$RUNTIME_DIR/node"
  mv "$extracted" "$RUNTIME_DIR/node"
  rm -rf "$stage"
  ln -sfn ../node/bin/node "$RUNTIME_DIR/bin/node"
  [[ -e "$RUNTIME_DIR/node/bin/npm" ]] && ln -sfn ../node/bin/npm "$RUNTIME_DIR/bin/npm"
  [[ -e "$RUNTIME_DIR/node/bin/npx" ]] && ln -sfn ../node/bin/npx "$RUNTIME_DIR/bin/npx"
  printf '%s' "$RUNTIME_DIR/node/bin/node"
}

find_opencode() {
  if [[ -n "$OPENCODE_BIN" ]]; then
    if check_opencode_bin "$OPENCODE_BIN" 1; then
      printf '%s' "$OPENCODE_BIN"
      return 0
    fi
    return 1
  fi
  if [[ -x "$RUNTIME_DIR/opencode/bin/opencode" ]] && check_opencode_bin "$RUNTIME_DIR/opencode/bin/opencode" 0; then
    printf '%s' "$RUNTIME_DIR/opencode/bin/opencode"
    return 0
  fi
  local p=""
  if p="$(command -v opencode 2>/dev/null)"; then
    if path_accessible_for_service "$p" && check_opencode_bin "$p" 0; then
      printf '%s' "$p"
      return 0
    fi
  fi
  return 1
}

install_isolated_opencode() {
  detect_linux_platform || return 1
  local variant="" expected_sha=""
  if [[ "$LINUX_ARCH" == "x64" ]]; then
    if [[ "$CPU_HAS_AVX2" -eq 0 ]]; then
      if [[ "$LINUX_LIBC" == "musl" ]]; then
        variant="linux-x64-baseline-musl"
        expected_sha="bc6b0d702163d859161ee8e43ea3f16d1bd43b305ac7ce17742eb01ba72489f3"
      else
        variant="linux-x64-baseline"
        expected_sha="8443113b3f3dfebf8b0fa91c4377e5519a62b9231732d9344a5df001e4a852b3"
      fi
    else
      if [[ "$LINUX_LIBC" == "musl" ]]; then
        variant="linux-x64-musl"
        expected_sha="2a22da39d0b69681272f4daeb51316244eda5c3d606d9e507d61bbf5c1b868a2"
      else
        variant="linux-x64"
        expected_sha="47734e08968b30cc22a0bffb6d9feeed76ad4aa743213a12122040392d09a057"
      fi
    fi
  elif [[ "$LINUX_ARCH" == "arm64" ]]; then
    if [[ "$LINUX_LIBC" == "musl" ]]; then
      variant="linux-arm64-musl"
      expected_sha="45407388777dfc1894591c9727c169f202ad92c75757038950630a0fbb12ca97"
    else
      variant="linux-arm64"
      expected_sha="5b68c1f4c5e75b4134e664cc8f36d634d64208d4fcfe5bcf3b48bab699c2dbac"
    fi
  else
    say "Automatic OpenCode installation is unavailable for $LINUX_ARCH." "错误：暂不支持自动下载此架构的 OpenCode（$LINUX_ARCH）。" >&2
    return 1
  fi

  local fname="opencode-${variant}.tar.gz"
  local url="https://github.com/anomalyco/opencode/releases/download/${PINNED_OPENCODE_VERSION}/${fname}"
  log "Preparing isolated OpenCode ${PINNED_OPENCODE_VERSION} with ACP support..." "未检测到兼容 ACP 的 OpenCode 1.x，正在准备隔离 OpenCode ${PINNED_OPENCODE_VERSION}（对应 opencode-ai@1.19.6，不覆盖系统 CLI）..." >&2
  local tarball=""
  tarball="$(fetch_verified_runtime_tarball "$url" "$expected_sha" "opencode-${PINNED_OPENCODE_VERSION}-${variant}.tar.gz")"
  check_tar_safe "$tarball"

  mkdir -p "$RUNTIME_DIR/bin"
  local stage="$RUNTIME_DIR/.tmp-opencode-$$"
  rm -rf "$stage"
  mkdir -p "$stage"
  tar -xzf "$tarball" -C "$stage"
  local bin_found=""
  bin_found="$(cd "$stage" && find . -maxdepth 3 -type f -name opencode 2>/dev/null | head -n 1 || true)"
  if [[ -n "$bin_found" ]]; then
    bin_found="$stage/${bin_found#./}"
  fi
  if [[ -z "$bin_found" || ! -f "$bin_found" ]]; then
    rm -rf "$stage"
    say "Missing opencode executable in archive." "错误：OpenCode 归档中未找到可执行文件 opencode。" >&2
    return 1
  fi
  rm -rf "$RUNTIME_DIR/opencode"
  mkdir -p "$RUNTIME_DIR/opencode/bin"
  mv "$bin_found" "$RUNTIME_DIR/opencode/bin/opencode"
  chmod 755 "$RUNTIME_DIR/opencode/bin/opencode"
  rm -rf "$stage"
  ln -sfn ../opencode/bin/opencode "$RUNTIME_DIR/bin/opencode"
  printf '%s' "$RUNTIME_DIR/opencode/bin/opencode"
}

# 构造服务账号 PATH（隔离运行时目录与自定义 Node/OpenCode 优先，标准系统目录置后，避免 /usr/bin 旧版遮蔽）
build_service_path() {
  local dirs=()
  [[ -d "$RUNTIME_DIR/bin" ]] && dirs+=("$RUNTIME_DIR/bin")
  local b="" d=""
  for b in "$NODE_BIN" "$OPENCODE_BIN" "$PYTHON_BIN"; do
    [[ -n "$b" ]] || continue
    d="$(dirname "$b")"
    case "$d" in
      /usr/local/bin|/usr/bin|/bin) ;;
      *) dirs+=("$d") ;;
    esac
  done
  dirs+=(/usr/local/bin /usr/bin /bin)
  local out=""
  for d in "${dirs[@]}"; do
    [[ -n "$d" ]] || continue
    case ":$out:" in
      *":$d:"*) ;;
      *) out="${out:+$out:}$d" ;;
    esac
  done
  printf '%s' "$out"
}

# 以非 root 服务账号执行验证命令（绝不以 root 执行下载的第三方 CLI）
run_as_service_user() {
  if [[ "$USER_MODE" -eq 1 ]]; then
    "$@"
    return $?
  fi
  if command -v runuser >/dev/null 2>&1; then
    runuser -u "$RUN_USER" -- "$@"
  elif command -v su >/dev/null 2>&1; then
    local quoted="" arg=""
    for arg in "$@"; do
      quoted+="${quoted:+ }$(printf '%q' "$arg")"
    done
    su -s /bin/sh "$RUN_USER" -c "$quoted"
  else
    say "Install runuser or su to verify the environment as $RUN_USER." "错误：缺少 runuser/su，无法切换到非 root 服务账号 $RUN_USER 执行验证。" >&2
    return 1
  fi
}

if [[ "$USER_MODE" -eq 0 && "$ACTION" != "check" && "$CHECK_ONLY" -eq 0 ]]; then
  if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
    say "Use sudo to configure the systemd service as $RUN_USER or use --user for a personal install." "系统模式需要 root/sudo 权限以创建隔离运行用户 ${RUN_USER} 并配置 systemd；普通用户请加 --user。" >&2
    exit 1
  fi
  if [[ "$RUN_USER" == "root" ]]; then
    say "The service must run as a non-root account. Use --run-user yourradar." "安全限制：禁止以 root 作为 Rovin 常驻服务运行用户，请使用 --run-user yourradar。" >&2
    exit 1
  fi
fi

# 升级会替换独立运行时并调整权限，拒绝误选已有的系统目录或共享目录。
check_runtime_directory() (
  shopt -s nullglob dotglob
  [[ ! -L "${RUNTIME_DIR%/}" ]] || return 1
  local entry
  for entry in "$RUNTIME_DIR"/*; do
    [[ ! -L "$entry" && -d "$entry" ]] || return 1
    case "${entry##*/}" in
      bin|node|python|opencode|.tmp-node-*|.tmp-python-*|.tmp-opencode-*) ;;
      *) return 1 ;;
    esac
  done
  return 0
)
if ! check_runtime_directory; then
  say "Choose an empty --runtime-dir or the existing Rovin runtime directory." "错误：--runtime-dir 必须是 Rovin 专用目录，请指定空目录或已安装的运行时目录。" >&2
  exit 1
fi

# 仅使用系统受信任包管理器按需安装基础系统包
if [[ "$INSTALL_DEPS" -eq 1 && "$USER_MODE" -eq 0 ]]; then
  if command -v apt-get >/dev/null 2>&1; then
    log "Installing prerequisites with apt-get..." "通过 apt-get 安装基础系统依赖（不执行外部下载脚本）..."
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -qq
    apt-get install -y -qq ca-certificates curl tar qrencode >/dev/null
  elif command -v dnf >/dev/null 2>&1; then
    log "Installing prerequisites with dnf..." "通过 dnf 安装基础系统依赖..."
    dnf install -y -q ca-certificates curl tar qrencode >/dev/null
  else
    log "No apt-get or dnf found. Skipping OS packages." "未检测到受支持的系统包管理器（apt-get/dnf），跳过基础包自动安装。"
  fi
fi

# 系统模式先准备非 root 服务账户，便于后续安全校验隔离运行时权限与服务账号可执行性
if [[ "$USER_MODE" -eq 0 && "$DRY_RUN" -eq 0 && "$ACTION" != "check" && "$CHECK_ONLY" -eq 0 ]]; then
  if ! id -u "$RUN_USER" >/dev/null 2>&1; then
    log "Creating non-root account $RUN_USER" "创建专用非 root 运行用户：$RUN_USER"
    NOLOGIN_BIN="$(command -v nologin || echo /usr/sbin/nologin)"
    useradd --system --user-group --home-dir "$DATA_DIR" --create-home --shell "$NOLOGIN_BIN" "$RUN_USER"
  fi
fi

# 1. 准备 Python 3.11+（含 FTS5）：优先复用，缺失自动装到隔离目录
if ! PYTHON_BIN="$(find_python)"; then
  if [[ "$AUTO_RUNTIME" -eq 1 && "$DRY_RUN" -eq 0 && "$ACTION" != "check" && "$CHECK_ONLY" -eq 0 ]]; then
    PYTHON_BIN="$(install_isolated_python)"
  else
    say "Python 3.11+ with SQLite FTS5 required. Specify --python or remove --no-auto-runtime." "错误：未找到带 SQLite FTS5 的 Python 3.11+。请去掉 --no-auto-runtime 自动准备隔离 Python，或用 --python 指定。" >&2
    exit 1
  fi
fi

# 2. 安装/升级阶段准备 Node.js 24+ 与兼容 ACP 的 OpenCode（优先复用，缺失自动装到隔离目录）
if [[ ("$ACTION" == "install" || "$ACTION" == "upgrade") && "$CHECK_ONLY" -eq 0 ]]; then
  if ! NODE_BIN="$(find_node)"; then
    if [[ "$AUTO_RUNTIME" -eq 1 && "$DRY_RUN" -eq 0 ]]; then
      NODE_BIN="$(install_isolated_node)"
    elif [[ "$DRY_RUN" -eq 1 ]]; then
      log "Dry run. Setup would prepare Node.js ${PINNED_NODE_VERSION}." "dry-run：本机未检测到可复用的 Node.js 24+，实际安装时将自动准备隔离 Node.js ${PINNED_NODE_VERSION}。"
    else
      say "Install Node.js 24+ or remove --no-auto-runtime." "错误：未找到 Node.js 24+（已启用 --no-auto-runtime）。请安装 Node.js 24+ 或去掉 --no-auto-runtime。" >&2
      exit 1
    fi
  fi

  if ! OPENCODE_BIN="$(find_opencode)"; then
    if [[ "$AUTO_RUNTIME" -eq 1 && "$DRY_RUN" -eq 0 ]]; then
      OPENCODE_BIN="$(install_isolated_opencode)"
    elif [[ "$DRY_RUN" -eq 1 ]]; then
      log "Dry run. Setup would prepare OpenCode ${PINNED_OPENCODE_VERSION}." "dry-run：本机未检测到兼容 ACP 的 OpenCode 1.x，实际安装时将自动准备隔离 OpenCode ${PINNED_OPENCODE_VERSION}。"
    else
      say "Specify ACP-compatible OpenCode 1.x using --opencode or remove --no-auto-runtime." "错误：未找到兼容 ACP 的 OpenCode 1.x（已启用 --no-auto-runtime）。请用 --opencode 指定或去掉 --no-auto-runtime。" >&2
      exit 1
    fi
  fi
else
  NODE_BIN="$(find_node || true)"
  OPENCODE_BIN="$(find_opencode || true)"
fi

if [[ "$USER_MODE" -eq 0 && "$DRY_RUN" -eq 0 && -d "$RUNTIME_DIR" ]]; then
  chown -R "root:$RUN_USER" "$RUNTIME_DIR"
  chmod -R g+rX,o-w "$RUNTIME_DIR"
fi

SERVICE_PATH="$(build_service_path)"
DEPLOY_PY_NATIVE="$(native_path "$DEPLOY_PY")"

if [[ "$ACTION" == "check" || "$CHECK_ONLY" -eq 1 ]]; then
  PATH="$SERVICE_PATH" "$PYTHON_BIN" -X utf8 "$DEPLOY_PY_NATIVE" check --mode server --python "$(native_path "$PYTHON_BIN")"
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
    say "Use --backup FILE to restore." "错误：restore 需要指定 --backup FILE。" >&2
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

# install / upgrade 来源解析（未指定时仓库内用本地源码，否则默认从 GitHub main 拉取，不假设已有 Release）
if [[ -z "$SOURCE_DIR" && -z "$ARCHIVE_PATH" && -z "$VERSION" && -z "$REF" ]]; then
  if [[ -f "$REPO_ROOT/yourradar.py" ]]; then
    SOURCE_DIR="$REPO_ROOT"
  else
    REF="main"
  fi
fi

SERVICE_WAS_ACTIVE=0
if [[ "$NO_SYSTEMD" -eq 0 && "$USER_MODE" -eq 0 && "$DRY_RUN" -eq 0 ]] && command -v systemctl >/dev/null 2>&1; then
  if systemctl is-active --quiet yourradar.service 2>/dev/null; then
    SERVICE_WAS_ACTIVE=1
    log "Stopping yourradar.service for a consistent database backup..." "升级前暂停 yourradar.service，确保数据库一致性快照..."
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
elif [[ -n "$REF" ]]; then
  DEPLOY_ARGS+=(--ref "$REF" --repo "$REPO")
else
  DEPLOY_ARGS+=(--version "$VERSION" --repo "$REPO")
fi
[[ "$ALLOW_PRERELEASE" -eq 1 ]] && DEPLOY_ARGS+=(--allow-prerelease)
[[ -n "$SHA256_SPEC" ]] && DEPLOY_ARGS+=(--sha256 "$SHA256_SPEC")
[[ "$DRY_RUN" -eq 1 ]] && DEPLOY_ARGS+=(--dry-run)

# 升级时沿用当前安装方式的直连设置，显式开关优先。
if ! command -v systemctl >/dev/null 2>&1; then
  NO_SYSTEMD=1
fi
if [[ -z "$ENABLE_TAILSCALE" ]]; then
  if [[ "$USER_MODE" -eq 1 || "$NO_SYSTEMD" -eq 1 ]]; then
    ENABLE_TAILSCALE=0
    if [[ -f "$BIN_DIR/rovin-host" ]] && grep -q -- " --tailscale " "$BIN_DIR/rovin-host"; then
      ENABLE_TAILSCALE=1
    fi
  elif [[ -f /etc/systemd/system/yourradar.service ]] && grep -q -- '--tailscale' /etc/systemd/system/yourradar.service 2>/dev/null; then
    ENABLE_TAILSCALE=1
  else
    ENABLE_TAILSCALE=0
  fi
fi

log "Deploying $ACTION to $INSTALL_DIR with data in $DATA_DIR..." "执行干净部署（$ACTION -> $INSTALL_DIR，数据目录 $DATA_DIR）..."
if ! PATH="$SERVICE_PATH" "$PYTHON_BIN" -X utf8 "$DEPLOY_PY_NATIVE" "${DEPLOY_ARGS[@]}"; then
  if [[ "$SERVICE_WAS_ACTIVE" -eq 1 && "$NO_SYSTEMD" -eq 0 && "$USER_MODE" -eq 0 ]] && command -v systemctl >/dev/null 2>&1; then
    log "Deployment failed. Restarting the previous yourradar.service..." "部署未完成，自动恢复先前运行中的 yourradar.service..."
    chown -R "root:$RUN_USER" "$INSTALL_DIR" 2>/dev/null || true
    chown -R "$RUN_USER:$RUN_USER" "$DATA_DIR" 2>/dev/null || true
    systemctl start yourradar.service || true
  fi
  exit 1
fi

if [[ "$DRY_RUN" -eq 1 ]]; then
  exit 0
fi

# 凭据文件（仅首次生成，升级绝不覆盖；无需在安装时填写 API Key，客户端可保存配置）
ENV_DIR="$(dirname "$ENV_FILE")"
ENV_DIR_CREATED=0
if [[ ! -d "$ENV_DIR" ]]; then
  mkdir -p "$ENV_DIR"
  ENV_DIR_CREATED=1
fi
mkdir -p "$DATA_DIR" "$DATA_DIR/.config" "$DATA_DIR/.local/share" "$DATA_DIR/.cache"
chmod 700 "$DATA_DIR"
if [[ ! -f "$ENV_FILE" ]]; then
  TOKEN="$("$PYTHON_BIN" -c 'import secrets; print(secrets.token_urlsafe(32))')"
  ( umask 077
    cat >"$ENV_FILE" <<EOF
PYTHONUTF8=1
PYTHONDONTWRITEBYTECODE=1
YOURRADAR_HOME=$(native_path "$DATA_DIR")
YOURRADAR_TOKEN=$TOKEN
EOF
  )
  log "Created credentials in $ENV_FILE. Upgrades will keep them." "已首次生成访问凭据（升级时保留）：$ENV_FILE"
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

# 以服务账号实际验证 PATH、可写 HOME、Python FTS5、Node 24+ 及 OpenCode ACP（绝不以 root 运行第三方 CLI）
log "Checking the service account environment, including writable HOME, PATH, Python, Node and OpenCode ACP..." "验证服务账号运行环境（PATH / 可写 HOME / Python / Node 24+ / OpenCode ACP）..."
VERIFY_HOME="$(native_path "$DATA_DIR")"
VERIFY_INSTALL="$(native_path "$INSTALL_DIR")"
if ! run_as_service_user env \
  HOME="$VERIFY_HOME" \
  XDG_CONFIG_HOME="$VERIFY_HOME/.config" \
  XDG_DATA_HOME="$VERIFY_HOME/.local/share" \
  XDG_CACHE_HOME="$VERIFY_HOME/.cache" \
  PATH="$SERVICE_PATH" \
  sh -c '
    set -eu
    py_bin="$1"
    inst_dir="$2"
    test -w "$HOME"
    test -w "$XDG_CONFIG_HOME"
    test -w "$XDG_DATA_HOME"
    test -w "$XDG_CACHE_HOME"
    "$py_bin" -c "import sys, sqlite3; assert sys.version_info >= (3, 11); sqlite3.connect(\":memory:\").execute(\"CREATE VIRTUAL TABLE _t USING fts5(x)\")"
    node -e "const major: number = Number(process.versions.node.split(\".\")[0]); if (major < 24) process.exit(1);"
    opencode --version >/dev/null 2>&1
    opencode acp --help >/dev/null 2>&1
    DETECT_OUT="$(node "$inst_dir/core/harness/models.ts" detect)"
    printf "%s" "$DETECT_OUT" | grep -q "\"opencode\":true"
  ' _ "$PYTHON_BIN" "$VERIFY_INSTALL"; then
  say "Check $RUN_USER access to $RUNTIME_DIR, $INSTALL_DIR and $DATA_DIR and verify OpenCode ACP support." "错误：服务账号运行环境验证失败（请检查 $RUN_USER 对 $RUNTIME_DIR、$INSTALL_DIR 与 $DATA_DIR 的访问权限及 OpenCode ACP 兼容性）。" >&2
  exit 1
fi
log "Service account checks passed (Python=$PYTHON_BIN, Node=$NODE_BIN, OpenCode=$OPENCODE_BIN)." "服务账号运行环境验证通过（Python=$PYTHON_BIN，Node=$NODE_BIN，OpenCode=$OPENCODE_BIN）。"

# 两个入口读取同一份认证配置，不把密钥写入可公开读取的脚本。
TS_FLAG=""
[[ "$ENABLE_TAILSCALE" -eq 1 ]] && TS_FLAG=" --tailscale"
mkdir -p "$BIN_DIR"
cat >"$BIN_DIR/yourradar-pair" <<EOF
#!/usr/bin/env bash
set -euo pipefail
export PATH="$SERVICE_PATH"
export YOURRADAR_HOME="$(native_path "$DATA_DIR")"
export YOURRADAR_TOKEN_FILE=$(printf '%q' "$(native_path "$ENV_FILE")")
exec "$PYTHON_BIN" -X utf8 "$(native_path "$INSTALL_DIR/yourradar.py")" pair --port "$PORT" --https-port "$HTTPS_PORT" "\$@"
EOF
chmod 755 "$BIN_DIR/yourradar-pair"

if [[ "$USER_MODE" -eq 1 || "$NO_SYSTEMD" -eq 1 ]]; then
  cat >"$BIN_DIR/rovin-host" <<EOF
#!/usr/bin/env bash
set -euo pipefail
export PATH="$SERVICE_PATH"
export HOME="$(native_path "$DATA_DIR")"
export XDG_CONFIG_HOME="$(native_path "$DATA_DIR/.config")"
export XDG_DATA_HOME="$(native_path "$DATA_DIR/.local/share")"
export XDG_CACHE_HOME="$(native_path "$DATA_DIR/.cache")"
export YOURRADAR_HOME="$(native_path "$DATA_DIR")"
export YOURRADAR_TOKEN_FILE=$(printf '%q' "$(native_path "$ENV_FILE")")
exec "$PYTHON_BIN" -X utf8 "$(native_path "$INSTALL_DIR/yourradar.py")" start --host 127.0.0.1 --port "$PORT"$TS_FLAG "\$@"
EOF
  chmod 755 "$BIN_DIR/rovin-host"
fi

# 配置并验证最小权限 systemd 服务
if [[ "$NO_SYSTEMD" -eq 0 && "$USER_MODE" -eq 0 ]] && command -v systemctl >/dev/null 2>&1; then
  PROTECT_HOME="true"
  case "$DATA_DIR:$INSTALL_DIR:$RUNTIME_DIR" in
    /root|/root/*|*:/root|*:/root/*)
      say "The $RUN_USER service cannot access /root. Use /opt/yourradar and /var/lib/yourradar." "错误：系统模式以非 root 用户 $RUN_USER 运行，不能将安装、运行时或数据目录放在 /root 下；请改用 /opt/yourradar 与 /var/lib/yourradar。" >&2
      exit 1
      ;;
    /home|/home/*|*:/home|*:/home/*|/run/user|/run/user/*|*:/run/user|*:/run/user/*)
      PROTECT_HOME="no"
      log "A path under /home or /run/user requires ProtectHome=no. Use /opt/yourradar and /var/lib/yourradar to keep ProtectHome=true." "提示：检测到安装、运行时或数据目录位于 /home 或 /run/user，systemd 的 ProtectHome=true 会阻塞访问；已自动设为 ProtectHome=no（建议生产环境使用 /opt/yourradar 与 /var/lib/yourradar 以保持 ProtectHome=true）。"
      ;;
  esac
  log "Writing systemd service (User=$RUN_USER, ProtectHome=$PROTECT_HOME)..." "写入非 root systemd 服务（User=$RUN_USER，ProtectHome=$PROTECT_HOME）..."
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
Environment="HOME=$DATA_DIR"
Environment="XDG_CONFIG_HOME=$DATA_DIR/.config"
Environment="XDG_DATA_HOME=$DATA_DIR/.local/share"
Environment="XDG_CACHE_HOME=$DATA_DIR/.cache"
Environment="PATH=$SERVICE_PATH"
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
  systemctl enable yourradar.service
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
    say "Health check failed. Rolling back to the previous version..." "错误：新版本启动后健康检查未通过，自动回滚上一版本..." >&2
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
  log "Service healthy (GET http://127.0.0.1:$PORT/v1/mobile -> 200)." "systemd 服务健康检查通过（GET http://127.0.0.1:$PORT/v1/mobile -> 200）。"
else
  log "Installation complete without systemd. Start the host with" "已完成非 systemd 安装。可使用封装命令启动："
  echo "  $BIN_DIR/rovin-host"
fi

log "Next steps" "后续使用说明："
say "  - Connect from desktop or mobile, then save your model and API settings. No SSH or API key is needed during installation." "  - 无需在安装时填写 API Key，也无需 SSH 手动配置环境变量；用桌面端或手机客户端连接后，直接在设置里保存模型与 API 配置即可。"
say "  - Optional cross-device access requires Tailscale. Install it, sign in and rerun with --tailscale. Same-account direct access requires no pairing. Run yourradar-pair for QR pairing." "  - Tailscale 为可选第三方工具（脚本未自动安装，也未强制启用）；如需跨设备直连与扫码配对，请按 Tailscale 官方文档安装登录后，以 --tailscale 重跑安装脚本。同账号直连无需配对，扫码配对才需执行 yourradar-pair。"
