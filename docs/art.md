# 美术与字体

所有图形由脚本计算绘制，不含照片、第三方图标或系统截图，运行 `tools/assets` 可重新生成全部素材，也可以指定单项，例如 `tools/assets icons`。

彩色图标的 PNG 在构建时由 `tools/icons` 生成。生成器与主题清单保存在仓库中，各档 PNG 留在本机。

| 素材 | 位置 | 生成方式 |
| --- | --- | --- |
| 壁纸「深空」 | `shell/art/day.jpg` `night.jpg` | `tools/wallpaper`。清晨与夜空两版构图相同，只有渐变和一处微光。锁屏始终用夜空版 |
| 应用与文件图标 | `share/icons/Regulus` | `tools/icons`。每个图标在 1024 坐标中描述一次，16 至 512 各档分别渲染。16 与 24 两档减少层次并加粗笔画 |
| 单色符号 | `share/icons/Regulus/symbolic` | `look/symbols/build`，线条转为实心轮廓 |
| 候选窗底板 | `look/fcitx` | `look/fcitx/build` |
| 窗口按钮的符号 | `look/glyph` | 手写 SVG |

没有专门绘制图标的应用沿用自己的图标，放进统一的底板并对齐留白。完全找不到图标时使用通用应用图标。映射在 `shell/core/Apps.qml`。

界面字体为 [Inter](https://rsms.me/inter/) 可变字体，SIL OFL 许可，原文在 `share/fonts/InterVariable-LICENSE.txt`。汉字使用系统的 Noto Sans CJK SC，字重在 `look/fonts.conf` 中与 Inter 对齐。终端字体沿用原有的 JetBrainsMono Nerd Font。

[图标四档对照](shots/icons.jpg)
