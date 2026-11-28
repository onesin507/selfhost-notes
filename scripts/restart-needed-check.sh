#!/usr/bin/env bash
# restart-needed-check.sh — 升级软件包之后，找出还在用旧程序或旧动态库的进程
#
# 用途：
#   apt / dnf 升级了 nginx、openssl、glibc、JDK 之类的包以后，正在跑的进程
#   还是加载的旧文件（磁盘上已被替换，内核里标记为 "(deleted)"），
#   不重启就等于没修。本脚本扫描 /proc，列出这些进程，按 systemd 服务
#   和 Docker / Podman 容器归类，并给出建议重启的服务名。
#   只读：不重启、不杀进程、不改任何设置。
#
# 用法：
#   sudo ./restart-needed-check.sh            # 按服务汇总
#   sudo ./restart-needed-check.sh -v         # 同时列出每个进程用到的旧文件
#   sudo ./restart-needed-check.sh -q         # 只输出结论一行，适合 cron / 监控
#   ./restart-needed-check.sh -h              # 帮助
#
# 退出码：0 没发现要重启的；1 有要重启的服务/进程；2 需要重启整机（内核或 systemd 本身）；3 参数错误
#
# 依赖：bash 4+、coreutils、awk。可选：systemctl（显示服务名）、uname。
# 不用 root 也能跑，但只能看到自己用户的进程，结果不完整。
#
# 思路参考 Debian needrestart 和 checkrestart（debian-goodies），代码为本仓库自写。
# License: MIT

set -uo pipefail

VERBOSE=0
QUIET=0

usage() {
  sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//'
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -v|--verbose) VERBOSE=1 ;;
    -q|--quiet) QUIET=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "未知参数: $1（用 -h 看帮助）" >&2; exit 3 ;;
  esac
  shift
done

say() { [[ $QUIET -eq 1 ]] || printf '%s\n' "$*"; }

if [[ $EUID -ne 0 ]]; then
  say "[提示] 没用 root 跑，只能看到当前用户的进程，结果不完整。"
fi

# 判断一个被删掉的路径算不算"旧程序/旧库"，过滤掉临时文件、共享内存等误报
is_code_path() {
  local p="$1"
  case "$p" in
    /memfd:*|/dev/*|/tmp/*|/var/tmp/*|/run/*|/proc/*|/SYSV*|/drm*|*"[aio]"*) return 1 ;;
  esac
  case "$p" in
    *.so|*.so.*|*/bin/*|*/sbin/*|*/libexec/*|*/lib/jvm/*) return 0 ;;
  esac
  return 1
}

# 从 cgroup 推出进程属于哪个服务或容器
owner_of() {
  local pid="$1" cg unit=""
  cg=$(cat "/proc/$pid/cgroup" 2>/dev/null | awk -F: '{print $3}' | tail -n1)
  if [[ "$cg" =~ docker-([0-9a-f]{12})[0-9a-f]*\.scope ]] || [[ "$cg" =~ /docker/([0-9a-f]{12}) ]]; then
    echo "docker:${BASH_REMATCH[1]}"; return
  fi
  if [[ "$cg" =~ libpod-([0-9a-f]{12})[0-9a-f]*\.scope ]]; then
    echo "podman:${BASH_REMATCH[1]}"; return
  fi
  unit=$(printf '%s\n' "$cg" | tr '/' '\n' | grep -E '\.(service|scope)$' | grep -v '^user@' | tail -n1)
  if [[ -n "$unit" ]]; then
    if [[ "$cg" == */user.slice/* ]]; then echo "user:$unit"; else echo "$unit"; fi
    return
  fi
  echo "pid:$pid"
}

declare -A OWNER_PIDS OWNER_FILES
found=0
unreadable=0

for d in /proc/[0-9]*; do
  pid=${d#/proc/}
  if ! head -c1 "$d/maps" >/dev/null 2>&1; then unreadable=$((unreadable+1)); continue; fi
  # 跳过内核线程（/proc 里的文件大小总是 0，不能用 -s 判断，要真读一下）
  first_arg=""
  IFS= read -r -d '' first_arg < "$d/cmdline" 2>/dev/null
  [[ -n "${first_arg:-}" ]] || continue
  files=""
  exe=$(readlink "$d/exe" 2>/dev/null || true)
  if [[ "$exe" == *" (deleted)" ]]; then
    p=${exe% (deleted)}
    is_code_path "$p" && files+="$p"$'\n'
  fi
  while IFS= read -r p; do
    is_code_path "$p" && files+="$p"$'\n'
  done < <(awk '/ \(deleted\)$/ { $1=$2=$3=$4=$5=""; sub(/^ +/,""); sub(/ \(deleted\)$/,""); print }' "$d/maps" 2>/dev/null | sort -u)
  [[ -z "$files" ]] && continue
  found=1
  o=$(owner_of "$pid")
  comm=$(cat "$d/comm" 2>/dev/null)
  OWNER_PIDS[$o]+="$pid($comm) "
  OWNER_FILES[$o]+=$(printf '%s' "$files" | sort -u | sed "s|^|    [$pid] |")$'\n'
done

# 内核：正在跑的版本和 /boot 里最新的版本不一样，说明装了新内核还没重启
kernel_note=""
reboot_needed=0
running=$(uname -r)
newest=$(find /boot -maxdepth 1 -name 'vmlinuz-*' -printf '%f\n' 2>/dev/null | sed 's|^vmlinuz-||' | sort -V | tail -n1)
if [[ -n "$newest" && "$newest" != "$running" ]]; then
  kernel_note="正在跑的内核 $running，/boot 里最新的是 $newest：要重启整机才会换到新内核。"
  reboot_needed=1
fi
if [[ -f /var/run/reboot-required ]]; then
  reboot_needed=1
  [[ -z "$kernel_note" ]] && kernel_note="系统标记了需要重启（/var/run/reboot-required）。"
fi

svc_list=()
other_list=()
pid1_old=0
for o in "${!OWNER_PIDS[@]}"; do
  case "$o" in
    init.scope) pid1_old=1 ;;
    *.service) [[ "$o" == user:* ]] && other_list+=("$o") || svc_list+=("$o") ;;
    *) other_list+=("$o") ;;
  esac
done
[[ $pid1_old -eq 1 ]] && reboot_needed=1

if [[ $QUIET -eq 1 ]]; then
  if [[ $reboot_needed -eq 1 ]]; then
    echo "REBOOT: 需要重启整机；另有 ${#svc_list[@]} 个服务、${#other_list[@]} 组其他进程在用旧文件"
  elif [[ $found -eq 1 ]]; then
    echo "RESTART: ${#svc_list[@]} 个服务、${#other_list[@]} 组其他进程在用旧文件"
  else
    echo "OK: 没有进程在用已被替换的程序或库"
  fi
else
  echo "== 升级后需要重启的进程检查（$(hostname)，$(date '+%F %T')）"
  if [[ $found -eq 0 && $reboot_needed -eq 0 ]]; then
    echo "[OK] 没有进程在用已被替换的程序或库。"
  fi
  if [[ $EUID -eq 0 && $unreadable -gt 0 ]]; then
    echo "[提示] 有 $unreadable 个进程的内存映射读不到（沙箱或安全策略限制），这些进程没查，结果可能不完整。"
  fi
  if [[ ${#svc_list[@]} -gt 0 ]]; then
    echo
    echo "[要重启] 这些 systemd 服务还在用旧文件："
    for o in $(printf '%s\n' "${svc_list[@]}" | sort); do
      echo "  - $o   进程: ${OWNER_PIDS[$o]}"
      [[ $VERBOSE -eq 1 ]] && printf '%s' "${OWNER_FILES[$o]}"
    done
    echo
    echo "  建议命令（确认后自己执行）："
    echo "    sudo systemctl restart $(printf '%s\n' "${svc_list[@]}" | sort | tr '\n' ' ')"
    echo "  注意：sshd 重启不会断开已经连着的会话；重启 dbus、systemd-logind 之类的系统服务前先确认影响，拿不准就整机重启。"
  fi
  if [[ ${#other_list[@]} -gt 0 ]]; then
    echo
    echo "[要处理] 这些容器、用户会话或零散进程也在用旧文件："
    for o in $(printf '%s\n' "${other_list[@]}" | sort); do
      case "$o" in
        docker:*) hint="容器 ${o#docker:}：宿主机升级不影响容器里的库；这里出现说明容器内部升级过包，重启容器（docker restart ${o#docker:}）或拉新镜像重建" ;;
        podman:*) hint="容器 ${o#podman:}：podman restart ${o#podman:}，或拉新镜像重建" ;;
        user:*) hint="用户会话里的 ${o#user:}：退出重新登录，或重启该用户服务" ;;
        *) hint="不属于任何服务，手动重启对应程序" ;;
      esac
      echo "  - $hint"
      echo "    进程: ${OWNER_PIDS[$o]}"
      [[ $VERBOSE -eq 1 ]] && printf '%s' "${OWNER_FILES[$o]}"
    done
  fi
  if [[ $reboot_needed -eq 1 ]]; then
    echo
    echo "[要重启整机]"
    [[ -n "$kernel_note" ]] && echo "  $kernel_note"
    [[ $pid1_old -eq 1 ]] && echo "  systemd（PID 1）本身在用旧库：可以 sudo systemctl daemon-reexec，或者直接重启整机。"
  fi
  [[ $VERBOSE -eq 0 && $found -eq 1 ]] && echo && echo "加 -v 可以看到每个进程具体用的是哪些旧文件。"
fi

if [[ $reboot_needed -eq 1 ]]; then exit 2; fi
if [[ $found -eq 1 ]]; then exit 1; fi
exit 0
