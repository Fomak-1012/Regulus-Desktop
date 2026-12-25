# 许可与来源

Regulus Desktop 原创代码、文档和美术素材使用 [MIT 许可证](LICENSE)。以下文件保留各自的声明和许可。

| 文件 | 来源与许可 |
| --- | --- |
| [regulus_frame.c](kernel/regulus_frame.c) | 可选的 Linux 内核模块，SPDX 标识为 `GPL-2.0-only`，见 [GPL v2 全文](kernel/COPYING) |
| [InterVariable.ttf](share/fonts/InterVariable.ttf) | [Inter](https://rsms.me/inter/) · The Inter Project Authors，字体使用 SIL OFL 1.1，保留[发行包声明](share/fonts/InterVariable-LICENSE.txt) |
| [frame.cpp](compositor/frame.cpp) 中的装饰定位 | 参考 [hyprbars](https://github.com/hyprwm/hyprland-plugins/tree/main/hyprbars)，© 2023 Hypr Development，[BSD-3-Clause](compositor/LICENSE.hyprbars) |
| [虚拟键盘](tests/virtual-keyboard-unstable-v1.xml) 与 [虚拟指针](tests/wlr-virtual-pointer-unstable-v1.xml) 协议 | Wayland 测试协议，分别保留 XML 中的作者、版权及 MIT 许可全文 |

## 本地构建的依赖

- [Quickshell](https://git.outfoxxed.me/quickshell/quickshell) 的版本和提交在 [tools/build](tools/build) 中固定。Hyprland 和 Qt 由系统提供。
- 拼音搜索用 [tools/pinyin](tools/pinyin) 从本机 [libime](https://github.com/fcitx/libime) 词库生成读音表。词库和生成表均未随源码分发。
- Ubuntu 软件包和开发头文件见 [桌面运行组件](tools/ubuntu.lock)、[插件头文件](compositor/headers.lock) 与 [LibreOffice 组件](workflow/office.lock)。这些锁文件只记录版本、来源或文件名及校验值。
- 源码仓库不附带上述依赖的安装包或本机编译的可执行程序。若另外打包发布构建结果，请逐项核对随包许可。应用名称及标识归各自权利人所有。

项目内的图标、壁纸和着色器可从[美术与字体](docs/art.md)所列的生成器和源码重建。
