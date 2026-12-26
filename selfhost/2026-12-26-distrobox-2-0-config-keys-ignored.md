# Distrobox 2.0（Go 重写版）升级前看一眼配置：文档示例里的好几个键，新版会悄悄忽略

- 日期：2026-12-26
- 分类：selfhost
- 来源：[Distrobox 2.0.0 发布说明](https://github.com/89luca89/distrobox/releases/tag/2.0.0)（2026-12-25）；2.0.0 的 [docs/README.md 配置一节](https://github.com/89luca89/distrobox/blob/2.0.0/docs/README.md)；2.0.0 源码 `pkg/config/config.go`
- 实测：是（box 上 Docker 环境，2.0.0 官方 amd64 二进制 + 1.8.2.5 旧版，见文末）

## 一句话

Distrobox 2.0.0 用 Go 重写成了一个单独的 `distrobox` 程序。发布说明说配置文件“和以前完全一样能用”，但实测不是：**`container_image_default`、`container_name_default`、`container_additional_volumes`、`skip_workdir` 这些写在官方文档示例里的键，2.0.0 读到了也不认，不报错，直接按默认值来**。另外配置文件改成按 INI 读，`$HOME`、`$(命令)`、`~` 都不再展开。升级前跑一遍检查脚本，把键名改掉。

## 2.0 改了什么

- 一个程序：`distrobox create`、`enter`、`assemble` 等都变成子命令；老的 `distrobox-create` 这类入口还在。
- 自动识别 Podman、Docker、podman-launcher。
- 老容器还能用，要换成新布局用 `distrobox migrate 名字` 或 `distrobox migrate --all`。
- **配置文件不再当 shell 执行**：以前 `~/.distroboxrc` 和 `distrobox.conf` 是被 source 的，可以写变量、命令、if、export。现在只按 `key=value` 读，值原样用。这一条 2.0.0 的文档里写了。

## 文档没写的坑：键名对不上

我对照了 2.0.0 源码里认的键（`pkg/config/config.go`），再用 `distrobox create --dry-run` 逐个验证：

| 旧写法（文档示例里还在用） | 2.0.0 | 怎么改 |
| --- | --- | --- |
| `container_image_default=` | **忽略**，镜像仍是默认的 fedora-toolbox | 改成 `container_image=` |
| `container_name_default=` | 忽略 | 改成 `container_name=` |
| `skip_workdir=` | 忽略 | 改成 `container_skip_workdir=` |
| `container_additional_volumes=` | 忽略，dry-run 里没有这个挂载 | 配置文件里没有对应项，改用 `distrobox create --volume`，或写进 assemble 清单 |
| `container_manager_additional_flags=`、`container_init_hook=`、`container_pre_init_hook=` | 配置文件里没有对应项 | 改用 `create` 的对应参数 |
| `container_user_custom_home="$HOME/xxx"` | **`$HOME` 原样传给容器管理器**，dry-run 里就是字面的 `$HOME/xxx` | 写绝对路径 |
| `PATH="$PATH:..."`、`export ...`、`if ...` | 不执行 | 在 shell 里 export，或用 `DBX_*` 环境变量 |

新版认的键是：`container_manager`、`sudo_program`（`distrobox_sudo_program` 也认）、`verbose`、`container_image`、`container_name`、`container_hostname`、`container_user_custom_home`、`container_home_prefix`、`container_always_pull`、`non_interactive`、`container_generate_entry`、`container_clean_path`、`container_skip_workdir`、`userns_nolimit`、`rm_home`。`DBX_*` 环境变量照旧有效。

最容易中招的是 `container_image_default`：很多人在 `~/.distroboxrc` 里用它把默认镜像换成 Debian 或 Ubuntu。升级后 `distrobox create -n xxx` 不加 `-i`，就会去拉 fedora-toolbox，不提示。

还有机器在用 1.x 的话，旧键先别删，新旧两行并存（2.0.0 会忽略旧键，见上表）。

## migrate 要注意

- `distrobox migrate` 会停掉容器，把它 commit 成一个新镜像（名字形如 `容器名:migrate-日期-时间`），再用新布局重建。所以**要留出和容器层一样大的空闲磁盘**，迁移完镜像也留着，确认没问题后可以手动删。
- v1 时用 `distrobox-export` 导出到宿主机的命令和桌面图标，迁移后要在容器里重新导出一遍。

## 检查脚本

[scripts/distrobox-v2-precheck.sh](../scripts/distrobox-v2-precheck.sh)：扫所有标准位置的配置文件（`/usr/share/distrobox/`、`/etc/distrobox/`、`~/.config/distrobox/distrobox.conf`、`~/.distroboxrc`，也可用 `-f` 指定），逐行指出 2.0.0 会忽略的键、不会展开的 `$变量` / `$(命令)` / `~`、不会执行的 shell 语句，能改名的给出新键名。加 `-c` 还会列出 Docker / Podman 里哪些 distrobox 容器还是 v1 布局、迁移要占多少磁盘。只读，不需要 root。用法见 [scripts/README.md](../scripts/README.md#distrobox-v2-prechecksh)。

```bash
./distrobox-v2-precheck.sh -c
```

## 实测记录（2026-12-26，box 上的 Docker 环境）

- 用 2.0.0 官方 amd64 二进制，在 `~/.distroboxrc` 里分别写不同的键，看 `create --dry-run` 生成的命令：
  - 什么都不写：镜像 `fedoraproject.org/fedora-toolbox:latest`
  - `container_image_default="...alpine:3.21"`：仍是 fedora-toolbox（被忽略）
  - `container_image="...alpine:3.21"`：alpine（生效）
  - 加 `container_additional_volumes="/opt/ex:/ex"`：命令里没有这个挂载（被忽略）
  - `container_user_custom_home="$HOME/dbxh"`：命令里是字面的 `$HOME/dbxh`；写绝对路径则正常
- 用 1.8.2.5（legacy 分支安装脚本）建了两个 v1 容器，再用 2.0.0 `migrate`：都成功换成 v2 布局，生成了 `:migrate-` 镜像。
- 检查脚本：没有配置文件、9 种错误写法混在一个文件里、全用新键名的正确配置、`-f` 指定文件、`-c` 时 v1 和 v2 容器混在一起、迁移完以后、指定的容器管理器不存在、错误参数，结论和退出码都对。第一版把 `container_name`、`container_skip_workdir` 误报成不认识的键（键名列表换行没处理），修好后重测通过。shellcheck 无告警。
- 测试用的容器、镜像、程序和配置文件都已删掉。

**没测到的**：Podman（box 上只有 Docker）、rootful 容器、arm64 版二进制、真的进入迁移后的容器长期使用、assemble 清单。
