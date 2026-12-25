"""显示器排列。只改动本次会话的运行时配置，原排列先行记录，随时可还原。"""

import copy
import json
import os
import re
import socket
import threading

from .module import Module, Refused, private, run, write

MODES = {'extend': '扩展', 'mirror': '镜像', 'external': '仅外接显示器', 'single': '仅内建显示屏'}


def inner(monitor):
    """内建屏的判断。隔离测试可指定一个虚拟输出充当内建屏。"""
    chosen = os.getenv('REGULUS_INTERNAL')
    return monitor['name'] == chosen if chosen else bool(re.match(r'(eDP|LVDS|DSI)-', monitor['name']))


def label(monitor):
    if inner(monitor):
        return '内建显示屏'
    model = str(monitor.get('model') or '').strip()
    maker = str(monitor.get('make') or '').strip()
    if model and not re.fullmatch(r'0x[0-9A-Fa-f]+', model):
        return model if maker.split(' ')[0].casefold() in model.casefold() else f'{maker} {model}'.strip()
    return maker or '外接显示器 ' + monitor['name']


def spec(monitor):
    """当前排列对应的配置行。"""
    return (f"{monitor['name']},{monitor['width']}x{monitor['height']}@{monitor['refreshRate']:.3f},"
            f"{monitor['x']}x{monitor['y']},{monitor['scale']:.6g}")


def describe(monitors):
    rows, mirrored = [], False
    for m in monitors:
        mirrored |= str(m.get('mirrorOf', 'none')) not in ('none', '-1', '') and not m.get('disabled')
        rows.append(dict(name=m['name'], label=label(m), width=m['width'], height=m['height'], scale=m['scale'],
                         refresh=round(m['refreshRate']), internal=inner(m), active=not m.get('disabled', False)))
    rows.sort(key=lambda r: not r['internal'])
    outer = [r for r in rows if not r['internal']]
    lit = [r for r in outer if r['active']]
    inside = any(r['internal'] and r['active'] for r in rows)
    if not outer or not lit:
        mode = 'single'
    elif mirrored:
        mode = 'mirror'
    else:
        mode = 'extend' if inside or len(lit) > 1 and not any(r['internal'] for r in rows) else 'external'
    return dict(mode=mode, outputs=rows)


class System:
    def __init__(self, folder):
        self.file = folder / 'displays.json'

    def monitors(self):
        rows = json.loads(run(['/usr/bin/hyprctl', '-j', 'monitors', 'all']))
        return [m for m in rows if re.fullmatch(r'[\w-]{1,64}', m['name']) and m['name'] != 'FALLBACK']

    def keyword(self, line):
        if 'ok' not in run(['/usr/bin/hyprctl', 'keyword', 'monitor', line]):
            raise Refused('显示器设置未生效，已保留原排列')

    def remember(self, monitors):
        """首次改动前保存内建屏排列。"""
        if not self.file.is_file():
            write(self.file, json.dumps({m['name']: spec(m) for m in monitors if inner(m) and not m.get('disabled')}).encode())

    def restore(self):
        try:
            saved = json.loads(self.file.read_text())
        except (OSError, ValueError):
            saved = {}
        present = {m['name'] for m in self.monitors()}
        for name, line in saved.items():
            if name in present:
                self.keyword(line)
        self.file.unlink(missing_ok=True)

    def apply(self, mode):
        monitors = self.monitors()
        inside = [m for m in monitors if inner(m)]
        outside = [m for m in monitors if not inner(m)]
        if mode != 'single' and not outside:
            raise Refused('没有检测到外接显示器')
        if mode in ('mirror', 'single') and not inside:
            raise Refused('没有检测到内建显示屏')
        self.remember(monitors)
        # 先点亮目标，再关闭其余，任何一步失败时至少保留一块可见的屏幕。
        if mode != 'external':
            saved = json.loads(self.file.read_text()) if self.file.is_file() else {}
            for m in inside:
                self.keyword(saved.get(m['name'], m['name'] + ',preferred,auto,auto'))
        for m in outside:
            self.keyword(m['name'] + {'mirror': f",preferred,auto,1,mirror,{inside[0]['name'] if inside else ''}",
                                      'single': ',disable'}.get(mode, ',preferred,auto,auto'))
        if mode == 'external':
            for m in inside:
                self.keyword(m['name'] + ',disable')
        if mode == 'extend':
            self.file.unlink(missing_ok=True)


class Simulation:
    def __init__(self):
        def screen(number, name, make, model, width, height, scale, disabled=False):
            return dict(id=number, name=name, make=make, model=model, width=width, height=height, refreshRate=60.0,
                        x=0, y=0, scale=scale, disabled=disabled, mirrorOf='none')
        self.data = dict(monitors=[screen(0, 'eDP-1', '', '', 2160, 1350, 1.5)])
        self.outer = screen(1, 'HDMI-A-1', '示例', '示例会议室投影', 1920, 1080, 1.0)
        self.writes = []

    def monitors(self):
        return copy.deepcopy(self.data['monitors'])

    def apply(self, mode):
        rows = self.data['monitors']
        if mode != 'single' and len(rows) < 2:
            raise Refused('没有检测到外接显示器')
        self.writes.append(mode)
        rows[0]['disabled'] = mode == 'external'
        for m in rows[1:]:
            m.update(disabled=mode == 'single', mirrorOf='0' if mode == 'mirror' else 'none')

    def restore(self):
        self.writes.append('restore')
        self.data['monitors'][0]['disabled'] = False


class Displays(Module):
    name = panel = 'displays'
    actions = ('display.mode',)
    trouble = '无法读取显示器，请检查合成器状态'

    def __init__(self, hub):
        super().__init__(hub)
        self.real = not hub.test or os.getenv('REGULUS_DISPLAYS') == 'real'
        self.system = System(private(hub.runtime)) if self.real else Simulation()
        self._events = None

    def start(self):
        # 上次外壳异常退出时可能停在“仅外接”，恢复监听以便拔线后点亮内建屏。
        if self.real and self.system.file.is_file():
            self.worker.submit(self._check)

    def read(self):
        return describe(self.system.monitors())

    def opened(self):
        self._listen()
        self.refresh()

    def closed(self):
        super().closed()
        self._rest()

    def _needed(self):
        return self.watched or (self.real and self.system.file.is_file())

    def _listen(self):
        """仅在需要时连接合成器事件，避免窗口标题变化不断唤醒进程。"""
        if not self.real or self._events:
            return
        path = f"{os.environ['XDG_RUNTIME_DIR']}/hypr/{os.environ['HYPRLAND_INSTANCE_SIGNATURE']}/.socket2.sock"
        self._events = socket.socket(socket.AF_UNIX)
        self._events.connect(path)

        def follow(stream):
            buffer = b''
            while True:
                try:
                    chunk = stream.recv(8192)
                except OSError:
                    return
                if not chunk:
                    return
                buffer += chunk
                *lines, buffer = buffer.split(b'\n')
                if any(line.startswith((b'monitoradded', b'monitorremoved', b'configreloaded')) for line in lines):
                    self.worker.submit(self._check, key='check', delay=.3)

        threading.Thread(target=follow, args=(self._events,), daemon=True).start()

    def _rest(self):
        if self._events and not self._needed():
            self._events.shutdown(socket.SHUT_RDWR)
            self._events.close()
            self._events = None

    def _check(self):
        """外接屏拔出后点亮内建屏。"""
        monitors = self.system.monitors()
        if not any(not inner(m) for m in monitors):
            dark = any(inner(m) and m.get('disabled') for m in monitors)
            if dark or (self.real and self.system.file.is_file()):
                self.system.restore()
            if dark:
                self.hub.post(message='外接显示器已断开，已恢复内建显示屏')
        else:
            self._listen()
        self.publish(self.read())
        self._rest()

    def handle(self, key, value):
        if value not in MODES:
            raise ValueError
        self.system.apply(value)
        if self._needed():
            self._listen()
        self.publish(self.read())
        self._rest()

    def simulate(self, value):
        if 'outer' in value:
            rows = self.system.data['monitors']
            del rows[1:]
            if value['outer']:
                rows.append(copy.deepcopy(self.system.outer))
        self.worker.submit(self._check)

    def close(self):
        if self._events:
            self._events.close()
        super().close()
