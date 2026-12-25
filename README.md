# Regulus Desktop

**用三指上滑找窗口，用拼音找应用和文件。** Regulus 是一套为 Ubuntu 笔记本开发的中文 Wayland 桌面。Hyprland 负责窗口与合成，Quickshell 绘制顶栏、程序坞、概览和设置面板。

[安装与回退](docs/install.md) · [快捷键与手势](docs/usage.md) · [设计规范](docs/design.md) · [参与开发](CONTRIBUTING.md) · [English](README.en.md)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/shots/desktop-dark.jpg">
  <img alt="Regulus 深空桌面，带顶栏、文件管理器和程序坞" src="docs/shots/desktop-light.jpg">
</picture>

| [窗口概览](docs/shots/overview.jpg) | [控制中心](docs/shots/center-dark.jpg) |
| --- | --- |
| ![窗口概览](docs/shots/overview.jpg) | ![深色控制中心](docs/shots/center-dark.jpg) |
| **聚焦搜索** | **硬件面板** |
| ![搜索应用、窗口和文件](docs/shots/launcher-dark.jpg) | ![硬件面板与资源读数](docs/shots/panel-machine.jpg) |

截图来自隔离运行的桌面，文件、账户和设备数据均为示例。

## 在桌面上

- **三指上滑**展开概览，左右滑切换工作区。窗口拖到边或角落时会预览贴靠区域，收进程序坞后点图标即可还原。
- **Super + 空格**查应用、窗口、文件和设置，支持拼音全拼和首字母。在文件管理器中选中文件后按空格，可快速预览 PDF、图片和文本。
- **Super + C** 打开控制中心，调亮度、音量和供电模式。点顶栏的芯片图标可查看处理器、内存、温度和网络读数。
- **Super + 逗号**打开设置，切换日夜外观、调节程序坞，或开启减少动态效果。剪贴板历史默认关闭。

## 第一次运行

开发预览版。参考平台为 ThinkPad X1 Nano Gen 1 和 Ubuntu Desktop 26.04 amd64，目前要求 **Hyprland 0.53.3+ds-4 与 Qt 6.10.2**。其他版本需要重新验证插件接口。普通桌面使用发行版内核，可选模块独立构建。

> [!WARNING]
> 参考环境中发现 hypridle 可能在启动时退出。请勿依赖自动锁屏或睡前锁屏。真实账户的解锁流程尚未全面验证，建议先在测试账户试用并保留 Ubuntu 登录入口。

按[安装指南](docs/install.md)核对依赖后，在源码目录用普通用户运行以下命令。构建会下载锁定版本的依赖，最后预览变更。

```sh
./regulus check
./regulus rebuild
./tests/deploy
```

确认部署计划后再运行 `./regulus apply`，下次登录选择 **Hyprland**。如果已有自定义 Hyprland 配置，安装程序会停止。可用 `./regulus rollback` 恢复上一次应用前的登录配置。

## 源码导览

| 目录 | 负责的功能 |
| --- | --- |
| [shell](shell) · [look](look) | QML 外壳、应用样式、[图标与壁纸](docs/art.md) |
| [compositor](compositor) · [gestures](gestures) | [玻璃与窗口插件](docs/compositor.md)、[手势](docs/gestures.md)和[动效](docs/motion.md) |
| [bridge.py](bridge.py) · [system](system) | [外壳接口](docs/interface.md)、硬件采样、搜索、文件面板和截图 |
| [workflow](workflow) | [终端与文档](docs/workflow.md) |
| [config](config) · [session](session) · [regulus](regulus) | 登录入口、构建、备份、诊断和恢复 |
| [kernel](kernel) | [可选的 CPU 空闲延迟实验](docs/kernel.md) |
| [tools](tools) · [tests](tests) | 构建脚本、依赖锁、单元测试和隔离图形测试 |

## 许可

原创部分使用 [MIT](LICENSE)。可选内核模块为 GPL-2.0-only。字体、测试协议和上游参考代码保留原声明，详见[第三方许可与来源](THIRD_PARTY.md)。
