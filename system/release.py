"""项目、应用与系统三类版本，以及检查和撤销入口。只读本机记录，不联网，不升级任何软件。"""

import json
import os
import re
import shlex
import subprocess
import threading
from pathlib import Path

from .module import ERRORS, Module, Refused, run

APPS = [('hyprland', 'Hyprland'), ('nautilus', '文件管理'), ('ghostty', 'Ghostty'), ('zsh', 'Zsh'), ('tmux', 'tmux'),
        ('fcitx5', '小企鹅输入法 5'), ('papers', '论文阅读'), ('google-chrome-stable', 'Chrome'), ('code', 'VS Code'),
        ('zotero', 'Zotero'), ('obsidian', 'Obsidian'), ('libreoffice-core', 'LibreOffice')]
STAMP = Path('/var/lib/apt/periodic/update-success-stamp')
FAULT = re.compile(r'未运行|未检测|不可用|不可|缺少|失败|未通过|改动|inactive|failed|不兼容|不符|尚未')


def manager(root, journal, home):
    """定位部署工具。部署后的版本目录可以不含它，依次查找来源记录与默认项目目录。"""
    known = [Path(root)]
    if isinstance(journal.get('source'), str):
        known.append(Path(journal['source']))
    if os.getenv('REGULUS_SOURCE'):
        known.append(Path(os.environ['REGULUS_SOURCE']))
    for folder in (*known, home / 'Regulus-Desktop'):
        file = folder / 'regulus'
        if file.is_file() and os.access(file, os.X_OK):
            return file
    return None


def load(file):
    try:
        data = json.loads(Path(file).read_text())
        return data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        return {}


def project(root, state, home):
    """源码版本、已安装版本与正在运行的版本分别给出。"""
    journal = load(state / 'installed.json')
    release = Path(journal['release']).name if journal.get('release') else None
    previous = Path(load(Path(journal['previous']) / 'installed.json').get('release') or '').name if journal.get('previous') else None
    clean = None
    if journal.get('entry') and journal.get('target'):
        import hashlib
        try:
            clean = hashlib.sha256(Path(journal['target']).read_bytes()).hexdigest() == journal['entry'].get('digest')
        except OSError:
            clean = False
    tool = manager(root, journal, home)
    source = None
    if tool and (tool.parent / '.git').exists():
        try:
            source = run(['/usr/bin/git', '-C', tool.parent, 'rev-parse', '--short', 'HEAD'], timeout=2).strip()
            if run(['/usr/bin/git', '-C', tool.parent, '--no-optional-locks', 'status', '--porcelain'], timeout=3).strip():
                source += ' 有未提交改动'
        except ERRORS:
            pass
    root = Path(root)
    try:
        installed = int((state / 'installed.json').stat().st_mtime) if journal else None
    except OSError:
        installed = None
    return dict(release=release, previous=previous or None, source=source, installed=installed, clean=clean,
                rollback=shlex.join([str(tool), "rollback"]) if tool else None,
                running=root.name if root.parent.name == 'releases' else '开发目录', undo=bool(tool and release))


def applications(root):
    done = subprocess.run(['/usr/bin/dpkg-query', '-W', '-f=${Package}\t${Version}\n', *[a for a, _ in APPS]],
                          stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, timeout=5)
    found = dict(line.split('\t') for line in done.stdout.splitlines() if line.count('\t') == 1)
    # 去掉发行版的纪元与打包后缀，保留上游版本。
    neat = lambda v: re.split(r'[~+-](?=\D|\d)', v.partition(':')[2] or v)[0]
    rows = [dict(id=key, name=name, version=neat(found[key])) for key, name in APPS if found.get(key)]
    for folder in (Path(root) / 'bin', Path(root) / '.build/runtime/bin'):
        if (folder / 'quickshell').is_file():
            try:
                hit = re.search(r'Quickshell ([\d.]+)', run([folder / 'quickshell', '--version'], timeout=3))
                rows.insert(1, dict(id='quickshell', name='Quickshell', version=hit[1]))
            except ERRORS:
                pass
            break
    if 'libreoffice-core' not in found:
        try:
            from workflow.office import ROOT
            if ROOT.is_dir():
                rows.append(dict(id='regulus-office', name='LibreOffice', version=ROOT.name.partition('-')[0]))
        except (ImportError, *ERRORS):
            pass
    return rows


def ubuntu():
    try:
        name = re.search(r'^PRETTY_NAME="?([^"\n]+)', Path('/etc/os-release').read_text(), re.M)[1]
    except ERRORS:
        name = 'Ubuntu'
    try:
        checked = int(STAMP.stat().st_mtime)
    except OSError:
        checked = None
    return dict(release=name, kernel=os.uname().release, updates=None, security=None,
                reboot=Path('/run/reboot-required').exists(), checked=checked)


def machine(home):
    """关于本机页面使用的机型与规格。不读取序列号等标识。"""
    def dmi(name):
        try:
            return Path('/sys/class/dmi/id', name).read_text().strip()
        except OSError:
            return ''
    model = dmi('product_version') if dmi('sys_vendor').upper() == 'LENOVO' else dmi('product_name')
    try:
        chip = re.search(r'model name\s*:\s*(.+)', Path('/proc/cpuinfo').read_text())[1]
        chip = re.sub(r'\((R|TM)\)|CPU|@.*|\d+th Gen', '', chip)
    except ERRORS:
        chip = ''
    try:
        size = int(re.search(r'MemTotal:\s*(\d+)', Path('/proc/meminfo').read_text())[1]) / 1024 ** 2
        memory = next((n for n in (2, 4, 6, 8, 12, 16, 18, 24, 32, 36, 48, 64, 96, 128, 192, 256) if n >= size), round(size))
    except ERRORS:
        memory = None
    try:
        disk = os.statvfs(home)
        room = dict(total=disk.f_blocks * disk.f_frsize, free=disk.f_bavail * disk.f_frsize)
    except OSError:
        room = None
    return dict(model=model or '这台电脑', chip=' '.join(chip.split()), memory=memory, disk=room, host=os.uname().nodename)


def pending():
    """从本机软件包缓存统计可更新数量，低优先级运行，不刷新来源。"""
    done = subprocess.run(['/usr/bin/nice', '-n', '15', '/usr/lib/update-notifier/apt-check'], stdin=subprocess.DEVNULL,
                          stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True, timeout=30)
    hit = re.search(r'^(\d+);(\d+)$', done.stderr.strip().splitlines()[-1] if done.stderr.strip() else '')
    if not hit:
        raise ValueError
    return int(hit[1]), int(hit[2])


def diagnose(text, code):
    """把检查工具的逐行输出整理为条目。"""
    items = []
    for line in text.splitlines():
        line = line.strip()
        if not line or 'ld.so' in line:
            continue
        name, _, detail = line.partition(' ')
        bad = bool(FAULT.search(line))
        items.append(dict(name=name if detail else '检查', ok=not bad, detail=detail or line))
    if code and all(i['ok'] for i in items):
        items.append(dict(name='检查', ok=False, detail='检查工具未能完成，请在终端运行 regulus doctor'))
    return dict(ok=not code and all(i['ok'] for i in items), items=items)


class Simulation:
    versions = dict(
        project=dict(release='a1b2c3d4e5f60718', previous='0f1e2d3c4b5a6978', source='示例', installed=1798160000, clean=True,
                     running='开发目录', undo=True),
        apps=[dict(id='hyprland', name='Hyprland', version='0.53.3'), dict(id='quickshell', name='Quickshell', version='0.3.2'),
              dict(id='ghostty', name='Ghostty', version='1.3.0')],
        ubuntu=dict(release='Ubuntu 26.04.1 LTS', kernel='7.0.0-示例', updates=None, security=None, reboot=False, checked=1798150000),
        machine=dict(model='示例笔记本电脑', chip='示例处理器', memory=16, disk=dict(total=512 * 10 ** 9, free=286 * 10 ** 9), host='example'))
    doctor = dict(ok=False, items=[dict(name='版本完整', ok=True, detail='入口与配置校验通过'),
                                   dict(name='NetworkManager', ok=True, detail='active'),
                                   dict(name='示例服务', ok=False, detail='未运行，请检查会话启动项')])


class Release(Module):
    name = 'versions'
    actions = ('versions', 'doctor', 'undo')
    trouble = '检查未能完成，请在终端运行 regulus doctor'

    def __init__(self, hub):
        super().__init__(hub)
        self.real = not hub.test or os.getenv('REGULUS_VERSIONS') == 'real'
        self._count = None
        self._counting = False
        self._last = None

    def request(self, key, value):
        self.worker.submit(self.handle, key, value, key=key)

    def handle(self, key, value):
        if key == 'versions':
            self.versions()
        elif key == 'doctor':
            self.hub.post(doctor=self.doctor())
        else:
            self.undo()

    def versions(self):
        """先给出立即可读的版本，更新数量统计完成后再发一次。"""
        if self.real:
            data = dict(project=project(self.hub.root, self.hub.state, self.hub.home), apps=applications(self.hub.root), ubuntu=ubuntu(),
                        machine=machine(self.hub.home))
        else:
            data = json.loads(json.dumps(Simulation.versions))
        stamp = self._stamp() if self.real else 0
        if self._count and self._count[0] == stamp:
            data['ubuntu'].update(updates=self._count[1], security=self._count[2])
        self._last = data
        self.hub.post(versions=data)
        if self._count and self._count[0] == stamp or self._counting:
            return
        self._counting = True

        def count():
            try:
                updates, security = pending() if self.real else (2, 1)
                self.worker.submit(self._counted, stamp, updates, security)
            except (OSError, ValueError, subprocess.SubprocessError):
                self._counting = False  # 保持未知，不猜测数量

        threading.Thread(target=count, name='regulus-apt', daemon=True).start()

    def _stamp(self):
        """软件包状态未变时沿用上次统计。"""
        times = []
        for file in ('/var/lib/dpkg/status', '/var/lib/apt/lists/partial', str(STAMP)):
            try:
                times.append(os.stat(file).st_mtime_ns)
            except OSError:
                times.append(0)
        return tuple(times)

    def _counted(self, stamp, updates, security):
        self._counting = False
        self._count = stamp, updates, security
        if self._last:
            self._last['ubuntu'].update(updates=updates, security=security)
            self.hub.post(versions=self._last)

    def _tool(self):
        tool = manager(self.hub.root, load(self.hub.state / 'installed.json'), self.hub.home)
        if not tool:
            raise Refused('没有找到 regulus 工具，请在项目目录的终端中运行')
        return tool

    def doctor(self):
        if not self.real:
            return json.loads(json.dumps(Simulation.doctor))
        done = subprocess.run([str(self._tool()), 'doctor'], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT, text=True, timeout=40)
        return diagnose(done.stdout, done.returncode)

    def undo(self):
        """只还原本项目管理的登录配置，当前会话保持不变。"""
        if not self.real:
            self.hub.post(message='已撤销本次外观变更，下次登录生效（隔离演示）')
            return
        done = subprocess.run([str(self._tool()), 'rollback'], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT, text=True, timeout=40)
        lines = [line for line in done.stdout.splitlines() if line.strip() and 'ld.so' not in line]
        self.hub.post(message='已撤销本次外观变更，下次登录生效' if not done.returncode
                      else '撤销未完成。' + (lines[-1] if lines else '请在终端运行 regulus doctor'))
        self.versions()
