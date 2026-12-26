#!/usr/bin/env bash
# distrobox-v2-precheck.sh — 升级到 Distrobox 2.0（Go 重写版）前后，检查配置文件和旧容器
#
# 用途：
#   Distrobox 2.0.0（2026-12-25）用 Go 重写，配置文件改成按 INI 读，不再当 shell 执行。
#   实测 2.0.0 还有一个发布说明没提的坑：文档示例里的好几个键名，新版根本不认，
#   读到了也不报错，直接用默认值。本脚本告诉你：
#     1. 每个配置文件里，哪些键 2.0.0 会悄悄忽略（能换名的给出新键名）；
#     2. 哪些值里写了 $变量、$(命令)、反引号、~，新版会原样当字符串用；
#     3. 哪些行是 shell 语句（export、if、source……），新版不会执行；
#     4. 用 -c 时：Docker / Podman 里哪些 distrobox 容器还是 v1 布局（要 distrobox migrate），
#        以及 migrate 时要多占的磁盘（会把容器整个 commit 成一个镜像）。
#   只读：不改文件、不动容器。
#
# 用法：
#   ./distrobox-v2-precheck.sh              # 只查配置文件
#   ./distrobox-v2-precheck.sh -c           # 再查容器（自动找 podman / docker）
#   ./distrobox-v2-precheck.sh -c -m docker # 指定容器管理器
#   ./distrobox-v2-precheck.sh -f my.conf   # 额外检查某个文件（可重复 -f）
#   ./distrobox-v2-precheck.sh -q           # 只输出结论一行
#   ./distrobox-v2-precheck.sh -h           # 帮助
#
# 退出码：0 没发现问题；1 有会被忽略或不再展开的配置，或有 v1 容器；3 参数错误
#
# 依赖：bash 4+、grep、sed、coreutils。可选：podman 或 docker（-c 时）。不需要 root。
#
# 背景：Distrobox 2.0.0 发布说明 https://github.com/89luca89/distrobox/releases/tag/2.0.0
#       键名对照来自 2.0.0 源码 pkg/config/config.go（defaultsMap / toStruct）。
# 代码为本仓库自写。License: MIT

set -uo pipefail

QUIET=0
CHECK_CT=0
MGR=""
EXTRA=()

usage() { sed -n '2,29p' "$0" | sed 's/^# \{0,1\}//'; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    -c|--containers) CHECK_CT=1 ;;
    -m|--manager) [[ $# -ge 2 ]] || { echo "-m 后面要跟 podman 或 docker" >&2; exit 3; }; MGR="$2"; shift ;;
    -f|--file) [[ $# -ge 2 ]] || { echo "-f 后面要跟文件名" >&2; exit 3; }; EXTRA+=("$2"); shift ;;
    -q|--quiet) QUIET=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "未知参数: $1（用 -h 看帮助）" >&2; exit 3 ;;
  esac
  shift
done

say() { [[ $QUIET -eq 1 ]] || printf '%s\n' "$*"; }

# 2.0.0 认的键（含 distrobox_sudo_program 别名）
KNOWN=" container_manager sudo_program distrobox_sudo_program verbose container_image container_name
 container_hostname container_user_custom_home container_home_prefix container_always_pull
 non_interactive container_generate_entry container_clean_path container_skip_workdir
 userns_nolimit rm_home "
KNOWN="${KNOWN//$'\n'/ }"

# 2.0.0 不认、但有同义新键的
declare -A RENAME=(
  [container_image_default]=container_image
  [container_name_default]=container_name
  [skip_workdir]=container_skip_workdir
)
# 2.0.0 配置文件里没有对应项的（只能改用命令行参数或 assemble 清单）
declare -A NOEQUIV=(
  [container_additional_volumes]="create --volume"
  [container_manager_additional_flags]="create --additional-flags"
  [container_init_hook]="create --init-hooks"
  [container_pre_init_hook]="create --pre-init-hooks"
  [container_additional_packages]="create --additional-packages"
  [PATH]="在 shell 里 export PATH，或用 DBX_CONTAINER_MANAGER"
)

H="${HOME:-/root}"
XDG="${XDG_CONFIG_HOME:-$H/.config}"
FILES=(
  /usr/share/distrobox/distrobox.conf
  /usr/share/defaults/distrobox/distrobox.conf
  /usr/etc/distrobox/distrobox.conf
  /usr/local/share/distrobox/distrobox.conf
  /etc/distrobox/distrobox.conf
  "$XDG/distrobox/distrobox.conf"
  "$H/.distroboxrc"
)
FILES+=("${EXTRA[@]}")

WARN=0
FOUND=0

flag() { WARN=$((WARN+1)); say "  WARN 第 $1 行：$2"; }

check_file() {
  local f="$1" n=0 line key val
  [[ -f "$f" ]] || return 0
  if [[ ! -r "$f" ]]; then say "跳过 $f：没有读权限"; return 0; fi
  FOUND=$((FOUND+1))
  say "== $f"
  local before=$WARN
  while IFS= read -r line || [[ -n "$line" ]]; do
    n=$((n+1))
    line="${line%$'\r'}"
    [[ "$line" =~ ^[[:space:]]*(#|;|$) ]] && continue
    if [[ "$line" =~ ^[[:space:]]*(export[[:space:]]+)?([A-Za-z_][A-Za-z0-9_]*)[[:space:]]*=(.*)$ ]]; then
      [[ -n "${BASH_REMATCH[1]}" ]] && flag "$n" "用了 export，新版按 INI 读，键名会变成 export ${BASH_REMATCH[2]} 而失效"
      key="${BASH_REMATCH[2]}"; val="${BASH_REMATCH[3]}"
      if [[ -n "${RENAME[$key]:-}" ]]; then
        flag "$n" "$key 在 2.0.0 里不认，会被忽略；改成 ${RENAME[$key]}（还有机器在用 1.x 的话，旧键别删，新旧两行并存）"
      elif [[ -n "${NOEQUIV[$key]:-}" ]]; then
        flag "$n" "$key 在 2.0.0 配置文件里没有对应项，会被忽略；改用：${NOEQUIV[$key]}"
      elif [[ "$KNOWN" != *" $key "* ]]; then
        if [[ "$key" == DBX_* ]]; then
          flag "$n" "$key 是环境变量名，写在配置文件里新版不读；要么 export 到环境里，要么换成对应的配置键"
        else
          flag "$n" "$key 不是 2.0.0 认识的键，会被忽略"
        fi
      fi
      if [[ "$val" == *'$('* || "$val" == *'`'* ]]; then
        flag "$n" "值里有命令替换，新版不执行，会原样当字符串：$val"
      elif [[ "$val" == *'$'* ]]; then
        flag "$n" "值里有 \$变量，新版不展开，请写绝对路径：$val"
      elif [[ "$val" =~ ^[[:space:]]*[\"\']?~ ]]; then
        flag "$n" "值以 ~ 开头，新版不展开，请写绝对路径：$val"
      fi
    else
      flag "$n" "不是 key=value，像是 shell 语句，新版不会执行：${line:0:80}"
    fi
  done < "$f"
  [[ $WARN -eq $before ]] && say "  OK   没发现 2.0.0 会忽略的内容"
}

say "[配置文件]"
for f in "${FILES[@]}"; do check_file "$f"; done
[[ $FOUND -eq 0 ]] && say "  INFO 没找到任何 distrobox 配置文件（全用默认值，这一项不受影响）"

if command -v distrobox >/dev/null 2>&1; then
  ver=$(distrobox --version 2>/dev/null | grep -Eo '[0-9]+(\.[0-9]+)+' | head -1)
  say "[已装版本] distrobox ${ver:-未知}（来自 $(command -v distrobox)）"
fi

V1=0
if [[ $CHECK_CT -eq 1 ]]; then
  say "[容器]"
  if [[ -z "$MGR" ]]; then
    for m in podman docker; do command -v "$m" >/dev/null 2>&1 && { MGR=$m; break; }; done
  fi
  if [[ -z "$MGR" ]] || ! command -v "$MGR" >/dev/null 2>&1; then
    say "  INFO 没找到 podman / docker，跳过容器检查"
  else
    mapfile -t ids < <("$MGR" ps -a --filter label=manager=distrobox --format '{{.ID}}' 2>/dev/null)
    if [[ ${#ids[@]} -eq 0 ]]; then
      say "  INFO $MGR 里没有 distrobox 容器（或当前用户看不到；rootful 的要用 sudo 再跑一次）"
    fi
    for id in "${ids[@]}"; do
      info=$("$MGR" inspect "$id" --format '{{.Name}}|{{index .Config.Labels "distrobox.version"}}|{{.Config.Image}}' 2>/dev/null) || continue
      IFS='|' read -r name lv img <<<"$info"
      name="${name#/}"
      if [[ "$lv" == "2" ]]; then
        say "  OK   $name：已是 v2 布局（镜像 $img）"
      else
        V1=$((V1+1))
        sz=$("$MGR" ps -a --size --filter "id=$id" --format '{{.Size}}' 2>/dev/null | head -1)
        say "  WARN $name：v1 布局，升级后建议 distrobox migrate $name（会停容器、commit 成新镜像再重建；容器层大小 ${sz:-未知}，要留出这么多空闲磁盘）"
      fi
    done
    if [[ $V1 -gt 0 ]]; then
      say "  INFO 当前磁盘空闲：$(df -h --output=avail "${H}" 2>/dev/null | tail -1 | tr -d ' ')（家目录所在分区；镜像实际存放位置见 $MGR info）"
      say "  INFO v1 时用 distrobox-export 导出的命令和桌面图标，迁移后要在容器里重新导出"
    fi
  fi
fi

TOTAL=$((WARN+V1))
if [[ $QUIET -eq 1 ]]; then
  if [[ $TOTAL -eq 0 ]]; then echo "OK: distrobox 配置和容器都没有 2.0 迁移问题"; else echo "WARN: $WARN 处配置在 2.0.0 会被忽略或不再展开，$V1 个 v1 容器待迁移"; fi
else
  echo
  if [[ $TOTAL -eq 0 ]]; then echo "结论：OK，没发现 2.0 迁移问题"; else echo "结论：WARN，$WARN 处配置会被忽略或不再展开，$V1 个 v1 容器待迁移"; fi
fi
[[ $TOTAL -eq 0 ]] && exit 0 || exit 1
