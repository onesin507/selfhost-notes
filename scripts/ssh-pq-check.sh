#!/usr/bin/env bash
# ssh-pq-check.sh — 只读检查 SSH 有没有用上抗量子（PQ）密钥交换、手里的密钥算法还稳不稳
#
# 用途：
#   2026-12-01 NSA 建议立即转向后量子密码，点名 256 位椭圆曲线（P-256、X25519、Ed25519）
#   可能已不够安全。这个脚本帮你查五件事：
#     0. 本机每个 ssh 客户端能不能读懂当前的 ssh 配置。配置里写了某个客户端不认识的
#        算法名（哪怕写在别的 Host 块里），这个客户端连任何主机都会直接失败；
#     1. 本机 ssh 客户端版本，支不支持 mlkem768x25519-sha256 / sntrup761x25519-sha512，
#        默认会不会优先用它们；
#     2. 本机 sshd（如果装了）实际生效的 KexAlgorithms 首选项、主机密钥类型；
#     3. ~/.ssh 下的公钥和 authorized_keys 里每把钥匙的类型和位数；
#     4. （可选）真连一次指定主机，看实际协商出的密钥交换算法、服务器认的是哪把钥匙。
#   脚本只读，不改任何配置，不生成、不删除任何密钥。
#
# 用法：
#   ./ssh-pq-check.sh                       # 只查本机
#   ./ssh-pq-check.sh --host git@github.com # 另外真连一次 GitHub（远端只跑 exit）
#   ./ssh-pq-check.sh --host myserver --host user@example.com
#   ./ssh-pq-check.sh --authorized /home/ubuntu/.ssh/authorized_keys
#   ./ssh-pq-check.sh --no-sshd --no-keys --host git@github.com
#   ./ssh-pq-check.sh --client /usr/local/bin/ssh   # 另外指定一个 ssh 客户端一起查第 0 项
#   ./ssh-pq-check.sh -h
#
# 判定：
#   OK    抗量子密钥交换（mlkem / sntrup）；ML-DSA 混合密钥
#   INFO  RSA ≥ 3072、ECDSA P-384/P-521：NSA 列为过渡方案，暂时可用
#   WARN  Ed25519、ECDSA P-256、RSA 2048；密钥交换落在 curve25519 / ecdh 等非 PQ 算法
#   CRIT  RSA < 2048、DSA；密钥交换落在 diffie-hellman-group1/group14-sha1 等老算法；
#         某个 ssh 客户端读不懂 ssh 配置；sshd -t 报配置错误
#   退出码：有 CRIT 返回 2，有 WARN 返回 1，否则 0。
#
# 依赖：bash、OpenSSH 客户端（ssh、ssh-keygen）、awk、grep。查 sshd 生效配置需要 root
#       （没有权限时自动用 sudo -n 试一次，不行就跳过并提示）。
#
# 思路来源：
#   https://bauer.codes/post/2026/12/post-quantum-github-ssh/ （2026-12-04）
#   https://words.filippo.io/nsa-advisory/ （2026-12-02）
#   https://nordlenord.github.io/my-shared-notes/?id=f86ed9e6f4ac17225617717a5a14255f
#     （What broke when I enabled PQC for Git and SSH，2026-12-05，第 0 项的由来）
# 代码为本仓库自写，MIT 授权。

set -u

HOSTS=()
AUTH_FILES=()
CLIENTS=()
DO_SSHD=1
DO_KEYS=1
WARNS=0
CRITS=0
SSH_TIMEOUT=10

usage() {
  sed -n '2,42p' "$0" | sed 's/^# \{0,1\}//'
}

while [ $# -gt 0 ]; do
  case "$1" in
    --host) [ $# -ge 2 ] || { echo "--host 需要一个参数" >&2; exit 64; }; HOSTS+=("$2"); shift 2 ;;
    --authorized) [ $# -ge 2 ] || { echo "--authorized 需要一个参数" >&2; exit 64; }; AUTH_FILES+=("$2"); shift 2 ;;
    --client) [ $# -ge 2 ] || { echo "--client 需要一个参数" >&2; exit 64; }; CLIENTS+=("$2"); shift 2 ;;
    --no-sshd) DO_SSHD=0; shift ;;
    --no-keys) DO_KEYS=0; shift ;;
    --timeout) [ $# -ge 2 ] || { echo "--timeout 需要一个参数" >&2; exit 64; }; SSH_TIMEOUT="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "未知参数：$1（用 -h 看用法）" >&2; exit 64 ;;
  esac
done

command -v ssh >/dev/null 2>&1 || { echo "找不到 ssh 命令" >&2; exit 3; }
command -v ssh-keygen >/dev/null 2>&1 || { echo "找不到 ssh-keygen 命令" >&2; exit 3; }

ok()   { printf '  [OK]   %s\n' "$*"; }
info() { printf '  [INFO] %s\n' "$*"; }
warn() { printf '  [WARN] %s\n' "$*"; WARNS=$((WARNS + 1)); }
crit() { printf '  [CRIT] %s\n' "$*"; CRITS=$((CRITS + 1)); }

# 按密钥交换算法名打分
rate_kex() {
  local k="$1" where="$2"
  case "$k" in
    mlkem*|sntrup*) ok "$where：$k（抗量子混合算法）" ;;
    curve25519*|ecdh-sha2-*) warn "$where：$k（不抗量子，建议换成 mlkem768x25519-sha256 或 sntrup761x25519-sha512）" ;;
    diffie-hellman-group1-*|diffie-hellman-group14-sha1|diffie-hellman-group-exchange-sha1) crit "$where：$k（老旧算法，应尽快停用）" ;;
    diffie-hellman-*) warn "$where：$k（不抗量子，且 GitHub 将于 2027-01-13 停用 group-exchange-sha256）" ;;
    "") warn "$where：没取到算法名" ;;
    *) info "$where：$k（脚本不认识这个算法，请自己核对）" ;;
  esac
}

# 按 "位数 类型" 打分，例如 rate_key 256 ED25519 描述
rate_key() {
  local bits="$1" type="$2" what="$3"
  case "$type" in
    *MLDSA*|*mldsa*) ok "$what：$type（ML-DSA 混合，抗量子）" ;;
    ED25519|ED25519-SK) warn "$what：$type（Ed25519 被 NSA 公告点名，GitHub 等支持时可换 ECDSA P-384 或 RSA 3072 过渡）" ;;
    ECDSA|ECDSA-SK)
      if [ "$bits" -ge 384 ] 2>/dev/null; then info "$what：$type-$bits（过渡方案，暂时可用）"
      else warn "$what：$type-$bits（P-256 被 NSA 公告点名）"; fi ;;
    RSA)
      if [ "$bits" -ge 3072 ] 2>/dev/null; then info "$what：RSA-$bits（过渡方案，暂时可用）"
      elif [ "$bits" -ge 2048 ] 2>/dev/null; then warn "$what：RSA-$bits（只适合兼容老系统；GitHub 2026-10-14 起新上传的 RSA 至少 3072 位）"
      else crit "$what：RSA-$bits（太短）"; fi ;;
    DSA) crit "$what：DSA（早已淘汰）" ;;
    *) info "$what：$type-$bits（脚本不认识这个类型，请自己核对）" ;;
  esac
}

# 读一个公钥文件（可能多行，如 authorized_keys），逐行打分
scan_pubfile() {
  local f="$1" label="$2" n=0 line out bits type tmp
  [ -r "$f" ] || { info "$label：读不到 $f，跳过"; return; }
  tmp=$(mktemp) || return
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in ''|'#'*) continue ;; esac
    printf '%s\n' "$line" > "$tmp"
    out=$(ssh-keygen -lf "$tmp" 2>/dev/null) || { info "$label 第 $((n + 1)) 把：ssh-keygen 解析不了（可能是本机 OpenSSH 不认识的新类型）"; n=$((n + 1)); continue; }
    n=$((n + 1))
    bits=$(printf '%s' "$out" | awk '{print $1}')
    type=$(printf '%s' "$out" | awk '{print $NF}' | tr -d '()')
    rate_key "$bits" "$type" "$label 第 $n 把"
  done < "$f"
  rm -f "$tmp"
  [ "$n" -eq 0 ] && info "$label：$f 里没有钥匙"
}

echo "== 0. 每个 ssh 客户端能不能读懂 ssh 配置"
# 收集本机能找到的 ssh：PATH 里所有的 ssh、几个常见位置、--client 指定的；按真实路径去重
cands=()
while IFS= read -r p; do [ -n "$p" ] && cands+=("$p"); done < <(type -ap ssh 2>/dev/null)
for p in /usr/bin/ssh /usr/local/bin/ssh /opt/homebrew/bin/ssh "${CLIENTS[@]+"${CLIENTS[@]}"}"; do cands+=("$p"); done
for c in "${CLIENTS[@]+"${CLIENTS[@]}"}"; do
  [ -x "$c" ] || warn "--client $c 不存在或不可执行"
done
seen=" "
for c in "${cands[@]}"; do
  [ -x "$c" ] || continue
  real=$(readlink -f "$c" 2>/dev/null || echo "$c")
  case "$seen" in *" $real "*) continue ;; esac
  seen="$seen$real "
  cver=$("$c" -V 2>&1 | head -n 1)
  # -G 只解析配置、打印结果，不发起连接；配置里有它不认识的算法名时会以 255 退出
  if cerr=$("$c" -G placeholder.invalid 2>&1 >/dev/null); then
    ok "$c（$cver）能读懂当前配置"
  else
    crit "$c（$cver）读不懂当前 ssh 配置，用它连任何主机都会直接失败：$(printf '%s\n' "$cerr" | grep -v terminating | head -n 1)"
    info "  写在别的 Host / Match 块里、用 Include 引进来、前面加 + 号都一样会报错；把新算法挪到单独的配置文件，用 ssh -F 只给新客户端用"
  fi
done

echo "== 1. 本机 ssh 客户端"
ver=$(ssh -V 2>&1)
info "版本：$ver"
kexlist=$(ssh -Q kex 2>/dev/null)
has_mlkem=0; has_sntrup=0
printf '%s\n' "$kexlist" | grep -qx 'mlkem768x25519-sha256' && has_mlkem=1
printf '%s\n' "$kexlist" | grep -q '^sntrup761x25519-sha512' && has_sntrup=1
if [ "$has_mlkem" -eq 1 ]; then ok "支持 mlkem768x25519-sha256（OpenSSH 9.9 起）"
elif [ "$has_sntrup" -eq 1 ]; then warn "只支持 sntrup761x25519-sha512，不支持 mlkem768x25519-sha256（要 OpenSSH 9.9 以上）"
else crit "两种抗量子密钥交换都不支持，客户端太老"; fi
if ssh -Q key 2>/dev/null | grep -qi mldsa; then ok "支持 ML-DSA 混合签名密钥（ssh-keygen -t mldsa44-ed25519）"
else info "不支持 ML-DSA 混合签名密钥（OpenSSH 10.4 实验支持、10.6 正式启用）"; fi
pref=$(ssh -G placeholder.invalid 2>/dev/null | awk '$1=="kexalgorithms"{print $2}' | cut -d, -f1)
rate_kex "$pref" "客户端默认首选"

if [ "$DO_SSHD" -eq 1 ]; then
  echo "== 2. 本机 sshd"
  if ! command -v sshd >/dev/null 2>&1 && [ ! -x /usr/sbin/sshd ]; then
    info "没装 sshd，跳过"
  else
    SSHD=$(command -v sshd 2>/dev/null || echo /usr/sbin/sshd)
    conf=$("$SSHD" -T 2>/dev/null)
    if [ -z "$conf" ] && command -v sudo >/dev/null 2>&1; then conf=$(sudo -n "$SSHD" -T 2>/dev/null); fi
    # 读不到时分清是没权限还是配置本身写错了（写错了 sshd -t 会报具体哪一行）
    terr=""
    if [ -z "$conf" ]; then
      if [ "$(id -u)" -eq 0 ]; then terr=$("$SSHD" -t 2>&1)
      elif command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then terr=$(sudo -n "$SSHD" -t 2>&1); fi
    fi
    if [ -n "$terr" ]; then
      crit "sshd -t 报配置错误，这时重启 sshd 会起不来：$(printf '%s\n' "$terr" | head -n 1)"
    elif [ -z "$conf" ]; then
      info "读不到 sshd 生效配置（需要 root，可用 sudo 重跑），跳过算法检查"
    else
      skex=$(printf '%s\n' "$conf" | awk '$1=="kexalgorithms"{print $2}')
      rate_kex "$(printf '%s' "$skex" | cut -d, -f1)" "sshd 首选"
      case ",$skex," in
        *,mlkem768x25519-sha256,*|*,sntrup761x25519-sha512*) : ;;
        *) warn "sshd 的 KexAlgorithms 里没有任何抗量子算法" ;;
      esac
      info "实际协商结果取决于客户端：客户端按自己的顺序挑第一个双方都支持的"
    fi
    for hk in /etc/ssh/ssh_host_*_key.pub; do
      [ -e "$hk" ] || continue
      scan_pubfile "$hk" "主机密钥 $(basename "$hk")"
    done
  fi
fi

if [ "$DO_KEYS" -eq 1 ]; then
  echo "== 3. 本机用户密钥（$HOME/.ssh）"
  found=0
  for pub in "$HOME"/.ssh/*.pub; do
    [ -e "$pub" ] || continue
    found=1
    scan_pubfile "$pub" "$(basename "$pub")"
  done
  [ "$found" -eq 0 ] && info "$HOME/.ssh 下没有 .pub 公钥文件"
  if [ -e "$HOME/.ssh/authorized_keys" ]; then
    scan_pubfile "$HOME/.ssh/authorized_keys" "authorized_keys"
  fi
fi
for af in "${AUTH_FILES[@]+"${AUTH_FILES[@]}"}"; do
  echo "== 3b. $af"
  scan_pubfile "$af" "$(basename "$af")"
done

for h in "${HOSTS[@]+"${HOSTS[@]}"}"; do
  echo "== 4. 实连 $h"
  # -T 不分配终端、BatchMode 不弹密码框、ControlPath=none 不复用旧连接；远端只执行一个 exit，马上断开
  log=$(ssh -v -T -o BatchMode=yes -o ControlPath=none -o ConnectTimeout="$SSH_TIMEOUT" "$h" exit 2>&1 </dev/null | tr -d '\r')
  k=$(printf '%s\n' "$log" | awk -F': ' '/kex: algorithm:/{print $NF; exit}')
  if [ -z "$k" ]; then
    warn "没连上或没拿到握手信息：$(printf '%s\n' "$log" | grep -vE '^(debug|OpenSSH_)' | tail -n 1)"
    continue
  fi
  rate_kex "$k" "实际密钥交换"
  hka=$(printf '%s\n' "$log" | awk -F': ' '/kex: host key algorithm:/{print $NF; exit}')
  [ -n "$hka" ] && info "服务器主机密钥算法：$hka"
  acc=$(printf '%s\n' "$log" | grep -m1 'Server accepts key:')
  if printf '%s\n' "$log" | grep -q 'Host key verification failed'; then
    warn "主机密钥不在 known_hosts 里或对不上，没走到认证这一步（先手动 ssh 一次确认指纹）"
  elif [ -z "$acc" ]; then
    info "服务器没有接受任何公钥（没配钥匙，或用的是别的认证方式）"
  else
    kpath=$(printf '%s\n' "$acc" | sed -E 's/.*Server accepts key: (.*) [A-Z0-9-]+ SHA256:.*/\1/')
    ktype=$(printf '%s\n' "$acc" | sed -E 's/.*Server accepts key: .* ([A-Z0-9-]+) SHA256:.*/\1/')
    kbits="?"
    [ -r "$kpath.pub" ] && kbits=$(ssh-keygen -lf "$kpath.pub" 2>/dev/null | awk '{print $1}')
    if [ "$kbits" = "?" ] && [ "$ktype" = "ED25519" ]; then kbits=256; fi
    rate_key "$kbits" "$ktype" "服务器接受的钥匙 $kpath"
  fi
done

echo "== 汇总：CRIT $CRITS 项，WARN $WARNS 项"
if [ "$CRITS" -gt 0 ]; then exit 2; elif [ "$WARNS" -gt 0 ]; then exit 1; else exit 0; fi
