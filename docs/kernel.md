# X1 Nano 的 Regulus 内核适配

电源通知可直接使用 Ubuntu 原有内核。窗口与手势的延迟控制需要额外加载 `regulus_frame.ko`。两条路径互相独立，缺少模块时桌面仍可登录。普通的 `regulus apply` 只更新桌面，不加载内核代码。

## 电源变化

[桥接](../bridge.py)在正式会话内把 [Netlink 套接字](../system/uevent.py) 接入已有事件循环。只接受内核多播的 AC 和 BAT0 新增、移除和变化通知。报文不携带控制指令。后端重新读取设备和电源服务，沿用现有的手动档位、20% / 25% 回差和 75%–80% 充电保护。

首批事件合并 150 毫秒，连续事件每秒最多增加一次采样，每轮最多处理 32 条报文。这个时间是合并等待时间，显示更新还要等设备服务完成。系统拒绝监听、丢包或通知中断时仍有原来的 10 秒轮询。测试与只读会话不监听。

## 手势和窗口动效

测试机 X1 Nano 上 8 个逻辑 CPU 的 `intel_idle` 在 sysfs 中都报告 C1、C2、C3 退出延迟分别为 1、253、1048 微秒。最深一档在采样时已启用且有使用记录。按 [Linux CPUIdle 文档](https://docs.kernel.org/admin-guide/pm/cpuidle.html)和 [PM QoS 接口](https://docs.kernel.org/power/pm_qos_interface.html)，[模块](../kernel/regulus_frame.c)在短时交互中请求 **500 微秒的全局 CPU 空闲退出延迟上限**，让 C2 仍可用。与其他请求并存时以最严格的限制为准。

这个值是内核选择空闲状态时的约束，无法保证 500 微秒内完成输入或渲染。限制期间整机功耗和温度可能增加。模块不固定 CPU 频率，不改调度优先级，不访问键盘、触控设备或屏幕内容。

| 操作 | 请求 |
| --- | --- |
| 三指或四指开始滑动、继续移动 | 180 毫秒，桥接每 90 毫秒至多续一次 |
| 窗口收起或还原 | 540 毫秒，覆盖 520 毫秒形变和约一帧余量。独立限频 |
| 开启减少动态效果、退出桥接或采样发现不再适用 | 撤销未到期的请求 |
| AC 状态变化、系统准备挂起、卸载模块 | 内核撤销自己的请求。恢复和重新插电均需新的交互 |

[桌面端](../system/frame.py)只在本机活动的 Regulus 会话、插电、性能档、无性能限制且无应用持有档位时申请。使用现有后台队列，处理前后检查事件年龄，超过 80 毫秒丢弃。写入前检查锁屏和减少动态效果。锁屏后不再续期，来不及撤销的请求由内核超时回收。

内核接口为 `/sys/kernel/regulus_frame/pulse_ms`，权限 0600，加载时指定桌面 UID。读取返回剩余毫秒，写入只接受 0、180、540。内核核对写入者有效 UID，独立检查交流供电，非零请求同类最小间隔 60 毫秒。重叠时保留较晚的截止时间，连续请求最多安排到首个请求后 1200 毫秒，空闲满 250 毫秒才重置预算。定时工作可能因系统负载延后执行。未加载模块时没有这个接口。

**权限范围**　同一 UID 下的其他程序也可使用这个接口。性能档和活动会话由桌面端判断，内核只约束身份、供电、挂起和时限。请在可信的单用户环境中试用。

## 构建、检查与回退

在项目根目录以普通用户运行。模块走 [Kbuild 外部模块流程](https://docs.kernel.org/kbuild/modules.html)，每次内核升级后要按新版头文件重建和复测。

```sh
make -C kernel
kernel/plan
python3 -B -m unittest system.test_backend tests.test_uevent tests.test_hints
make -C kernel test
```

- 输出位于 `.build/kernel/$(uname -r)/regulus_frame.ko`。`kernel/plan` 只读显示版本、摘要、签名、锁定模式和加载状态。
- 虚拟机使用静态 BusyBox、cpio、zstd、QEMU TCG、本机同版本的内核镜像和 `test_power`。默认不联网。若缺少 QEMU，可用 `kernel/vm-test --prepare` 将工具从本机配置的可信 Ubuntu 包源下载并解包到 `.build/kernel-vm/`，不会安装系统软件。若 `/boot` 中的镜像不可读，需要本机 APT 缓存中同版本、可按 Ubuntu 软件索引核验的 `linux-image-$(uname -r)` 包。测试用电源驱动只进入无盘、断网的虚拟机。
- 参考平台启用了 [Ubuntu Secure Boot](https://documentation.ubuntu.com/security/security-features/platform-protections/secure-boot/)，锁定模式为 `integrity`。本地编译的模块默认未签名。若要在主机试用，由管理员先审阅源码、在受保护的目录核对模块摘要，并用本机内核已信任的模块签名证书为副本签名。没有可用的受信任证书时，保留 Ubuntu 原策略即可。无需关闭安全启动。
- 桌面用户执行 `kernel/plan 已签名副本的路径`，核对目标内核、摘要、UID 和打印出的命令。签名者字段不能证明受信任，最终由内核检查。管理员可按预览临时加载，下一次设备采样即可发现模块。没有写入启动项、自动加载规则或 DKMS 配置。
- **撤销模块**由管理员执行 `/usr/sbin/rmmod regulus_frame`，无需重启。**撤销桌面更新**用 `./regulus rollback` 回到上次部署前的用户配置。两项操作各自独立。

## 已验证的范围

2026-12-25，Ubuntu 26.04.1，`7.0.0-56-generic`。同版头文件构建及 vermagic 核对通过。缺少带调试信息的 vmlinux 和 pahole，Kbuild 跳过 BTF。无盘虚拟机实际装载并卸载模块，使用 `/dev/cpu_dma_latency` 核对全局上限，包含更严格的 100 微秒请求并存时的行为。七组检查见[来宾测试](../kernel/guest.sh)。主机只验证了 Netlink 绑定，未触发真实插拔或挂起。

隔离 Hyprland 会话中使用合成数据记录到 2 次窗口和 19 次手势开始、移动通知。开启减少动态效果后重复操作无新增通知。此处观测桥接入口，内核写入另由虚拟机验证。主机端还没有带模块的物理屏幕帧时间、耗电或温度对照数据。
