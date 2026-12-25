"""无线网络列表与连接。只加入已保存或开放的网络，从不读取或收集密码。"""

import copy
import time

from .hardware import ERRORS, NM, Bus, endpoint
from .module import Gio, Module, Refused

DEVICE = NM[0] + '.Device'
WIFI = DEVICE + '.Wireless'
POINT = NM[0] + '.AccessPoint'
SETTINGS = endpoint(NM[0], '/org/freedesktop/NetworkManager/Settings', NM[0] + '.Settings')
ACTIVE = NM[0] + '.Connection.Active'
OWE = 0x800 | 0x1000
# NetworkManager 设备失败原因，只翻译与加入无线网络有关的几项。
REASONS = {7: '需要密码，请在系统设置中加入', 8: '网络拒绝了连接', 9: '密码验证未通过', 10: '验证超时',
           11: '验证超时', 5: '未取得网络地址', 15: '未取得网络地址', 16: '未取得网络地址', 17: '未取得网络地址',
           53: '信号中断或已超出范围'}


def title(ssid):
    """网络名称是任意字节，常见为 UTF-8，部分旧路由使用 GBK。"""
    raw = bytes(ssid)
    for code in ('utf-8', 'gb18030'):
        try:
            return raw.decode(code)
        except UnicodeDecodeError:
            continue
    return raw.decode('latin-1')


def secured(point):
    if point.get('Flags', 0) & 1 or point.get('WpaFlags', 0):
        return True
    return bool(point.get('RsnFlags', 0) & ~OWE & 0xffff00) or (
        bool(point.get('RsnFlags', 0)) and not point['RsnFlags'] & OWE)


def merge(points, saved, active, state):
    """同名接入点合并为一行，信号取最强者。隐藏网络不列出。"""
    rows = {}
    for path, point in points.items():
        raw = bytes(point.get('Ssid', b''))
        if not raw.strip(b'\0'):
            continue
        lock = secured(point)
        key = raw.hex() + ('s' if lock else 'o')
        row = rows.setdefault(key, dict(id=key, ssid=title(raw), strength=0, secure=lock,
                                        known=raw in saved, state='', _path=path))
        if point.get('Strength', 0) >= row['strength']:
            row.update(strength=int(point['Strength']), _path=path)
        if path == active and state:
            row['state'] = state
    return sorted(rows.values(), key=lambda r: (not r['state'], not r['known'], -r['strength'], r['ssid']))


class System(Bus):
    def __init__(self):
        super().__init__()
        self.rows = []
        self.device = None

    def read(self):
        try:
            root = self._all(NM)
        except ERRORS:
            return dict(state='unavailable', ssid='', strength=0, wired=False, vpn=False, list=[])
        wireless = wired = None
        for path in root['Devices']:
            info = self._all(endpoint(NM[0], path, DEVICE))
            if info['DeviceType'] == 2 and not wireless:
                wireless = path, info
            elif info['DeviceType'] == 1 and info['State'] == 100:
                wired = path
        vpn = False
        for path in root['ActiveConnections']:
            try:
                info = self._all(endpoint(NM[0], path, ACTIVE))
                vpn |= (info['Vpn'] or info['Type'] in ('vpn', 'wireguard')) and info['State'] == 2
            except ERRORS:
                continue  # 读取期间刚好断开
        result = dict(state='unavailable', ssid='', strength=0, wired=bool(wired), vpn=bool(vpn), list=[])
        self.rows, self.device = [], None
        if not wireless or not root['WirelessHardwareEnabled']:
            return result
        if not root['WirelessEnabled']:
            return {**result, 'state': 'off'}
        self.device, info = wireless
        state = 'connected' if info['State'] == 100 else 'connecting' if 40 <= info['State'] < 100 else ''
        radio = self._all(endpoint(NM[0], self.device, WIFI))
        points = {}
        for path in radio['AccessPoints']:
            try:
                points[path] = self._all(endpoint(NM[0], path, POINT))
            except ERRORS:
                continue
        self.rows = merge(points, self.saved(), radio['ActiveAccessPoint'], state)
        current = next((r for r in self.rows if r['state']), None)
        return {**result, 'state': state or 'disconnected',
                'ssid': current['ssid'] if current else '', 'strength': current['strength'] if current else 0,
                'list': [{k: v for k, v in r.items() if k[0] != '_'} for r in self.rows]}

    def saved(self):
        """已保存网络的名称与配置路径。GetSettings 不包含密码。"""
        found = {}
        for path in self._call(SETTINGS, 'ListConnections', '()')[0]:
            try:
                item = self._call(endpoint(NM[0], path, SETTINGS[2] + '.Connection'), 'GetSettings', '()')[0]
            except ERRORS:
                continue
            if item['connection'].get('type') == '802-11-wireless':
                found[bytes(item['802-11-wireless']['ssid'])] = path
        return found

    def connect(self, row):
        raw = bytes.fromhex(row['id'][:-1])
        self._allowed(NM[0] + '.network-control')
        if row['known']:
            self._call(NM, 'ActivateConnection', '(ooo)', self.saved()[raw], self.device, row['_path'])
        else:
            self._call(NM, 'AddAndActivateConnection', '(a{sa{sv}}oo)', {}, self.device, row['_path'])

    def scan(self):
        if self.device:
            self._allowed(NM[0] + '.wifi.scan')
            self._call(endpoint(NM[0], self.device, WIFI), 'RequestScan', '(a{sv})', {})


class Simulation:
    def __init__(self):
        def row(name, strength, secure, known, state=''):
            return dict(id=name.encode().hex() + ('s' if secure else 'o'), ssid=name, strength=strength,
                        secure=secure, known=known, state=state)
        self.data = dict(state='connected', ssid='示例实验室', strength=82, wired=False, vpn=False,
                         list=[row('示例实验室', 82, True, True, 'connected'), row('示例校园网', 71, True, True),
                               row('示例访客网络', 64, False, False), row('示例会议室', 48, True, False),
                               row('示例手机热点', 33, True, True)])
        self.rows = self.data['list']
        self.fail = False
        self.writes = []

    def read(self):
        self.rows = self.data['list'] if self.data['state'] not in ('off', 'unavailable') else []
        self.rows.sort(key=lambda r: (not r['state'], not r['known'], -r['strength'], r['ssid']))
        return copy.deepcopy({**self.data, 'list': self.rows})

    def connect(self, row):
        self.writes.append(row['ssid'])
        self.data.update(state='connecting', ssid=row['ssid'], strength=row['strength'])
        for item in self.data['list']:
            item['state'] = 'connecting' if item['id'] == row['id'] else ''

    def settle(self):
        """测试中代替真实的连接结果。"""
        good = not self.fail
        for item in self.data['list']:
            if item['state'] == 'connecting':
                item.update(state='connected' if good else '', known=item['known'] or good)
        self.data.update(state='connected' if good else 'disconnected')
        if not good:
            self.data.update(ssid='', strength=0)
        return '' if good else REASONS[9]

    def scan(self):
        pass


class Network(Module):
    name = panel = 'network'
    actions = ('network.connect', 'network.scan')
    trouble = '无法读取网络状态，请检查 NetworkManager'

    def __init__(self, hub):
        super().__init__(hub)
        self.system = Simulation() if hub.test else System()
        self._signal = None
        self._wanted = None

    def read(self):
        return self.system.read()

    def opened(self):
        self.refresh()
        if self.hub.test:
            return
        if not self._signal and self.watched:
            bus = self.system.connection()
            self._signal = self.hub.loop.call(bus.signal_subscribe, NM[0], None, None, None, None,
                                              Gio.DBusSignalFlags.NONE, self._changed)
        try:
            self.hub.permit()
            self.system.scan()
        except ERRORS:
            pass  # 只读场合或刚扫描过，沿用现有列表

    def closed(self):
        super().closed()
        if self._signal:
            self.hub.loop.call(self.system.connection().signal_unsubscribe, self._signal)
            self._signal = None

    def _changed(self, bus, sender, path, interface, member, args):
        if interface == DEVICE and member == 'StateChanged':
            new, _, reason = args.unpack()
            if new == 120 and self._wanted:
                name, self._wanted = self._wanted, None
                self.hub.post(message=f'未能加入“{name}”，{REASONS.get(reason, "请检查信号和网络设置")}')
            elif new == 100:
                self._wanted = None
            self.nudge(.1)
        else:
            self.nudge(.8)

    def handle(self, key, value):
        self.system.read()
        if key == 'network.scan':
            self.hub.permit()
            self.system.scan()
            self.nudge(1.5)
            return
        row = next((r for r in self.system.rows if r['id'] == value), None)
        if not row:
            raise Refused('这个网络已不在范围内')
        if row['state']:
            return
        if row['secure'] and not row['known']:
            raise Refused(f'“{row["ssid"]}”需要密码，请在系统设置的无线局域网中加入')
        self.hub.permit()
        self._wanted = row['ssid']
        self.system.connect(row)
        self.refresh()
        if self.hub.test:
            self.worker.submit(self._settle, key='settle', delay=.5)

    def _settle(self):
        error = self.system.settle()
        if error:
            self.hub.post(message=f'未能加入“{self._wanted}”，{error}')
        self._wanted = None
        self.refresh()
        self.hub.sample()

    def simulate(self, value):
        self.system.fail = value.pop('fail', self.system.fail)
        self.system.data.update(value)
        self.nudge(0)
