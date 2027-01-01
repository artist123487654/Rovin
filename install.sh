#!/usr/bin/env bash
# Rovin Linux 一条命令安装/升级入口（无需先克隆仓库，不假设已有 GitHub Release）。
# 用法：
#   curl -fsSL https://raw.githubusercontent.com/artist123487654/Rovin/main/install.sh | sudo bash
#   curl -fsSL https://raw.githubusercontent.com/artist123487654/Rovin/main/install.sh | sudo bash -s -- --tailscale
#   curl -fsSL https://raw.githubusercontent.com/artist123487654/Rovin/main/install.sh | bash -s -- --user
set -euo pipefail

REPO="${YOURRADAR_GITHUB_REPO:-artist123487654/Rovin}"
REF="${YOURRADAR_GITHUB_REF:-main}"
SHA256_SPEC=""
USER_MODE=0
EXPLICIT_SOURCE=0
EXPLICIT_SOURCE_DIR=""
EXPLICIT_REF=0
EXPLICIT_VERSION=0
ACTION="install"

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
Rovin for Linux

  sudo bash install.sh [install|upgrade|check|backup|restore|rollback] [options]
  bash install.sh --user --source "$PWD"

Common options (see deploy/install-server.sh --help for all options)
  --ref REF            GitHub branch, tag or commit (default main)
  --allow-prerelease   Permit the selected pre-release
  --version TAG|latest Install from a GitHub release
  --repo OWNER/REPO    GitHub repository (default artist123487654/Rovin)
  --sha256 HEX|FILE    Verify the source archive
  --user               Install under ~/.local/share/rovin and ~/.yourradar
  --tailscale          Enable optional direct connections for the same account
  --port PORT          Listen on this port (default 8787)
  --dry-run            Check arguments and prerequisites without installing
  -h, --help           Show help

Uses Python 3.11+ with FTS5, Node.js 24+ and ACP-compatible OpenCode 1.x.
Missing runtimes are downloaded from official sources, checked with SHA-256
and installed separately. Configure your API key in a client after setup.
EOF
    return
  fi
  cat <<'EOF'
Rovin Linux 一条命令部署入口

用法：
  sudo bash install.sh [install|upgrade|check|backup|restore|rollback] [选项]
  curl -fsSL https://raw.githubusercontent.com/artist123487654/Rovin/main/install.sh | sudo bash
  curl -fsSL https://raw.githubusercontent.com/artist123487654/Rovin/main/install.sh | sudo bash -s -- --tailscale
  curl -fsSL https://raw.githubusercontent.com/artist123487654/Rovin/main/install.sh | bash -s -- --user

常用选项（完整选项由 deploy/install-server.sh 支持并自动透传）：
  --ref REF            从 GitHub 仓库分支/标签/提交拉取源码（默认 main，无需 Release）
  --allow-prerelease   允许安装指定的 GitHub 预发布版本
  --version TAG|latest 从 GitHub Release 安装（仓库发布 Release 后可用）
  --repo OWNER/REPO    指定 GitHub 仓库（默认 artist123487654/Rovin）
  --sha256 HEX|FILE    校验下载源码归档的 SHA-256
  --user               免 root 用户级安装（默认 ~/.local/share/rovin 与 ~/.yourradar）
  --tailscale          启用 --tailscale 同账号直连（可选第三方，脚本不安装也不强制）
  --port PORT          监听端口（默认 8787）
  --dry-run            仅校验参数与环境，不写入磁盘
  -h, --help           显示帮助

说明：
  - 自动检测并优先复用本机 Python 3.11+（含 FTS5）、Node.js 24+ 与兼容 ACP 的 OpenCode（1.x）；
    缺失时从官方受信任分发源下载并校验 SHA-256，安装到独立隔离目录，不覆盖系统环境。
  - 安装过程无需填写 API Key，部署完成后可直接在客户端连接并保存配置。
EOF
}

ORIG_ARGS=("$@")
FORWARD_ARGS=()

idx=0
if [[ $# -gt 0 ]]; then
  case "$1" in
    install|upgrade|check|backup|restore|rollback)
      ACTION="$1"
      FORWARD_ARGS+=("$1")
      shift
      ;;
  esac
fi

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)
      usage
      exit 0
      ;;
    --repo)
      [[ $# -ge 2 ]] || { say "--repo requires an argument." "错误：--repo 需要参数。" >&2; exit 2; }
      REPO="$2"
      FORWARD_ARGS+=("$1" "$2")
      shift 2
      ;;
    --ref)
      [[ $# -ge 2 ]] || { say "--ref requires an argument." "错误：--ref 需要参数。" >&2; exit 2; }
      REF="$2"
      EXPLICIT_REF=1
      shift 2
      ;;
    --source)
      [[ $# -ge 2 ]] || { say "$1 requires an argument." "错误：$1 需要参数。" >&2; exit 2; }
      EXPLICIT_SOURCE=1
      EXPLICIT_SOURCE_DIR="$2"
      FORWARD_ARGS+=("$1" "$2")
      shift 2
      ;;
    --archive)
      [[ $# -ge 2 ]] || { say "$1 requires an argument." "错误：$1 需要参数。" >&2; exit 2; }
      EXPLICIT_SOURCE=1
      FORWARD_ARGS+=("$1" "$2")
      shift 2
      ;;
    --version)
      [[ $# -ge 2 ]] || { say "--version requires an argument." "错误：--version 需要参数。" >&2; exit 2; }
      EXPLICIT_VERSION=1
      EXPLICIT_SOURCE=1
      FORWARD_ARGS+=("$1" "$2")
      shift 2
      ;;
    --sha256)
      [[ $# -ge 2 ]] || { say "--sha256 requires an argument." "错误：--sha256 需要参数。" >&2; exit 2; }
      SHA256_SPEC="$2"
      FORWARD_ARGS+=("$1" "$2")
      shift 2
      ;;
    --user)
      USER_MODE=1
      FORWARD_ARGS+=("$1")
      shift
      ;;
    *)
      FORWARD_ARGS+=("$1")
      shift
      ;;
  esac
done

# 若显式指定了本地 --source 且含 deploy/install-server.sh，直接离线委托执行
if [[ -n "$EXPLICIT_SOURCE_DIR" && -f "$EXPLICIT_SOURCE_DIR/deploy/install-server.sh" ]]; then
  exec bash "$EXPLICIT_SOURCE_DIR/deploy/install-server.sh" "${ORIG_ARGS[@]}"
fi

# 若在本地 Rovin 仓库目录运行，且未显式要求拉取远端 --ref/--version，直接委托 deploy/install-server.sh
SELF_PATH="${BASH_SOURCE[0]:-}"
if [[ -n "$SELF_PATH" && -f "$SELF_PATH" ]]; then
  SCRIPT_DIR="$(cd "$(dirname "$SELF_PATH")" && pwd)"
  if [[ -f "$SCRIPT_DIR/yourradar.py" && -f "$SCRIPT_DIR/deploy/install-server.sh" && "$EXPLICIT_REF" -eq 0 && "$EXPLICIT_VERSION" -eq 0 ]]; then
    exec bash "$SCRIPT_DIR/deploy/install-server.sh" "${ORIG_ARGS[@]}"
  fi
fi

# 非安装操作若本机已有安装目录，直接复用已安装的 deploy/install-server.sh
if [[ "$ACTION" != "install" && "$ACTION" != "upgrade" ]]; then
  for existing in /opt/yourradar/deploy/install-server.sh "$HOME/.local/share/rovin/app/deploy/install-server.sh"; do
    if [[ -f "$existing" ]]; then
      exec bash "$existing" "${ORIG_ARGS[@]}"
    fi
  done
fi

# 校验仓库名与 Git 引用格式
if ! [[ "$REPO" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]]; then
  say "Invalid GitHub repository $REPO" "错误：非法 GitHub 仓库名：$REPO" >&2
  exit 2
fi
if ! [[ "$REF" =~ ^[A-Za-z0-9._/+-]+$ ]] || [[ "$REF" == /* || "$REF" == */ || "$REF" == *".."* ]]; then
  say "Invalid Git ref $REF" "错误：非法 Git 引用：$REF" >&2
  exit 2
fi

if ! command -v tar >/dev/null 2>&1; then
  say "Install tar to extract the source archive." "错误：需要 tar 以解压源码包，请先安装 tar。" >&2
  exit 1
fi

download_https() {
  local url="$1"
  local dest="$2"
  local token="${GITHUB_TOKEN:-${GH_TOKEN:-}}"
  if command -v curl >/dev/null 2>&1; then
    local curl_args=(--proto '=https' --tlsv1.2 -fL --silent --show-error --retry 2 --connect-timeout 15 --max-time 180 -H "User-Agent: Rovin-Installer/1.0")
    if [[ -n "$token" && "$url" == https://api.github.com/* ]]; then
      curl_args+=(-H "Authorization: Bearer $token")
    fi
    curl "${curl_args[@]}" -o "$dest" "$url"
  elif command -v wget >/dev/null 2>&1; then
    local wget_args=(--https-only --secure-protocol=TLSv1_2 -q --tries=2 --timeout=30 --user-agent="Rovin-Installer/1.0")
    if [[ -n "$token" && "$url" == https://api.github.com/* ]]; then
      wget_args+=(--header="Authorization: Bearer $token")
    fi
    wget "${wget_args[@]}" -O "$dest" "$url"
  else
    say "Install curl or wget to fetch Rovin over HTTPS." "错误：需要 curl 或 wget 以通过 HTTPS 下载 Rovin 源码。" >&2
    return 1
  fi
}

verify_sha256_optional() {
  local file="$1"
  local spec="$2"
  [[ -z "$spec" ]] && return 0
  local expected=""
  if [[ "$spec" =~ ^[0-9a-fA-F]{64}$ ]]; then
    expected="$(printf '%s' "$spec" | tr 'A-F' 'a-f')"
  elif [[ -f "$spec" ]]; then
    expected="$(awk '/^[0-9a-fA-F]{64}([[:space:]]|$)/ {print tolower($1); exit}' "$spec")"
  else
    say "Invalid --sha256 value or file $spec" "错误：无效的 --sha256 值或文件：$spec" >&2
    return 1
  fi
  [[ -n "$expected" ]] || { say "No SHA-256 hash found in $spec." "错误：未在 $spec 中找到有效 SHA-256。" >&2; return 1; }
  local actual=""
  if command -v sha256sum >/dev/null 2>&1; then
    actual="$(sha256sum "$file" | awk '{print tolower($1)}')"
  elif command -v shasum >/dev/null 2>&1; then
    actual="$(shasum -a 256 "$file" | awk '{print tolower($1)}')"
  else
    say "Install sha256sum or shasum to verify --sha256." "错误：缺少 sha256sum/shasum，无法校验 --sha256。" >&2
    return 1
  fi
  if [[ "$actual" != "$expected" ]]; then
    say "Source archive SHA-256 mismatch (expected=$expected actual=$actual)." "错误：Rovin 源码归档 SHA-256 校验失败（expected=$expected actual=$actual）。" >&2
    return 1
  fi
}

check_tar_safe() {
  local archive="$1"
  local entry=""
  while IFS= read -r entry; do
    if [[ "$entry" == /* || "$entry" == ".." || "$entry" == ../* || "$entry" == */../* || "$entry" == */.. ]]; then
      say "Unsafe source archive entry $entry" "错误：拒绝包含非法路径的源码归档条目：$entry" >&2
      return 1
    fi
  done < <(tar -tzf "$archive")
}

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/rovin-bootstrap-XXXXXX")"
chmod 700 "$TMP_DIR"
trap 'rm -rf "$TMP_DIR"' EXIT

ARCHIVE_FILE="$TMP_DIR/rovin-source.tar.gz"
EXTRACT_DIR="$TMP_DIR/src"
mkdir -p "$EXTRACT_DIR"

printf '\n[Rovin] %s\n' "$(choose_text "Fetching $REPO ($REF) from GitHub..." "正在从 GitHub 仓库 $REPO（$REF）拉取干净源码...")"
API_URL="https://api.github.com/repos/$REPO/tarball/$REF"
CODELOAD_URL="https://codeload.github.com/$REPO/tar.gz/$REF"
if ! download_https "$API_URL" "$ARCHIVE_FILE"; then
  if ! download_https "$CODELOAD_URL" "$ARCHIVE_FILE"; then
    say "Could not fetch $REPO@$REF. Set GITHUB_TOKEN for private repositories or use --source or --archive." "错误：无法从 GitHub 拉取 $REPO@$REF。若仓库为私有，请设置 GITHUB_TOKEN；或使用本地 --source/--archive。" >&2
    exit 1
  fi
fi

# 仅在安装动作且未传 --archive/--version 时在此校验源码归档
if [[ "$EXPLICIT_SOURCE" -eq 0 && -n "$SHA256_SPEC" ]]; then
  verify_sha256_optional "$ARCHIVE_FILE" "$SHA256_SPEC"
fi

check_tar_safe "$ARCHIVE_FILE"
tar -xzf "$ARCHIVE_FILE" -C "$EXTRACT_DIR"

SRC_ROOT=""
for cand in "$EXTRACT_DIR" "$EXTRACT_DIR"/*; do
  if [[ -f "$cand/yourradar.py" && -f "$cand/deploy/install-server.sh" ]]; then
    SRC_ROOT="$cand"
    break
  fi
done

if [[ -z "$SRC_ROOT" ]]; then
  say "The archive lacks yourradar.py or deploy/install-server.sh." "错误：下载的源码包缺少 yourradar.py 或 deploy/install-server.sh。" >&2
  exit 1
fi

RUN_ARGS=("${FORWARD_ARGS[@]}")
if [[ "$EXPLICIT_SOURCE" -eq 0 && ("$ACTION" == "install" || "$ACTION" == "upgrade") ]]; then
  # 剥离已在引导阶段校验过的 --sha256，避免 deploy/install-server.sh 误将其当作本地 --archive 校验
  CLEAN_ARGS=()
  skip_next=0
  for a in "${RUN_ARGS[@]}"; do
    if [[ "$skip_next" -eq 1 ]]; then
      skip_next=0
      continue
    fi
    if [[ "$a" == "--sha256" ]]; then
      skip_next=1
      continue
    fi
    CLEAN_ARGS+=("$a")
  done
  RUN_ARGS=("${CLEAN_ARGS[@]}" --source "$SRC_ROOT")
fi

bash "$SRC_ROOT/deploy/install-server.sh" "${RUN_ARGS[@]}"
