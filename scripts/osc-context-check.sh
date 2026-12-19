#!/usr/bin/env bash
# osc-context-check.sh — 检查 systemd 258+ 有没有往 bash 提示符里塞 OSC 3008 上下文序列
#
# 用途：
#   systemd 258 起自带 /etc/profile.d/80-systemd-osc-context.sh。登录 bash 以后，
#   每出一次提示符、每跑一条命令，都会向终端输出一段看不见的转义序列，
#   里面带 machine-id、boot-id、用户名、主机名、当前目录。老终端、串口、
#   script(1) 录下的日志里会看到这些内容。本脚本告诉你：
#     1. 本机 systemd 版本、这个 profile.d 链接在不在；
#     2. 有没有用 tmpfiles 屏蔽、有没有用 dpkg-divert 挂起（两个都要做，否则会回来）；
#     3. 实际起一个登录 bash，看钩子有没有生效；
#     4. 可选：扫描指定的日志文件，看里面有没有带 machineid 的 OSC 3008 序列。
#   只读：不删文件、不改配置，只打印建议的命令。
#
# 用法：
#   ./osc-context-check.sh                    # 检查本机
#   ./osc-context-check.sh -s typescript.log  # 同时扫描日志文件（可重复 -s）
#   ./osc-context-check.sh -q                 # 只输出结论一行
#   ./osc-context-check.sh -h                 # 帮助
#
# 退出码：0 没有生效；1 登录 bash 会输出 OSC 3008，或日志里发现了它；
#         2 已关掉但关得不彻底（升级或重启后会回来）；3 参数错误
#
# 依赖：bash 4+、coreutils、grep。可选：systemctl、dpkg-divert。不需要 root。
#
# 背景：John Goerzen, 2026-12-17
#   https://changelog.complete.org/archives/45354-using-a-terminal-built-in-1983-showed-me-systemd-is-hooking-into-bash-to-silently-reveal-machine-information
# 代码为本仓库自写。License: MIT

set -uo pipefail

QUIET=0
SCAN=()
LINK=/etc/profile.d/80-systemd-osc-context.sh
MASK=/etc/tmpfiles.d/20-systemd-osc-context.conf

usage() { sed -n '2,29p' "$0" | sed 's/^# \{0,1\}//'; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    -s|--scan) [[ $# -ge 2 ]] || { echo "-s 后面要跟文件名" >&2; exit 3; }; SCAN+=("$2"); shift ;;
    -q|--quiet) QUIET=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "未知参数: $1（用 -h 看帮助）" >&2; exit 3 ;;
  esac
  shift
done

say() { [[ $QUIET -eq 1 ]] || printf '%s\n' "$*"; }

# 1. systemd 版本
ver=""
if command -v systemctl >/dev/null 2>&1; then
  ver=$(systemctl --version 2>/dev/null | awk 'NR==1{print $2}')
fi
vnum=${ver%%[!0-9]*}
if [[ -n "$vnum" ]]; then
  if (( vnum >= 258 )); then say "[INFO] systemd $ver（258 起带这个功能）"
  else say "[OK]   systemd $ver，低于 258，不带这个功能"; fi
else
  say "[INFO] 没找到 systemctl（容器里常见），只看文件"
fi

# 2. 文件层面
link_present=0; masked=0; diverted=0
if [[ -e "$LINK" || -L "$LINK" ]]; then
  link_present=1
  say "[INFO] $LINK 存在（-> $(readlink "$LINK" 2>/dev/null || echo 普通文件)）"
else
  say "[OK]   $LINK 不存在"
fi
if [[ -L "$MASK" && "$(readlink "$MASK")" == /dev/null ]]; then
  masked=1; say "[OK]   tmpfiles 片段已屏蔽（$MASK -> /dev/null）"
fi
if command -v dpkg-divert >/dev/null 2>&1 && dpkg-divert --list "$LINK" 2>/dev/null | grep -q .; then
  diverted=1; say "[OK]   已用 dpkg-divert 挂起：$(dpkg-divert --list "$LINK")"
fi
shipped=0
if [[ -e /usr/lib/systemd/profile.d/80-systemd-osc-context.sh ]]; then shipped=1; fi

# 3. 实际起一个登录 bash 看钩子
hooked=0
probe=$(env -i HOME="${HOME:-/root}" USER="${USER:-}" PATH="$PATH" TERM=xterm-256color \
  bash -lic 'declare -p PROMPT_COMMAND 2>/dev/null; printf "PS0=%s\n" "${PS0:-}"' 2>/dev/null </dev/null)
if grep -q '__systemd_osc_context' <<<"$probe"; then
  hooked=1
  say "[WARN] 登录 bash 里钩子在生效：每个提示符和命令都会输出带 machine-id 的 OSC 3008 序列"
else
  say "[OK]   登录 bash 里没有 systemd 的 OSC 钩子（当前用户 $(id -un 2>/dev/null)）"
fi

# 4. 扫日志
found_in_logs=0
for f in "${SCAN[@]}"; do
  if [[ ! -r "$f" ]]; then say "[FAIL] 读不了 $f"; continue; fi
  n=$(grep -a -c $'\e\\]3008;' "$f" 2>/dev/null); n=${n:-0}
  m=$(grep -a -c $'\e\\]3008;[^\e]*machineid=' "$f" 2>/dev/null); m=${m:-0}
  if (( n > 0 )); then
    found_in_logs=1
    say "[WARN] $f：$n 行含 OSC 3008，其中 $m 行带 machineid（分享前先清掉）"
  else
    say "[OK]   $f：没有 OSC 3008 序列"
  fi
done

# 结论
rc=0
if (( hooked || found_in_logs )); then
  rc=1; concl="OSC 3008 在生效或已进了日志"
elif (( link_present )); then
  concl="整机还开着，但当前用户的登录 bash 已去掉（多半是 ~/.bashrc 片段）；其他用户、root 要各自查"
elif (( shipped && !(masked && diverted) )) && command -v dpkg-divert >/dev/null 2>&1; then
  rc=2; concl="现在没生效，但只做了一半：升级 systemd 或重启后链接可能回来"
elif (( shipped && !masked )); then
  rc=2; concl="现在没生效，但 tmpfiles 没屏蔽，重启后链接会回来"
else
  concl="没有生效"
fi

if [[ $QUIET -eq 1 ]]; then
  echo "osc-context: $concl"
else
  echo
  echo "结论：$concl"
  if (( rc != 0 )); then
    cat <<'EOF'

建议（示例，自己确认后再跑；本脚本不会替你执行）：
  # 整机关掉（Debian / Ubuntu）：屏蔽 tmpfiles + dpkg-divert，两步都要
  sudo ln -sf /dev/null /etc/tmpfiles.d/20-systemd-osc-context.conf
  sudo dpkg-divert --local --rename \
       --divert /etc/profile.d/80-systemd-osc-context.sh.disabled \
       --add /etc/profile.d/80-systemd-osc-context.sh
  # 只管自己：把笔记里的 ~/.bashrc 片段加到末尾
  # 重新登录后再跑一次本脚本确认
EOF
  fi
fi
exit "$rc"
