#!/usr/bin/env bash
# orjson-check.sh — 找出本机（和可选的 Docker / Podman 容器）里装着、正在用的 orjson，看有没有换成 meteorjson
#
# 用途：
#   2026-12-10 Trail of Bits 和 OpenAI 公开了 Python JSON 库 orjson 的几个严重漏洞
#   （CVE-2026-111182、CVE-2026-120505、CVE-2026-120506 等）：dumps() 堆越界写可能被远程执行代码，
#   loads() 的键缓存可以被“撞键”篡改，让程序把别人塞的字段读成 admin 之类的字段。
#   上游没有修复版：最新的 3.13.0、整个 3.12 / 3.11 系列、往前至少到 3.10.6 都受影响
#   （CVE-2026-111182 写的是 2.0.10 到 3.13.0），降级没用。
#   官方建议：换成标准库 json 或 jiter；一时换不了，先换成 Trail of Bits 的临时分支 meteorjson。
#   脚本只读，查四件事：
#     1. 磁盘上每一份 orjson / meteorjson（按 *.dist-info / *.egg-info 找，覆盖系统包、pip、venv、pipx、uv）
#        的版本，以及同一个环境里还有哪些包依赖 orjson；
#     2. 同一个环境里有没有装 meteorjson[orjson] 的兼容层（会把 import orjson 转到 meteorjson）；
#     3. 正在跑的进程里，哪些已经把 orjson 的二进制模块载进了内存（读 /proc/PID/maps）——
#        这些进程就算你已经换了包，也要重启才算换掉；
#     4. 加 -d 时，再进每个正在跑的 Docker / Podman 容器里找 orjson。
#   不装软件，不改文件，不重启任何服务。
#
# 用法：
#   orjson-check.sh [选项]
#   选项：
#     -r 目录    在这个目录下找（可以写多次）；不写就找 /usr /opt /srv /home /root /var/lib
#     -d         同时检查正在跑的 Docker / Podman 容器（要能执行 docker exec，一般要 root 或 docker 组）
#     -P         不查进程
#     -q         只在有问题（WARN / CRIT）时输出，适合 cron
#     -h         显示帮助
#
# 判定：
#   CRIT  有进程把 orjson 载进了内存（没被兼容层转走），或容器里装着 orjson
#   WARN  磁盘上装着 orjson，但没发现进程在用（可能是没在跑的程序，也可能是本脚本看不到的进程）
#   INFO  orjson 还在，但同一环境装了 meteorjson[orjson] 兼容层；或者只是装了 meteorjson
#   OK    没找到 orjson
#
# 退出码：0 正常；1 有 WARN；2 有 CRIT；64 用法错误
#
# 依赖：bash 4+、find、grep、sed、awk。查进程需要 /proc；不用 root 也能跑，但只看得到自己的进程。
#
# 判断依据（2026-12-12 查的，以下面几个页面为准）：
#   Trail of Bits 公告：https://blog.trailofbits.com/2026/12/10/unpatched-critical-vulnerabilities-in-orjson/
#   CERT/CC VU#691395：https://kb.cert.org/vuls/id/691395
#   Debian 安全追踪（trixie 3.10.7-2、forky/sid 3.13.0-1 都是 vulnerable，unfixed）：
#     https://security-tracker.debian.org/tracker/CVE-2026-111182
#   meteorjson：https://github.com/trailofbits/meteorjson
#
# 示例：
#   ./orjson-check.sh
#   sudo ./orjson-check.sh -d
#   ./orjson-check.sh -r /opt/mybot -P
#
# 许可：MIT

set -uo pipefail

QUIET=0
CHECK_CONTAINERS=0
CHECK_PROCS=1
ROOTS=()
WORST=0
OUT=()

usage() { sed -n '2,/^# 许可/p' "$0" | sed 's/^# \{0,1\}//'; }

while getopts ":r:dPqh" opt; do
  case "$opt" in
    r) ROOTS+=("$OPTARG") ;;
    d) CHECK_CONTAINERS=1 ;;
    P) CHECK_PROCS=0 ;;
    q) QUIET=1 ;;
    h) usage; exit 0 ;;
    :) echo "选项 -$OPTARG 需要参数" >&2; exit 64 ;;
    *) echo "不认识的选项 -$OPTARG，用 -h 看帮助" >&2; exit 64 ;;
  esac
done

if (( ${#ROOTS[@]} == 0 )); then
  for d in /usr /opt /srv /home /root /var/lib; do [[ -d "$d" && -r "$d" ]] && ROOTS+=("$d"); done
fi
for d in "${ROOTS[@]}"; do
  [[ -d "$d" ]] || { echo "目录不存在：$d" >&2; exit 64; }
done

emit() {  # emit 状态 文字
  local st="$1"; shift
  case "$st" in
    WARN) (( WORST < 1 )) && WORST=1 ;;
    CRIT) WORST=2 ;;
  esac
  OUT+=("$(printf '%-5s %s' "$st" "$*")")
}

# 从 dist-info / egg-info 目录名里取版本：orjson-3.13.0.dist-info -> 3.13.0
ver_of() {
  local b; b="$(basename "$1")"
  b="${b%.dist-info}"; b="${b%.egg-info}"
  b="${b#*-}"            # 去掉包名
  echo "${b%%-py*}"       # egg-info 可能带 -py3.13
}

# 版本是否 >= 2.0.10（CVE-2026-111182 写的受影响下限）
affected_ver() {
  local v="$1" a b c
  IFS=. read -r a b c <<<"${v%%[!0-9.]*}"
  a=${a:-0}; b=${b:-0}; c=${c:-0}
  (( a > 2 )) && return 0
  (( a == 2 && b > 0 )) && return 0
  (( a == 2 && b == 0 && c >= 10 )) && return 0
  return 1
}

# 同一个 site-packages 里，谁的 METADATA 写了 Requires-Dist: orjson
required_by() {
  local sp="$1" f n list=()
  while IFS= read -r f; do
    n="$(basename "$(dirname "$f")")"; n="${n%.dist-info}"; n="${n%.egg-info}"; n="${n%%-*}"
    [[ "$n" == orjson || "$n" == meteorjson ]] && continue
    list+=("$n")
  done < <(grep -lsiE '^Requires-Dist: *orjson([^a-z0-9_-]|$)' "$sp"/*.dist-info/METADATA "$sp"/*.egg-info/PKG-INFO 2>/dev/null)
  if (( ${#list[@]} )); then local IFS=,; echo "${list[*]}"; fi
}

# ---------- 1/2. 磁盘上的 orjson / meteorjson ----------
FOUND_ORJSON=0
declare -A SHIM_SP=()

mapfile -t META < <(find "${ROOTS[@]}" -xdev \( -path /proc -o -path /sys -o -path '*/node_modules' -o -path '*/.git' \) -prune -o \
  -type d \( -iname 'orjson-[0-9]*.dist-info' -o -iname 'orjson-[0-9]*.egg-info' -o -iname 'meteorjson-[0-9]*.dist-info' \) -print 2>/dev/null | sort -u)

for m in "${META[@]}"; do
  sp="$(dirname "$m")"
  if compgen -G "$sp/meteorjson_orjson*.pth" >/dev/null; then SHIM_SP["$sp"]=1; fi
done

for m in "${META[@]}"; do
  sp="$(dirname "$m")"
  v="$(ver_of "$m")"
  case "$(basename "$m" | tr 'A-Z' 'a-z')" in
    meteorjson-*)
      if [[ -n "${SHIM_SP[$sp]:-}" ]]; then
        emit INFO "meteorjson $v（带 orjson 兼容层）：$sp"
      else
        emit INFO "meteorjson $v：$sp"
      fi
      ;;
    *)
      FOUND_ORJSON=1
      rb="$(required_by "$sp")"
      extra=""; [[ -n "$rb" ]] && extra="；依赖它的包：$rb"
      if [[ -n "${SHIM_SP[$sp]:-}" ]]; then
        emit INFO "orjson $v 还在，但同一环境装了 meteorjson[orjson] 兼容层，import orjson 会转到 meteorjson：$sp$extra"
      elif affected_ver "$v"; then
        emit WARN "orjson $v（受影响，上游没有修复版）：$sp$extra"
      else
        emit WARN "orjson $v（比 2.0.10 还老，CVE 没覆盖到但更老的版本也可能有问题，别靠降级躲）：$sp$extra"
      fi
      ;;
  esac
done

# 系统包（Debian/Ubuntu 的 python3-orjson），补一行包版本，方便对安全追踪页
if command -v dpkg-query >/dev/null 2>&1; then
  pv="$(dpkg-query -W -f='${Status} ${Version}' python3-orjson 2>/dev/null | awk '/install ok installed/{print $NF}')"
  [[ -n "$pv" ]] && emit WARN "系统包 python3-orjson $pv 已安装（Debian 截至 2026-12-12 还没有修复包）"
fi

(( FOUND_ORJSON == 0 )) && emit OK "在 ${ROOTS[*]} 下没找到 orjson"

# ---------- 3. 正在跑的进程 ----------
if (( CHECK_PROCS )) && [[ -d /proc ]]; then
  seen=0; hidden=0
  for maps in /proc/[0-9]*/maps; do
    pid="${maps#/proc/}"; pid="${pid%/maps}"
    [[ "$pid" == "$$" ]] && continue
    if [[ ! -r "$maps" ]]; then hidden=$((hidden+1)); continue; fi
    so="$(grep -m1 -oE '/[^ ]*/orjson/orjson[^ /]*\.so' "$maps" 2>/dev/null)" || true
    [[ -z "$so" ]] && continue
    seen=1
    cmd="$(tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null | cut -c1-120)"
    unit="$(grep -m1 -oE '[^/]+\.service' "/proc/$pid/cgroup" 2>/dev/null)" || true
    cont=""
    if grep -qE 'docker|containerd|libpod|kubepods' "/proc/$pid/cgroup" 2>/dev/null; then cont="（在容器里）"; fi
    emit CRIT "进程 $pid ${unit:+[$unit] }$cont已载入 $so：$cmd"
  done
  (( seen == 0 )) && emit OK "没有看到已载入 orjson 的进程"
  if (( hidden > 0 )) && (( EUID != 0 )); then
    emit INFO "有 $hidden 个进程没权限看，用 sudo 跑能看全"
  fi
fi

# ---------- 4. 容器 ----------
if (( CHECK_CONTAINERS )); then
  ran=0
  for rt in docker podman; do
    command -v "$rt" >/dev/null 2>&1 || continue
    if ! ids="$("$rt" ps -q 2>/dev/null)"; then emit INFO "$rt ps 失败（没权限？）"; continue; fi
    ran=1
    for id in $ids; do
      name="$("$rt" inspect -f '{{.Name}}' "$id" 2>/dev/null | sed 's#^/##')"
      hits="$("$rt" exec "$id" sh -c "find / -xdev \( -path /proc -o -path /sys \) -prune -o -type d \( -iname 'orjson-[0-9]*.dist-info' -o -iname 'meteorjson-[0-9]*.dist-info' \) -print -o -type f -iname 'meteorjson_orjson*.pth' -print 2>/dev/null" 2>/dev/null)" || true
      if [[ -z "$hits" ]]; then
        emit OK "容器 $name（$rt）：没找到 orjson"
        continue
      fi
      if grep -qi 'meteorjson_orjson' <<<"$hits"; then shim=1; else shim=0; fi
      while IFS= read -r h; do
        v="$(ver_of "$h")"
        case "$(basename "$h" | tr 'A-Z' 'a-z')" in
          meteorjson_orjson*) ;;
          meteorjson-*) emit INFO "容器 $name（$rt）：meteorjson $v（$h）" ;;
          *) if (( shim )); then
               emit INFO "容器 $name（$rt）：orjson $v 还在，但装了兼容层（$h）"
             else
               emit CRIT "容器 $name（$rt）：orjson $v（$h）——要等镜像换掉 orjson，或自己改镜像后重建容器"
             fi ;;
        esac
      done <<<"$hits"
    done
  done
  (( ran == 0 )) && emit INFO "没有可用的 docker / podman，跳过容器检查"
fi

# ---------- 输出 ----------
if (( QUIET == 0 )) || (( WORST > 0 )); then
  echo "== orjson 检查（$(hostname 2>/dev/null || echo localhost)，$(date '+%F %T')）=="
  for l in "${OUT[@]}"; do
    if (( QUIET )) && [[ "$l" != WARN* && "$l" != CRIT* ]]; then continue; fi
    echo "$l"
  done
  if (( WORST > 0 )); then
    echo
    echo "处理办法：能换就换成标准库 json 或 jiter；换不了先换 meteorjson（pip install meteorjson，import 改成 meteorjson），"
    echo "          第三方包依赖 orjson 的可装 'meteorjson[orjson]' 兼容层。换完要重启用到它的服务，容器要重建。"
  fi
fi
exit "$WORST"
