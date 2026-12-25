"""供 Regulus 控制中心使用。普通模式只采样，测试模式不接触任何系统总线。"""

import atexit
import json
import math
import os
import tempfile
import time
from pathlib import Path

from .hardware import ERRORS, Hardware

HELP = {
    'volume': '调整音量失败，请检查 PipeWire 和默认输出',
    'muted': '切换静音失败，请检查 PipeWire 和默认输出',
    'brightness': '调整亮度失败，请检查 logind 活动会话及内屏背光',
    'profile': '切换档位失败，请检查 power-profiles-daemon 与当前登录权限',
    'wifi': '切换无线网络失败，请检查飞行模式和 NetworkManager',
    'bluetooth': '切换蓝牙失败，请检查飞行模式和 BlueZ',
    'mic': '切换麦克风失败，请检查 PipeWire 和默认输入',
    'full': '调整充电限制失败，请在系统电源设置检查 75–80% 保护及 UPower 权限',
}


def choose_profile(info):
    """仅选择实际支持的档位，电池低电量采用 20/25 回差避免反复切换。"""
    if info['ac'] is None:
        return None
    if info['ac']:
        order = ('performance', 'balanced', 'power-saver')
    else:
        level = info['battery']
        low = level is not None and level <= (24 if info['profile'] == 'power-saver' else 20)
        order = ('power-saver', 'balanced') if low else ('balanced', 'power-saver')
    return next((p for p in order if p in info['profiles']), None)


class Simulation:
    """只含合成数据的测试替身。测试可通过 data 注入插拔、掉线等事件。"""

    def __init__(self):
        self.data = dict(ac=True, battery=80, charging='Not charging', thresholds='75–80%',
                         profile='balanced', profiles=['power-saver', 'balanced', 'performance'],
                         degraded='', held=False, volume=43, muted=False, brightness=71,
                         wifi=True, connected=True, strength=82, bluetooth=True, error='',
                         mic=dict(volume=68, muted=False), remaining=None, health=92, cycles=118)
        self.writes = []

    def snapshot(self):
        mic = self.data['mic']
        return dict(self.data, profiles=list(self.data['profiles']), mic=dict(mic) if mic else None,
                    strength=self.data['strength'] if self.data['connected'] else None)

    def level(self, kind):
        if kind == 'mic':
            if not self.data['mic']:
                raise OSError
            return self.data['mic']['volume'], self.data['mic']['muted']
        return self.data[kind], kind == 'volume' and self.data['muted']

    power = snapshot

    def active(self):
        return True

    def write(self, key, value):
        self.writes.append((key, value))
        if key == 'full':
            self.data.update(thresholds='0–100%' if value else '75–80%',
                             charging='Charging' if value else 'Not charging')
        elif key == 'mic':
            if not self.data['mic']:
                raise OSError
            self.data['mic']['muted'] = value
        else:
            self.data[key] = value
            if key == 'wifi' and not value:
                self.data['connected'] = False


def load_state(path):
    if path.is_symlink() or (path.exists() and not path.is_file()):
        raise ValueError
    state = json.loads(path.read_text()) if path.is_file() else {}
    if not isinstance(state, dict) or state.keys() - {'manual', 'expected', 'full_until'}:
        raise ValueError
    for key in ('manual', 'expected'):
        if state.get(key) not in (None, 'balanced', 'performance', 'power-saver'):
            raise ValueError
    until = state.get('full_until', 0)
    if type(until) not in (int, float) or not math.isfinite(until) or until < 0:
        raise ValueError
    return state


def save_state(path, state):
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    if path.is_symlink():
        raise ValueError
    with tempfile.NamedTemporaryFile('w', dir=path.parent, delete=False) as f:
        try:
            json.dump(state, f)
            f.flush()
            os.fsync(f.fileno())
            os.replace(f.name, path)
        finally:
            Path(f.name).unlink(missing_ok=True)


class Backend:
    def __init__(self):
        self._test = os.getenv('REGULUS_TEST') == '1'
        self._live = not self._test and os.getenv('REGULUS_LIVE') == '1'
        self.device = Simulation() if self._test else Hardware()
        self._error = ''
        self._state = {}
        self._bad = False
        self._other = False
        if not self._test:
            base = os.getenv('XDG_STATE_HOME') or Path.home() / '.local/state'
            self._path = Path(base) / 'regulus/power.json'
            try:
                self._state = load_state(self._path)
            except (OSError, ValueError, OverflowError):
                self._bad = True
            # 档位来源单独记录，power.json 的格式保持与旧版一致，回退后仍可读取。
            self._other = bool(self._state.get('manual')) and self._path.with_name('power-other').is_file()
        if self._live:
            atexit.register(self.close)

    def _store(self, **changes):
        state = {**self._state, **changes}
        if state != self._state:
            if self._live:
                self._verify_state()
                try:
                    save_state(self._path, state)
                except (OSError, ValueError):
                    raise RuntimeError('无法写入电源偏好，请检查状态目录权限') from None
            self._state = state

    def _verify_state(self):
        """不使用过期的内存副本覆盖外部编辑。"""
        if self._live and not self._bad:
            try:
                self._bad = load_state(self._path) != self._state
            except (OSError, ValueError, OverflowError):
                self._bad = True
        if self._bad:
            raise RuntimeError('电源偏好发生变化，请检查 power.json 后重启外壳')

    def _mark(self, other):
        """区分本机手动选择与其他程序改动，仅影响界面说明。"""
        self._other = other
        if self._live:
            try:
                marker = self._path.with_name('power-other')
                marker.touch(0o600) if other else marker.unlink(missing_ok=True)
            except OSError:
                pass

    def snapshot(self):
        info = self.device.snapshot()
        manual = self._state.get('manual')
        until = self._state.get('full_until', 0)
        info.update(automatic=not manual, full=bool(until), fullUntil=int(until),
                    source='auto' if not manual else 'other' if self._other else 'manual')
        if self._bad:
            info['error'] = 'power.json 已更改或无法读取，请检查该文件后重启外壳'
            info['automatic'] = False
        elif self._error:
            info['error'] = self._error
        return info

    def _ready(self):
        if not self._test and not self._live:
            return False
        try:
            return self.device.active()
        except ERRORS:
            return False

    def _write(self, key, value):
        try:
            self.device.write(key, value)
        except ERRORS:
            raise RuntimeError(HELP[key]) from None

    def _set_profile(self, info, mode):
        self._verify_state()
        target = choose_profile(info) if mode == 'auto' else mode
        if not target or target not in info['profiles']:
            raise RuntimeError('未检测到请求的档位，请检查电源设备和 power-profiles-daemon')
        if info['held'] is not False:
            raise RuntimeError('档位状态未知或有应用暂时占用，请稍后重试')
        if target != info['profile']:
            self._write('profile', target)
        self._store(manual=None if mode == 'auto' else target, expected=target)
        self._mark(False)

    def _full(self, info, enable):
        self._verify_state()
        if enable:
            if self._state.get('full_until'):
                return
            if not info['ac'] or info['thresholds'] != '75–80%':
                raise RuntimeError('请先连接充电器并确认 75–80% 保护')
            if info['battery'] is None or info['battery'] >= 100:
                raise RuntimeError('电量未知或已充满')
            # 先登记，后关闭限制。即使 D-Bus 超时也会尝试恢复。
            self._store(full_until=time.time() + 6 * 3600)
            try:
                self._write('full', True)
            except RuntimeError:
                self._store(full_until=1)
                raise
        elif self._state.get('full_until'):
            self._write('full', False)
            self._store(full_until=0)

    def action(self, key, value):
        if not self._ready():
            return '仅可在本机活动的 Regulus 独立会话中调节设备'
        if key not in HELP:
            return '未识别的系统操作'
        if key in ('volume', 'brightness'):
            if type(value) not in (int, float) or not 0 <= value <= 100:
                return '请输入 0 到 100 之间的数值'
            value = max(1 if key == 'brightness' else 0, round(value))
        elif key != 'profile' and type(value) is not bool:
            return '请使用开关进行调节'
        try:
            if key == 'profile':
                self._set_profile(self.device.power(), value)
            elif key == 'full':
                self._full(self.device.power(), value)
            else:
                self._write(key, value)
            self._error = ''
        except RuntimeError as error:
            self._error = str(error)
        return self._error

    def tick(self):
        if self._bad or not self._ready():
            return ''
        info = self.device.power()
        deadline = self._state.get('full_until')
        try:
            if deadline and (not info['ac'] or info['battery'] in (100, None)
                             or info['charging'] == 'Full' or deadline <= time.time()):
                self._full(info, False)
            if not info['held'] and info['profile'] and info['profiles'] and not self._state.get('manual'):
                if self._state.get('expected') not in (None, info['profile']):
                    # 其他客户端已更改档位，尊重其选择，不与之争写。
                    self._store(manual=info['profile'], expected=info['profile'])
                    self._mark(True)
                elif choose_profile(info):
                    self._set_profile(info, 'auto')
            self._error = ''
        except RuntimeError as error:
            self._error = str(error)
        return self._error

    def close(self):
        if self._state.get('full_until') and self._ready():
            return self.action('full', False)
        return ''
