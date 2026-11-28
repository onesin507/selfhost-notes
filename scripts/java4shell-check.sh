#!/usr/bin/env bash
# java4shell-check.sh — 检查本机（和可选的 Docker 容器）里的 Java 有没有中 Java4Shell（CVE-2026-114938）
#
# 用途：
#   Java4Shell 是 OpenJDK Base64 解码器里的内存破坏漏洞，2026-11-17 公开并修复。
#   只有同时满足下面两条才会中：
#     1. JDK 版本没修：17.0.6 到 17.0.21、21.0.13 及更早、25.0.5 及更早、27.0.1 及更早，
#        以及 18–20、22–24、26 这些已经停更的版本；
#     2. CPU 是 x86-64 且支持 AVX-512 VBMI（Intel Ice Lake 以后的至强、AMD Zen 4 以后）。ARM64 不受影响。
#   脚本只读，查四件事：
#     1. CPU 有没有 avx512f / avx512bw / avx512vbmi / bmi2 这四个标志；
#     2. 本机找得到的每个 java 是什么版本、修没修；
#     3. 正在跑的 Java 进程用的哪个 java、有没有带临时缓解参数
#        （-XX:-UseBASE64Intrinsics 或 -XX:UseAVX=0/1/2，命令行或 JAVA_TOOL_OPTIONS 里都算）；
#     4. 加 -d 时，再进每个正在跑的 Docker / Podman 容器里看 java 版本。
#   不装软件，不改配置，不重启任何服务。
#
# 用法：
#   java4shell-check.sh [选项]
#   选项：
#     -j 路径    额外检查这个 java 可执行文件，可以写多次
#     -d         同时检查正在跑的 Docker / Podman 容器（需要能执行 docker exec，一般要 root 或 docker 组）
#     -V 版本    不执行 java，直接把版本当成这个（比如 21.0.12.1+1），只判断版本，测试用
#     -c 状态    把 CPU 当成 affected 或 unaffected，测试用
#     -q         只在有问题（WARN / CRIT）时输出，适合 cron
#     -h         显示帮助
#
# 退出码：0 正常；1 有 WARN；2 有 CRIT；64 用法错误
#
# 依赖：bash 4+、grep、sed、awk、uname。查进程需要 /proc；不用 root 也能跑，
#       但看不到别的用户进程的环境变量（JAVA_TOOL_OPTIONS），这时会标“看不到”。
#
# 判断依据（2026-11-18 查的，之后会更新，以下面几个页面为准）：
#   原始公告和硬件条件、缓解参数：https://calif.io/java4shell/
#   OpenJDK 官方公告（受影响 27.0.1.0.3、25.0.5.0.3、21.0.13.0.3、17.0.21.0.3 及更早，8 和 11 不在这个 CVE 的影响列表里）：
#     https://openjdk.org/groups/vulnerability/advisories/2026-11-17
#   修复版号按 Debian 的修复包取：17.0.21.1、21.0.13.1、25.0.5.1、27.0.1.1
#     https://security-tracker.debian.org/tracker/CVE-2026-114938
#   发行版自己打补丁、不改上游版本号的情况，脚本判断不出来，以发行版公告为准。
#
# 示例：
#   ./java4shell-check.sh
#   sudo ./java4shell-check.sh -d
#   ./java4shell-check.sh -j /opt/jenkins/jdk/bin/java
#
# 许可：MIT

set -uo pipefail

QUIET=0
CHECK_CONTAINERS=0
FAKE_VERSION=""
FAKE_CPU=""
EXTRA_JAVAS=()
WORST=0
OUT=()

usage() { sed -n '2,/^# 许可/p' "$0" | sed 's/^# \{0,1\}//'; }

while getopts ":j:dV:c:qh" opt; do
  case "$opt" in
    j) EXTRA_JAVAS+=("$OPTARG") ;;
    d) CHECK_CONTAINERS=1 ;;
    V) FAKE_VERSION="$OPTARG" ;;
    c) case "$OPTARG" in affected|unaffected) FAKE_CPU="$OPTARG" ;; *) echo "-c 只能是 affected 或 unaffected" >&2; exit 64 ;; esac ;;
    q) QUIET=1 ;;
    h) usage; exit 0 ;;
    :) echo "选项 -$OPTARG 需要参数" >&2; exit 64 ;;
    *) echo "不认识的选项 -$OPTARG，用 -h 看帮助" >&2; exit 64 ;;
  esac
done

emit() {  # emit 状态 文字
  local st="$1"; shift
  case "$st" in
    WARN) (( WORST < 1 )) && WORST=1 ;;
    CRIT) WORST=2 ;;
  esac
  OUT+=("$(printf '%-5s %s' "$st" "$*")")
}

# ---------- 1. CPU ----------
cpu_affected=0
arch=$(uname -m)
if [[ -n "$FAKE_CPU" ]]; then
  [[ "$FAKE_CPU" == affected ]] && cpu_affected=1
  emit INFO "CPU：测试模式，当成 $FAKE_CPU"
elif [[ "$arch" != "x86_64" ]]; then
  emit OK "CPU：$arch，不是 x86-64，硬件条件不满足（ARM64 不受影响）"
else
  flags=$(grep -m1 '^flags' /proc/cpuinfo 2>/dev/null | tr ' ' '\n')
  missing=()
  for f in avx512f avx512bw avx512vbmi bmi2; do
    grep -qx "$f" <<<"$flags" || missing+=("$f")
  done
  if (( ${#missing[@]} == 0 )); then
    cpu_affected=1
    emit INFO "CPU：x86-64，四个标志齐全（avx512f avx512bw avx512vbmi bmi2），硬件条件满足"
  else
    emit OK "CPU：x86-64，缺 ${missing[*]}，硬件条件不满足"
  fi
fi

# ---------- 版本判断 ----------
# 把 "21.0.12.1+1-1-deb13u1-Debian" / "1.8.0_412-b08" 变成 "21 0 12 1" 这样的数字串
norm_version() {
  local v="${1%%[+-]*}"
  v="${v%%_*}"
  if [[ "$v" == 1.* ]]; then v="${v#1.}"; fi
  tr '.' ' ' <<<"$v"
}

# 比较两个点分版本：a < b 时返回 0
ver_lt() {
  local -a a b
  read -r -a a <<<"$(tr '.' ' ' <<<"$1")"
  read -r -a b <<<"$(tr '.' ' ' <<<"$2")"
  local i x y
  for i in 0 1 2 3 4; do
    x=${a[i]:-0}; y=${b[i]:-0}
    (( 10#$x < 10#$y )) && return 0
    (( 10#$x > 10#$y )) && return 1
  done
  return 1
}

# 输出：fixed / vulnerable / eol-vuln / eol-old / unknown，以及一句说明
version_status() {
  local raw="$1" parts major dotted
  parts=$(norm_version "$raw")
  read -r major _ <<<"$parts"
  dotted=$(tr ' ' '.' <<<"$parts")
  if ! [[ "$major" =~ ^[0-9]+$ ]]; then echo "unknown 读不出版本号"; return; fi
  case "$major" in
    8|11) echo "fixed 这个 CVE 不影响 $major" ;;
    17)
      if ver_lt "$dotted" 17.0.6; then echo "eol-old 17.0.6 以前不受这个漏洞影响，但版本太旧，别的漏洞没修"
      elif ver_lt "$dotted" 17.0.21.1; then echo "vulnerable 要升到 17.0.21.1 或更新"
      else echo "fixed 已是修复版"; fi ;;
    21) if ver_lt "$dotted" 21.0.13.1; then echo "vulnerable 要升到 21.0.13.1 或更新"; else echo "fixed 已是修复版"; fi ;;
    25) if ver_lt "$dotted" 25.0.5.1; then echo "vulnerable 要升到 25.0.5.1 或更新"; else echo "fixed 已是修复版"; fi ;;
    27) if ver_lt "$dotted" 27.0.1.1; then echo "vulnerable 要升到 27.0.1.1 或更新"; else echo "fixed 已是修复版"; fi ;;
    18|19|20|22|23|24|26) echo "eol-vuln $major 已经停更，不会有修复版，换到 21 或 25" ;;
    9|10|12|13|14|15|16) echo "eol-old 这个漏洞从 17.0.6 开始才有，但 $major 早就停更" ;;
    *) echo "unknown 不认识的大版本 $major，自己查一下" ;;
  esac
}

java_version_of() {  # 执行 java 拿 java.runtime.version，失败返回空
  local j="$1" v
  if [[ -n "$FAKE_VERSION" ]]; then echo "$FAKE_VERSION"; return; fi
  v=$(timeout 20 "$j" -XshowSettings:properties -version 2>&1 | awk -F'= ' '/java.runtime.version/{print $2; exit}')
  if [[ -z "$v" ]]; then
    v=$(timeout 20 "$j" -version 2>&1 | awk -F'"' '/version/{print $2; exit}')
  fi
  echo "$v"
}

# 给一个 java（或容器里的 java）下结论；第三个参数是缓解状态：yes / no / unknown / na
judge() {
  local label="$1" ver="$2" mitig="$3" st note
  if [[ -z "$ver" ]]; then emit WARN "$label：执行失败，读不出版本"; return; fi
  read -r st note <<<"$(version_status "$ver")"
  case "$st" in
    fixed) emit OK "$label：$ver，$note" ;;
    eol-old) emit WARN "$label：$ver，$note" ;;
    unknown) emit WARN "$label：$ver，$note" ;;
    vulnerable|eol-vuln)
      if (( cpu_affected == 0 )); then
        emit WARN "$label：$ver，版本没修（$note）；这台 CPU 不满足条件所以现在不会中，迁到新 CPU 前要升级"
      elif [[ "$mitig" == yes ]]; then
        emit WARN "$label：$ver，版本没修，但进程带了缓解参数，暂时安全；$note"
      else
        local extra=""
        [[ "$mitig" == unknown ]] && extra="（看不到它的环境变量，JAVA_TOOL_OPTIONS 里有没有缓解参数不确定）"
        emit CRIT "$label：$ver，受影响：版本没修、CPU 满足条件、没带缓解参数$extra；$note"
      fi ;;
  esac
}

has_mitigation() {  # 参数是一串 JVM 参数文本
  grep -Eq -- '-XX:-UseBASE64Intrinsics|-XX:UseAVX=[012]([^0-9]|$)' <<<"$1"
}

# ---------- 2. 本机安装的 java ----------
declare -A SEEN=()
candidates=()
if [[ -n "$FAKE_VERSION" ]]; then
  candidates+=("(测试版本)")
else
  command -v java >/dev/null 2>&1 && candidates+=("$(command -v java)")
  [[ -n "${JAVA_HOME:-}" && -x "$JAVA_HOME/bin/java" ]] && candidates+=("$JAVA_HOME/bin/java")
  for j in /usr/lib/jvm/*/bin/java /usr/java/*/bin/java /opt/*/bin/java /opt/*/*/bin/java /opt/java/*/bin/java; do
    [[ -x "$j" ]] && candidates+=("$j")
  done
fi
candidates+=("${EXTRA_JAVAS[@]}")

for j in "${candidates[@]}"; do
  if [[ "$j" == "(测试版本)" ]]; then
    judge "本机 (测试版本)" "$FAKE_VERSION" na
    continue
  fi
  real=$(readlink -f "$j" 2>/dev/null || echo "$j")
  [[ -n "${SEEN[$real]:-}" ]] && continue
  SEEN[$real]=1
  if [[ ! -x "$real" ]]; then emit WARN "本机 $j：文件不存在或不能执行"; continue; fi
  judge "本机 $real" "$(java_version_of "$real")" na
done
if [[ -z "$FAKE_VERSION" ]] && (( ${#SEEN[@]} == 0 )) && (( ${#EXTRA_JAVAS[@]} == 0 )); then
  emit OK "本机：没找到 java"
fi

# ---------- 3. 正在跑的 Java 进程 ----------
if [[ -z "$FAKE_VERSION" && -d /proc ]]; then
  nproc_java=0
  for d in /proc/[0-9]*; do
    pid=${d#/proc/}
    exe=$(readlink "$d/exe" 2>/dev/null) || exe=""
    cmd=$(tr '\0' ' ' < "$d/cmdline" 2>/dev/null) || cmd=""
    [[ -z "$cmd" ]] && continue
    if [[ "$exe" == */java || ( -z "$exe" && "$cmd" == */java\ * ) || "$cmd" == java\ * ]]; then
      (( pid == $$ )) && continue
      nproc_java=$((nproc_java + 1))
      short=$(cut -c1-60 <<<"${cmd#* }")
      # 容器里的进程：它的 java 路径在容器自己的文件系统里，从宿主机执行不了，交给 -d 去查
      self_ns=$(readlink /proc/self/ns/mnt 2>/dev/null) || self_ns=""
      proc_ns=$(readlink "$d/ns/mnt" 2>/dev/null) || proc_ns=""
      if [[ -n "$self_ns" && -n "$proc_ns" && "$self_ns" != "$proc_ns" ]]; then
        emit INFO "进程 $pid（$short…）：跑在容器里，加 -d 去容器里查"
        continue
      fi
      bin="${exe:-${cmd%% *}}"
      mitig=no
      if has_mitigation "$cmd"; then mitig=yes
      elif [[ -r "$d/environ" ]]; then
        envs=$(tr '\0' '\n' < "$d/environ" 2>/dev/null | grep -E '^(JAVA_TOOL_OPTIONS|JDK_JAVA_OPTIONS|_JAVA_OPTIONS)=' || true)
        has_mitigation "$envs" && mitig=yes
      else
        mitig=unknown
      fi
      if [[ ! -x "$bin" ]]; then
        emit WARN "进程 $pid（$short…）：看不到它用的 java（权限不够的话用 sudo 再跑）"
        continue
      fi
      ver=$(java_version_of "$bin")
      judge "进程 $pid（$short…）" "$ver" "$mitig"
    fi
  done
  (( nproc_java == 0 )) && emit INFO "进程：现在没有正在跑的 Java 进程（或看不到）"
fi

# ---------- 4. 容器 ----------
if (( CHECK_CONTAINERS == 1 )); then
  engine=""
  for e in docker podman; do command -v "$e" >/dev/null 2>&1 && { engine="$e"; break; }; done
  if [[ -z "$engine" ]]; then
    emit INFO "容器：没装 docker / podman"
  elif ! ids=$("$engine" ps -q 2>/dev/null); then
    emit WARN "容器：$engine ps 执行失败（权限不够？试试 sudo）"
  elif [[ -z "$ids" ]]; then
    emit INFO "容器：$engine 里没有正在跑的容器"
  else
    for id in $ids; do
      name=$("$engine" inspect -f '{{.Name}}' "$id" 2>/dev/null | sed 's#^/##')
      # shellcheck disable=SC2016
      jbin=$(timeout 20 "$engine" exec "$id" sh -c 'command -v java 2>/dev/null || { [ -n "$JAVA_HOME" ] && [ -x "$JAVA_HOME/bin/java" ] && echo "$JAVA_HOME/bin/java"; } || { [ -x /opt/java/openjdk/bin/java ] && echo /opt/java/openjdk/bin/java; }' 2>/dev/null | head -1)
      if [[ -z "$jbin" ]]; then
        emit OK "容器 $name：里面没找到 java（或者没有 sh）"
        continue
      fi
      ver=$(timeout 30 "$engine" exec "$id" "$jbin" -XshowSettings:properties -version 2>&1 | awk -F'= ' '/java.runtime.version/{print $2; exit}')
      cenv=$("$engine" inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "$id" 2>/dev/null | grep -E '^(JAVA_TOOL_OPTIONS|JDK_JAVA_OPTIONS|_JAVA_OPTIONS|JAVA_OPTS)=' || true)
      ccmd=$("$engine" inspect -f '{{join .Config.Entrypoint " "}} {{join .Config.Cmd " "}}' "$id" 2>/dev/null || true)
      mitig=no
      has_mitigation "$cenv $ccmd" && mitig=yes
      judge "容器 $name（$jbin）" "$ver" "$mitig"
    done
  fi
fi

# ---------- 输出 ----------
if (( QUIET == 1 && WORST == 0 )); then exit 0; fi
printf '%s\n' "${OUT[@]}"
if (( WORST == 2 )); then
  echo
  echo "建议：先升级 JDK 并重启 Java 服务；一时升不了，就在启动参数或 JAVA_TOOL_OPTIONS 里加 -XX:-UseBASE64Intrinsics，然后重启。"
fi
exit "$WORST"
