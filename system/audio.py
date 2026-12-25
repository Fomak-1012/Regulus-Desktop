"""声音输出与输入设备。只列出 PipeWire 已有的设备，切换默认项不改动音量。"""

import json
import re
import subprocess
import threading
from collections import Counter

from .module import Module, Refused, run, tool

# 按顺序匹配声卡给出的端口名，得到类别与中文名称。
PORTS = [(r'hdmi|displayport', 'hdmi', 'HDMI / DisplayPort'),
         (r'headset mic|stereo mic|headphones? mic', 'microphone', '耳机麦克风'),
         (r'headset', 'headphones', '有线耳麦'),
         (r'headphone|earphone', 'headphones', '有线耳机'),
         (r'speaker', 'speaker', '内建扬声器'),
         (r'mic', 'microphone', '内建麦克风'),
         (r'line', 'other', '线路接口')]
NOISE = re.compile(r'\s*\b(analog|digital|stereo|mono|surround [\d.]+|\(?iec958\)?|pro \d+|output|input)\b\s*', re.I)


def pairs(info):
    """PipeWire 的端口附加信息是平铺列表，首项为数量。"""
    if not isinstance(info, list):
        return {}
    items = info[1:] if info and isinstance(info[0], int) else info
    return dict(zip(items[::2], items[1::2]))


def describe(node, device, route):
    """得到类别与名称。外接设备保留厂商名称，内建端口使用中文。"""
    port = ' '.join(str(x) for x in (route.get('description'), node.get('device.profile.description'), node.get('node.nick')) if x)
    bus = device.get('device.bus') or node.get('device.bus')
    form = device.get('device.form-factor') or node.get('device.form-factor') or ''
    maker = NOISE.sub(' ', device.get('device.description') or node.get('node.description') or '').strip()
    source = node.get('media.class', '').startswith('Audio/Source')
    if (device.get('device.api') or node.get('device.api')) == 'bluez5' or bus == 'bluetooth':
        return 'bluetooth', device.get('device.alias') or maker or '蓝牙设备'
    if bus == 'usb':
        kind = 'microphone' if source else 'headphones' if re.search(r'head', form) else 'usb'
        return kind, maker or 'USB 音频设备'
    if node.get('api.alsa.path') or device.get('device.api') == 'alsa':
        for pattern, kind, label in PORTS:
            if re.search(pattern, port, re.I):
                if kind == 'hdmi':
                    screen = pairs(route.get('info')).get('device.product.name')
                    number = re.search(r'(\d+)', port)
                    label = str(screen) if screen else label + (' ' + number[1] if number else '')
                return kind, label
    return ('microphone' if source else 'other'), node.get('node.description') or node.get('node.name') or '未命名设备'


def parse(objects):
    devices, nodes, default = {}, [], {}
    for item in objects:
        kind = item.get('type', '').rpartition(':')[2]
        info = item.get('info') or {}
        props = info.get('props') or {}
        if kind == 'Device' and props.get('media.class') == 'Audio/Device':
            devices[item['id']] = props, (info.get('params') or {}).get('EnumRoute') or []
        elif kind == 'Node' and re.match(r'Audio/(Sink|Source)', props.get('media.class', '')):
            nodes.append((item['id'], props))
        elif kind == 'Metadata' and (item.get('props') or {}).get('metadata.name') == 'default':
            for row in item.get('metadata') or []:
                if row.get('key') in ('default.audio.sink', 'default.audio.source') and isinstance(row.get('value'), dict):
                    default[row['key'].rpartition('.')[2]] = row['value'].get('name')
    result = dict(outputs=[], inputs=[])
    for number, props in sorted(nodes, key=lambda n: -int(n[1].get('priority.session') or 0)):
        side = 'sink' if 'Sink' in props['media.class'] else 'source'
        device, routes = devices.get(props.get('device.id'), ({}, []))
        direction = 'Output' if side == 'sink' else 'Input'
        route = next((r for r in routes if r.get('direction') == direction
                      and props.get('card.profile.device') in (r.get('devices') or [])), {})
        kind, label = describe(props, device, route)
        result['outputs' if side == 'sink' else 'inputs'].append(dict(
            id=number, label=label, kind=kind, current=props.get('node.name') == default.get(side),
            available=route.get('available') != 'no'))
    for side, rows in result.items():
        # 多个空闲的视频接口只保留一行，说明当前不可用即可。
        idle = [r for r in rows if r['kind'] == 'hdmi' and not r['available'] and not r['current']]
        for row in idle[1:]:
            rows.remove(row)
        if idle:
            idle[0]['label'] = 'HDMI / DisplayPort'
        rows.sort(key=lambda r: not r['available'])
        total, seen = Counter(r['label'] for r in rows), Counter()
        for row in rows:
            name = row['label']
            if total[name] > 1:
                seen[name] += 1
                row['label'] = f'{name} {seen[name]}'
    return result


class Simulation:
    def __init__(self):
        self.data = dict(
            outputs=[dict(id=41, label='内建扬声器', kind='speaker', current=True, available=True),
                     dict(id=52, label='示例蓝牙耳机', kind='bluetooth', current=False, available=True),
                     dict(id=43, label='HDMI / DisplayPort', kind='hdmi', current=False, available=False)],
            inputs=[dict(id=61, label='内建麦克风', kind='microphone', current=True, available=True),
                    dict(id=62, label='示例 USB 麦克风', kind='microphone', current=False, available=True)])
        self.writes = []

    def read(self):
        return json.loads(json.dumps(self.data))

    def select(self, side, number):
        self.writes.append((side, number))
        for row in self.data[side]:
            row['current'] = row['id'] == number


class System:
    def read(self):
        return parse(json.loads(run(['/usr/bin/pw-dump'], timeout=3)))

    def select(self, side, number):
        run(['/usr/bin/wpctl', 'set-default', number], timeout=2)


class Audio(Module):
    name = panel = 'audio'
    actions = ('audio.output', 'audio.input')
    trouble = '无法读取声音设备，请检查 PipeWire 和 WirePlumber'

    def __init__(self, hub):
        super().__init__(hub)
        self.system = Simulation() if hub.test else System()
        self._monitor = None

    def read(self):
        return self.system.read()

    def opened(self):
        self.refresh()
        monitor = tool('pw-mon')
        if self.hub.test or self._monitor or not monitor or not self.watched:
            return
        self._monitor = subprocess.Popen([monitor, '-N', '-a', '-o'], stdin=subprocess.DEVNULL,
                                         stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)

        def follow(process):
            while process.stdout.read1(65536):
                self.nudge()

        threading.Thread(target=follow, args=(self._monitor,), daemon=True).start()

    def closed(self):
        super().closed()
        if self._monitor:
            self._monitor.terminate()
            self._monitor.wait(2)
            self._monitor = None

    def handle(self, key, value):
        side = 'outputs' if key == 'audio.output' else 'inputs'
        row = next((r for r in self.read()[side] if r['id'] == value and type(value) is int), None)
        if not row:
            raise Refused('这个声音设备已断开，请重新选择')
        if not row['available']:
            raise Refused(f'{row["label"]} 当前不可用，请检查连接')
        if not row['current']:
            self.hub.permit()
            self.system.select(side, value)
        self.refresh()
        self.hub.sample()

    def simulate(self, value):
        self.system.data.update(value)
        self.nudge(0)

    def close(self):
        if self._monitor:
            self._monitor.terminate()
        super().close()
