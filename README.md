# selfhost-notes

自建服务、开源工具、服务器安全的中文实操笔记。

Self-hosting, dev tools & server hardening notes, written in Chinese.

每天从 linux.do、V2EX、Hacker News、Lobsters、GitHub Trending、Reddit（r/selfhosted、r/linux、r/sysadmin 等）、少数派等社区挑 1 到 3 条有干货的帖子、文章或项目，用自己的话写成实操笔记，附上原链接。能给出命令或配置的，尽量给一段可以直接改了用的示例。

## 四个主题

| 目录 | 内容 |
| --- | --- |
| [selfhost/](selfhost/) | 自建服务与 Linux 运维：Docker / Podman、反向代理、备份、监控、systemd、家用服务器、小内存 VPS 调优。 |
| [devtools/](devtools/) | 好用的开源工具和效率技巧：命令行工具、终端、Git 技巧、编辑器配置、自动化脚本。 |
| [scripts/](scripts/) | 自己写、实际跑过的小脚本（Bash、Python 为主）：证书到期检查、备份轮转、磁盘告警、Git 批量操作等。清单见 [scripts/README.md](scripts/README.md)。 |
| [security/](security/) | 服务器安全加固：SSH 加固、防火墙、fail2ban、证书、密钥和机密管理、日志审计、常见漏洞的修复。只写防御，不写攻击教程。 |

## 不收什么

本仓库和 AI 编程代理、A 股量化、免费云资源无关，这三类内容一律不收。

## 收录原则

- **自己的话**：每条都是重新组织的中文笔记，不整段照搬原文。
- **附原链接**：写明来源社区、原文链接和日期，原文版权归原作者。
- **只搬公开内容**：需要登录才能看的内容不往外搬。
- **不放推广和个人信息**：没有推广链接、邀请码、返利链接，也没有任何人的个人信息、token、密码、IP。
- **安全类只写防御**：怎么加固、怎么修、怎么查，不写怎么打。
- **宁缺毋滥**：没有好素材的日子宁可不加，或者回头更新旧条目（工具出了新版、做法过时了）。

详细格式见 [CONTRIBUTING.md](CONTRIBUTING.md)。

## 索引

按日期倒序，每条一行：日期 · 主题 · 标题。

<!-- INDEX:START -->
- 2026-12-26 · selfhost · [Distrobox 2.0（Go 重写版）升级前看一眼配置：文档示例里的好几个键，新版会悄悄忽略](selfhost/2026-12-26-distrobox-2-0-config-keys-ignored.md)
- 2026-12-26 · scripts · [distrobox-v2-precheck.sh：升级 Distrobox 2.0 前找出会被忽略的配置键和待迁移的 v1 容器](scripts/README.md#distrobox-v2-prechecksh)
- 2026-12-26 · security · [anacron 被藏了一年的后门：Debian testing / sid 和 Ubuntu 26.10 中招，稳定版和 LTS 没有](security/2026-12-26-anacron-backdoor-2-3-46.md)
- 2026-12-26 · scripts · [anacron-backdoor-check.sh：查本机 anacron 是不是后门版本、/tmp 里有没有可疑的触发文件](scripts/README.md#anacron-backdoor-checksh)
- 2026-12-19 · security · [Redis 的 APT 签名钥匙被吊销：用 packages.redis.io 装的机器要换钥匙，顺便查一遍“全局信任”](security/2026-12-19-redis-apt-signing-key-revoked.md)
- 2026-12-19 · scripts · [apt-trust-audit.sh：查每个 APT 源用哪把钥匙、全局信任里有什么、有没有已吊销的钥匙，以及 Redis 源换没换新钥匙](scripts/README.md#apt-trust-auditsh)
- 2026-12-19 · security · [systemd 258+ 往 bash 提示符里塞 OSC 3008：每条命令都向终端发 machine-id，照官方注释关掉会自己回来](security/2026-12-19-systemd-osc3008-bash-machine-id.md)
- 2026-12-19 · scripts · [osc-context-check.sh：查本机登录 bash 会不会输出 OSC 3008、关得彻不彻底，并扫日志里的 machineid](scripts/README.md#osc-context-checksh)
- 2026-12-12 · security · [自建 GitLab 19.2+ 在每个议题页里给 AI 代理塞了隐藏指令：管理员关不掉，先用 nginx sub_filter 删掉命令式句子](security/2026-12-12-gitlab-hidden-ai-context-block.md)
- 2026-12-12 · scripts · [gitlab-ai-context-check.sh：真请求议题页看有没有隐藏的 AI 指令块、sub_filter 生没生效，并检查本机 / 容器里的 GitLab 版本和配置](scripts/README.md#gitlab-ai-context-checksh)
- 2026-12-12 · security · [orjson 出了没人修的严重漏洞：Home Assistant 先升 2026.12.2，自己的 Python 服务换成 meteorjson](security/2026-12-12-orjson-unpatched-meteorjson.md)
- 2026-12-12 · scripts · [orjson-check.sh：找出本机和容器里的 orjson、哪些进程正在用、有没有换成 meteorjson](scripts/README.md#orjson-checksh)
- 2026-12-05 · security · [追加：真动手开抗量子会坏在哪——配置里一个新算法名能让老 ssh 连所有主机都失败，ssh-pq-check.sh 加了这项检查](security/2026-12-05-ssh-post-quantum-nsa-advisory.md#真动手以后会坏在哪同日追加)
- 2026-12-05 · security · [NSA 公告点名 Ed25519 和 P-256：自己的 SSH 先把密钥交换换成抗量子的，登录钥匙再看情况换](security/2026-12-05-ssh-post-quantum-nsa-advisory.md)
- 2026-12-05 · scripts · [ssh-pq-check.sh：检查 SSH 有没有用上抗量子密钥交换、手里的钥匙在不在 NSA 点名范围](scripts/README.md#ssh-pq-checksh)
- 2026-11-28 · selfhost · [Android 17 开始管局域网访问：手机 App 连不上家里的自建服务时先查这个权限](selfhost/2026-11-28-android-17-local-network-permission.md)
- 2026-11-28 · scripts · [restart-needed-check.sh：升级软件包后，找出还在用旧程序和旧库、需要重启的服务](scripts/README.md#restart-needed-checksh)
- 2026-11-28 · security · [Java4Shell（CVE-2026-114938）：OpenJDK Base64 解码能被远程打穿，哪些机器会中、怎么查、怎么修](security/2026-11-28-java4shell-openjdk-base64.md)
- 2026-11-28 · scripts · [java4shell-check.sh：检查本机和容器里的 Java 有没有中 Java4Shell](scripts/README.md#java4shell-checksh)
- 2026-11-21 · selfhost · [PostgreSQL 19 发布了：升级前先查这几项，有的会让 pg_upgrade 直接拒绝](selfhost/2026-11-21-postgresql-19-upgrade-precheck.md)
- 2026-11-21 · scripts · [pg19-upgrade-precheck.sh：升级 PostgreSQL 19 之前的只读体检](scripts/README.md#pg19-upgrade-prechecksh)
- 2026-11-20 · security · [Nginx 1.30.7 / 1.31.9 修了两个 HTTP/2 远程代码执行漏洞：怎么查、怎么修](security/2026-11-20-nginx-http2-rce.md)
- 2026-11-20 · scripts · [nginx-h2-cve-check.sh：检查本机 Nginx 有没有中这批 HTTP/2 漏洞](scripts/README.md#nginx-h2-cve-checksh)
- 2026-11-17 · security · [NoisyTCP（CVE-2026-99288）：只要开着 SSH 就可能被远程打崩内核，怎么查、怎么临时缓解](security/2026-11-17-noisytcp-cve-2026-99288.md)
- 2026-11-17 · scripts · [noisytcp-check.sh：检查内核修没修 NoisyTCP、临时缓解开了没有](scripts/README.md#noisytcp-checksh)
- 2026-11-17 · selfhost · [Redict 停更了，换 Valkey 不能只搬配置文件：RDB 格式不兼容，要先转成 AOF](selfhost/2026-11-17-redict-deprecated-migrate-to-valkey.md)
- 2026-11-16 · selfhost · [Debian 12 内核 6.1.192-1（6.1.0-55）重启后几分钟死机：怎么查、怎么救、等哪个版本](selfhost/2026-11-16-debian12-kernel-6.1.192-1-ext4-freeze.md)
- 2026-11-16 · scripts · [kernel-fallback-check.sh：重启前检查有没有能退回去的旧内核](scripts/README.md#kernel-fallback-checksh)
- 2026-11-15 · security · [PostgreSQL 18.7 / 17.12 / 16.16 / 15.20 / 14.25 修了 52 个 CVE：普通账号就能执行系统命令，怎么查、怎么升](security/2026-11-15-postgresql-nov-2026-cves.md)
- 2026-11-15 · scripts · [pg-cve-2026-6460-check.sh：检查本机和容器里的 PostgreSQL 有没有修](scripts/README.md#pg-cve-2026-6460-checksh)
- 2026-11-14 · security · [Apache 2.4.71 修了 mod_http2 远程代码执行漏洞 CVE-2026-119618：怎么查、怎么修](security/2026-11-14-apache-mod-http2-rce.md)
- 2026-11-14 · scripts · [apache-h2-cve-check.sh：检查本机 Apache 有没有中 CVE-2026-119618](scripts/README.md#apache-h2-cve-checksh)
- 2026-11-14 · devtools · [GitHub Actions 有锁文件了：用 gh actions-lock 锁住 Actions 依赖，不用再手写 SHA](devtools/2026-11-14-github-actions-lockfile.md)
- 2026-11-09 · scripts · [cert-expiry-check.sh：检查站点和本地证书还剩几天过期](scripts/README.md#cert-expiry-checksh)
- 2026-11-09 · devtools · [libghostty-vt 1.0：Ghostty 的终端内核拆成独立 C 库，JetBrains 和 Neovim 都在用](devtools/2026-11-09-libghostty-vt-1-0.md)
- 2026-11-09 · security · [Outlook.com 开始拒收没有 DMARC 记录的域名的邮件：补一条 p=none](security/2026-11-09-outlook-dmarc-p-none.md)
- 2026-11-09 · selfhost · [nspawn 3.0：用 docker 命令管理 systemd-nspawn 容器](selfhost/2026-11-09-nspawn-3-docker-api.md)
- 2026-11-09 · selfhost · [512 MB 内存的 10 美元小盒子能跑哪些自建服务](selfhost/2026-11-09-openstick-512mb-homelab.md)
<!-- INDEX:END -->

## 许可证

- 笔记正文：[知识共享 署名 4.0 国际许可协议（CC BY 4.0）](https://creativecommons.org/licenses/by/4.0/deed.zh-hans)，转载请注明出处。
- 笔记里的命令和配置片段：MIT 许可证，可以随意复制使用。
- `scripts/` 目录下的脚本代码：MIT 许可证。
- 被引用、被总结的原帖和原文，版权归各自原作者所有，不在上述许可范围内；每条笔记都附有原文链接。

Notes are licensed under [CC BY 4.0](LICENSE); code and config snippets in the notes, and all scripts under `scripts/`, are MIT-licensed. Copyright of the original posts belongs to their authors; every entry links to its source.
