#!/usr/bin/env bash
# apt-trust-audit.sh — 只读检查 APT 信任了哪些签名钥匙，哪些源靠“全局信任”在验证，
#                      有没有已吊销的钥匙（内置 2026-12 被 Redis 吊销的旧 packages.redis.io 钥匙）。
#
# 用途：
#   1. 列出每个 APT 源（sources.list、*.list、deb822 的 *.sources），看它有没有用 signed-by 指定钥匙。
#   2. 列出 /etc/apt/trusted.gpg 和 /etc/apt/trusted.gpg.d/ 里的钥匙：这些钥匙对所有没写 signed-by 的源都有效。
#   3. 标出已吊销 / 已过期的钥匙，不管它放在哪个钥匙文件里。
#   4. 对 packages.redis.io 源，检查它用的是不是 2026-12-16 换的新 APT 钥匙。
#   5. 可选：扫一个目录（Dockerfile、Ansible、cloud-init 脚本），找还在拉旧钥匙地址的地方。
#
# 用法：
#   apt-trust-audit.sh                    检查本机
#   apt-trust-audit.sh --root /path       检查挂载的另一个系统根目录（例如镜像解包目录）
#   apt-trust-audit.sh --revoked FPR      额外把某个指纹当作已吊销（可重复）
#   apt-trust-audit.sh --scan-dir DIR     扫 DIR 里引用旧钥匙地址 packages.redis.io/gpg 的文件
#   apt-trust-audit.sh -h | --help
#
# 退出码：0 没问题；1 有需要留意的（WARN）；2 有严重问题（CRIT）；3 用法错误或缺依赖。
# 依赖：bash、gpg（gnupg）、grep、sed、awk。不需要 root（读不了的文件会提示）。
# 只看，不改任何文件，不联网。
#
# 指纹来源：Redis APT 安装文档 https://redis.io/docs/latest/operate/oss_and_stack/install/install-stack/apt/
#   旧钥匙（已吊销）54318FA4052D1E61A6B6F7BB5F4349D6BF53AA0C
#   新 APT 钥匙    7D18B3118601AE8E7164060C1DAFBC586C45B649
# 许可：MIT。仓库 https://github.com/onesin507/selfhost-notes

set -u

ROOT=""
SCAN_DIR=""
REVOKED=("54318FA4052D1E61A6B6F7BB5F4349D6BF53AA0C")
REDIS_NEW="7D18B3118601AE8E7164060C1DAFBC586C45B649"
WORST=0

usage() { sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//'; }

while [ $# -gt 0 ]; do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    --root) [ $# -ge 2 ] || { echo "--root 需要一个目录" >&2; exit 3; }; ROOT="${2%/}"; shift 2 ;;
    --revoked) [ $# -ge 2 ] || { echo "--revoked 需要一个指纹" >&2; exit 3; }
      REVOKED+=("$(printf '%s' "$2" | tr -d ' ' | tr '[:lower:]' '[:upper:]')"); shift 2 ;;
    --scan-dir) [ $# -ge 2 ] || { echo "--scan-dir 需要一个目录" >&2; exit 3; }; SCAN_DIR="$2"; shift 2 ;;
    *) echo "不认识的参数：$1（看 --help）" >&2; exit 3 ;;
  esac
done

if ! command -v gpg >/dev/null 2>&1; then
  echo "[CRIT] 没找到 gpg，读不了钥匙文件。Debian/Ubuntu 上装 gnupg（apt install gnupg）后再跑。" >&2
  exit 3
fi

ok()   { echo "  [OK]   $*"; }
warn() { echo "  [WARN] $*"; [ "$WORST" -lt 1 ] && WORST=1; }
crit() { echo "  [CRIT] $*"; WORST=2; }
info() { echo "         $*"; }

NOW=$(date +%s)
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
export GNUPGHOME="$TMPD/gnupg"
mkdir -m 700 "$GNUPGHOME"

is_revoked() { local f; for f in "${REVOKED[@]}"; do [ "$1" = "$f" ] && return 0; done; return 1; }

# 输出每把主钥匙一行：指纹|过期时间(epoch 或空)|有效性字段|用户名
key_lines() {
  gpg --batch --with-colons --show-keys "$1" 2>/dev/null | awk -F: '
    $1=="pub" {ex=$7; val=$2; want=1; next}
    $1=="fpr" && want==1 {fpr=$10; want=2; next}
    $1=="uid" && want==2 {print fpr "|" ex "|" val "|" $10; want=0; next}
    $1=="sub" && want==2 {print fpr "|" ex "|" val "|(无用户名)"; want=0}
    END {if (want==2) print fpr "|" ex "|" val "|(无用户名)"}'
}

# 检查一个钥匙文件，打印其中每把钥匙；第二个参数是说明
check_keyfile() {
  local file="$1" ctx="$2" lines fpr exp val uid n=0
  if [ ! -e "$file" ]; then crit "$ctx：钥匙文件不存在：$file（这个源 apt update 会失败）"; return; fi
  if [ ! -r "$file" ]; then warn "$ctx：没权限读 $file，用 sudo 再跑一次"; return; fi
  lines=$(key_lines "$file")
  if [ -z "$lines" ]; then warn "$ctx：$file 里读不出钥匙（文件坏了或不是 OpenPGP 钥匙）"; return; fi
  while IFS='|' read -r fpr exp val uid; do
    n=$((n+1))
    if is_revoked "$fpr"; then
      crit "$ctx：$file 里有已吊销的钥匙 $fpr（$uid）"
    elif [ "$val" = "r" ]; then
      crit "$ctx：$file 里的钥匙 $fpr 带吊销证书（$uid）"
    elif [ -n "$exp" ] && [ "$exp" -lt "$NOW" ]; then
      warn "$ctx：$file 里的钥匙 $fpr 已过期（$(date -d "@$exp" +%F 2>/dev/null || echo "$exp")，$uid）"
    else
      ok "$ctx：$fpr  $uid"
    fi
  done <<< "$lines"
}

fprs_of() { key_lines "$1" | cut -d'|' -f1; }

# ---------- 收集源 ----------
# 每个源输出一行：来源文件|URI|signed-by（可为空，INLINE 表示内嵌钥匙）
SRC="$TMPD/sources"
: > "$SRC"

parse_list() {
  local f="$1"
  grep -hvE '^[[:space:]]*(#|$)' "$f" 2>/dev/null | while read -r line; do
    case "$line" in deb\ *|deb-src\ *) ;; *) continue ;; esac
    local opts="" rest uri sb
    rest=${line#* }
    if [ "${rest#\[}" != "$rest" ]; then opts=${rest%%]*}; opts=${opts#[}; rest=${rest#*] }; fi
    uri=${rest%% *}
    sb=$(printf '%s' "$opts" | tr ' ' '\n' | sed -n 's/^signed-by=//p' | head -1)
    echo "$f|$uri|$sb"
  done
}

parse_deb822() {
  local f="$1"
  awk -v F="$f" '
    function flush() { if (uris != "" && enabled != "no") { n=split(uris, u, " "); for (i=1;i<=n;i++) print F "|" u[i] "|" sb } uris=""; sb=""; enabled=""; inkey=0 }
    /^[[:space:]]*#/ {next}
    /^[[:space:]]*$/ {flush(); next}
    /^[ \t]/ { if (inkey) next; next }
    { inkey=0; k=tolower($0); sub(/:.*/, "", k); v=$0; sub(/^[^:]*:[ \t]*/, "", v)
      if (k=="uris") uris=v
      else if (k=="signed-by") { if (v=="" || v ~ /BEGIN PGP/) { sb="INLINE"; inkey=1 } else sb=v }
      else if (k=="enabled") enabled=tolower(v) }
    END {flush()}' "$f"
}

for f in "$ROOT/etc/apt/sources.list" "$ROOT"/etc/apt/sources.list.d/*.list; do
  [ -f "$f" ] && parse_list "$f" >> "$SRC"
done
for f in "$ROOT"/etc/apt/sources.list.d/*.sources; do
  [ -f "$f" ] && parse_deb822 "$f" >> "$SRC"
done

echo "== APT 源（共 $(wc -l < "$SRC") 条）"
NO_SB=0
while IFS='|' read -r file uri sb; do
  short=${file#"$ROOT"}
  if [ -z "$sb" ]; then
    NO_SB=$((NO_SB+1))
    case "$uri" in
      *deb.debian.org*|*security.debian.org*|*archive.ubuntu.com*|*security.ubuntu.com*|*ports.ubuntu.com*|*ftp.*.debian.org*|*mirrors.*|*mirror.*)
        info "$uri  （$short，没写 signed-by，用全局信任；系统官方源通常这样，问题不大）" ;;
      *) warn "$uri 没写 signed-by：/etc/apt/trusted.gpg(.d) 里任何一把钥匙都能给它签名（$short）" ;;
    esac
  elif [ "$sb" = "INLINE" ]; then
    ok "$uri  钥匙直接写在 $short 里（deb822 内嵌）"
  else
    for k in $(printf '%s' "$sb" | tr ',' ' '); do
      case "$k" in /*) check_keyfile "$ROOT$k" "$uri" ;; *) info "$uri signed-by 用的是指纹 $k，跳过" ;; esac
    done
  fi
done < "$SRC"
[ -s "$SRC" ] || warn "一个 APT 源都没读到（路径对吗？--root 用的是 ${ROOT:-/}）"

echo
echo "== 全局信任的钥匙（对所有没写 signed-by 的源都有效）"
GLOBAL=0
for f in "$ROOT/etc/apt/trusted.gpg" "$ROOT"/etc/apt/trusted.gpg.d/*; do
  [ -f "$f" ] || continue
  GLOBAL=$((GLOBAL+1))
  check_keyfile "$f" "全局 $(basename "$f")"
done
[ "$GLOBAL" -eq 0 ] && ok "没有全局钥匙文件"
if [ -f "$ROOT/etc/apt/trusted.gpg" ]; then
  warn "/etc/apt/trusted.gpg 还在：这是 apt-key 时代的老做法，里面的钥匙对所有源生效，建议把钥匙挪到 /etc/apt/keyrings 并在源里写 signed-by"
fi

echo
echo "== 其他钥匙目录里没被任何源引用的钥匙文件（只看有没有吊销 / 过期）"
USED=$(cut -d'|' -f3 "$SRC" | tr ',' '\n' | grep '^/' | sort -u)
found=0
for f in "$ROOT"/etc/apt/keyrings/* "$ROOT"/usr/share/keyrings/*; do
  [ -f "$f" ] || continue
  rel=${f#"$ROOT"}
  printf '%s\n' "$USED" | grep -qxF "$rel" && continue
  lines=$(key_lines "$f") || true
  [ -z "$lines" ] && continue
  while IFS='|' read -r fpr exp val uid; do
    if is_revoked "$fpr"; then
      found=1; warn "$rel 里有已吊销的钥匙 $fpr（$uid），没有源在用，可以删掉这个文件"
    fi
  done <<< "$lines"
done
[ "$found" -eq 0 ] && ok "没发现吊销的钥匙"

echo
echo "== packages.redis.io（2026-12-16 换钥匙）"
if grep -q 'packages\.redis\.io' "$SRC"; then
  while IFS='|' read -r file uri sb; do
    case "$uri" in *packages.redis.io*) ;; *) continue ;; esac
    if [ -z "$sb" ]; then
      if for g in "$ROOT/etc/apt/trusted.gpg" "$ROOT"/etc/apt/trusted.gpg.d/*; do [ -r "$g" ] && fprs_of "$g"; done | grep -qx "$REDIS_NEW"; then
        warn "$uri 没写 signed-by，靠全局信任里的新钥匙验证；能用，但建议按 Redis 文档改成 signed-by"
      else
        crit "$uri 没写 signed-by，全局信任里也没有新钥匙 $REDIS_NEW，apt update 会报 NO_PUBKEY 1DAFBC586C45B649；按 Redis 文档重新加源"
      fi
    elif [ "$sb" = "INLINE" ]; then
      info "$uri 用内嵌钥匙，请手动核对指纹是否为 $REDIS_NEW"
    else
      kf="$ROOT${sb%%,*}"
      if [ -r "$kf" ] && fprs_of "$kf" | grep -qx "$REDIS_NEW"; then
        ok "$uri 用的是新 APT 钥匙 $REDIS_NEW"
      else
        crit "$uri 的 signed-by（${sb}）里没有新钥匙 $REDIS_NEW；从 https://packages.redis.io/keys/deb 重新导入"
      fi
    fi
  done < "$SRC"
else
  ok "没有 packages.redis.io 的源"
fi

if [ -n "$SCAN_DIR" ]; then
  echo
  echo "== 扫 $SCAN_DIR 里的旧钥匙地址 packages.redis.io/gpg"
  if [ ! -d "$SCAN_DIR" ]; then
    warn "$SCAN_DIR 不是目录"
  else
    hits=$(grep -rnI --exclude-dir=.git -E 'packages\.redis\.io/gpg([^a-zA-Z0-9]|$)' "$SCAN_DIR" 2>/dev/null | head -50)
    if [ -n "$hits" ]; then
      while IFS= read -r h; do warn "还在用旧地址：$h"; done <<< "$hits"
      info "改成 https://packages.redis.io/keys/deb（RPM 用 /keys/rpm）"
    else
      ok "没找到"
    fi
  fi
fi

echo
case "$WORST" in
  0) echo "结论：OK" ;;
  1) echo "结论：WARN（有需要留意的地方，见上）" ;;
  2) echo "结论：CRIT（有已吊销的钥匙或会坏掉的源，见上）" ;;
esac
exit "$WORST"
