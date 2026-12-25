"""手势与窗口动画可短暂请求 CPU 唤醒延迟上限。模块缺席时走原路径。"""

import os
import time

PULSE = '/sys/kernel/regulus_frame/pulse_ms'
GESTURE = 180
WINDOW = 540  # 520 毫秒形变，另留一帧


def now():
    # 挂起期间也计时，恢复后丢弃尚未处理的旧手势。
    return time.clock_gettime(time.CLOCK_BOOTTIME)


def eligible(info):
    return (info.get('ac') is True and info.get('profile') == 'performance'
            and info.get('held') is False and info.get('degraded') == '')


def write_pulse(ms):
    fd = os.open(PULSE, os.O_WRONLY | os.O_NOFOLLOW | os.O_CLOEXEC)
    try:
        os.write(fd, f'{ms}\n'.encode('ascii'))
    finally:
        os.close(fd)


class FrameHints:
    """与电源操作共用串行队列，合成和输入线程不等待设备或 D-Bus。"""

    def __init__(self, backend, worker, locked):
        self.backend = backend
        self.worker = worker
        self.locked = locked
        self.enabled = False
        self.until = 0
        self.next_request = {GESTURE: 0, WINDOW: 0}

    def update(self, info):
        # 在常规设备采样时探测，允许登录后再加载或卸载模块。
        self.enabled = self.backend._live and eligible(info) and os.access(PULSE, os.W_OK)
        if not self.enabled:
            self.release()

    def request(self, window=False):
        if not self.enabled:
            return
        start = now()
        ms = WINDOW if window else GESTURE
        if start < self.next_request[ms]:
            return
        self.next_request[ms] = start + .09
        self.worker.submit(self._apply, ms, start, key=('frame', ms))

    def _apply(self, ms, start):
        if not self.enabled or now() - start > .08:
            return
        if not self.backend._ready() or not eligible(self.backend.device.power()) or self.locked():
            self.release()
            return
        if now() - start > .08:
            return
        try:
            write_pulse(ms)
            self.until = max(self.until, now() + ms / 1000)
        except OSError:
            # 拔电、冷却或模块已卸载时，保留原来的动画与手势。
            pass

    def release(self):
        if self.until > now():
            try:
                write_pulse(0)
            except OSError:
                pass  # 内核仍会独立超时
        self.until = 0
