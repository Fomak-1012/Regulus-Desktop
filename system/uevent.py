"""监听内核电源变化。报文仅触发重新采样，电源策略始终读取实时设备状态。"""

import errno
import selectors
import socket
import time

NETLINK_KOBJECT_UEVENT = 15  # linux/netlink.h
KERNEL_GROUP = 1


def power_event(data, sender):
    """只接受内核多播的本机 AC 和 BAT0，丢弃用户态和其他设备的通知。"""
    if sender != (0, KERNEL_GROUP) or not data.endswith(b'\0'):
        return False
    header, *fields = data.split(b'\0')
    action, _, path = header.partition(b'@')
    return (action in (b'add', b'change', b'remove')
            and path.startswith(b'/devices/') and path.endswith((b'/power_supply/AC', b'/power_supply/BAT0'))
            and b'SUBSYSTEM=power_supply' in fields
            and b'ACTION=' + action in fields and b'DEVPATH=' + path in fields)


class PowerEvents:
    """主循环合并插拔的多条通知，保留最后一次变化，连续事件至多每秒采样一次。"""

    def __init__(self, selector, live):
        self.selector = selector
        self.sock = None
        self.due = float('inf')
        self.next_allowed = 0
        if live:
            try:
                self.sock = socket.socket(socket.AF_NETLINK, socket.SOCK_DGRAM, NETLINK_KOBJECT_UEVENT)
                self.sock.setblocking(False)
                self.sock.bind((0, KERNEL_GROUP))
                selector.register(self.sock, selectors.EVENT_READ)
            except OSError:
                self.close()  # 内核接口不可用时仍有原来的周期采样

    def receive(self):
        # 单轮限制收包数，让手势和快捷键仍能及时分发。
        for _ in range(32):
            try:
                data, _, flags, sender = self.sock.recvmsg(8192)
            except BlockingIOError:
                return
            except OSError as error:
                if error.errno != errno.ENOBUFS:
                    self.close()
                return
            if not flags & socket.MSG_TRUNC and power_event(data, sender):
                self.due = min(self.due, max(time.monotonic() + .15, self.next_allowed))

    def ready(self, now):
        if now < self.due:
            return False
        self.due = float('inf')
        self.next_allowed = now + 1
        return True

    def close(self):
        if self.sock is not None:
            try:
                self.selector.unregister(self.sock)
            except KeyError:
                pass  # 绑定或注册失败
            self.sock.close()
            self.sock = None
