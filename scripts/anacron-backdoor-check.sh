#!/usr/bin/env bash
# anacron-backdoor-check.sh — 只读检查本机的 anacron 是不是 2025-12 被植入后门的版本，
#                            /tmp 里有没有可能是触发文件的 anacron-* 文件。
#
# 背景：2026-12-24 Google 在 oss-security 公开，Debian anacron 2.3-46 到 2.3-53
#       （2025-12-18 起）在“检查脚本哈希”的新代码里藏了后门：/tmp/anacron-XXXXXXX 存在、
#       正好 4KB、SHA256 对上一个内置值时，anacron 会以 root 执行这个文件里的命令。
#       修复：Debian 2.3-53.1、Ubuntu 26.10 的 2.3-50ubuntu1.1、Ubuntu 开发版 2.3-53.1ubuntu1
#       （都是把那次提交整个撤掉）。
#
# 用途：
#   1. 看 dpkg 里装的 anacron 版本，落在受影响区间、又不是已修复版本时报 CRIT。
#   2. 不看版本号，直接在 anacron 程序文件里找后门特有的字符串（编进程序的那串“哈希提示”），
#      对自己编译的、从别的发行版拷来的、容器里的程序也有效。
#   3. 列出 /tmp 和 /var/tmp 下的 anacron-* 文件；大小正好 4096 字节的算可疑，
#      SHA256 等于公告里那个值的就是攻击者的载荷。
#   4. 顺带说一下 anacron 有没有在跑（systemd 定时器 / cron）。
#
# 用法：
#   anacron-backdoor-check.sh                 检查本机
#   anacron-backdoor-check.sh --binary PATH   额外检查某个 anacron 程序文件（可重复，例如容器里拷出来的）
#   anacron-backdoor-check.sh --tmp DIR       额外检查某个临时目录（可重复）
#   anacron-backdoor-check.sh -h | --help
#
# 退出码：0 没问题；1 有需要留意的（WARN）；2 有严重问题（CRIT）；3 用法错误。
# 依赖：bash、coreutils（sha256sum、stat）、grep。dpkg 和 systemctl 有就用，没有就跳过。
# 不需要 root（看不到的文件会提示）。只看，不改任何文件，不联网，也不会运行 anacron。
#
# 来源：https://www.openwall.com/lists/oss-security/2026/12/24/12
#       https://tracker.debian.org/pkg/anacron  （2.3-53.1 changelog）
#       https://launchpad.net/ubuntu/+source/anacron
# 许可：MIT。仓库 https://github.com/onesin507/selfhost-notes

set -u

PAYLOAD_SHA="d7f2db3b224f3a5fe4365534d3c64bbf893f5329beabd698d3c65fb93964d01d"
# 公告里贴出的、编进后门程序的那串“哈希提示”开头，正常版本没有
MARKER="AAAAAAABKCDX8ts7Ik86X"
# 受影响区间（含）起点和 Debian 修复版
AFFECTED_FROM="2.3-46"
FIXED_DEBIAN="2.3-53.1"
# Ubuntu 26.10 的修复版比 Debian 修复版号小，单独列出
FIXED_EXTRA=("2.3-50ubuntu1.1")

BINARIES=()
TMPDIRS=("/tmp" "/var/tmp")
WORST=0

usage() { sed -n '2,27p' "$0" | sed 's/^# \{0,1\}//'; }

while [ $# -gt 0 ]; do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    --binary) [ $# -ge 2 ] || { echo "--binary 需要一个文件路径" >&2; exit 3; }; BINARIES+=("$2"); shift 2 ;;
    --tmp) [ $# -ge 2 ] || { echo "--tmp 需要一个目录" >&2; exit 3; }; TMPDIRS+=("${2%/}"); shift 2 ;;
    *) echo "不认识的参数：$1（看 --help）" >&2; exit 3 ;;
  esac
done

ok()   { echo "  [OK]   $*"; }
warn() { echo "  [WARN] $*"; [ "$WORST" -lt 1 ] && WORST=1; }
crit() { echo "  [CRIT] $*"; WORST=2; }
info() { echo "         $*"; }

# ---------- 1. 包版本 ----------
echo "== 1. 包管理器里的 anacron 版本"
PKG_VER=""
if command -v dpkg-query >/dev/null 2>&1; then
  st=$(dpkg-query -W -f='${db:Status-Abbrev}|${Version}' anacron 2>/dev/null || true)
  case "$st" in
    ii*|hi*|iU*|iF*)
      PKG_VER="${st#*|}"
      fixed=0
      for f in "${FIXED_EXTRA[@]}"; do
        # 同一条 Ubuntu 修复线上（例如 2.3-50ubuntu1.1 及其后续 2.3-50ubuntu1.x）
        base="${f%.*}"
        if [ "${PKG_VER#"$base"}" != "$PKG_VER" ] && dpkg --compare-versions "$PKG_VER" ge "$f"; then fixed=1; fi
      done
      if dpkg --compare-versions "$PKG_VER" lt "$AFFECTED_FROM"; then
        ok "anacron $PKG_VER：比 $AFFECTED_FROM 老，不在受影响区间"
      elif dpkg --compare-versions "$PKG_VER" ge "$FIXED_DEBIAN" || [ "$fixed" -eq 1 ]; then
        ok "anacron $PKG_VER：已是撤掉后门提交的修复版"
      else
        crit "anacron $PKG_VER：落在受影响区间（$AFFECTED_FROM 到 2.3-53，且不是已知修复版）"
        info "立刻 apt update && apt install --only-upgrade anacron；源里还没有修复版就先 apt purge anacron"
      fi ;;
    "") ok "dpkg 里没有装 anacron" ;;
    *)  ok "dpkg 里 anacron 不是已安装状态（${st%%|*}）" ;;
  esac
else
  info "没有 dpkg-query，跳过包版本检查（非 Debian 系系统请看第 2 步的程序文件检查）"
fi

# ---------- 2. 程序文件里找后门字符串 ----------
echo "== 2. 在 anacron 程序文件里找后门特征"
for p in /usr/sbin/anacron /usr/bin/anacron /usr/local/sbin/anacron /usr/local/bin/anacron; do
  [ -e "$p" ] && BINARIES+=("$p")
done
if [ "${#BINARIES[@]}" -eq 0 ]; then
  ok "常见位置都没有 anacron 程序"
else
  seen=""
  for b in "${BINARIES[@]}"; do
    real=$(readlink -f "$b" 2>/dev/null || echo "$b")
    case " $seen " in *" $real "*) continue ;; esac
    seen="$seen $real"
    if [ ! -e "$real" ]; then warn "$b：文件不存在"; continue; fi
    if [ ! -r "$real" ]; then warn "$b：没有读权限，没法检查（用 sudo 再跑）"; continue; fi
    if grep -aqF "$MARKER" "$real"; then
      crit "$b：程序里有后门特征字符串，是被植入后门的版本"
    elif grep -aqF "invalid hash information on line" "$real"; then
      warn "$b：有后门那次提交加的报错文字，但没找到特征串；可能是改过的变种，按受影响处理"
    else
      ok "$b：没有后门特征"
    fi
  done
fi

# ---------- 3. /tmp 里的 anacron-* 文件 ----------
echo "== 3. 临时目录里的 anacron-* 文件（后门的触发文件就放在这里）"
found=0
for d in "${TMPDIRS[@]}"; do
  [ -d "$d" ] || continue
  if [ ! -r "$d" ] || [ ! -x "$d" ]; then warn "$d：读不了，没法检查"; continue; fi
  for f in "$d"/anacron-*; do
    [ -e "$f" ] || [ -L "$f" ] || continue
    found=1
    if [ -L "$f" ]; then warn "$f：是符号链接（指向 $(readlink "$f")），不正常，人工看一下"; continue; fi
    [ -f "$f" ] || { info "$f：不是普通文件，跳过"; continue; }
    size=$(stat -c %s "$f" 2>/dev/null || echo "?")
    owner=$(stat -c %U "$f" 2>/dev/null || echo "?")
    mtime=$(stat -c %y "$f" 2>/dev/null | cut -d. -f1)
    if [ ! -r "$f" ]; then
      if [ "$size" = "4096" ]; then warn "$f：正好 4096 字节，属主 $owner，读不了没法算哈希（用 sudo 再跑）"
      else info "$f：$size 字节，属主 $owner，读不了"; fi
      continue
    fi
    sha=$(sha256sum "$f" | cut -d' ' -f1)
    if [ "$sha" = "$PAYLOAD_SHA" ]; then
      crit "$f：SHA256 等于公告里的攻击载荷！属主 $owner，修改时间 $mtime"
      info "别删，先断网保留现场（复制一份文件、记下属主和时间），这台机器按已被拿下 root 处理"
    elif [ "$size" = "4096" ]; then
      warn "$f：正好 4096 字节（后门要求的大小），哈希不是已知载荷；属主 $owner，修改时间 $mtime"
      info "SHA256 $sha，看一下是谁、什么程序放的"
    else
      info "$f：$size 字节，属主 $owner，修改时间 $mtime（大小不符合后门条件）"
    fi
  done
done
[ "$found" -eq 0 ] && ok "$(IFS=' '; echo "${TMPDIRS[*]}") 下没有 anacron-* 文件"

# ---------- 4. 有没有在跑 ----------
echo "== 4. anacron 是否会被定时拉起"
ran=0
if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
  for u in anacron.timer anacron.service; do
    s=$(systemctl is-enabled "$u" 2>/dev/null || true)
    [ -n "$s" ] && [ "$s" != "not-found" ] && { info "$u：$s"; ran=1; }
  done
fi
for c in /etc/cron.d/anacron /etc/cron.d/anacron0; do
  [ -e "$c" ] && { info "$c 存在（cron 会拉起 anacron）"; ran=1; }
done
[ "$ran" -eq 0 ] && info "没看到 anacron 的定时器或 cron 条目"

echo
case "$WORST" in
  0) echo "结论：没问题。" ;;
  1) echo "结论：有需要留意的项（WARN），看上面的说明。" ;;
  2) echo "结论：有严重问题（CRIT），按上面的提示处理。" ;;
esac
[ -n "$PKG_VER" ] || [ "${#BINARIES[@]}" -gt 0 ] || echo "（本机没有 anacron，这个后门与它无关。）"
exit "$WORST"
