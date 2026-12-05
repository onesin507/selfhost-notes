# NSA 公告点名 Ed25519 和 P-256：自己的 SSH 先把密钥交换换成抗量子的，登录钥匙再看情况换

**一句话结论**：2026-12-01 NSA 发公告要求“立即”转向后量子密码，点名要盘点 P-384 / P-521 以外的椭圆曲线和 EdDSA。密码学工程师 Filippo Valsorda 的解读是：256 位椭圆曲线（P-256、X25519、Ed25519）可能已经被攻破或比想象中弱。对自建服务器来说，最要紧的是让 SSH 的**密钥交换**走 `mlkem768x25519-sha256` 或 `sntrup761x25519-sha512`（防“现在录下、以后解密”）；**登录钥匙**暂时可以从 Ed25519 换成 ECDSA P-384 或 RSA 3072 过渡，等两端都到 OpenSSH 10.6 再换 ML-DSA 混合钥匙。先用 [ssh-pq-check.sh](../scripts/ssh-pq-check.sh) 查一遍再动手。

## 要点

- **公告说了什么**：NSA 要求国家安全系统加快转向后量子密码，并要求盘点每个系统用的算法，重点查 DSA、P-384 / P-521 以外的椭圆曲线、EdDSA、老的 Diffie-Hellman 组。没有点名 RSA。需要混合密钥交换时，它破例接受 X25519 + ML-KEM-768 这种混合方案。另一份面向公众的声明称“目前不构成紧迫且广泛的威胁”。
- **Filippo 的建议顺序**：先把 256 位椭圆曲线的密钥交换换掉（换成 X25519MLKEM768 这类混合方案）；认证这边准备换 ML-DSA，换不了就用 RSA 3072 / P-384 过渡，再不行才用 RSA 2048。导读文章作者据此建议：GitHub 的登录钥匙尽快离开 Ed25519，改用 RSA 3072 以上或 ECDSA P-384。
- **好消息：新系统的密钥交换多半已经是抗量子的**。OpenSSH 9.0 起默认用 sntrup761x25519，9.9 加了 mlkem768x25519，10.0 起默认用 mlkem768x25519。客户端会按自己的顺序挑第一个双方都支持的，所以两端都够新就自动用上。常见发行版大致是：
  - Ubuntu 22.04（OpenSSH 8.9）：sntrup761 在默认列表里，但排在 curve25519 后面，**不配置就不会用上**。
  - Ubuntu 24.04（OpenSSH 9.6）：默认 sntrup761，没有 mlkem768。
  - Debian 13（OpenSSH 10.0）：默认 mlkem768。
- **GitHub 这边**：2026-10-14 起 github.com 支持 `mlkem768x25519-sha256`，新上传的 RSA 钥匙至少 3072 位。`ssh-rsa`（SHA-1 签名）和 `diffie-hellman-group-exchange-sha256` 将于 2026-12-09 再停一次做演练，2027-01-13 正式移除。登录钥匙方面 GitHub 还没有任何抗量子选项，官方文档仍然推荐 Ed25519。
- **登录钥匙不必今天就换**：密钥交换是“录下来以后解”的问题，换得越早越好；登录钥匙是“有人能当场伪造”的问题，官方说暂无广泛威胁。但它要把所有机器、所有网站上登记的公钥都换一遍，工作量大，建议现在就列清单。
- **ML-DSA 钥匙现在还用不上**：OpenSSH 10.4 加了实验支持，10.6（2026-10-06）正式启用 `ssh-mldsa44-ed25519`，10.4 时生成的实验钥匙得重新生成。上面几个发行版自带的版本都没到 10.6，GitHub 也不认。

## 适合谁

- 自己管 VPS、家用服务器，用 SSH 登录的人。
- 用 SSH 推 GitHub、用部署密钥做自动化的人。
- 还在用 Ubuntu 22.04 或更老系统的人，密钥交换大概率还在 curve25519 上。

## 怎么查

用本仓库的 [ssh-pq-check.sh](../scripts/ssh-pq-check.sh)，只读不改：

```sh
# 查本机客户端、sshd、~/.ssh 里的钥匙，再实连一次 GitHub
sudo ./ssh-pq-check.sh --host git@github.com

# 在要登录的那台客户端上，实连自己的服务器，看实际协商出了什么
./ssh-pq-check.sh --no-sshd --host myserver
```

不想跑脚本，手动看两行日志也行（示例，来自原文的做法）：

```sh
ssh -v -o ControlPath=none -T git@github.com 2>&1 | grep -E "kex: algorithm|Server accepts key"
```

`kex: algorithm:` 后面不是 `mlkem…` 或 `sntrup…`，就是密钥交换还没抗量子；`Server accepts key:` 后面是 `ED25519`，就是登录钥匙还是 Ed25519。

## 怎么改（示例）

**1. 客户端：让连 GitHub 和自己服务器时优先用抗量子密钥交换**。写进 `~/.ssh/config`，只写 `ssh -Q kex` 里有的算法：

```
Host github.com myserver
    KexAlgorithms mlkem768x25519-sha256,sntrup761x25519-sha512
```

这么写是“只用这两个”，对方不支持就直接连不上。想留后路，在末尾加上 `,curve25519-sha256`。

**2. 服务端：把抗量子算法放在最前面**。Ubuntu 22.04 这类默认不优先用 sntrup 的机器最值得加：

```
# /etc/ssh/sshd_config.d/10-pq-kex.conf（示例，OpenSSH 8.9 / 9.6 没有 mlkem，就去掉第一项）
KexAlgorithms mlkem768x25519-sha256,sntrup761x25519-sha512,curve25519-sha256
```

改完一定先检查语法再重载，并且**保留当前这个 SSH 会话不要关**，另开一个窗口试登录：

```sh
sudo sshd -t && sudo systemctl reload ssh   # 有的发行版服务名是 sshd
```

我在 OpenSSH 10.2 上试过：KexAlgorithms 里写了一个本机不认识的名字，`sshd -t` 会报 `Bad SSH2 KexAlgorithms` 并返回非 0。跳过这一步直接重启，就可能把自己锁在外面。

**3. 登录钥匙：加一把 P-384 的，试通了再撤旧的**：

```sh
ssh-keygen -t ecdsa -b 384 -f ~/.ssh/id_ecdsa384 -C "新钥匙 2026-12"
ssh-copy-id -i ~/.ssh/id_ecdsa384.pub myserver   # 这是追加，不会删掉旧钥匙
ssh -i ~/.ssh/id_ecdsa384 -o IdentitiesOnly=yes myserver true && echo 新钥匙能用
```

确认新钥匙能登录之后，再去服务器的 `~/.ssh/authorized_keys` 里删掉旧的 Ed25519 那一行。GitHub 要在 https://github.com/settings/keys 上传新公钥，用 SSH 签名提交的还要把它登记成签名钥匙。

## 注意和坑

- **服务端别只留抗量子算法**：Ubuntu 20.04 自带的 OpenSSH 8.2、很多手机 SSH App、老的 Go / Java SSH 库可能两种都不支持，只留它们会让这些客户端连不上。先放在最前面、保留 curve25519 兜底，确认没人用老客户端了再去掉。OpenSSH 10.6 的 sshd 新增了默认开启的 `WarnWeakCrypto`，客户端用非抗量子密钥交换时会记日志，升上去以后可以拿来统计。
- **云服务器先确认有控制台可以救场**：换钥匙、改 sshd 之前，确认云厂商的网页串口控制台能用。
- **主机密钥也是 Ed25519 / P-256**：服务器身份靠主机密钥证明。换主机密钥会让所有客户端弹“指纹变了”，要提前通知、更新 known_hosts。这一步可以等 ML-DSA 可用时一起做。
- **Tailscale、WireGuard 不在这篇范围内**：它们的握手也用 Curve25519，要看各自官方的说法，这里没有查。
- **这是一份仍在发酵的公告**：官方没公布具体攻击细节，上面“256 位曲线可能已被攻破”是 Filippo 从公告措辞里读出来的判断，不是官方原话。

## 来源

- 导读：Post-Quantum GitHub SSH（bauer.codes，2026-12-04，Lobsters 热帖）：https://bauer.codes/post/2026/12/post-quantum-github-ssh/
- Filippo Valsorda：What to Make of the NSA Advisory（2026-12-02）：https://words.filippo.io/nsa-advisory/
- NSA 公告原文（2026-12-01）：https://media.defense.gov/2026/Dec/01/2004039413/-1/-1/0/CSA_Immediate_Actions_Push_Toward_PQC.PDF
- GitHub Changelog：Security improvements for SSH（2026-09-22）：https://github.blog/changelog/2026-09-22-security-improvements-for-ssh/
- OpenSSH 发布说明（各版本的密钥交换默认值、ML-DSA 支持、WarnWeakCrypto）：https://www.openssh.com/releasenotes.html
- Ubuntu 软件包版本：https://packages.ubuntu.com/jammy/openssh-server 、https://packages.ubuntu.com/noble/openssh-server
