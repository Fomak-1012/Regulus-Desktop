"""在相同采样窗中记录温度、内存压力和指定桌面进程 RSS。仅采集汇总值。"""

import argparse
import json
import os
import time
from pathlib import Path
from statistics import mean

from .hardware import POWER, read

NAMES = {'gnome-shell', 'Xwayland', 'Hyprland', 'qs', 'quickshell'}


def measure():
    rss = {}
    for name in Path('/proc').glob('[0-9]*/comm'):
        key = read(name)
        if key not in NAMES:
            continue
        data = read(name.with_name('statm'))
        if data:
            rss[key] = rss.get(key, 0) + int(data.split()[1]) * os.sysconf('SC_PAGESIZE') / (1 << 20)
    heat = next((read(p.with_name('temp'), int)
                 for p in Path('/sys/class/thermal').glob('thermal_zone*/type')
                 if read(p) == 'x86_pkg_temp'), None)
    result = {'rss_MiB_' + k: v for k, v in rss.items()}
    if heat is not None:
        result['package_C'] = heat / 1000
    for line in Path('/proc/meminfo').read_text().splitlines():
        if line.startswith('MemAvailable:'):
            result['available_MiB'] = int(line.split()[1]) / 1024
    for line in (read(Path('/proc/pressure/memory')) or '').splitlines():
        result['psi_' + line.split()[0] + '_10s_pct'] = float(line.split()[1].split('=')[1])
    return result


def sample(seconds):
    start = time.monotonic()
    rows = []
    ac = set()
    for index in range(seconds + 1):
        time.sleep(max(0, start + index - time.monotonic()))
        ac.add(read(POWER / 'AC/online'))
        rows.append(measure())
    result = {'seconds': round(time.monotonic()-start, 2), 'samples': len(rows), 'AC': list(ac)}
    for key in sorted(set().union(*rows)):
        values = [row[key] for row in rows if key in row]
        result[key] = dict(n=len(values), min=round(min(values), 2),
                           mean=round(mean(values), 2), max=round(max(values), 2))
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('seconds', type=int, nargs='?', default=10)
    args = parser.parse_args()
    if not 1 <= args.seconds <= 3600:
        parser.error('采样时间范围为 1 至 3600 秒')
    print(json.dumps(sample(args.seconds), indent=2))
