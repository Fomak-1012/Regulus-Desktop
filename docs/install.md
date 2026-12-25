# 在 Ubuntu 上构建、试用与回退

[返回首页](../README.md) · [快捷键](usage.md) · [开发与测试](../CONTRIBUTING.md)

## 适用范围

目前按 Ubuntu Desktop 26.04 amd64 构建，保留 GDM 和原有 Ubuntu 桌面入口。开发机为 ThinkPad X1 Nano Gen 1。默认显示规则使用首选模式和自动缩放。若要指定内屏比例，请先核对实际输出名，再在 [Hyprland 配置](../config/hyprland.conf) 的通用规则前添加对应规则。例如参考机使用 `monitor = eDP-1,2160x1350@60,0x0,1.5`。

- 合成器插件依赖 Hyprland `0.53.3+ds-4` 的 ABI。Quickshell `v0.3.2` 使用 Qt `6.10.2` 及其私有头文件。版本检查不通过时先停止，避免把不同版本编译的插件混用。
- 参考机的电池、背光、蓝牙设备分别为 `BAT0`、`intel_backlight`、`hci0`。其他机型可能缺少对应读数或控制项，详见 [hardware.py](../system/hardware.py)。电源策略依赖 UPower 和 power-profiles-daemon，声音依赖 PipeWire 和 WirePlumber。
- 当前发现 hypridle 0.1.7 在缺少默认配置时可能启动即退出。**不要依赖自动锁屏和睡前锁屏**。隔离测试使用模拟认证，不代表真实密码或指纹可以解锁。请先在测试账户中保存工作、检查手动锁屏和解锁，再决定是否日常使用。
- 默认安装不编译或加载[可选内核模块](kernel.md)，也不改动引导项。

## 1. 核对系统依赖

进入解压或克隆后的源码根目录。建议放在本地磁盘，避免软链接、空格及特殊字符。系统需要保留 `ubuntu-session`。以下命令只预演依赖变化。

```sh
dpkg --print-architecture
apt-cache policy hyprland libqt6core6t64 libqt6quick6
xargs apt-get --simulate --no-remove --no-upgrade install < docs/ubuntu-packages.txt
```

逐项审阅[软件包清单](ubuntu-packages.txt)与预演结果。所列软件包含编译、桌面和图形测试依赖。管理员可通过系统包管理器补齐缺少的部分。如果发行版仓库已不提供对应版本，先核对锁文件和插件接口。不要关闭包校验或强制降级系统库。

## 2. 普通用户构建

以下项目命令都使用普通用户。先运行 `check` 核对登录入口、基础工具、Qt 版本与 Hyprland ABI。它不会检查全部开发头文件。若存在非本项目管理的 `~/.config/hypr/hyprland.conf`，检查会停止。保留原件，可换独立的测试账户试用。

```sh
./regulus check
./regulus rebuild
./tests/deploy
```

- [tools/build](../tools/build) 获取锁定提交的 Quickshell，校验并解包 [Ubuntu 组件](../tools/ubuntu.lock)，从本机 libime 词库生成 `shell/core/readings.js`。插件构建另用[开发包清单](../compositor/headers.lock)。输出主要在 `.build/`。着色器和单色 SVG 随仓库提供。构建会使用 NumPy、Cairo 和 Pillow 从 [tools/icons](../tools/icons) 绘制各尺寸的应用和文件图标。
- [workflow/office-build](../workflow/office-build) 也会下载和解包一套用户级 LibreOffice 到 `~/.local/opt/regulus-office/`，缓存位于 `~/.cache/regulus-office/`。已有系统 LibreOffice 时启动器优先使用系统版本。见[文档组件说明](workflow.md)。
- 第一次构建需要网络和数 GB 可用空间。锁定的旧包下架时，构建可能停止。已校验的缓存可以重用。
- 构建成功后会执行 `./regulus plan`，列出即将部署的文件。`./tests/deploy` 在临时 HOME 里演练安装、重复应用、保护已有文件和回退。以上步骤不会接管真实登录配置。

要查看界面，可在支持嵌套图形测试的机器运行 `./regulus preview`，截图写入 `.build/shots/`。相关条件见[参与开发](../CONTRIBUTING.md)。

## 3. 选择是否启用

先保存工作并查看计划。建议从原 Ubuntu 会话部署，正在运行的 Hyprland 可能自动重读配置。

```sh
./regulus plan
./regulus apply
./regulus doctor
```

登录界面选择普通 **Hyprland**。要回到 GNOME，选择 **Ubuntu**。保留源码目录供诊断和回退使用。

| 默认位置 | 作用 |
| --- | --- |
| `~/.config/hypr/hyprland.conf` | 指向受管理的版本目录 |
| `~/.config/gtk-{3,4}.0/gtk.css` | 仅在原位置为空时创建链接，目标位于会话运行目录 |
| `~/.local/share/regulus/releases/` | 按内容摘要存放版本 |
| `~/.local/state/regulus/` | 安装记录、备份、偏好及测试日志 |

## 4. 诊断与恢复

外壳无法启动时，可以先选 Ubuntu 登录，或通过 Ctrl + Alt + F3 进入文字终端。切换到保存源码的目录后执行以下命令。

```sh
./regulus doctor
./regulus rollback
```

`rollback` 回到上次应用之前。`./regulus reset` 沿备份链撤销全部受管理的登录入口。若入口被手动修改，回退会停止。先保存自己改动的内容，再决定是否运行 `./regulus repair` 备份并恢复受管理的入口。这些命令会保留个人文件、系统包、历史版本和独立办公组件。
