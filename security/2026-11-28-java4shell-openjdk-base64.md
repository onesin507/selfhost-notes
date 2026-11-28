# Java4Shell（CVE-2026-114938）：OpenJDK 的 Base64 解码能被远程打穿，哪些机器会中、怎么查、怎么修

**一句话结论**：2026-11-17 公开的 Java4Shell 是 OpenJDK 自己的漏洞，不是哪个框架的。只有同时满足“JDK 没修”和“CPU 是支持 AVX-512 VBMI 的 x86-64”才会中；ARM 机器（甲骨文 Ampere A1、AWS Graviton、苹果 M 系列）不受影响。Jenkins、Keycloak、Jira、Confluence 这类自建常见服务在默认配置下就能被未登录远程执行代码。Debian、Ubuntu 都已出修复包；Docker 镜像要重新拉、重新构建、重建容器才算修好。暂时升不了，就在 JVM 参数里加 `-XX:-UseBASE64Intrinsics`。

## 要点

- **是什么**：HotSpot 为了加速 Base64 解码，在支持 AVX-512 VBMI 的 x86-64 CPU 上换用一段手写的汇编（intrinsic）。这段代码处理末尾 `=` 时把输出长度算成负数，结果往数组外多写了 62 个字节。发现者 Calif 用它做到了读内存（类似 Heartbleed）和远程执行代码。CVSS 3.1 是 8.1，CVSS 4.0 是 9.2。
- **要同时满足三条才会中**：
  1. JDK 版本没修：17.0.6 到 17.0.21、21 到 21.0.13、25 到 25.0.5、27 到 27.0.1，以及已经停更的 18–20、22–24、26。所有 HotSpot 系发行版都算（Temurin、Corretto、Zulu、Liberica、Red Hat、Oracle 等）。8 和 11 不在这个 CVE 的影响列表里。
  2. CPU 是 x86-64，并且 `/proc/cpuinfo` 里同时有 `avx512f`、`avx512bw`、`avx512vbmi`、`bmi2` 四个标志。主流对应 Intel 至强 Ice Lake 以后、AMD Zen 4 以后。
  3. 程序会解码外部传进来的 Base64。几乎所有 HTTP 服务都会：Basic 认证头、JWT、上传的文件。
- **影响哪些自建服务**：Calif 在默认配置下打通了未登录远程执行的有 Keycloak、Jira、Confluence、JFrog Artifactory、Jenkins、PingFederate；要先登录的有 Kafka、Solr、Elasticsearch、Gerrit、Spinnaker。他们还说，一个 Java 程序只要主动去连恶意的 TLS 服务器也可能中招，不一定要对外开服务。
- **这个 bug 其实 6 月就有人报过**：有用户 6 月 9 日在 Adoptium 报了崩溃，9 月有人给出复现，也有人向 OpenJDK 提了修复补丁，但补丁没合并就关了。直到 Calif 证明能远程利用，11 月 17 日 OpenJDK 才发修复。
- **VPS 要自己看 CPU**：云厂商同一种规格可能落在不同代的 CPU 上。我手上一台 AWS 的 AMD EPYC 虚拟机四个标志全有，系统自带的 Debian openjdk-21（21.0.13+9）用 Calif 公开的有界触发样例一跑就复现了越界写。

## 各发行版的修复包

下表是 2026-11-28 从 Debian 和 Ubuntu 的安全追踪页抄来的，之后可能还会更新，以官方页面为准。注意修复版都多了一位：`21.0.13.1`，不是 `21.0.13`。

| 发行版 | 修复的包版本 |
| --- | --- |
| Debian 12 bookworm | openjdk-17 17.0.21.1+2-1~deb12u1（DLA-4917-1） |
| Debian 13 trixie | openjdk-21 21.0.13.1+2-1~deb13u1（DSA-6639-1）；openjdk-25 25.0.5.1+2-1~deb13u1（DSA-6640-1） |
| Debian forky（testing） | 写这篇笔记时 openjdk-21、openjdk-25 还没修 |
| Ubuntu 22.04 / 24.04 / 26.04 / 26.10 | openjdk-17 17.0.21.1、openjdk-21 21.0.13.1、openjdk-25 25.0.5.1（包名后缀如 `~24.04.1`） |
| Ubuntu 20.04 / 18.04 | 有修复包，但要 Ubuntu Pro（ESM Apps）才装得到 |
| 上游和 Docker 镜像 | 17.0.21.1、21.0.13.1、25.0.5.1、27.0.1.1 及以上 |

## 怎么查

用配套脚本 [java4shell-check.sh](../scripts/README.md#java4shell-checksh)，只读，不装软件、不改配置、不重启服务：

```bash
# 本机：CPU 条件 + 找得到的每个 java + 正在跑的 Java 进程有没有带缓解参数
sudo ./java4shell-check.sh

# 再进每个正在跑的 Docker / Podman 容器里看 java 版本
sudo ./java4shell-check.sh -d
```

不想下脚本，手动查两步（示例）：

```bash
# 1. CPU：四个都出来才满足硬件条件，少一个就不会中
grep -m1 '^flags' /proc/cpuinfo | tr ' ' '\n' | grep -E '^(avx512f|avx512bw|avx512vbmi|bmi2)$'

# 2. 版本：看 java.runtime.version，要带 .1 的那一版
java -XshowSettings:properties -version 2>&1 | grep java.runtime.version
docker run --rm --entrypoint java <你的镜像> -version
```

## 怎么修

- **系统包装的 JDK**：`sudo apt update && sudo apt upgrade`，然后**重启所有 Java 服务**。正在跑的进程还是旧 JDK，不重启不算修好。
- **Docker 镜像**：修复的基础镜像不会改你已经构建好的镜像，也不会改正在跑的容器。要 `docker pull` 新镜像（自己构建的用 `docker build --pull`），再重建容器。钉死了版本号或 digest 的，要手动改到修复版。
  - Eclipse Temurin 的 Docker 镜像 11 月 20 日才更新。据 ComputingForGeeks 实测，17 和 21 的 arm64 版本当时还是旧 JDK，所以同一个标签在 x86 上是新的、在 ARM 上是旧的。ARM 上不会被利用，但扫描器会继续报警，从 Mac 上查镜像版本也会误以为没修。
  - 基于 Temurin 的二次镜像（比如 `maven:3-eclipse-temurin-21`）要等它们自己重建，别以为基础镜像修了就跟着修了。
- **暂时升不了的临时办法**：在 JVM 启动参数里加 `-XX:-UseBASE64Intrinsics`，关掉这段汇编，退回普通 Java 实现，解码结果一样，只是慢一点。Calif 还给了另一个办法 `-XX:UseAVX=2`（关掉 AVX-512），**只能在 x86-64 上用**，ARM 上的 JVM 不认这个参数，会直接起不来。
  - 放在哪：直接加在启动命令里，或者设环境变量 `JAVA_TOOL_OPTIONS=-XX:-UseBASE64Intrinsics`（JVM 自己会读，所有 java 进程都生效）。`JAVA_OPTS` 只有启动脚本认，不是 JVM 自己读的，要确认你的服务的启动脚本真的用了它。
  - 改完重启服务，升级到修复版以后把参数去掉。

## 我实测了什么

在一台 Debian 13、AMD EPYC（四个标志齐全）的虚拟机上：

- 系统自带 openjdk-21 21.0.13+9：Calif 公开的有界触发样例（越界写都落在一个 4096 字节数组内部，不会破坏别的东西）输出复现，数组外 62 个字节被改写。
- 同一个 JDK 加 `-XX:-UseBASE64Intrinsics`，或加 `-XX:UseAVX=2`：都不再复现。
- 修复版 21.0.13.1+2（trixie-security 的包）：不再复现。

## 适合谁

跑着 Jenkins、Keycloak、Jira、Confluence、Elasticsearch、Kafka、Minecraft 服务端或者任何 Java 程序的 x86 机器，尤其是 Intel 新至强、AMD Zen 4 及以后的云主机。纯 ARM 机器不会被利用，但也建议顺手升级，免得以后迁到 x86 上忘了。

## 注意

- 发行版有时把补丁打进去但不改上游版本号，脚本按版本号判断会误报，以发行版公告为准。
- 这次 OpenJDK 同一批还修了另外 10 个 CVE（有几个连 8 和 11 也在影响范围里），所以就算你的 CPU 不满足条件，也值得升级。
- 只写防御。Calif 说针对各产品的利用链暂时不公开，以后会放出来，到时候没修的机器风险更大。

## 来源

- Calif 原始公告和技术分析（2026-11-17）：https://calif.io/java4shell/
- OpenJDK 官方安全公告（2026-11-17，最后更新 11-23）：https://openjdk.org/groups/vulnerability/advisories/2026-11-17
- Debian 安全追踪：https://security-tracker.debian.org/tracker/CVE-2026-114938
- Ubuntu 安全追踪（最后更新 11-25）：https://ubuntu.com/security/CVE-2026-114938
- Quarkus 官方博客的缓解说明（最后更新 11-25）：https://quarkus.io/blog/java4shell
- ComputingForGeeks：Docker / Kubernetes 镜像修复实测（2026-11-21 更新）：https://computingforgeeks.com/patch-java4shell-docker-kubernetes/
- 最早的崩溃报告（Adoptium，2026-06-09）：https://github.com/adoptium/adoptium-support/issues/1480
