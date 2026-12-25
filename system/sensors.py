"""本机的处理器、内存、温度、功耗、网速与磁盘读数。只读取公开的内核接口，不需要额外权限。

面板打开时每两秒读一次并统计占用最高的程序。平时每十五秒只记一次汇总值，供走势线使用，不向外壳发送。
"""

import os
import time
from collections import deque
from pathlib import Path

from .module import Module

SPAN = 300          # 走势线覆盖的秒数
NEAR, FAR = 2, 15   # 面板打开与平时的采样间隔
TICK, PAGE = os.sysconf('SC_CLK_TCK'), os.sysconf('SC_PAGESIZE')


def number(path, scale=1):
    try:
        return int(path.read_text()) / scale
    except (OSError, ValueError):
        return None


def rate(now, before, seconds):
    return max(0, round((now - before) / seconds)) if before is not None and seconds > 0 else None


class System:
    def __init__(self, proc='/proc', sys='/sys'):
        self.proc, self.sys = Path(proc), Path(sys)
        self.cores = os.cpu_count() or 1
        self.last = {}
        self.tasks = None
        self.found = None

    def _monitors(self):
        """温度与风扇的位置。编号每次开机可能不同，因此按名称查找，只找一次。"""
        if self.found is None:
            self.found = {}
            for folder in sorted((self.sys / 'class/hwmon').glob('hwmon*')):
                try:
                    name = (folder / 'name').read_text().strip()
                except OSError:
                    continue
                for key, chips, file in (('cpu', ('coretemp', 'k10temp'), 'temp1_input'), ('disk', ('nvme',), 'temp1_input'), ('fan', ('thinkpad',), 'fan1_input')):
                    if name in chips and (folder / file).exists():
                        self.found.setdefault(key, folder / file)
        return self.found

    def _delta(self, key, value):
        """与上一次读数相比的增量和间隔。"""
        now = time.monotonic()
        before, then = self.last.get(key, (None, now))
        self.last[key] = value, now
        return before, now - then

    def cpu(self):
        fields = [int(v) for v in (self.proc / 'stat').read_text().split('\n', 1)[0].split()[1:9]]
        total, idle = sum(fields), fields[3] + fields[4]
        before, _ = self._delta('cpu', (total, idle))
        if not before or total <= before[0]:
            return None
        return min(100, max(0, round(100 * (1 - (idle - before[1]) / (total - before[0])))))

    def speed(self):
        rows = [v for f in (self.sys / 'devices/system/cpu').glob('cpu[0-9]*/cpufreq/scaling_cur_freq') if (v := number(f, 1e6))]
        return round(max(rows), 1) if rows else None

    def memory(self):
        rows = dict(line.split(':', 1) for line in (self.proc / 'meminfo').read_text().splitlines())
        total, free = [int(rows[k].split()[0]) * 1024 for k in ('MemTotal', 'MemAvailable')]
        return dict(used=total - free, total=total)

    def heat(self, all=True):
        spots = self._monitors()
        data = {k: number(spots[k], 1000) if k in spots else None for k in (('cpu', 'disk') if all else ('cpu',))}
        data = {k: round(v) if v is not None else None for k, v in data.items()}
        if all:
            data['fan'] = round(v) if 'fan' in spots and (v := number(spots['fan'])) is not None and v < 60000 else None
        return data

    def power(self):
        """电池端的功率。接通电源且不在充电时电池没有电流，整机功耗无法读到。"""
        base = self.sys / 'class/power_supply/BAT0'
        try:
            state = (base / 'status').read_text().strip()
        except OSError:
            return dict(watts=None, state='none')
        watts = number(base / 'power_now', 1e6)
        if watts is None and None not in (a := number(base / 'current_now', 1e6), v := number(base / 'voltage_now', 1e6)):
            watts = a * v
        kind = {'Charging': 'charging', 'Discharging': 'discharging'}.get(state, 'idle')
        return dict(watts=round(abs(watts), 1) if watts and kind != 'idle' else None, state=kind)

    def net(self):
        down = up = 0
        for line in (self.proc / 'net/dev').read_text().splitlines()[2:]:
            name, _, rest = line.partition(':')
            if (self.sys / 'class/net' / name.strip() / 'device').exists():
                fields = rest.split()
                down, up = down + int(fields[0]), up + int(fields[8])
        before, gap = self._delta('net', (down, up))
        return dict(down=rate(down, before and before[0], gap), up=rate(up, before and before[1], gap))

    def disk(self):
        read = wrote = 0
        for line in (self.proc / 'diskstats').read_text().splitlines():
            fields = line.split()
            if (self.sys / 'block' / fields[2] / 'device').exists():
                read, wrote = read + int(fields[5]) * 512, wrote + int(fields[9]) * 512
        before, gap = self._delta('disk', (read, wrote))
        space = os.statvfs(Path.home())
        return dict(read=rate(read, before and before[0], gap), write=rate(wrote, before and before[1], gap),
                    free=space.f_bavail * space.f_frsize, total=space.f_blocks * space.f_frsize)

    def top(self, count=3):
        """占用处理器最高的程序。同名进程合并，百分比以全部核心为 100。"""
        now, tasks = time.monotonic(), {}
        for folder in self.proc.iterdir():
            if not folder.name.isdigit():
                continue
            try:
                head, _, rest = (folder / 'stat').read_text().rpartition(')')
            except OSError:
                continue
            fields = rest.split()
            tasks[int(folder.name), fields[19]] = head.partition('(')[2], int(fields[11]) + int(fields[12]), int(fields[21]) * PAGE
        before, self.tasks = self.tasks, (now, tasks)
        if not before or now - before[0] > 10 * NEAR:
            return []
        rows = {}
        for key, (name, ticks, size) in tasks.items():
            row = rows.setdefault(name, [0, 0])
            row[0] += ticks - before[1].get(key, (0, 0))[1]
            row[1] += size
        gap = max(.2, now - before[0]) * TICK * self.cores
        best = sorted(rows.items(), key=lambda r: (-r[1][0], -r[1][1]))[:count]
        return [dict(name=name, use=round(100 * ticks / gap, 1), size=size) for name, (ticks, size) in best]

    def brief(self):
        return dict(cpu=self.cpu(), heat=self.heat(False)['cpu'], watts=self.power()['watts'], down=self.net()['down'])

    def full(self):
        return dict(cpu=dict(use=self.cpu(), ghz=self.speed(), cores=self.cores, top=self.top()), memory=self.memory(),
                    heat=self.heat(), power=self.power(), net=self.net(), disk=self.disk())


class Simulation:
    """合成读数，形状固定，便于截图比较。"""

    def __init__(self):
        self.data = dict(cpu=dict(use=23, ghz=2.4, cores=8, top=[dict(name='示例拟合', use=11.5, size=824 << 20), dict(name='示例浏览器', use=6.2, size=1310 << 20), dict(name='示例编辑器', use=1.4, size=268 << 20)]),
                         memory=dict(used=int(6.4 * 2**30), total=int(15.4 * 2**30)), heat=dict(cpu=48, disk=41, fan=2900),
                         power=dict(watts=6.8, state='discharging'), net=dict(down=1_240_000, up=86_000),
                         disk=dict(read=0, write=420_000, free=208 * 10**9, total=272 * 10**9))
        wave = [0, 2, 5, 4, 9, 14, 11, 7, 6, 3, 1, 4, 8, 6, 3, 2, 1, 5, 3, 0]
        self.past = [dict(cpu=14 + w * 2, heat=44 + w / 2, watts=5 + w / 4, down=w * 160_000) for w in wave]

    def brief(self):
        d = self.data
        return dict(cpu=d['cpu']['use'], heat=d['heat']['cpu'], watts=d['power']['watts'], down=d['net']['down'])

    def full(self):
        return self.data


class Sensors(Module):
    name = panel = 'sensors'
    trouble = '暂时无法读取硬件信息'

    def __init__(self, hub):
        super().__init__(hub)
        self.system = Simulation() if hub.test else System()
        self.trail = deque()
        if hub.test:
            now = time.monotonic()
            self.trail.extend((now - SPAN + 15 * i, row) for i, row in enumerate(self.system.past))

    def start(self):
        self.worker.submit(self.refresh, key='refresh', delay=1)

    def opened(self):
        self.refresh()

    def closed(self):
        pass        # 只是放慢，下一次采样时自行按平时的间隔继续

    def refresh(self):
        wait = FAR
        try:
            if self.watched:
                data = self.system.full()
                self._note(dict(cpu=data['cpu']['use'], heat=data['heat']['cpu'], watts=data['power']['watts'], down=data['net']['down']))
                self.publish({**data, 'trail': self._trail()})
                wait = 1 if not data['cpu']['top'] else NEAR
            else:
                self._note(self.system.brief())
        finally:
            self.worker.submit(self.refresh, key='refresh', delay=wait)

    def _note(self, row):
        now = time.monotonic()
        self.trail.append((now, row))
        while self.trail and self.trail[0][0] < now - SPAN:
            self.trail.popleft()

    def _trail(self):
        """每一项为 [距今秒数, 数值]，没有读数的时刻不补零。"""
        now = time.monotonic()
        return {k: [[round(now - t, 1), round(row[k], 1)] for t, row in self.trail if row[k] is not None] for k in ('cpu', 'heat', 'watts', 'down')}

    def simulate(self, value):
        for key, part in value.items():
            self.system.data[key] = {**self.system.data[key], **part}
        self.refresh()
