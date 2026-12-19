# Redis 的 APT 签名钥匙被吊销：用 packages.redis.io 装的机器要换钥匙，顺便查一遍“全局信任”

- 日期：2026-12-19
- 分类：security
- 来源：Redis 官方公告 [Security incident: Redis development systems](https://redis.io/blog/security-incident-redis-development-systems-122026/)（最后更新 2026-12-17 23:26 UTC）；Redis 官方文档 [Install Redis Open Source on Linux → Signing key change](https://redis.io/docs/latest/operate/oss_and_stack/install/install-stack/apt/#signing-key-change)；上了 Hacker News 首页的转述 [knoxcall.com](https://knoxcall.com/blog/article/redis-github-breach-package-signing-key)
- 实测：是（检查脚本在 Debian 13 / Ubuntu 24.04 容器里用真实的新旧两把钥匙测过，见文末）

## 一句话

Redis 的 CI 被入侵，给 packages.redis.io 签名的旧钥匙已经当作泄露处理并吊销。**12 月 16 日起仓库换了新钥匙，还在用旧钥匙的机器下次 `apt-get update` 会报错、拿不到 Redis 更新**。已装的 Redis 不受影响，官方说没有软件被改。要做的是：删旧钥匙、装新钥匙、把 Dockerfile 和脚本里的钥匙地址改掉。

顺带一件更通用的事：如果你当年是把第三方钥匙丢进 `/etc/apt/trusted.gpg` 或 `trusted.gpg.d/` 的，那把钥匙对**所有**没写 `signed-by` 的源都有效。这次的旧钥匙如果真被偷走，它能冒充的就不只是 Redis 一个源。

## 发生了什么（以 Redis 官方公告为准）

- **12 月 13 日**：攻击者拿到了 Redis 用来管理测试结果的一个服务，用泄露的访问密钥读了里面存的凭据。
- **12 月 14 日**：用偷来的 GitHub 令牌在公开和内部仓库里加了恶意 workflow。内部仓库里的跑起来了，泄露了一部分凭据；九个公开仓库（Redis Search、RedisJSON、Redis Time Series 等）里的没跑起来，被 GitHub 扣下等审批。另外从 26 个入门级数据库的备份里取走了 8.4 MB 数据。
- **12 月 15 日**：208 个仓库的 GitHub Actions 确认关掉。
- **12 月 16 日**：替换签名钥匙，APT 和 RPM 分开用两把新钥匙，私钥放到 AWS KMS 里，不再放在 GitHub Actions 能碰到的地方。所有已有包都用新钥匙重新签了一遍。
- **12 月 17 日**：审查完成。官方原话是攻击者没有修改、替换或发布任何 Redis 软件，覆盖开源版、企业版、官方容器镜像和客户端库，不需要回滚或重装。新版本发布暂停，等构建系统换好凭据再恢复。

官方给用户的要求只有一条：从 packages.redis.io 装 Redis 的，下次安装或更新前删掉旧钥匙、配好新钥匙。

## 钥匙对照（指纹抄自 Redis 官方文档，用之前请再对一次官网）

| | 指纹 | 下载地址 |
| --- | --- | --- |
| 旧钥匙（已吊销） | `5431 8FA4 052D 1E61 A6B6 F7BB 5F43 49D6 BF53 AA0C` | `https://packages.redis.io/gpg`（我 12-19 请求时已返回 403） |
| 新 APT 钥匙 | `7D18 B311 8601 AE8E 7164 060C 1DAF BC58 6C45 B649` | `https://packages.redis.io/keys/deb` |

RPM 用的是另一把新钥匙，地址 `https://packages.redis.io/keys/rpm`，指纹看 Redis 的 RPM 安装文档。

## 怎么判断自己中没中

没添过 packages.redis.io 这个源就不用管。用发行版自带的 `redis-server` 包、或者 Docker 官方 `redis` 镜像的，都不走这把钥匙。

还在用旧钥匙时，`apt-get update` 会报：

- Ubuntu / Debian 12 及更早（gpgv）：`NO_PUBKEY 1DAFBC586C45B649`
- Debian 13 及更新（sqv）：`Missing key 7D18B3118601AE8E7164060C1DAFBC586C45B649, which is needed to verify signature`

两种都是“新钥匙没装”。Redis 要求别为了省事关掉签名检查。

## 怎么改

**1. 找出所有放了旧钥匙的文件**（官方给的循环）：

```sh
for f in /usr/share/keyrings/* /etc/apt/keyrings/* /etc/apt/trusted.gpg /etc/apt/trusted.gpg.d/*; do
  gpg --show-keys "$f" 2>/dev/null | grep -q 54318FA4052D1E61A6B6F7BB5F4349D6BF53AA0C && echo "$f"
done
```

打印出来的文件直接删。如果打印的是 `/etc/apt/trusted.gpg` 这个大文件，官方让你用 `sudo apt-key del 5F4349D6BF53AA0C` 只删这一把。

> 我实测发现的坑：**Debian 13 里已经没有 `apt-key` 这个命令了**（Ubuntu 24.04 还有）。Debian 13 上如果真碰到 `/etc/apt/trusted.gpg` 里有旧钥匙，官方这条命令会直接报“找不到命令”。替代做法我没测，不写在这里；稳妥的办法是先把这个文件备份，再按下面第 2 步把各个源都改成 `signed-by`，最后再处理它。

官方这个循环漏了一种情况：deb822 格式的 `.sources` 文件可以把钥匙直接写在 `Signed-By:` 字段里，它查不到。下面的脚本会把这种源列出来让你手动核对。

**2. 装新钥匙、重写源**（官方安装命令，会覆盖原来的 `redis.list`）：

```sh
sudo apt-get install lsb-release curl gpg
curl -fsSL https://packages.redis.io/keys/deb | sudo gpg --dearmor --yes -o /usr/share/keyrings/redis-archive-keyring.gpg
sudo chmod 644 /usr/share/keyrings/redis-archive-keyring.gpg
echo "deb [signed-by=/usr/share/keyrings/redis-archive-keyring.gpg] https://packages.redis.io/deb $(lsb_release -cs) main" | sudo tee /etc/apt/sources.list.d/redis.list
sudo apt-get update
```

装完对一下指纹，应该是 `7D18B3118601AE8E7164060C1DAFBC586C45B649`：

```sh
gpg --show-keys /usr/share/keyrings/redis-archive-keyring.gpg
```

如果你当时是用别的文件名加的源（比如自己写的 `redis.sources`），记得删掉旧的，不然同一个源会出现两次、一个用新钥匙一个用旧钥匙。

**3. 改 Dockerfile、Ansible、cloud-init 里的地址**：把 `https://packages.redis.io/gpg` 换成 `https://packages.redis.io/keys/deb`。旧地址现在已经下载不到，没改的镜像下次构建会在 `curl` 这一步失败。

```sh
grep -rnI --exclude-dir=.git 'packages\.redis\.io/gpg' ~/your-infra-repo
```

## 顺便做的：别让第三方钥匙进“全局信任”

APT 验证一个源时：

- 源里写了 `signed-by=某文件`：只认这个文件里的钥匙。
- 没写：`/etc/apt/trusted.gpg` 和 `/etc/apt/trusted.gpg.d/` 里**任何一把**钥匙签的都认。

所以一把放在全局信任里的第三方钥匙一旦泄露，理论上可以给你机器上所有没写 `signed-by` 的源伪造签名，前提是攻击者还能控制你到那个源的网络或镜像。这是 APT 本身的规则，不是 Redis 特有的。做法：

- 第三方源一律把钥匙放 `/etc/apt/keyrings/` 或 `/usr/share/keyrings/`，并在源里写 `signed-by`。
- `/etc/apt/trusted.gpg` 这个文件是 `apt-key add` 时代留下的，还在就值得看看里面有什么。
- 系统官方源（deb.debian.org、archive.ubuntu.com）没写 `signed-by` 是常见情况，它们靠发行版自己的钥匙包，不用改。

## 检查脚本

[`scripts/apt-trust-audit.sh`](../scripts/apt-trust-audit.sh)，只看不改、不联网、不需要 root。它查：

- 每个 APT 源（`.list` 和 deb822 `.sources` 都认）写没写 `signed-by`，指向的钥匙文件在不在、读不读得出。
- 全局信任里有哪些钥匙。
- 任何位置有没有已吊销 / 已过期的钥匙（内置 Redis 旧钥匙指纹，可用 `--revoked` 加别的）。
- packages.redis.io 源是不是已经用上新钥匙。
- `--scan-dir` 可以扫一个目录里还在用旧钥匙地址的文件。

```sh
curl -fsSLO https://raw.githubusercontent.com/onesin507/selfhost-notes/main/scripts/apt-trust-audit.sh
less apt-trust-audit.sh     # 先看一遍再跑
bash apt-trust-audit.sh                    # 查本机
bash apt-trust-audit.sh --scan-dir ~/infra # 顺便扫部署脚本
```

退出码：0 没问题，1 有要留意的（WARN），2 有已吊销的钥匙或会坏掉的源（CRIT）。

## 实测记录

在 box 上的 Debian 13 和 Ubuntu 24.04 容器里测。新钥匙从 `packages.redis.io/keys/deb` 下载；旧地址已经 403，旧钥匙从 keyserver.ubuntu.com 按完整指纹取回。两把钥匙的指纹都和官方文档一致。两个系统结果相同：

| 情况 | 结论 |
| --- | --- |
| 干净系统，没有 Redis 源 | OK |
| `.list` + `signed-by` 指向新钥匙 | OK |
| `signed-by` 指向旧钥匙 | CRIT（指出已吊销 + 没有新钥匙） |
| 没写 `signed-by`，旧钥匙在 `trusted.gpg.d` | CRIT |
| 没写 `signed-by`，新钥匙在 `trusted.gpg.d` | WARN（能用，建议改 `signed-by`） |
| deb822 `.sources` 用新钥匙，`/etc/apt/keyrings` 里残留旧钥匙文件 | WARN（提示可以删） |
| `signed-by` 指向不存在的文件 + 第三方源没写 `signed-by` + 残留 `/etc/apt/trusted.gpg` | CRIT，三处都报出 |
| `--scan-dir` 扫到 Dockerfile 里的旧地址，没误报用新地址的脚本 | WARN |

系统自带的 Debian / Ubuntu 官方钥匙全部读出、判为正常。第一版脚本在 Debian 默认的 mawk 下读不出任何钥匙（变量名撞了 awk 内置函数 `exp`），已修，上表是修好后的结果。测试容器和临时文件已删。

**没测到的**：真实机器上跑 `apt-get update` 看报错（box 的容器里证书链不全，连不上 packages.redis.io）、RPM 系统、Debian 13 上替代 `apt-key del` 的命令、带吊销证书的钥匙文件。
