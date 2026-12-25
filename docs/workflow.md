# 终端和文档

## 常用入口

| 新桌面操作 | 结果 |
| --- | --- |
| Super + Enter | 启动独立 Ghostty，沿用登录 Zsh 和终端配置 |
| Super + 反引号 | 在命名特殊工作区显示或收起快捷终端。收起后保留进程，主动退出后可重建 |
| Super + H、Super + K | 分别向左、向右切换窗口焦点 |
| Super + 空格 | 搜索应用、窗口、文件与系统设置 |

`workflow/run` 支持 `terminal`、`quick` 和办公文档入口。SSH、tmux 与 AI 工具由用户在自己的终端里直接使用，本项目不代为管理。

## 配置与边界

- 沿用现有的 Ghostty 和 Zsh 配置。参见 [Ghostty 集成说明](https://ghostty.org/docs/features/shell-integration)。
- 通过独立 class 和单实例开关区分终端，避免日常窗口被移走。规则见 `workflow/rules.conf`，语法与 [Hyprland 0.53 窗口规则](https://wiki.hypr.land/0.53.0/Configuring/Window-Rules/)一致。进程和窗口标识只在会话运行目录短暂保存，未持久化窗口标题或输入内容。
- “外观”中默认保留原配色。选“跟随主题”后，后续新窗口按明暗状态选用 Ghostty 自带的 Flexoki Light 或 TokyoNight，文字背景不透明度 98.5%。自动模式以本地 07:00 和 19:00 为界。正在运行的终端保持原状，避免触发重载。[Ghostty 配置说明](https://ghostty.org/docs/config/reference)列出主题和单实例选项。
- 所有应用使用原生 Wayland 输入，XWayland 应用使用 Fcitx 模块。Ghostty 的候选窗位置由玻璃插件校正，见[合成器插件](compositor.md)。[Fcitx Wayland 指南](https://www.fcitx-im.org/wiki/Using_Fcitx_5_on_Wayland)区分了这些路径。

## 私有办公组件

启动器通过 `workflow/run writer` 新建文档。`sheet`、`slides`、`draw` 分别进入表格、演示和绘图。用 `workflow/run document 路径` 打开已有文件，PDF 在 Draw 中以图形页形式编辑。若系统已有 LibreOffice，入口优先使用系统版本。

私有 LibreOffice 26.2.7.3 和中文语言文件位于 `~/.local/opt/regulus-office/26.2-99ad2131b6`。58 个 Ubuntu Resolute 官方仓库的新增依赖按签名索引取 SHA-256，完整版本与下载路径在 `workflow/office.lock`。只解包到用户目录，修复包内链接和注册表路径，未运行维护脚本、写系统目录、注册 MIME 关联或修改 GNOME。仅启动子进程时传入库搜索路径。个人首选项和恢复数据位于 `~/.local/share/regulus-office/profile`，缓存位于 `~/.cache/regulus-office`。源码不包含个人文件、Office 二进制、缓存和测试原始日志。

| 项目根目录命令 | 用途 |
| --- | --- |
| `workflow/office-build verify` | 只读核对版本标记和核心文件 |
| `workflow/office-build` | 用锁定版本、校验和与本地缓存重建。目标已存在时不覆盖 |
| `workflow/office-build disable` | 在关闭本套 Office 后将私有版本改名为同名加 .disabled，保留数据 |
| `workflow/office-build enable` | 从该副本恢复，目标存在时停止 |
| `workflow/test-office` | 在临时 HOME 和本地随机管道中执行真实 Office 读写 |
| `tests/flow` | 连贯的桌面流程，包括快捷终端、中文文稿与外壳重启 |

系统安全更新不受影响。解包版本不会通过系统 APT 自动更新。新版本须核对 Ubuntu 官方依赖及哈希、保留旧版，复测后再启用。若日后 Ubuntu 镜像移除旧包，仍可用本次保留的缓存重建。撤销桌面配置不会移除私有办公组件或个人数据。

## 隔离测试

使用临时 HOME、总线与合成器，内容为合成文本。可用 `tests/flow`、`tests/ime` 与 `workflow/test-office` 复现。

- **文档读写**　用 UNO 新建 PPTX、DOCX、XLSX、PDF，重新打开、编辑中文、另存，再从副本提取文字比对，四类均一致，原稿校验和不变。
- **窗口**　快捷终端三轮显隐保持同一进程，焦点归还，主动退出后可重建。外壳重启后窗口位置不变。

文档结果覆盖简单的合成页面，未验证复杂宏、特殊字体替换或第三方模板。
