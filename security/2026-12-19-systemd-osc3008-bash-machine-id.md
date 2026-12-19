# systemd 258+ 往 bash 提示符里塞 OSC 3008：每条命令都在向终端发 machine-id，照官方注释关掉会自己回来

- 日期：2026-12-19
- 分类：security
- 来源：John Goerzen（Debian 开发者），2026-12-17，[Using a Terminal Built in 1983 Showed Me systemd Is Hooking Into bash To Silently Reveal Machine Information](https://changelog.complete.org/archives/45354-using-a-terminal-built-in-1983-showed-me-systemd-is-hooking-into-bash-to-silently-reveal-machine-information)；规范 [UAPI.15 OSC 3008](https://uapi-group.org/specifications/specs/osc_context/)；systemd 源码 `profile.d/80-systemd-osc-context.sh`、`tmpfiles.d/20-systemd-osc-context.conf.in`
- 实测：是（Debian sid / Ubuntu 26.04 / Debian 13 容器，见文末）

## 一句话

systemd 258 起给登录 bash 装了一个钩子：每出一次提示符、每跑一条命令，都向终端输出一段看不见的转义序列，里面有 **machine-id、boot-id、主机名、用户名、当前目录**。现代终端模拟器会吞掉它，但 `script` 录的会话日志、串口、老终端和一些网页控制台会原样留下或显示出来。照文件里官方注释的办法关掉，升级 systemd 后会自己回来；Debian / Ubuntu 上要 **tmpfiles 屏蔽 + dpkg-divert 两步一起做**才关得住。

## 影响谁

只看 systemd 版本。我在容器里查了各发行版当前源里的 systemd（2026-12-19）：

| 发行版 | systemd | 带不带 |
| --- | --- | --- |
| Debian 13 trixie | 257.13 | 不带 |
| Debian sid | 263 | **带**，默认开 |
| Ubuntu 24.04 | 255.4 | 不带 |
| Ubuntu 25.10 | 257.9 | 不带 |
| Ubuntu 26.04 | 259.9 | **带**，默认开 |

即将升到 Ubuntu 26.04、或者用 sid / Arch / Fedora 这类跟得紧的发行版时要注意。Fedora、Arch 我没查。

容器里只要装了 systemd 包、用登录 shell（`bash -l`），同样会生效。

## 它到底发了什么

钩子在 `/etc/profile.d/80-systemd-osc-context.sh`（一个指向 `/usr/lib/systemd/profile.d/` 的链接），把一个函数加进 `PROMPT_COMMAND`，又在 `PS0` 前面拼了一段。我在 Debian sid 容器里用 `script` 录了一次交互式登录，抓到的序列长这样（各值已换成占位）：

```
ESC ]3008;start=<随机UUID>;type=shell;machineid=<machine-id>;user=<用户>;hostname=<主机名>;bootid=<boot-id>;pid=<pid>;cwd=<目录>
ESC ]3008;start=<随机UUID>;type=command;machineid=<machine-id>;...
```

一次登录加一条 `echo`，日志里就有 4 行带 `machineid=` 的序列。

这是 UAPI 小组的 OSC 3008“分层上下文信号”规范，本意是让终端给每条命令的输出打书签、提权时变色、右键杀进程等。

## 为什么算问题

- **machine-id 会进日志**：`machine-id(5)` 自己写着它“应视为机密，不得暴露在不受信任的环境，尤其是网络上”。现在它会跟着每条命令进 `script` 日志、运维审计录屏、丢到 issue 里的终端输出。原作者的话：要么它真是机密、systemd 应该小心，要么不是、文档该改。
- **老终端和串口直接乱码**：只认 VT100 的终端、常见的串口工具不认这套序列，会原样打印出来，提示符几乎没法用。原作者就是在 1983 年的终端上发现的。
- **没有任何认证**：原作者指出，任何程序的输出都能夹带同样的序列（比如 `curl` 一个被劫持的网址），支持这套规范的终端可能被骗着显示错误的上下文、右键杀错进程。这是他的推演，我没有验证哪个终端会上当。

## 怎么查

```sh
systemctl --version | head -1          # 258 及以上才有
ls -l /etc/profile.d/ | grep osc       # 有 80-systemd-osc-context.sh 就是开着
bash -lic 'declare -p PROMPT_COMMAND'  # 里面有 __systemd_osc_context_precmdline 就在生效
```

或者用配套脚本 [osc-context-check.sh](../scripts/README.md#osc-context-checksh)，它还能扫已有的日志文件、判断你关得彻不彻底。

## 怎么关

### 坑：官方注释里的办法在 Debian / Ubuntu 上关不住

文件开头的注释说：删掉 `/etc/profile.d/` 里的链接，再把 `/etc/tmpfiles.d/20-systemd-osc-context.conf` 指向 `/dev/null`。原作者照做了，下一次 systemd 升级后又回来了。我在 Debian sid 容器里复现了：

| 做法 | `systemd-tmpfiles --create` 后 | `apt install --reinstall systemd` 后 |
| --- | --- | --- |
| 只删链接 + tmpfiles 屏蔽（官方注释） | 没回来 | **回来了** |
| 只用 dpkg-divert | **回来了** | — |
| tmpfiles 屏蔽 + dpkg-divert | 没回来 | 没回来 |

原因：这个链接既由 tmpfiles 在开机时创建，又被 Debian 的 systemd 包当作自己的文件装进去，屏蔽一边另一边会把它放回来。

### 整机关掉（Debian / Ubuntu，实测有效）

```sh
sudo ln -sf /dev/null /etc/tmpfiles.d/20-systemd-osc-context.conf
sudo dpkg-divert --local --rename \
     --divert /etc/profile.d/80-systemd-osc-context.sh.disabled \
     --add /etc/profile.d/80-systemd-osc-context.sh
```

第二条会把现有链接改名成 `.disabled`（profile.d 只读 `*.sh`，改名后不再加载），以后包管理器装的新链接也写到这个名字上。重新登录生效。

想恢复：

```sh
sudo dpkg-divert --local --rename --remove /etc/profile.d/80-systemd-osc-context.sh
sudo rm /etc/tmpfiles.d/20-systemd-osc-context.conf
```

我实测过恢复后链接会按原样回来。

非 Debian 系（没有 dpkg-divert）我没测。思路是一样的：先屏蔽 tmpfiles，再查 `rpm -qf` / `pacman -Qo` 这个链接归不归包管理器管。

### 只管自己（没有 root，或不想动整机）

把下面这段加到 `~/.bashrc` 末尾：

```bash
# 去掉 systemd 258+ 往 bash 提示符里塞的 OSC 3008 上下文序列（只影响当前用户）
if [ -n "${BASH_VERSION:-}" ] && declare -F __systemd_osc_context_precmdline >/dev/null; then
    for __i in "${!PROMPT_COMMAND[@]}"; do
        [ "${PROMPT_COMMAND[$__i]}" = "__systemd_osc_context_precmdline" ] && unset 'PROMPT_COMMAND[__i]'
    done
    unset __i
    PS0="${PS0//\$(__systemd_osc_context_ps0)/}"
    unset systemd_osc_context_cmd_id systemd_osc_context_shell_id
fi
```

实测：加了以后录一次交互式登录，日志里 OSC 3008 序列为 0；`PS0` 变空，`PROMPT_COMMAND` 里不再有那个函数。注意它只管你自己，root 和其他用户要各自加。

### 已经录下的日志

分享 `script` 日志或终端输出前，可以先删掉这些序列（先对副本做；实测删后 OSC 3008 和 machineid 都是 0，正常输出保留）：

```sh
perl -pe 's/\e\]3008;[^\a\e]*(\a|\e\\)//g' typescript > typescript.clean
```

## 改错了会怎样

- 只是少了终端里的书签、变色这类功能，系统和服务不受影响。我没有见到依赖它的服务。
- `dpkg-divert` 写错路径不会报错，但也不起作用。改完用 `dpkg-divert --list | grep osc` 和上面的检查命令确认。

## 实测记录

全部在 box 上的 Docker 容器里做：

- **Debian sid**（systemd 263）：默认装完就有链接；`script` 录到了带 machineid 的序列；上面三种做法的对比表、`~/.bashrc` 片段、恢复步骤都在这里测的。
- **Ubuntu 26.04**（systemd 259）：默认生效，和 sid 一样。
- **Debian 13**（systemd 257）：没有这个链接。
- Ubuntu 24.04 / 25.10 只查了版本号，没装。

**没测到的**：真机重启（容器里用 `systemd-tmpfiles --create` 模拟开机时的行为）、zsh / fish、Fedora / Arch、支持 OSC 3008 的终端会不会被伪造序列骗到。
