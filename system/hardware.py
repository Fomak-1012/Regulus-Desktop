"""X1 Nano 的只读采样和无交互写操作。D-Bus 只访问正在运行的服务。"""

import os
import re
import subprocess
from pathlib import Path

try:
    from gi.repository import Gio, GLib
except ImportError:
    Gio = GLib = None


def endpoint(service, path=None, interface=None):
    return service, path or '/' + service.replace('.', '/'), interface or service


PPD = endpoint('org.freedesktop.UPower.PowerProfiles')
NM = endpoint('org.freedesktop.NetworkManager')
BLUE = endpoint('org.bluez', '/org/bluez/hci0', 'org.bluez.Adapter1')
BATT = endpoint('org.freedesktop.UPower', '/org/freedesktop/UPower/devices/battery_BAT0',
                'org.freedesktop.UPower.Device')
LOGIN = endpoint('org.freedesktop.login1', '/org/freedesktop/login1/session/auto',
                 'org.freedesktop.login1.Session')
AUTH = endpoint('org.freedesktop.PolicyKit1', '/org/freedesktop/PolicyKit1/Authority',
                'org.freedesktop.PolicyKit1.Authority')
POWER = Path('/sys/class/power_supply')
LIGHT = Path('/sys/class/backlight/intel_backlight')
PROPS = 'org.freedesktop.DBus.Properties'
SINK = '@DEFAULT_AUDIO_SINK@'
SOURCE = '@DEFAULT_AUDIO_SOURCE@'
ERRORS = (OSError, ValueError, subprocess.SubprocessError, RuntimeError)
if GLib:
    ERRORS += (GLib.Error,)


def read(path, cast=str):
    try:
        return cast(path.read_text().strip())
    except (OSError, ValueError):
        return None


def thresholds():
    start, end = [read(POWER / 'BAT0' / f'charge_control_{name}_threshold', int)
                  for name in ('start', 'end')]
    return f'{start}–{end}%' if None not in (start, end) else None


def audio(command, *args, target=SINK):
    return subprocess.run(['/usr/bin/wpctl', command, target, *args], timeout=1.3,
                          stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                          check=True, text=True, env={**os.environ, 'LC_ALL': 'C'}).stdout


def loudness(target=SINK):
    """返回音量百分比与静音状态。音量为零不等于静音。"""
    line = audio('get-volume', target=target)
    match = re.search(r'Volume:\s*([0-9.]+)', line)
    if not match:
        raise ValueError
    return min(100, round(float(match[1]) * 100)), '[MUTED]' in line


def battery():
    """电池健康与剩余时间所需的只读数值，缺少任一项时返回 None。"""
    base = POWER / 'BAT0'
    unit = 'energy' if (base / 'energy_full').exists() else 'charge'
    now, full, design = [read(base / f'{unit}_{name}', int) for name in ('now', 'full', 'full_design')]
    rate = read(base / ('power_now' if unit == 'energy' else 'current_now'), int)
    cycles = read(base / 'cycle_count', int)
    return dict(now=now, full=full, rate=abs(rate) if rate is not None else None,
                health=min(100, round(100 * full / design)) if full and design else None,
                cycles=cycles if cycles and cycles > 0 else None)


class Bus:
    """系统总线访问。只使用已在运行的服务，不触发认证窗口。"""

    def __init__(self):
        self._bus = None

    def connection(self):
        if not Gio:
            raise RuntimeError('缺少 python3-gi')
        if not self._bus or self._bus.is_closed():
            self._bus = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
            self._bus.set_exit_on_close(False)
        return self._bus

    def _call(self, target, method, signature, *args, interface=None):
        name, obj, iface = target
        result = self.connection().call_sync(name, obj, interface or iface, method,
                                             GLib.Variant(signature, args), None,
                                             Gio.DBusCallFlags.NO_AUTO_START, 1300, None)
        return result.unpack()

    def _get(self, target, key):
        return self._call(target, 'Get', '(ss)', target[2], key, interface=PROPS)[0]

    def _all(self, target):
        return self._call(target, 'GetAll', '(s)', target[2], interface=PROPS)[0]

    def _set(self, target, key, typ, value):
        self._call(target, 'Set', '(ssv)', target[2], key, GLib.Variant(typ, value), interface=PROPS)

    def _allowed(self, action):
        # 仅用当前进程的总线身份查询。flags=0 禁止请求用户认证。
        subject = ('system-bus-name', {'name': GLib.Variant('s', self.connection().get_unique_name())})
        allowed, challenge, _ = self._call(AUTH, 'CheckAuthorization',
                                           '((sa{sv})sa{ss}us)', subject, action, {}, 0, '')[0]
        if not allowed or challenge:
            raise PermissionError('没有无交互权限')


class Hardware(Bus):
    def __init__(self):
        super().__init__()
        self._rates = []

    def _remaining(self, info, cell):
        """按最近一分钟的平均功率估算。供电状态变化后重新计算，功率过低时不给出数字。"""
        state = info['charging']
        if self._rates and self._rates[0][0] != state:
            self._rates = []
        if None in (cell['now'], cell['full'], cell['rate']) or state not in ('Charging', 'Discharging'):
            return None
        self._rates = [*self._rates, (state, cell['rate'])][-6:]
        rate = sum(r for _, r in self._rates) / len(self._rates)
        if rate < 300000:
            return None
        if state == 'Discharging':
            left = cell['now']
        else:
            limit = re.search(r'–(\d+)%', info['thresholds'] or '')
            left = cell['full'] * (int(limit[1]) if limit else 100) / 100 - cell['now']
        seconds = 3600 * left / rate
        return int(seconds // 300 * 300) if 0 < seconds < 48 * 3600 else None

    def _signal(self, device):
        """已连接接入点的信号强度。漫游瞬间可能读取不到，按未知处理。"""
        try:
            point = self._get(endpoint(NM[0], device, NM[0]+'.Device.Wireless'), 'ActiveAccessPoint')
            return int(self._get(endpoint(NM[0], point, NM[0]+'.AccessPoint'), 'Strength')) if point != '/' else None
        except ERRORS:
            return None

    def level(self, kind):
        """快捷键使用的单项读取，返回数值与静音状态。"""
        if kind == 'volume':
            return loudness()
        if kind == 'mic':
            return loudness(SOURCE)
        maximum = read(LIGHT / 'max_brightness', int)
        current = read(LIGHT / 'actual_brightness', int)
        if not maximum or current is None:
            raise OSError
        return round(100 * current / maximum), False

    def active(self):
        desktop = os.getenv('XDG_CURRENT_DESKTOP', '').lower().split(':')
        signature = os.getenv('HYPRLAND_INSTANCE_SIGNATURE', '')
        if ('hyprland' not in desktop or not re.fullmatch(r'[A-Za-z0-9_-]+', signature)
                or not Path(f'/run/user/{os.getuid()}/hypr/{signature}/.socket.sock').is_socket()):
            return False
        return (self._get(LOGIN, 'Active') and not self._get(LOGIN, 'Remote')
                and self._get(LOGIN, 'Type') == 'wayland' and self._get(LOGIN, 'Class') == 'user'
                and self._get(LOGIN, 'User')[0] == os.getuid())

    def power(self):
        online = read(POWER / 'AC/online', int)
        data = dict(ac=bool(online) if online is not None else None,
                    battery=read(POWER / 'BAT0/capacity', int),
                    charging=read(POWER / 'BAT0/status'), thresholds=thresholds(),
                    profile=None, profiles=[], degraded=None, held=None)
        try:
            data['profile'] = self._get(PPD, 'ActiveProfile')
            data['profiles'] = [p['Profile'] for p in self._get(PPD, 'Profiles') if p.get('Profile')]
            data['degraded'] = self._get(PPD, 'PerformanceDegraded')
            data['held'] = bool(self._get(PPD, 'ActiveProfileHolds'))
        except ERRORS:
            pass
        return data

    def snapshot(self):
        data = self.power()
        errors = []
        if not data['profiles']:
            errors.append('电源档位不可用，请检查 power-profiles-daemon')
        if data['ac'] is None or data['battery'] is None:
            errors.append('未检测到 AC 或 BAT0')
        maximum = read(LIGHT / 'max_brightness', int)
        current = read(LIGHT / 'actual_brightness', int)
        cell = battery()
        data.update(brightness=round(100 * current / maximum) if maximum and current is not None else None,
                    wifi=None, connected=None, bluetooth=None, volume=None, muted=None, mic=None, strength=None,
                    health=cell['health'], cycles=cell['cycles'], remaining=self._remaining(data, cell))
        if data['brightness'] is None:
            errors.append('未找到 intel_backlight 背光')
        try:
            data['wifi'] = self._get(NM, 'WirelessEnabled')
            # 不读取连接名、网络地址或 Wi-Fi 密码，不将 VPN 等同于已连接 Wi-Fi。
            devices = [endpoint(NM[0], path, NM[0]+'.Device') for path in self._get(NM, 'Devices')]
            online = next((dev for dev in devices if self._get(dev, 'DeviceType') == 2
                           and self._get(dev, 'State') == 100), None) if data['wifi'] else None
            data['connected'] = data['wifi'] and online is not None
            if online:
                data['strength'] = self._signal(online[1])
        except ERRORS:
            errors.append('无线网络不可用，请检查 NetworkManager')
        try:
            data['bluetooth'] = self._get(BLUE, 'Powered')
        except ERRORS:
            errors.append('蓝牙不可用，请检查蓝牙适配器和 BlueZ')
        try:
            data['volume'], data['muted'] = loudness()
        except ERRORS:
            errors.append('音频不可用，请检查 PipeWire、WirePlumber 和默认输出')
        try:
            volume, muted = loudness(SOURCE)
            data['mic'] = dict(volume=volume, muted=muted)
        except ERRORS:
            pass  # 没有麦克风属于正常情况，由 mic 为空表示
        data['error'] = '。'.join(errors)
        return data

    def write(self, key, value):
        if key == 'volume':
            audio('set-volume', f'{value}%')
        elif key == 'muted':
            audio('set-mute', str(int(value)))
        elif key == 'mic':
            audio('set-mute', str(int(value)), target=SOURCE)
        elif key == 'brightness':
            maximum = read(LIGHT / 'max_brightness', int)
            if not maximum:
                raise OSError
            self._call(LOGIN, 'SetBrightness', '(ssu)', 'backlight', LIGHT.name,
                       max(1, round(max(1, value) * maximum / 100)))
        elif key == 'profile':
            self._allowed(PPD[0]+'.switch-profile')
            self._set(PPD, 'ActiveProfile', 's', value)
            if self._get(PPD, 'ActiveProfile') != value:
                raise OSError
        elif key == 'wifi':
            self._allowed(NM[0]+'.enable-disable-wifi')
            if value and not self._get(NM, 'WirelessHardwareEnabled'):
                raise OSError
            self._set(NM, 'WirelessEnabled', 'b', value)
        elif key == 'bluetooth':
            self._set(BLUE, 'Powered', 'b', value)
        elif key == 'full':
            self._allowed('org.freedesktop.UPower.enable-charging-limit')
            if (not self._get(BATT, 'ChargeThresholdSupported')
                    or self._get(BATT, 'ChargeStartThreshold') != 75
                    or self._get(BATT, 'ChargeEndThreshold') != 80):
                raise OSError
            if value and (not self._get(BATT, 'ChargeThresholdEnabled') or thresholds() != '75–80%'):
                raise OSError
            self._call(BATT, 'EnableChargeThreshold', '(b)', not value)
            if self._get(BATT, 'ChargeThresholdEnabled') == value:
                raise OSError
            if not value and thresholds() != '75–80%':
                raise OSError
        else:
            raise ValueError
