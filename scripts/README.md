# scripts：可以直接用的小脚本

自己写的运维和开发小脚本，以 Bash、Python 为主。每个脚本是一个独立文件，开头注释写了用途、用法和依赖，`-h` 可以看帮助。

约定：

- 收录前都在 Linux 上实际跑过；Bash 脚本过了 shellcheck，Python 脚本过了 `python3 -m py_compile`。
- 会删东西、改东西的脚本默认只演示（dry-run），要加参数才真的执行。
- 借鉴了别人思路的，在脚本注释和下面的清单里注明来源链接。
- 脚本代码按 MIT 许可证授权，可以随意复制、修改、商用。

## 脚本清单

| 脚本 | 语言 | 用途 | 收录日期 |
| --- | --- | --- | --- |
| [distrobox-v2-precheck.sh](distrobox-v2-precheck.sh) | Bash | 升级 Distrobox 2.0（Go 重写）前后，逐行找出配置文件里 2.0.0 会悄悄忽略的键（container_image_default 等）和不再展开的 $变量 / $(命令) / ~，可列出还是 v1 布局、要 migrate 的容器 | 2026-12-26 |
| [anacron-backdoor-check.sh](anacron-backdoor-check.sh) | Bash | 检查本机 anacron 是不是 2.3-46–2.3-53 的后门版本（看包版本 + 在程序里找特征串），列出 /tmp、/var/tmp 里可疑的 anacron-* 触发文件 | 2026-12-26 |
| [apt-trust-audit.sh](apt-trust-audit.sh) | Bash | 列出每个 APT 源有没有 signed-by、全局信任（trusted.gpg / trusted.gpg.d）里有哪些钥匙、任何位置的已吊销或过期钥匙，检查 packages.redis.io 源是否已换 2026-12-16 的新钥匙，可扫目录里的旧钥匙地址 | 2026-12-19 |
| [osc-context-check.sh](osc-context-check.sh) | Bash | 检查 systemd 258+ 的 OSC 3008 钩子在不在、登录 bash 会不会输出带 machine-id 的序列、tmpfiles 屏蔽和 dpkg-divert 做没做全，可扫已有的日志文件 | 2026-12-19 |
| [gitlab-ai-context-check.sh](gitlab-ai-context-check.sh) | Bash | 检查自建 GitLab（19.2–19.6）议题页里有没有隐藏的 AI 代理指令块、nginx sub_filter 缓解生没生效，以及本机 / 容器里 Omnibus 的版本和配置 | 2026-12-12 |
| [orjson-check.sh](orjson-check.sh) | Bash | 找出本机和 Docker / Podman 容器里的 orjson（2026-12 公开的未修复漏洞），哪些进程已载入它，有没有换成 meteorjson 或装兼容层 | 2026-12-12 |
| [ssh-pq-check.sh](ssh-pq-check.sh) | Bash | 检查 SSH 有没有用上抗量子密钥交换（mlkem768x25519 / sntrup761x25519），本机和 authorized_keys 里的钥匙是不是 NSA 公告点名的 Ed25519 / P-256，可实连指定主机看实际协商结果 | 2026-12-05 |
| [restart-needed-check.sh](restart-needed-check.sh) | Bash | 升级软件包以后，找出还在用旧程序、旧动态库的进程，按 systemd 服务和 Docker / Podman 容器归类，顺便看要不要重启整机 | 2026-11-28 |
| [java4shell-check.sh](java4shell-check.sh) | Bash | 检查本机和 Docker / Podman 容器里的 Java 有没有中 Java4Shell（CVE-2026-114938，OpenJDK Base64 内存破坏），正在跑的进程有没有带临时缓解参数 | 2026-11-28 |
| [nginx-h2-cve-check.sh](nginx-h2-cve-check.sh) | Bash | 检查本机 Nginx 有没有中 2026-11-18 这批漏洞（CVE-2026-123007 / 123633，HTTP/2 远程代码执行），升级后有没有重启 | 2026-11-20 |
| [noisytcp-check.sh](noisytcp-check.sh) | Bash | 检查本机有没有修 NoisyTCP（CVE-2026-99288，内核 TCP 远程打崩），没修的话临时缓解开了没有 | 2026-11-17 |
| [kernel-fallback-check.sh](kernel-fallback-check.sh) | Bash | 升级内核、重启之前，检查有没有能退回去的旧内核，以及下次重启会进哪个内核（可标出已知有问题的版本） | 2026-11-16 |
| [pg-cve-2026-6460-check.sh](pg-cve-2026-6460-check.sh) | Bash | 检查本机和 Docker / Podman 容器里的 PostgreSQL 有没有修 2026-11-12 这批漏洞（CVE-2026-6460 等） | 2026-11-15 |
| [apache-h2-cve-check.sh](apache-h2-cve-check.sh) | Bash | 检查本机 Apache 有没有中 CVE-2026-119618（mod_http2 远程代码执行） | 2026-11-14 |
| [cert-expiry-check.sh](cert-expiry-check.sh) | Bash | 检查线上站点和本地证书文件还剩几天过期，用退出码告警 | 2026-11-09 |

## gitlab-ai-context-check.sh

检查自建 GitLab 有没有在页面里给 AI 代理塞隐藏指令（背景见 [这篇笔记](../security/2026-12-12-gitlab-hidden-ai-context-block.md)）。两类检查，可以一起用：

1. `-u`：用 curl（带 `--compressed`，跟浏览器一样要 gzip）真请求议题 / 工作项页面，取出 `data-testid="ai-context"` 块，看是老的命令式写法、新的温和写法、还是命令式句子已被 sub_filter 删掉；有群组自定义指令就把原文列出来。跳到登录页、非 200、返回的不像 GitLab 页面（人机验证之类）都报 FAIL，不会误判成 OK。
2. `-l` / `-C 容器`：读 Omnibus 安装的 `VERSION`、`app/helpers/ai_context_helper.rb`（有没有 `ai_context_block` 开关、是哪种写法）和 `/etc/gitlab/gitlab.rb`（有没有没被注释的 sub_filter 缓解）。

只读：不改配置、不重启、不调写接口。

**常用写法**（示例）：

```sh
# 公开项目的议题页
./gitlab-ai-context-check.sh -u https://git.example.com/group/proj/-/work_items/1

# 私有项目：从浏览器导出 Netscape 格式 cookie
./gitlab-ai-context-check.sh -c cookie.txt -u https://git.example.com/group/proj/-/issues

# 官方 Docker 镜像：容器里的版本和配置 + 真请求一次
./gitlab-ai-context-check.sh -C gitlab -u http://127.0.0.1:8080/group/proj/-/issues

# 本机 Omnibus；放进 cron 用 -q，只在有问题时输出
sudo ./gitlab-ai-context-check.sh -q -l || echo "GitLab 还在输出隐藏指令"
```

结论：

- **CRIT**：页面里有老的命令式块（或 gitlab.com 上 `ref=HEAD` 的链接）；或安装里没有开关、gitlab.rb 也没配 sub_filter。
- **WARN**：页面里的块是新写法（19.7+ 有人打开了开关）或只剩文件列表（sub_filter 生效）；或安装没有开关但配了 sub_filter，要用 `-u` 确认。
- **INFO**：块里具体含什么、自定义指令原文；不是 Omnibus 安装时跳过。
- **OK**：页面里没有这个块；或版本早于 19.2；或代码里已有 `ai_context_block` 开关（默认关）。
- **FAIL**：页面没取到、容器找不到。

**退出码**：0 OK，1 WARN，2 CRIT，3 有页面没取到（且没有 WARN / CRIT），64 用法错误。

**实测**（2026-12-12，box 上的 Debian、Docker、nginx:stable）：

- 真实公开实例：KDE、Framagit 的议题页 → CRIT，三项老内容都列出；gitlab.com 的议题页 → OK；Framagit 上不存在的项目（会被跳到登录页）→ FAIL，没有误判成 OK。
- 安装检查（`-C`）：用 Debian 容器模拟 Omnibus 目录结构，放进官方源码里的真实 helper 文件：
  - 19.6.3 的 helper、无 gitlab.rb → CRIT；同一个 helper + 写了 sub_filter 的 gitlab.rb → WARN。
  - master 的 helper（带 `ai_context_block` 开关）→ OK；没有 helper 的 19.1 → OK；没有 `/opt/gitlab` 的容器 → INFO 跳过；不存在的容器 → FAIL。
- sub_filter 实测（后端 nginx 开 gzip 提供页面，前端 nginx 做 sub_filter）：
  - 直连后端：老写法页面 → CRIT；新写法 + 群组自定义指令的页面 → WARN，并列出指令原文；删掉块的页面 → OK。
  - 前端只写 sub_filter：脚本判 CRIT（带 gzip 请求时替换没生效），而不带压缩的 curl 看起来是干净的——这就是脚本强制 `--compressed` 的原因。
  - 前端加 `proxy_set_header Accept-Encoding "";` → WARN（句子已删，块还在）。
- `-q` 只输出 WARN / CRIT；不带参数、错误选项退出码 64；shellcheck 无告警。

**没测到的**：真正装好的 Omnibus / 官方 Docker 镜像（用的是模拟目录 + 真实 helper 文件）、Omnibus 自带 nginx 里的 sub_filter、源码安装和 Helm 部署、带 cookie 的私有项目、Podman。

## orjson-check.sh

找出本机和容器里的 orjson。2026-12-10 公开的几个 orjson 漏洞（CVE-2026-111182、CVE-2026-120505、CVE-2026-120506 等，背景见 [这篇笔记](../security/2026-12-12-orjson-unpatched-meteorjson.md)）上游没有修复版，只能换库，所以脚本不判断版本修没修，只查“还有没有、在不在用”：

1. 在 `/usr /opt /srv /home /root /var/lib`（或 `-r` 指定的目录）下找每一份 `orjson-*.dist-info` / `egg-info` 和 `meteorjson-*.dist-info`，列出版本、所在环境，以及同一环境里还有哪些包写了依赖 orjson。系统包 `python3-orjson` 另报一行。
2. 同一环境里有没有 `meteorjson[orjson]` 兼容层（`meteorjson_orjson*.pth`）。
3. 读 `/proc/PID/maps`，找已经把 orjson 二进制模块载入内存的进程，带上 systemd 服务名、是否在容器里。换了包没重启的进程会在这里出现；兼容层生效的进程载入的是 meteorjson，不会报。
4. 加 `-d` 时，进每个正在跑的 Docker / Podman 容器里找。

只读，不装软件、不改文件、不重启服务。

**依赖**：bash 4+、find、grep、sed、awk，查进程读 `/proc`。看别的用户的进程和用 `-d` 一般要 sudo。

**常用写法**（示例）：

```sh
# 本机：磁盘上的 orjson + 正在用它的进程
sudo ./orjson-check.sh

# 顺便查正在跑的容器
sudo ./orjson-check.sh -d

# 只查某个项目目录，不查进程
./orjson-check.sh -r /opt/mybot -P

# 放进 cron：-q 只在有问题时输出
sudo ./orjson-check.sh -q -d || echo "这台还有 orjson"
```

结论：

- **CRIT**：有进程载入了 orjson（没被兼容层转走），或容器里有 orjson 且没装兼容层。
- **WARN**：磁盘上有 orjson，但没看到进程在用；或装了系统包 `python3-orjson`。
- **INFO**：orjson 还在但同环境装了兼容层；或只装了 meteorjson；或有进程没权限看。
- **OK**：没找到。

**退出码**：0 OK，1 WARN，2 CRIT，64 用法错误。

**实测**（2026-12-12，Debian 13、Python 3.13、Docker）：

- 三个 venv：只装 orjson 3.13.0 → WARN；只装 meteorjson → INFO；orjson + `meteorjson[orjson]` → INFO（标出兼容层）。
- 同时跑两个 `import orjson` 的进程：只装 orjson 的那个判 CRIT 并给出 `.so` 路径；装了兼容层的那个没报（它实际载入的是 meteorjson）。
- 系统包：临时装 Debian 的 `python3-orjson`（3.10.7-2+b1）后判 WARN 并报出包版本，测完已卸载。
- 依赖关系：造了一个写着 `Requires-Dist: orjson>=3.9` 的包和一个写 `orjsonx` 的包，只报了前者。
- 容器（`-d`）：干净的 `python:3.13-slim` → OK；装 orjson 的 → CRIT；装了兼容层的 → INFO。
- `-q` 只输出 WARN / CRIT；空目录 + 无进程判 OK；错误选项退出码 64。

**没测到的**：Podman、conda 环境、zipapp / PyInstaller 打包进单个文件的 orjson（找不到 dist-info，脚本看不到）、非 Debian 系系统。

## distrobox-v2-precheck.sh

Distrobox 2.0.0 用 Go 重写后，配置文件按 INI 读，而且官方文档示例里的几个键不再认（背景见 [这篇笔记](../selfhost/2026-12-26-distrobox-2-0-config-keys-ignored.md)）。脚本查：

- 标准位置的配置文件（`/usr/share/distrobox/`、`/etc/distrobox/`、`~/.config/distrobox/distrobox.conf`、`~/.distroboxrc`），`-f 文件` 可再加；
- 每一行：2.0.0 不认的键（能改名的给出新键名，如 `container_image_default` → `container_image`）、值里的 `$变量` / `$(命令)` / 反引号 / `~`、用了 `export`、不是 key=value 的 shell 语句、写在配置文件里的 `DBX_*`；
- `-c`：Docker / Podman 里带 `manager=distrobox` 标签的容器，没有 `distrobox.version=2` 标签的报 v1 布局，并给出容器层大小（migrate 要多占的磁盘）。`-m` 指定 podman 或 docker。

只读：不改文件、不动容器，不需要 root（rootful 容器要用 sudo 再跑一次）。`-q` 只输出一行结论。退出码 0 没问题，1 有要改的配置或 v1 容器，3 参数错误。

**测过的**：box 上 Docker 环境，用 2.0.0 官方二进制和 1.8.2.5 旧版，测了没有配置、9 种错误写法、全用新键名、`-f`、v1 和 v2 容器混在一起、迁移之后、指定的管理器不存在、错误参数，结论和退出码都对。键名清单对照 2.0.0 源码 `pkg/config/config.go`，并用 `create --dry-run` 实测了忽略和不展开的情况。没测 Podman。

## anacron-backdoor-check.sh

Debian anacron 2.3-46 到 2.3-53 被植入了本地提权后门（背景见 [这篇笔记](../security/2026-12-26-anacron-backdoor-2-3-46.md)）。脚本查：

- dpkg 里 anacron 的版本，落在受影响区间又不是修复版（Debian 2.3-53.1、Ubuntu 2.3-50ubuntu1.1 / 2.3-53.1ubuntu1）就报 CRIT；
- 不看版本号，直接在 anacron 程序里找后门特征串；`--binary 路径` 可以查从容器里拷出来的程序；
- `/tmp`、`/var/tmp`（`--tmp` 可加目录）里的 `anacron-*`：哈希等于公告载荷报 CRIT，正好 4096 字节或是符号链接报 WARN；
- anacron 的定时器和 cron 条目在不在（只列出）。

只看不改、不联网、不运行 anacron，不需要 root（读不到的文件会提示用 sudo）。退出码 0 / 1 / 2 对应 OK / WARN / CRIT。

**测过的**：用 snapshot.debian.org 上真实的 2.3-43 / 2.3-46 / 2.3-53 / 2.3-53.1 包，在 Debian sid、Debian 13、Ubuntu 24.04 容器里测了 7 种情况，另用假版本号测了 8 个版本的判断，结论全对，详见笔记的实测记录。

**没测到的**：arm64 包、真实的 Ubuntu 26.10、自己编译的 anacron。

## apt-trust-audit.sh

Redis 在 2026-12-16 吊销了 packages.redis.io 的旧签名钥匙（背景见 [这篇笔记](../security/2026-12-19-redis-apt-signing-key-revoked.md)）。脚本查：

- 每个 APT 源（`.list` 和 deb822 `.sources`）写没写 `signed-by`，指向的钥匙文件在不在、读不读得出；
- `/etc/apt/trusted.gpg` 和 `trusted.gpg.d/` 里的全局钥匙；
- 任何钥匙目录里已吊销 / 过期的钥匙（内置 Redis 旧钥匙指纹，`--revoked` 可加别的）；
- packages.redis.io 源有没有用上新 APT 钥匙 `7D18B3118601AE8E7164060C1DAFBC586C45B649`；
- `--scan-dir 目录`：找还在用旧地址 `packages.redis.io/gpg` 的文件。

只看不改、不联网、不需要 root；需要 gpg。退出码 0 / 1 / 2 对应 OK / WARN / CRIT。

**测过的**：Debian 13 和 Ubuntu 24.04 容器，用真实的新旧两把钥匙造了 8 种情况，结论全对，详见笔记的实测记录。

**没测到的**：RPM 系统、带吊销证书的钥匙文件、真实机器上的 `apt-get update`。

## osc-context-check.sh

systemd 258 起给登录 bash 装了 OSC 3008 钩子，每个提示符和命令都会向终端输出带 machine-id、boot-id、主机名的序列（背景见 [这篇笔记](../security/2026-12-19-systemd-osc3008-bash-machine-id.md)）。脚本查四件事：

- systemd 版本（258 以下直接判没有这个功能）；
- `/etc/profile.d/80-systemd-osc-context.sh` 在不在，tmpfiles 片段屏蔽了没有，有没有用 dpkg-divert 挂起；
- 用干净环境起一个登录 bash，看 `PROMPT_COMMAND` 里钩子是不是真在生效（只查当前用户）；
- `-s 文件` 可选：扫日志文件，数出含 OSC 3008 的行和带 machineid 的行。

只读：不删链接、不改配置，只在需要时打印建议命令。不需要 root。

**用法**（示例）：

```sh
./osc-context-check.sh                    # 查本机
./osc-context-check.sh -s typescript.log  # 再扫一个 script 日志，可写多个 -s
./osc-context-check.sh -q                 # 只输出一行结论
```

**退出码**：0 没有生效；1 登录 bash 会输出 OSC 3008，或日志里发现了；2 现在没生效但只关了一半（升级或重启后会回来）；3 参数错误。

**实测**（box 上的 Docker 容器，shellcheck `-S warning` 无告警）：

- Debian sid（systemd 263）默认：判钩子生效，退出码 1。
- 只删链接 + tmpfiles 屏蔽（官方注释的做法）：判“只做了一半”，退出码 2。
- tmpfiles 屏蔽 + dpkg-divert：判没有生效，退出码 0。
- 只在 `~/.bashrc` 加笔记里的片段：判当前用户已去掉、整机还开着，退出码 0。
- `-s`：真实录的 script 日志报 4 行含 OSC 3008、4 行带 machineid；干净文件判 OK；不存在的文件报读不了。`-q` 只出一行。
- Ubuntu 26.04（systemd 259）默认：判生效，退出码 1。Debian 13（systemd 257）：判不带这个功能，退出码 0。

**没测到的**：真机重启、zsh / fish、非 Debian 系系统（没有 dpkg-divert 时只看 tmpfiles 屏蔽）。

## ssh-pq-check.sh

2026-12-01 NSA 公告点名 Ed25519、P-256 等 256 位椭圆曲线之后，用来盘点 SSH 的只读脚本（背景见 [这篇笔记](../security/2026-12-05-ssh-post-quantum-nsa-advisory.md)）。它查五件事：

- **每个 ssh 客户端能不能读懂配置**（同日晚追加）：本机 PATH 里的 ssh、`/usr/bin/ssh`、`/usr/local/bin/ssh`、`/opt/homebrew/bin/ssh`，再加 `--client` 指定的，逐个用 `ssh -G` 读一遍当前配置。配置里写了某个客户端不认识的算法名，哪怕写在别的 `Host` 块里，这个客户端连任何主机都会失败，判 CRIT 并给出报错的那一行。
- **本机 ssh 客户端**：版本，支不支持 `mlkem768x25519-sha256`、`sntrup761x25519-sha512`、ML-DSA 混合钥匙，默认首选哪个密钥交换算法。
- **本机 sshd**（装了才查）：生效配置里 KexAlgorithms 的首选项、有没有抗量子算法，以及主机密钥的类型和位数。读生效配置要 root，没权限会先试 `sudo -n`，不行就跳过。
- **用户钥匙**：`~/.ssh/*.pub` 和 `authorized_keys` 里每把钥匙的类型和位数；`--authorized` 可以指定别的 authorized_keys 文件。
- **实连主机**（`--host`，可写多次）：真的连一次，远端只执行 `exit`，从握手日志里读出实际协商的密钥交换算法、主机密钥算法、服务器接受的是哪把钥匙。用 `BatchMode`，不会弹密码框。

sshd 那项另外加了一条：读不到生效配置时，如果有 root 权限，会跑一次 `sshd -t`，报配置错误就判 CRIT（这时重启 sshd 会起不来）。

只读：不改配置，不生成、不删除钥匙。

**判定**：OK 是抗量子密钥交换或 ML-DSA 钥匙；INFO 是 RSA 3072 以上、ECDSA P-384 / P-521 这类过渡方案；WARN 是 Ed25519、P-256、RSA 2048，以及落在 curve25519 等非抗量子算法上的密钥交换；CRIT 是 RSA 2048 以下、DSA、`diffie-hellman-group1` 这类老算法。

**依赖**：bash、OpenSSH 客户端（ssh、ssh-keygen）、awk、grep。

**常用写法**（示例）：

```sh
# 查本机，再实连一次 GitHub
sudo ./ssh-pq-check.sh --host git@github.com

# 在客户端上实连自己的服务器，只看协商结果
./ssh-pq-check.sh --no-sshd --no-keys --host myserver

# 装了第二个 ssh（比如自己编译的 10.6），一起查它和系统自带的能不能读懂配置
./ssh-pq-check.sh --no-sshd --no-keys --client /opt/openssh/bin/ssh
```

**退出码**：0 全部通过，1 有 WARN，2 有 CRIT，3 缺命令，64 参数错误。

**实测**：在一台 Ubuntu（OpenSSH 10.2p1）上测过：

- 本机：客户端和 sshd 默认首选都是 mlkem768x25519，判 OK；主机密钥 Ed25519、P-256 判 WARN，RSA 3072 判 INFO。
- 钥匙：现生成 RSA 1024 / 2048 / 3072、ECDSA 256 / 384、Ed25519 各一把，分别判为 CRIT / WARN / INFO / WARN / INFO / WARN。authorized_keys 里的注释行跳过，乱写的一行提示“解析不了”，不算问题。
- 实连本机 sshd：客户端强制 curve25519 判 WARN，强制 sntrup761 判 OK，默认判 OK（mlkem768x25519）；用 P-384 钥匙登录，读出“服务器接受 ECDSA-384”；端口不通给出 WARN 和原因；主机指纹不在 known_hosts 里时提示先手动确认，不会自动接受。
- 实连 GitHub：实际协商 mlkem768x25519-sha256；用的部署钥匙是 Ed25519，判 WARN。
- 第 0 项（2026-12-05 晚追加，在 box 的 Debian 13 上测，系统 ssh 是 OpenSSH 10.0；另用 Ubuntu 22.04 容器里的 OpenSSH 8.9 当“老客户端”，用 `--client` 传进去）：
  - 干净配置：两个都判 OK，退出码 0。
  - 在一个不相干的 `Host` 块里写 `KexAlgorithms mlkem768x25519-sha256`：10.0 判 OK，8.9 判 CRIT（报 `Unsupported KEX algorithm`），退出码 2。
  - 在不相干的 `Host` 块里写 `HostKeyAlgorithms +ssh-mldsa44-ed25519`：两个都不认识，都判 CRIT，并指出是配置第几行。
  - 把新算法挪到单独文件、主配置不提：两个都判 OK；用 `ssh -F` 指定那个文件时，新客户端照样读出 mlkem768。
  - `--client` 给了不存在的路径：判 WARN。
  - 在 Ubuntu 22.04 容器里装 openssh-server，往 `sshd_config.d` 写一行它不认识的 mlkem：判 CRIT，报出 `sshd -t` 的错误；去掉之前正常读出首选 curve25519（Ubuntu 22.04 默认确实不优先用 sntrup）。
  - 用 Include、`Match exec` 包起来也会报错这几点，是在 OpenSSH 10.2 上手动用 `ssh -F 测试文件 -G` 验证的。
- 脚本过了 shellcheck。
- 没测到：OpenSSH 10.6 的 ML-DSA 钥匙（测试机的 10.2 不支持）、OpenSSH 8.x / 9.x 客户端、非 Debian 系系统。

## cert-expiry-check.sh

给一串域名（可带端口）或本地 PEM 证书文件，列出每张证书的到期日和剩余天数。剩余天数不超过 `-w`（默认 21 天）标 WARN，不超过 `-c`（默认 7 天）或已过期、连不上的标 CRIT。只读，不改任何东西。

**依赖**：bash 4+、openssl、GNU date、timeout（Linux 一般都自带）。

**常用写法**（示例）：

```sh
# 查几个站点，邮件服务这类非 443 端口写上端口
./cert-expiry-check.sh example.com www.example.com mail.example.com:993

# 查本机 certbot 申请的证书（需要有读权限，一般要 sudo）
sudo ./cert-expiry-check.sh -w 30 -c 10 /etc/letsencrypt/live/*/fullchain.pem

# 目标多了写进文件，一行一个，# 后面是注释
./cert-expiry-check.sh -f ~/sites.txt
```

输出大概长这样：

```
STATE   DAYS  EXPIRES     TARGET
WARN      15  2026-11-24  www.example.com
CRIT       5  2026-11-14  mail.example.com:993
CRIT       -  -           old.example.com（连不上或读不出证书）
OK       200  2027-05-28  example.com
```

**退出码**：0 全部正常，1 有 WARN，2 有 CRIT，64 用法错误。

**放进 cron 每天跑**（示例）：`-q` 只在有问题时打印，配合 cron 的 MAILTO，没事就不会发邮件。

```cron
# 每天早上 9 点查一次，输出非空时 cron 会把输出发给 MAILTO
MAILTO=admin@example.com
0 9 * * * /usr/local/bin/cert-expiry-check.sh -q -f /etc/cert-targets.txt
```

也可以接到自己的通知脚本上：

```sh
out=$(/usr/local/bin/cert-expiry-check.sh -q -f /etc/cert-targets.txt) || your-notify-command "$out"
```

**注意**：

- 站点只看叶子证书（也就是你自己的那张），不验证证书链是否完整、是否受信任。用了 CDN 的域名，查到的是 CDN 边缘节点的证书，不是你源站的。
- 剩余天数向下取整，还剩 6.9 天按 6 天算。
- 本地文件只读第一张证书，`fullchain.pem` 和 `cert.pem` 的第一张都是叶子证书，结果一样。
- 端口只支持 `主机名:端口` 写法，不支持裸 IPv6 地址。需要 STARTTLS 的端口（比如 SMTP 587）不在支持范围里，只支持一连上就是 TLS 的端口，如 443、993、995、465。
- macOS 自带的 date 不是 GNU 版，要先装 coreutils。

## pg19-upgrade-precheck.sh

升级到 PostgreSQL 19 之前的只读体检（背景见 [这篇笔记](../selfhost/2026-11-21-postgresql-19-upgrade-precheck.md)）。对照官方 19 版发布说明的「Migration to Version 19」，检查：

1. 会让 pg_upgrade 直接拒绝的：数据库 / 角色 / 表空间名字里有回车换行、btree_gist 的 inet/cidr 索引、MULE_INTERNAL 编码；
2. 升级后要重建的索引：非 libc 区域的库里用全文检索或 pg_trgm 的索引，所有库里用 fuzzystrmatch 函数的索引；
3. 认证：pg_hba.conf 里的 radius / md5 规则，仍用 MD5 存密码的角色；
4. 配置：`standard_conforming_strings = off`、写了 `io_workers`、手动设过 `max_locks_per_transaction`、JIT 默认值变化；
5. 每个库装的扩展清单，数据目录大小和剩余磁盘空间（够不够 pg_upgrade 复制一份）。

只跑 SELECT / SHOW，不改数据、不改配置。需要超级用户。

```bash
sudo -u postgres ./pg19-upgrade-precheck.sh
./pg19-upgrade-precheck.sh --sudo                 # 脚本自己 sudo -u postgres
PGHOST=db PGUSER=admin ./pg19-upgrade-precheck.sh # 连别的实例
./pg19-upgrade-precheck.sh --docker pg            # Docker 容器（-U 指定用户，默认 postgres）
./pg19-upgrade-precheck.sh --sudo -q || echo "升 19 前要处理"   # 只在有问题时出声
```

结论有三档：

- **BLOCK**：不处理就升不上去。
- **WARN**：升级前后要处理。
- **OK / INFO**：没问题，或仅供参考。

**退出码**：0 没问题，1 有 WARN，2 有 BLOCK，64 用法错误。

**实测**：Ubuntu 26.04 + PostgreSQL 18.6。干净集群全部 OK、退出码 0。造了一个带问题的集群（ICU 库里的 btree_gist inet 索引、pg_trgm / 全文检索 / soundex 索引，名字带换行的角色，MD5 密码角色，pg_hba 里的 md5 和 radius 规则，io_workers、max_locks_per_transaction、standard_conforming_strings = off），全部报出，退出码 2；libc 库里的 pg_trgm 索引没有误报。没测到：MULE_INTERNAL 编码、`--docker` 模式、真实的 18→19 pg_upgrade。脚本过了 shellcheck。

## nginx-h2-cve-check.sh

检查本机的 Nginx 有没有中 2026-11-18 公布的那批漏洞，重点是两个 HTTP/2 远程代码执行（CVE-2026-123007、CVE-2026-123633，背景见 [这篇笔记](../security/2026-11-20-nginx-http2-rce.md)）。它看四件事：

1. nginx 的包版本有没有到各发行版的修复版本；nginx.org 官方源的包和自己编译的，看上游版本号是否 >= 1.30.7 / 1.31.9；
2. 生效配置（`nginx -T`）里有没有开 HTTP/2，`listen ... http2` 和 `http2 on;` 两种写法都认，注释掉的不算；
3. 顺带提示有没有开 HTTP/3、有没有反向代理（对应同批另外两个漏洞的条件）；
4. 正在跑的 nginx 进程是不是升级前的旧程序（升级了没重启）。

只读，不改配置，不重启服务。

```bash
sudo ./nginx-h2-cve-check.sh

# 只在有问题时出声，适合放 cron
sudo ./nginx-h2-cve-check.sh -q || echo "这台的 Nginx 要处理"

# 不在本机跑：把别的机器 dpkg-query -W nginx 的版本贴进来，配上发行版代号
./nginx-h2-cve-check.sh -P 1.24.0-2ubuntu7.19 -C noble

# Docker 容器 / nginx.org 官方包：只判断上游版本号
./nginx-h2-cve-check.sh -V "$(docker exec web nginx -v 2>&1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
```

结论有三种：

- **OK**：已修复，或者本机没装 Nginx。
- **WARN**：版本没修但 HTTP/2 没开；包已经升级但进程没重启；或者有一项判断不了。
- **CRIT**：版本没修，而且 HTTP/2 开着，要尽快升级并重启。暂时升不了就先关 HTTP/2。

**退出码**：0 OK，1 WARN，2 CRIT，64 用法错误。

**实测**：在 Ubuntu 26.04 上用真实的两版官方包跑过。先装没修的 1.28.3-2ubuntu1：默认配置判 WARN；加上一个开了 HTTP/2 的站（curl 确认确实走的 HTTP/2）判 CRIT。再在 nginx 运行中升到修复版 1.28.3-2ubuntu1.14：没重启时判 WARN 并提示重启，重启后判 OK。`listen ... http2`、`http2 on;`、注释掉的 http2、HTTP/3、proxy_pass 都识别对了。上游版本边界：1.30.6、1.31.8 判 WARN，1.30.7、1.31.9、1.32.0 判 OK。Debian / Ubuntu 包版本边界（如 1.24.0-2ubuntu7.19 / 7.20、1.22.1-9+deb12u10 / u11）也对。没测到的：nginx.org 官方源包的识别、非 Debian 系系统。脚本过了 shellcheck。

## noisytcp-check.sh

NoisyTCP 是 2026-11-15 公开的 Linux 内核 TCP 漏洞：只要有对外的 TCP 端口，网卡是多队列或开了 RPS，就可能被远程打到内核崩溃。背景和修法见 [这篇笔记](../security/2026-11-17-noisytcp-cve-2026-99288.md)。脚本查四件事：

- 正在跑的内核修没修。Debian 12 / 13 按 `uname -v` 里的包版本对安全追踪页的修复版；Ubuntu 和 RHEL 系看内核包 changelog 里有没有 `CVE-2026-99288`；认不出的（云平台自带的、自己编的内核）写“确认不了”；
- Debian 上修复版装了但还没重启进去；以及 Debian 12 正在跑会死机的 6.1.192-1；
- 临时缓解生效没有：`net.ipv4.tcp_syncookies` 是不是 0，对外网卡（默认路由走的网卡）是不是只有 1 个收包队列、RPS 关；
- 有没有监听在非回环地址上的 TCP 端口。

只读，不改 sysctl，不动网卡，不用 root。`tcp_syncookies` 按网络命名空间算，脚本只看当前这个，发现本机有 Docker / Podman 时会提醒你容器要单独查。

**依赖**：bash 4+、grep、sed、awk、iproute2（`ip`、`ss`）；看内核包时用 dpkg 或 rpm，查 changelog 用 zgrep。

**常用写法**（示例）：

```sh
# 普通检查
./noisytcp-check.sh

# 指定网卡（可以写多个）
./noisytcp-check.sh -i eth0 -i ens3

# 放进 cron：只在有问题时输出
./noisytcp-check.sh -q || echo "这台还没修也没缓解"

# 不在 Debian 上也想看各种版本会怎么判：假装是 Debian 12，正在跑 6.1.191-1，已装 6.1.192-2
./noisytcp-check.sh -D bookworm -V 6.1.191-1 -P 6.1.192-2
```

结论有四种：

- **OK**：内核已修。
- **INFO**：确认不了修没修，但缓解已经生效；或者只是告诉你网卡、端口、容器的情况。
- **WARN**：没修但缓解生效；或没修、没缓解但没有对外端口；确认不了修没修、也没缓解；修复版装了没重启；Debian 12 在跑 6.1.192-1。
- **CRIT**：没修、两种缓解都没生效、还有对外监听的 TCP 端口。

**退出码**：0 正常，1 有 WARN，2 有 CRIT，64 用法错误。

**实测**：过了 shellcheck。
- Ubuntu 26.04（平台自带内核、单队列网卡）和 Debian 13（平台自带内核、单队列）上真跑：都判“确认不了、缓解二生效”，退出码 0。Debian 13 那台装了 Docker，也提醒了容器要单独查。
- 在一个独立的网络命名空间里建了一块 4 队列的 dummy 网卡，开一个 0.0.0.0:8080 的监听，用 `-D bookworm -V 6.1.191-1` 假装没修：
  - syncookies=1、4 队列：CRIT，退出码 2；
  - 换成单队列、RPS 关的网卡：WARN（缓解二生效），退出码 1；把这块网卡的 `rps_cpus` 写成 f：变回 CRIT；
  - `tcp_syncookies` 改成 0：WARN（缓解一生效），退出码 1；
  - 关掉监听：WARN，退出码 1。
- 版本判断：假装 Debian 12 跑 6.1.192-1 判 WARN（修了但会死机），跑 6.1.191-1、已装 6.1.192-2 判 WARN（重启后生效），已装 6.1.192-2 且 `-q` 无输出、退出码 0；Debian 13 跑 6.12.117-1 判 OK，6.12.116-1 判 WARN。
- **没测到的**：没在装着发行版官方内核包的真机上跑过，查 Ubuntu / RHEL changelog 那段代码没碰到过真数据。

## kernel-fallback-check.sh

内核更新偶尔会出事，比如 2026-11 Debian 12 的 6.1.192-1：重启后几分钟到几小时内整机卡死，背景见 [这篇笔记](../selfhost/2026-11-16-debian12-kernel-6.1.192-1-ext4-freeze.md)。出了事能不能救回来，取决于重启前的状态。这个脚本就是在重启前看一遍：

- 现在跑的是哪个内核，下次重启默认进哪个（装着的最新那个）；
- 除此之外还有没有 vmlinuz 和 initrd 都在的旧内核可以退回去；
- 用 `-b` 指定的有问题版本是不是正在跑，或者下次重启就会进；
- GRUB 默认启动项、启动菜单是不是隐藏的、unattended-upgrades 会不会自动重启、内核包有没有被 hold。

只读，不改 GRUB，不装卸软件包，不重启。

`-b` 同时匹配 `uname -r` 的写法（如 `6.1.0-55-cloud-arm64`）和内核包的版本号（如 `6.1.192-1`，从 dpkg 读）。Debian 的修复版常常沿用同一个 `uname -r`，这时一定要写包版本，不然修好的内核也会被判成坏的。

**依赖**：bash 4+、coreutils（`sort -V`）、grep、sed；Debian / Ubuntu 上有 dpkg-query 时会显示包版本。适用于 `/boot` 下放 `vmlinuz-版本` 和 `initrd.img-版本`（或 `initramfs-版本.img`）的系统；用 systemd-boot / UKI 的机器结果只作参考。

**常用写法**（示例）：

```sh
# 普通检查
./kernel-fallback-check.sh

# 这次 Debian 12 的情况：标出 6.1.192-1
./kernel-fallback-check.sh -b 6.1.192-1

# 救援模式下检查挂到 /mnt 的系统
sudo ./kernel-fallback-check.sh -R /mnt -b 6.1.192-1

# 放进 cron：只在有问题时输出
./kernel-fallback-check.sh -q -b 6.1.192-1 || echo "这台重启前要先处理"
```

结论有四种：

- **OK**：这一项没问题。
- **INFO**：只是告诉你，比如 GRUB 菜单是隐藏的、开了自动重启。
- **WARN**：没有可以退回去的旧内核；某个内核缺 initrd；正在跑的内核文件已经被删了；或者 `/boot` 下根本没有内核，判断不了。
- **CRIT**：正在跑的内核，或者下次重启要进的内核，匹配 `-b` 指定的有问题版本。

**退出码**：0 正常，1 有 WARN，2 有 CRIT，64 用法错误。

**实测**：从 security.debian.org 下了 Debian 12 真实的内核包 linux-image-6.1.0-54-cloud-amd64（6.1.190-1）和 linux-image-6.1.0-55-cloud-amd64（6.1.192-1），解到一个测试目录里，用 `-R` 检查。
- 正在跑 6.1.0-54、装了 6.1.192-1：「下次重启」判 CRIT，退路是 6.1.0-54，退出码 2。
- 正在跑 6.1.192-1：「正在运行」和「下次重启」都判 CRIT，退出码 2。
- 把包版本改成修复版 6.1.192-2、`uname -r` 不变：全部 OK，退出码 0。同样的情况写成 `-b 6.1.0-55`，会误判成 CRIT，所以上面要求写包版本。

另外用假的 `/boot` 测了几种情况：
- 只剩一个内核、正在跑的内核文件已被删掉：两条 WARN，退出码 1。
- 旧内核缺 initrd：WARN，退出码 1。
- GRUB 菜单隐藏、`GRUB_DEFAULT=saved`、开了自动重启：都显示成 INFO。
- 一切正常时加 `-q`：不输出，退出码 0。

在没有 `/boot` 内核的容器里跑，判为 WARN，退出码 1。没有在真的会重启的机器上跑过。脚本过了 shellcheck 0.11.0。

## pg-cve-2026-6460-check.sh

检查本机的 PostgreSQL 有没有修 2026-11-12 公布的那批漏洞，以 CVE-2026-6460（普通账号借 `ALTER ... SET DATA TYPE` 执行系统命令）为代表，背景见 [这篇笔记](../security/2026-11-15-postgresql-nov-2026-cves.md)。它会找三处：本机装的服务端程序、正在跑的 Docker / Podman 容器（镜像名带 postgres、postgis、timescale、pgvector 的），加 `-c` 时再用 psql 连上正在跑的库读 `server_version`。按小版本号判断，修复版是 18.7、17.12、16.16、15.20、14.25。只读，不改配置，不重启服务，不拉镜像。

Debian、Ubuntu 和 PostgreSQL 官方 apt 源都直接用上游小版本号，所以看版本号就准。红帽系可能把补丁回移植到旧版本号上，结论只作参考。修复版本是 2026-11-15 从官方公告抄的。

**依赖**：bash 4+、grep、sed；查容器要能执行 docker 或 podman（一般要 sudo 或在 docker 组里）；`-c` 要有 psql。

**常用写法**（示例）：

```sh
# 查本机和容器
sudo ./pg-cve-2026-6460-check.sh

# 连上正在跑的库，确认重启后真的是新版本
sudo -u postgres ./pg-cve-2026-6460-check.sh -c

# 放进 cron：只在有问题时输出
sudo ./pg-cve-2026-6460-check.sh -q || echo "这台的 PostgreSQL 要处理"

# 不在本机跑：直接判断一个版本号
./pg-cve-2026-6460-check.sh -V 16.15
```

结论有三种：

- **OK**：已修。
- **WARN**：已修但大版本停止维护（14 系列）；或者判断不了，比如版本号格式不认识、`-c` 连不上库。
- **CRIT**：没修，或者是 13 及更早、没有修复版的大版本。

**退出码**：0 全部已修，1 有 WARN，2 有 CRIT，3 本机没找到 PostgreSQL，64 用法错误。

**实测**：在 Ubuntu 26.04 上装了官方源的 postgresql-18（18.6-0ubuntu0.26.04.1，还没修），本机程序和 `-c` 连库两项都判为 CRIT，退出码 2；按笔记里的办法换到 PostgreSQL 官方 apt 源、升到 18.7-1.pgdg26.04+2 并重启后，两项都变成 OK，退出码 0。卸掉以后再跑，提示没找到，退出码 3。另外用 `-V` 测了边界：18.6、17.11、16.15、14.24、13.22、9.6.24 判 CRIT，18.7、17.12、16.16、15.20 判 OK，14.25 判 WARN。容器检查这部分没有实际跑过，因为测试机上没有 Docker。脚本过了 shellcheck。

## apache-h2-cve-check.sh

检查本机的 Apache 有没有中 2026-11-11 公布的 CVE-2026-119618（mod_http2 远程代码执行，背景见 [这篇笔记](../security/2026-11-14-apache-mod-http2-rce.md)）。它看三件事：apache2 的包版本有没有到各发行版的修复版本、mod_http2 有没有加载、生效的配置里有没有 `Protocols h2` / `h2c`。只读，不改配置，不重启服务。

Debian / Ubuntu 上按**包版本**判断，因为发行版会把补丁回移植到旧的 2.4.x 版本号上。别的系统没有 dpkg，就按上游版本号判断（受影响的是 2.4.55 至 2.4.70），红帽系请再对照厂商公告。修复版本表是 2026-11-14 抄的，之后可能更新。

**依赖**：bash 4+、coreutils、grep；Debian / Ubuntu 上用 dpkg。读模块列表和完整配置一般要 sudo。

**常用写法**（示例）：

```sh
# 在要检查的机器上跑
sudo ./apache-h2-cve-check.sh

# 放进 cron 或批量巡检：-q 只在有问题时输出，退出码非 0 就要处理
sudo ./apache-h2-cve-check.sh -q || echo "这台的 Apache 要处理"

# 不在本机跑：把别的机器 dpkg-query -W apache2 的版本贴进来，配上发行版代号
./apache-h2-cve-check.sh -P 2.4.58-1ubuntu8.18 -C noble
```

结论有三种：

- **OK**：已修复，或者根本没装 Apache。
- **WARN**：版本没修，但 HTTP/2 没开；或者有一项判断不了，比如没用 sudo 读不到模块列表。
- **CRIT**：版本没修，而且 HTTP/2 开着，要尽快升级。暂时升不了，就先把 `Protocols` 改成只留 `http/1.1`。

**退出码**：0 OK，1 WARN，2 CRIT，64 用法错误。

**实测**：在 Ubuntu 26.04 上装了 apache2 2.4.66-2ubuntu2.8（已修复版）跑过。分别试了 HTTP/2 开、关，用 sudo 和不用 sudo，还把修复版本临时改高来模拟“没修”，三种结论和退出码都对得上。另外用假的 `httpd` 测了上游版本号的边界：2.4.54 和 2.4.71 判为 OK，2.4.55 和 2.4.70 判为 CRIT。脚本过了 shellcheck。

## java4shell-check.sh

检查本机和容器里的 Java 有没有中 2026-11-17 公开的 Java4Shell（CVE-2026-114938，OpenJDK Base64 解码内存破坏，背景见 [这篇笔记](../security/2026-11-28-java4shell-openjdk-base64.md)）。只有“JDK 没修”加上“CPU 是支持 AVX-512 VBMI 的 x86-64”才会中，所以脚本查四件事：

1. CPU 有没有 `avx512f`、`avx512bw`、`avx512vbmi`、`bmi2` 四个标志（ARM64 直接判不满足）。
2. 本机找得到的每个 `java`（PATH 里的、`JAVA_HOME` 的、`/usr/lib/jvm`、`/usr/java`、`/opt` 下常见位置的，另加 `-j` 指定的）是什么版本、修没修。
3. 正在跑的 Java 进程用的是哪个 java，有没有带临时缓解参数（`-XX:-UseBASE64Intrinsics` 或 `-XX:UseAVX=0/1/2`，写在命令行或 `JAVA_TOOL_OPTIONS` 里都算）。升了包没重启的进程还是旧版本，这一项能看出来。
4. 加 `-d` 时，再进每个正在跑的 Docker / Podman 容器里看 `java -version`。

只读，不装软件、不改配置、不重启服务。按上游版本号判断：修复版是 17.0.21.1、21.0.13.1、25.0.5.1、27.0.1.1 及以上；17.0.6 以前的 17 不受这个漏洞影响；18–20、22–24、26 已经停更，没有修复版。

**依赖**：bash 4+、grep、sed、awk、uname，查进程读 `/proc`。看别的用户的进程和用 `-d` 一般要 sudo。

**常用写法**（示例）：

```sh
# 本机：CPU + 所有 java + 正在跑的 Java 进程
sudo ./java4shell-check.sh

# 顺便查正在跑的容器
sudo ./java4shell-check.sh -d

# 加一个不在常见位置的 JDK
./java4shell-check.sh -j /srv/app/jre/bin/java

# 放进 cron：-q 只在有问题时输出，退出码非 0 就要处理
sudo ./java4shell-check.sh -q -d || echo "这台的 Java 要处理"
```

结论有三种：

- **OK**：已是修复版。
- **WARN**：版本没修，但现在不会中（CPU 不满足条件，或者进程带了缓解参数）；或者版本太旧、停更、读不出来。
- **CRIT**：版本没修、CPU 满足条件、没带缓解参数，要尽快升级。

另有 **INFO** 行只作说明，比如 CPU 标志齐不齐。

**退出码**：0 OK，1 WARN，2 CRIT，64 用法错误。

**实测**：在一台 Debian 13、AMD EPYC（四个标志齐全）的虚拟机上跑过：

- 系统自带 openjdk-21 21.0.13+9：判 CRIT，退出码 2。用 Calif 公开的有界触发样例确认这个 JDK 确实会越界写。
- 同一个 JDK 跑三个进程：不带参数的判 CRIT；命令行带 `-XX:-UseBASE64Intrinsics` 的和用 `JAVA_TOOL_OPTIONS` 带的，都判 WARN（暂时安全、仍要升级）。
- 容器：`eclipse-temurin:21.0.13_9-jre` 判 CRIT，当天拉的 `eclipse-temurin:21-jre`（21.0.13.1+2）判 OK。
- 用 `-V` / `-c` 测了版本边界：21.0.13+9、25.0.5+8、24.0.2 判 CRIT；21.0.13.1+2、17.0.21.1+2 判 OK；17.0.5+8 判 WARN（太旧）；CPU 不满足时 21.0.13+9 降为 WARN。`-q` 在没问题时不输出。
- 脚本过了 shellcheck。
- 没测到：ARM 真机（只用 `-c unaffected` 模拟）、Podman、非 Debian 系系统。发行版把补丁打进去但不改上游版本号的情况会误报，请对照发行版公告。

## restart-needed-check.sh

这几天的 Nginx、Java4Shell、PostgreSQL 笔记里反复说到一点：**包升级完，正在跑的进程还是旧程序，不重启就等于没修**。这个脚本把"哪些还没重启"做成通用检查，不管升的是 openssl、glibc、nginx 还是 JDK 都能用。

原理：包管理器升级时是删掉旧文件、放上新文件。还在用旧文件的进程，在 `/proc/<pid>/exe` 和 `/proc/<pid>/maps` 里会看到 `(deleted)` 标记。脚本扫一遍，只留下程序和动态库（`/tmp`、共享内存、memfd 这类被删的临时文件不算），再通过 cgroup 按服务归类：

- **要重启**：systemd 服务，直接给出 `systemctl restart` 的服务名。
- **要处理**：Docker / Podman 容器（给出容器 ID）、用户登录会话、不属于任何服务的零散进程。
- **要重启整机**：装了新内核还没重启（正在跑的 `uname -r` 和 `/boot` 里最新的不一样）、系统有 `/var/run/reboot-required` 标记、或者 systemd（PID 1）自己在用旧库。

只读：不重启、不杀进程、不改配置，建议命令只打印出来，要不要执行自己决定。

思路参考 Debian 的 [needrestart](https://github.com/liske/needrestart) 和 debian-goodies 里的 checkrestart，代码是自己写的。装得上 needrestart 的机器用它更全面；这个脚本的好处是一个文件、不用装包，容器宿主机、临时登上去的机器也能直接跑。

**依赖**：bash 4+、coreutils、awk、find。看别的用户的进程要 sudo，不用 root 跑结果不全。

**常用写法**（示例）：

```sh
# apt upgrade 之后跑一下，按服务汇总
sudo ./restart-needed-check.sh

# 看每个进程具体占着哪些旧文件
sudo ./restart-needed-check.sh -v

# 放进 cron 或监控：只输出一行，靠退出码判断
sudo ./restart-needed-check.sh -q || echo "这台有服务还没重启"
```

**退出码**：0 没有要重启的，1 有服务或进程要重启，2 要重启整机，3 参数错误。

**实测**：在一台 Debian 13（systemd、Docker）上造了几种情况：

- 用 `systemd-run` 起一个服务跑复制出来的程序，再把磁盘上的程序删掉换新：替换前不报，替换后报出这个服务。`systemctl restart` 之后不再报。
- 服务用 `LD_PRELOAD` 加载一份复制的 libz，再按包管理器的做法用 `mv` 覆盖这个库：报出这个服务和具体的 `.so` 路径。
- 另一个服务打开 `/tmp` 里的文件再删掉：没有误报。
- Docker 容器里替换正在跑的程序：归到对应的容器 ID，提示重启或重建容器。
- 顺带发现了一个真实的：那台机器自带的终端程序已经被更新过、进程还是旧的，归在"用户会话"里。
- 不用 root 跑时只报当前用户看得到的进程，并给出提示；`-q` 只输出一行；未知参数退出码 3。
- 脚本过了 shellcheck。
- 没测到：真的 `apt upgrade` 一整批包之后的情况（用的是同样原理的手动替换）、装了新内核未重启的判断（测试机 `/boot` 是空的）、Podman、非 Debian 系系统。另外在一些沙箱环境（比如部分容器、gVisor）里，连 root 也读不了 `/proc/<pid>/maps`；脚本会提示有多少进程没查到，这时的 OK 不代表真的没问题（在一个这样的沙箱里实测过这条提示）。
