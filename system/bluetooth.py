"""蓝牙设备列表与连接。只操作已配对的设备，配对需要确认配对码，由系统设置完成。"""

import copy
import re

from .hardware import BLUE, Bus, endpoint
from .module import Gio, GLib, Module, Refused

DEVICE = 'org.bluez.Device1'
KINDS = [('headset|headphone', 'headphones'), ('audio|speaker', 'speaker'), ('mouse', 'mouse'), ('keyboard', 'keyboard'),
         ('phone', 'phone'), ('computer', 'computer'), ('gaming|joystick', 'gamepad'), ('tablet|pen', 'tablet'), ('watch', 'watch')]
FAULTS = [('profile-unavailable|NotAvailable', '设备没有可用的服务，请确认它已开机并处于可连接状态'),
          ('page-timeout|Host is down|timeout|Timeout|NoReply', '设备没有回应，请确认它已开机并在附近'),
          ('Authentication|refused', '设备拒绝了连接，请在系统设置中重新配对'),
          ('InProgress|busy', '设备正忙，请稍后再试')]


def kind_of(icon):
    return next((kind for pattern, kind in KINDS if re.search(pattern, icon or '')), 'other')


def explain(text):
    return next((reason for pattern, reason in FAULTS if re.search(pattern, text or '')), '请稍后再试或在系统设置中查看')


def parse(objects, pending=()):
    """pending 为本机刚发起、尚未返回的操作。"""
    adapter = next((i['org.bluez.Adapter1'] for i in objects.values() if 'org.bluez.Adapter1' in i), None)
    if not adapter:
        return dict(state='unavailable', scanning=False, list=[])
    if not adapter.get('Powered'):
        return dict(state='off', scanning=False, list=[])
    rows = []
    for path, item in objects.items():
        info = item.get(DEVICE)
        # 没有名称的广播设备数量多且无法辨认，不列出。
        if not info or not (info.get('Paired') or info.get('Name')):
            continue
        level = item.get('org.bluez.Battery1', {}).get('Percentage')
        rows.append(dict(id=path, name=info.get('Alias') or info.get('Name') or '未命名设备',
                         kind=kind_of(info.get('Icon')), paired=bool(info.get('Paired')),
                         battery=int(level) if level is not None else None,
                         state=dict(pending).get(path) or ('connected' if info.get('Connected') else '')))
    rows.sort(key=lambda r: (not r['paired'], r['state'] == '', r['name']))
    return dict(state='on', scanning=bool(adapter.get('Discovering')), list=rows)


class System(Bus):
    def read(self, pending=()):
        return parse(self._call((BLUE[0], '/', 'org.freedesktop.DBus.ObjectManager'), 'GetManagedObjects', '()')[0], pending)


class Simulation:
    def __init__(self):
        def row(name, kind, battery, paired=True, state=''):
            return dict(id='/sim/' + kind, name=name, kind=kind, paired=paired, battery=battery, state=state)
        self.data = dict(state='on', scanning=False, list=[
            row('示例耳机', 'headphones', 86, state='connected'), row('示例鼠标', 'mouse', 54),
            row('示例键盘', 'keyboard', None), row('示例投影遥控器', 'other', None, paired=False)])
        self.fail = False
        self.writes = []

    def read(self, pending=()):
        data = copy.deepcopy(self.data)
        if data['state'] != 'on':
            data['list'] = []
        for row in data['list']:
            row['state'] = dict(pending).get(row['id']) or row['state']
        return data


class Bluetooth(Module):
    name = 'devices'
    panel = 'bluetooth'
    actions = ('bluetooth.connect', 'bluetooth.disconnect')
    trouble = '蓝牙不可用，请检查蓝牙适配器和 BlueZ'

    def __init__(self, hub):
        super().__init__(hub)
        self.system = Simulation() if hub.test else System()
        self.pending = {}
        self._signal = None

    def request(self, key, value):
        self.worker.submit(self.handle, key, value, key=f'{key} {value}')

    def read(self):
        try:
            return self.system.read(self.pending)
        except Exception:
            if self.hub.test:
                raise
            return dict(state='unavailable', scanning=False, list=[])

    def opened(self):
        self.refresh()
        if not self.hub.test and not self._signal and self.watched:
            bus = self.system.connection()
            self._signal = self.hub.loop.call(bus.signal_subscribe, BLUE[0], None, None, None, None,
                                              Gio.DBusSignalFlags.NONE, lambda *_: self.nudge(.3))

    def closed(self):
        super().closed()
        if self._signal:
            self.hub.loop.call(self.system.connection().signal_unsubscribe, self._signal)
            self._signal = None

    def handle(self, key, value):
        joining = key == 'bluetooth.connect'
        row = next((r for r in self.read()['list'] if r['id'] == value), None)
        if not row:
            raise Refused('这个蓝牙设备已不可用')
        if value in self.pending or (row['state'] == 'connected') == joining:
            return
        if not row['paired']:
            raise Refused(f'“{row["name"]}”尚未配对，请在系统设置的蓝牙中完成配对')
        self.hub.permit()
        self.pending[value] = 'connecting' if joining else 'disconnecting'
        self.refresh()
        if self.hub.test:
            self.system.writes.append((key, value))
            self.worker.submit(self._finished, value, row['name'], joining, '示例 page-timeout' if self.system.fail else '',
                               delay=.4)
            return
        # 连接可能持续二十余秒，异步等待，期间面板仍可刷新。
        self.hub.loop.call(self._begin, endpoint(BLUE[0], value, DEVICE), 'Connect' if joining else 'Disconnect',
                           value, row['name'], joining)

    def _begin(self, target, method, path, name, joining):
        def done(bus, result):
            error = ''
            try:
                bus.call_finish(result)
            except GLib.Error as fault:
                error = fault.message or '超时'
            self.worker.submit(self._finished, path, name, joining, error)

        self.system.connection().call(*target, method, None, None, Gio.DBusCallFlags.NO_AUTO_START, 30000, None, done)

    def _finished(self, path, name, joining, error):
        self.pending.pop(path, None)
        if self.hub.test and not error:
            for row in self.system.data['list']:
                if row['id'] == path:
                    row['state'] = 'connected' if joining else ''
        if error:
            self.hub.post(message=f'未能{"连接" if joining else "断开"}“{name}”，{explain(error)}')
        self.refresh()

    def simulate(self, value):
        self.system.fail = value.pop('fail', self.system.fail)
        self.system.data.update(value)
        self.nudge(0)
