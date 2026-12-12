# orjson 出了没人修的严重漏洞：Home Assistant 先升 2026.12.2，自己的 Python 服务换成 meteorjson

- 日期：2026-12-12
- 主题：security
- 来源：
  - Trail of Bits 公告（与 OpenAI 合写，2026-12-10）：https://blog.trailofbits.com/2026/12/10/unpatched-critical-vulnerabilities-in-orjson/
  - CERT/CC VU#691395（2026-12-08 公开，12-10 更新）：https://kb.cert.org/vuls/id/691395
  - Debian 安全追踪 CVE-2026-111182：https://security-tracker.debian.org/tracker/CVE-2026-111182
  - Home Assistant 官方博客（2026-12-11）：https://www.home-assistant.io/blog/2026/12/11/critical-security-update-in-home-assistant-2026-12-2/
  - meteorjson：https://github.com/trailofbits/meteorjson
- 实测情况：在 Debian 13 上复现了公告里公开的“撞键”样例，对比了 meteorjson 和兼容层；配套脚本实测过，见文末。堆越界写那两个没有复现。

## 一句话

orjson 是很多 Python 服务用来提速 JSON 的库（公告说每天下载约 800 万次，直接依赖它的包约 3000 个）。这次的漏洞能让攻击者执行代码，或者改掉程序读到的 JSON 内容，**而且上游没有修复版**：作者一直没回应，中间还发了两个没修这些问题的新版本。等升级没用，只能换库。

## 是什么问题

- **序列化时堆越界写（CVE-2026-120505、CVE-2026-120506）**：`orjson.dumps()` 处理嵌套很深的数组、或 NumPy float64 数组时，会写到分配的内存外面。轻则崩溃，重则被执行代码。前提是攻击者能影响传给 `dumps()` 的数据。
- **反序列化时“撞键”（CVE-2026-111182）**：`orjson.loads()` 把 JSON 对象的键名按 64 位哈希缓存起来，哈希一样就直接拿缓存，不再比较键名本身。攻击者可以挑一个哈希撞上 `admin` 的键名，程序就会把它读成 `admin`。这个缓存在同一个进程里一直存在，所以别的用户前一个请求里的键名，也会影响后面的请求。公告里用它伪造了一个有效的管理员 JWT。

## 哪些版本会中

- Trail of Bits：最新的 3.13.0、整个 3.12 和 3.11 系列、往前至少到 3.10.6（2024 年 7 月）都受影响，更老的也可能有问题，**别靠降级躲**。
- CVE-2026-111182 写的范围是 2.0.10 到 3.13.0。
- 发行版：Debian 安全追踪里 trixie（Debian 13）的 3.10.7-2、forky/sid 的 3.13.0-1 都标着 vulnerable，还没有修复包。

注意 orjson 常常不是你自己装的，而是别的包顺带装进来的（公告说间接依赖它的包约 1.7 万个）。所以要按“环境里有没有”来查，而不是“我有没有写 import orjson”。

## 自建服务里最要紧的：Home Assistant 一家

Home Assistant 官方 12 月 11 日发文：它用 orjson 处理 JSON，已经发了 **2026.12.2**，用 meteorjson 替换了 orjson，要求马上升级。官方说目前没有发现任何实例被利用。

- **Home Assistant OS**：没看到更新就去 设置 > 右上角 ⋮ > 检查更新，Core 2026.12.2 就会出来，同时会自动装 Supervisor 2026.12.2。
- **Docker 部署（Container）**：把镜像升到 2026.12.2，重建容器。
- **远程访问被停了**：Nabu Casa 作为预防，已经停掉 2026.12.1 及更老版本的 Home Assistant Link（原 Home Assistant Cloud）远程访问，升到 2026.12.2 就恢复。人不在家、远程连不上时，可以在 Nabu Casa 账号页临时重新打开，开了就马上升级。
- **同一家的其他项目**：Music Assistant（2.10.16）和 ESPHome（2026.11.3）也发了同样的紧急更新，用到了也要升。

## 自己的 Python 服务怎么办

按 Trail of Bits 的建议，从好到凑合：

1. **换成标准库 `json` 或 `jiter`**，性能和接口够用就这么换。orjson 大约比标准库快 10 倍，还自带 NumPy 支持，所以不是所有人都能直接换。
2. **换不了就先换 meteorjson**：这是 Trail of Bits 的临时分支，接口和 orjson 3.13 一样，只改了这几个漏洞。他们承诺维护到 **2027 年 5 月 31 日**，所以这只是过渡，还是要计划换库。
   - 代码里 `import orjson` 改成 `import meteorjson as orjson`，`from orjson import` 改成 `from meteorjson import`；公告里给了批量替换的 sed 命令，换完要人工看一遍并跑测试。
   - 依赖里把 `orjson` 换成 `meteorjson`（uv：`uv add meteorjson && uv remove orjson`）。
3. **第三方包还依赖 orjson**：先查是谁在依赖它（`pip show orjson` 看 `Required-by`，或 `uv tree --frozen --invert --package orjson`），有新版不再依赖 orjson 就升。没有的话，装兼容层 `pip install 'meteorjson[orjson]'`，它会把所有 `import orjson` 转到 meteorjson。
   - 兼容层不会删掉原来的 orjson 包，而且 orjson 在钩子生效前已经被载入、或者有别的 import 钩子干扰时会失效。所以装完要确认进程里实际载入的是哪个，脚本会查。
4. **一时什么都换不了**：CERT/CC 的临时办法是限制传给 `dumps()` 的数据嵌套层数（少于 200 层）、用 NumPy 序列化时先检查数组、最小权限运行。但这挡不住“撞键”那个问题。

不管哪种，**换完都要重启用到它的服务**，容器要拉新镜像重建。已经跑着的 Python 进程内存里还是旧的 orjson。

## 我实测了什么

在 Debian 13（Python 3.13）上用公告里公开的“撞键”样例（先 `loads` 一次 `{"admin":false}`，再 `loads` 一个无关键名）：

- **orjson 3.13.0**：第二次解析结果变成 `{'admin': True}`，复现。
- **meteorjson 3.13.0**：结果是原来的键名，没有被改。
- **orjson + `meteorjson[orjson]` 兼容层装在同一个环境**：代码不改、仍然 `import orjson`，结果也正常，进程里实际载入的是 meteorjson 的模块。
- 顺带发现：当天 PyPI 上新版 `langsmith` 的依赖已经从 orjson 换成了 `meteorjson>=3.13.0`。依赖链上的包会陆续这样换，升级上游包也是一条路。

堆越界写那两个漏洞没有复现，也不写利用方法。

## 怎么查自己的机器

用配套脚本 [`scripts/orjson-check.sh`](../scripts/README.md#orjson-checksh)：它会找出磁盘上每一份 orjson（系统包、pip、venv、pipx、uv 都算）和是谁依赖它、同一环境有没有装兼容层、哪些正在跑的进程已经把 orjson 载进内存；加 `-d` 还会进 Docker / Podman 容器里找。只看不改。

```sh
sudo ./orjson-check.sh -d
```

也可以手动快速看一眼（只看当前环境）：

```sh
python3 -m pip show orjson        # 有输出就是装着，Required-by 是谁带进来的
dpkg -l python3-orjson 2>/dev/null | tail -1   # Debian / Ubuntu 系统包
```

## 改错了会怎样

- 批量 sed 替换 import 可能顺手改到多行字符串里的文字；别名导入、一行导入多个模块的写法要手工改。先在 Git 里提交一版，改完看 diff、跑测试。
- 兼容层失效时不会报错，程序照常用旧 orjson。装完重启服务后用脚本确认进程里没有 orjson。
- Home Assistant 不要自己去容器里换库，直接升官方版本。
