# anacron 被藏了一年的后门：Debian testing / sid 和 Ubuntu 26.10 中招，稳定版和 LTS 没有

- 日期：2026-12-26
- 分类：security
- 来源：Google 在 oss-security 的公告 [backdoor in upstream anacron since Dec 2025](https://www.openwall.com/lists/oss-security/2026/12/24/12)（2026-12-23 发出）；Matthew Garrett [Anacron was backdoored, what now](https://codon.org.uk/~mjg59/blog/p/anacron-was-backdoored-what-now/)（2026-12-24）；[Debian 包追踪页](https://tracker.debian.org/pkg/anacron) 和 2.3-53.1 changelog；[Ubuntu Launchpad](https://launchpad.net/ubuntu/+source/anacron)；Lobsters 讨论 [4fbd1w](https://lobste.rs/s/4fbd1w/backdoor_upstream_anacron_since_dec_2025)
- 实测：是（从 snapshot.debian.org 取了真实的受影响包和修复包，在容器里测了检查脚本，没有运行 anacron，见文末）

## 一句话

Debian 的 anacron **2.3-46 到 2.3-53**（2025-12-18 起）里藏了后门：只要 `/tmp` 里有一个符合条件的 `anacron-XXXXXXX` 文件，anacron 下次运行时就会用 root 执行它。中招的是 Debian testing / sid 和 Ubuntu 26.10；**Debian 13、Ubuntu 24.04 和 26.04 自带的版本更老，不受影响**。中招的机器马上升级到修复版，并看一眼 `/tmp` 里有没有可疑文件。

## 发生了什么

- 2025 年有人给 anacron 报了一个 bug（[#1120956](https://bugs.debian.org/cgi-bin/bugreport.cgi?bug=1120956)），又自己提交了补丁：给 anacron 加“检查脚本哈希”的功能。补丁在 2.3-46（2025-12-18）合进了 Debian。Debian 的 anacron 维护者实际上就是上游。
- 后门藏在这段新代码里：一条报错文字里嵌着一个编码过的 SHA256；读配置时，如果 `/tmp/anacron-XXXXXXX` 存在、正好 4KB、哈希对得上，就把它当成“发邮件命令”用 root 执行。日志里这个任务还被刻意藏起来了。
- 只认一个特定载荷（SHA256 `d7f2db3b224f3a5fe4365534d3c64bbf893f5329beabd698d3c65fb93964d01d`）。载荷内容不明，公告推测是一个再去运行其他代码的小程序（stager）。
- Google 在审计 Debian 包时发现，12-23 公开。前后大约一年没人注意到。
- **修复**：Debian 安全团队 12-24 发了 2.3-53.1，Ubuntu 12-25 前后发了 26.10 的 2.3-50ubuntu1.1 和开发版的 2.3-53.1ubuntu1。三个版本的做法都是把“检查脚本哈希”那次提交整个撤掉。

## 危险有多大

- **不是远程漏洞**。攻击者得先能往你的 `/tmp` 里放文件：有一个本地账号，或者拿下了某个能写 `/tmp` 的服务。所以它的作用是把“普通权限”变成 root。oss-security 跟帖和 Garrett 的文章都是这么判断的。
- 但对多用户机器、跑着 Web 应用或 CI 的机器，这一步并不难。而且后门是有人刻意放进去的，就该当作有人准备用它。

## 哪些系统中招（版本取自 Debian 追踪页和 Launchpad，2026-12-26）

| 系统 | anacron 版本 | 结论 |
| --- | --- | --- |
| Debian 11 / 12 / 13 | 2.3-30 / 2.3-36 / 2.3-43 | 不受影响 |
| Debian testing / sid | 曾是 2.3-46–2.3-53，现在 2.3-53.1 | 升级到 2.3-53.1 |
| Ubuntu 22.04 / 24.04 | 2.3-31ubuntu2 / 2.3-39ubuntu2 | 不受影响 |
| Ubuntu 26.04 LTS | 2.3-45ubuntu1 | 不受影响（刚好差一版） |
| Ubuntu 26.10 | 2.3-50ubuntu1 | 升级到 2.3-50ubuntu1.1 |
| Ubuntu 开发版 | 2.3-53.1ubuntu1 | 已修 |

基于 testing / sid 或 Ubuntu 26.10 的衍生版（以及用它们做底的 Docker 镜像）也可能带着，按版本号或用下面的脚本查。没装 anacron 的机器跟这件事无关。

## 怎么查（示例）

```sh
# 1. 装没装、什么版本
dpkg-query -W anacron 2>/dev/null || echo "没装 anacron"

# 2. 不信版本号就直接看程序：后门版本里有这串字符，正常版本没有
grep -acF 'AAAAAAABKCDX8ts7Ik86X' /usr/sbin/anacron   # 输出 1 就是中招，0 是正常

# 3. /tmp 里有没有正好 4096 字节的 anacron-* 文件
sudo find /tmp /var/tmp -maxdepth 1 -name 'anacron-*' -printf '%s %u %t %p\n'
```

第 2 条我在真实的包上对过：2.3-46 和 2.3-53 的程序里都有这串，2.3-43 和修复版 2.3-53.1 里都没有。

## 怎么修（示例）

```sh
sudo apt update
sudo apt install --only-upgrade anacron
dpkg-query -W anacron        # Debian 应为 2.3-53.1 或更新；Ubuntu 26.10 应为 2.3-50ubuntu1.1 或更新

# 源里一时还没有修复版（镜像没同步、离线机器），先停掉或卸掉：
sudo systemctl disable --now anacron.timer anacron.service 2>/dev/null
sudo apt purge anacron       # 一直开机的服务器本来就用不着 anacron，cron 照常跑 cron.daily 等
```

要注意的几点：

- **先看 `/tmp` 再升级**。如果真的发现哈希对得上的文件，说明有人已经动手了：别删，先断网、保留文件和时间，整台机器按已被拿下 root 处理（重装、换掉上面的所有密钥）。升级只是关上门，已经进来的赶不走。
- `/tmp` 里有 `anacron-*` 但哈希对不上，不一定是攻击。看属主和创建时间，对不上已知程序就当可疑。
- Docker 镜像里很少装 anacron，但自己做的 “全功能” 镜像可能有，用 `--binary` 让脚本查从容器里拷出来的程序。
- 把 testing / sid 当服务器系统用的，这次是个提醒：后门在 testing 里呆了一年。稳定版和 LTS 这次是靠“版本旧”躲过去的，就像 Ubuntu 26.04 刚好停在 2.3-45。

## 思路（Garrett 的文章要点）

- 这次和 xz 不一样：没有深入的社工、后门就在 git 里、也经过了另一个人的审查。xz 之后提的大部分防范办法在这里都不管用。
- 他把补丁丢给一个中档的大模型，它立刻指出可疑；把编译好的程序丢给同厂最便宜的模型，不看源码也找到了后门。他的意思是，以后可能要靠自动化审查来补人手的不足。这是他的观点，他自己也提醒了要考虑他雇主的立场。

## 检查脚本

[scripts/anacron-backdoor-check.sh](../scripts/anacron-backdoor-check.sh)：看包版本、在程序里找后门特征、列出 `/tmp` 和 `/var/tmp` 里的 `anacron-*` 文件（算哈希对公告里的载荷）、说明 anacron 会不会被定时拉起。只看不改，不联网，不运行 anacron。用法和实测见 [scripts/README.md](../scripts/README.md#anacron-backdoor-checksh)。

## 实测记录（2026-12-26，box 上的 Docker 容器）

从 snapshot.debian.org 取了 amd64 的 2.3-43、2.3-46、2.3-53、2.3-53.1 四个真实包。后门特征串只出现在 2.3-46 和 2.3-53 里。脚本结果：

| 情况 | 结论 | 退出码 |
| --- | --- | --- |
| Debian sid 装 2.3-53 | 版本 CRIT + 程序特征 CRIT | 2 |
| Debian sid 装修复版 2.3-53.1 | OK | 0 |
| Debian 13 从源装（2.3-43） | OK | 0 |
| Ubuntu 24.04 从源装（2.3-39ubuntu2） | OK | 0 |
| 没装，`--binary` 指向未安装的 2.3-46 程序；/tmp 里放 4096 字节随机文件、小文件、符号链接 | 程序 CRIT，4096 字节文件 WARN，符号链接 WARN，小文件只列出 | 2 |
| 把内置哈希换成测试文件的哈希（测命中分支） | CRIT | 2 |
| 什么都没装 | OK | 0 |

另用假的 dpkg-query 测了版本判断：2.3-50ubuntu1、2.3-46、2.3-53 判 CRIT；2.3-50ubuntu1.1、2.3-50ubuntu1.2、2.3-53.1ubuntu1、2.3-45ubuntu1、2.3-54 判 OK。shellcheck 无告警。全程没有运行 anacron，测试文件和容器已删。

**没测到的**：arm64 的包（特征串是程序里的文字，按理不分架构，但没实测）、真实的 Ubuntu 26.10 系统、自己从上游源码编译的 anacron。

本笔记只写检查和修复，不抄公告里的触发代码。
