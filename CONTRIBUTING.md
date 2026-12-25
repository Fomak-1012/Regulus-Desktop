# 参与开发

欢迎提交可复现的问题、硬件兼容性记录、界面改进和补丁。桌面主要使用简体中文，Issue 和 Pull Request 也可以使用英文。

## 本地检查

在 Git 工作区根目录运行以下两条命令。Linux、Bash、Git 和 Python 3.11 以上即可。检查使用模拟设备，无需安装 Hyprland。GitHub Actions 在推送与 Pull Request 时运行相同的检查。

```sh
./tests/source
/usr/bin/python3 -B -m unittest system.test_backend tests.test_uevent tests.test_hints
```

快捷键会同时核对合成器配置、QML 动作、菜单标注、设置页和[使用说明](docs/usage.md)。修改图标、壁纸或着色器时运行对应生成器，例如 `tools/assets shaders`。完整素材重建还需要 NumPy、Pillow 和 Cairo，见[素材说明](docs/art.md)。

## 桌面回归

完成[构建](docs/install.md)后，可按改动范围分别运行以下测试。

| 命令 | 检查范围 |
| --- | --- |
| `./tests/deploy` | 临时 HOME，核对安装、冲突保护、修复和回退 |
| `./tests/stage` | 隔离登录、重载、退出、插件降级 |
| `./tests/surface overview focus` | 概览、三指短滑和输入焦点 |
| `./gestures/test` | 合成手势和插件装卸 |
| `./tools/test --list` | 查看分组和分段 |
| `./regulus test` | 包括性能对照在内的完整桌面回归 |

图形测试由 `tools/lab` 建立临时 HOME、D-Bus 和嵌套 Wayland 显示，需要能访问 `/dev/dri/renderD128`。锁屏测试需要 Bubblewrap，认证数据在独立命名空间中模拟。测试会占用 CPU 和 GPU，性能对照宜单独运行。临时文件和日志留在本机。

## 提交前

- 说明现象、预期结果和最小复现步骤，附上 Ubuntu、Hyprland、Qt 的版本以及已运行的测试。触控板问题请注明手指数、方向和快慢。
- 界面变更可用 `./regulus preview` 生成合成示例。请检查截图中的窗口标题、路径和账户信息，避免上传私人桌面、剪贴板、原始日志或密钥。
- 将变更限制在相关模块内。调整依赖版本时同步更新锁文件、校验值、兼容性检查和说明。新增第三方素材时保留许可和出处。
