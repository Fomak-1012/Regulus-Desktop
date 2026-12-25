"""隔离测试的公共部分：分段并行、窗口查询、真实按键与指针、截图比较。"""
import json
import os
from pathlib import Path
import subprocess as sp
import sys
import tempfile
import threading
import time

BASE = Path(__file__).resolve().parents[1]
QUIET = ('ld.so', 'dbus-daemon', '[LOG]', 'Got interface', 'pipewire', 'portal', 'Broken pipe', 'kill: No such process', 'SpiRegistry')


def outside(file, names, limit=70, jobs=4, **env):
    """每段使用独立的 HOME、总线与合成器，同时运行，结果逐行汇报。最多同时四段，不挤占正在使用的桌面。"""
    results = {}
    slots = threading.Semaphore(jobs)

    def one(name):
        slots.acquire()
        begun = time.monotonic()
        try:
            done = sp.run([BASE / 'tools/lab', file, '--inside', name], capture_output=True, text=True, errors='replace', timeout=limit,
                          env={**os.environ, 'REGULUS_CONFIG': str(BASE / 'config/hyprland.conf'), **env})
            results[name] = done.returncode, done.stdout + done.stderr, time.monotonic() - begun
        except sp.TimeoutExpired as error:
            results[name] = 1, (error.stdout or b'').decode('utf-8', 'replace') + '\n超时', time.monotonic() - begun
        finally:
            slots.release()

    threads = [threading.Thread(target=one, args=(n,)) for n in names]
    for t in threads:
        t.start()
    for t in threads:
        t.join()
    failed = 0
    for name in names:
        code, text, spent = results[name]
        note = '' if code else next((line for line in text.splitlines() if line.startswith('通过 ')), '')
        failed += not note
        print(f"{name:9s}{'通过' if note else '失败'}  {spent:4.1f} 秒  {note[3:]}")
        if not note:
            print('\n'.join(line for line in text.splitlines() if line.strip() and not any(q in line for q in QUIET))[-3500:])
    return bool(failed)


def main(file, segments, table, **more):
    args = sys.argv[1:]
    if args[:1] == ['--inside']:
        assert os.environ.get('REGULUS_LAB') == 'inside' and str(Path.home()).startswith('/tmp/rg.')
        print('\n通过 ' + table[args[1]](), flush=True)
        return 0
    bad = set(args) - set(segments)
    return '没有这个分段：' + ' '.join(sorted(bad)) if bad else outside(Path(file).resolve(), args or segments, **more)


def run(*args, check=True, **more):
    return sp.run([str(a) for a in args], capture_output=True, text=True, timeout=20, check=check, **more).stdout.strip()


def start(*args, **env):
    """启动会话内的程序。测试结束时随之退出，不会在显示断开后空转。"""
    return sp.Popen(['setpriv', '--pdeathsig', 'KILL', *(str(a) for a in args)], stdin=sp.DEVNULL, stdout=sp.DEVNULL, stderr=sp.DEVNULL, start_new_session=True, env={**os.environ, **env})


def hypr(*args):
    return run('hyprctl', *args, check=False)


def query(kind):
    return json.loads(hypr('-j', *kind.split()) or 'null')


def find(name):
    return next((c for c in query('clients') if c['class'] == name and c['mapped']), None)


def until(test, note, limit=6):
    end = time.monotonic() + limit
    while time.monotonic() < end:
        try:
            if value := test():
                return value
        except (OSError, ValueError, KeyError, TypeError, sp.SubprocessError):
            pass
        time.sleep(.04)
    raise AssertionError(note() if callable(note) else note)


def keys(*steps):
    run(os.environ['REGULUS_INPUT'], *steps)


def copy(text):
    """写入隔离会话的剪贴板。wl-copy 会留在后台，输出不能接管道。"""
    sp.run(['wl-copy', text], stdout=sp.DEVNULL, stderr=sp.DEVNULL, timeout=5, check=True)


def shot(name=None):
    """整屏截图。设置 REGULUS_SHOTS 时另存一份供人工核对。"""
    from PIL import Image
    with tempfile.NamedTemporaryFile(suffix='.png') as f:
        run('grim', '-o', 'RG', f.name)
        image = Image.open(f.name).convert('RGB').copy()
    if name and os.getenv('REGULUS_SHOTS'):
        image.save(Path(os.environ['REGULUS_SHOTS']) / f'{name}.png')
    return image


def changed(before, after, box, level=24):
    """box 为逻辑坐标，返回其中明显变化的逻辑范围。"""
    from PIL import ImageChops
    px = [round(v * 1.5) for v in box]
    diff = ImageChops.difference(before.crop(px), after.crop(px)).convert('L').point(lambda v: 255 if v > level else 0).getbbox()
    return diff and [box[0] + diff[0] / 1.5, box[1] + diff[1] / 1.5, box[0] + diff[2] / 1.5, box[1] + diff[3] / 1.5]


SHELL = BASE / 'shell'


def shell(settings=None, plugins=('glass', 'frame')):
    """按会话启动的同一次序装载插件、外观与外壳。"""
    if settings:
        file = Path.home() / '.local/state/regulus/settings.json'
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(json.dumps(settings))
    env = dict(line.split('=', 1) for line in run('bash', '-c', f'. {BASE}/look/env; env').splitlines() if '=' in line)
    os.environ.update({k: env[k] for k in ('XDG_DATA_DIRS', 'REGULUS_DATA_DIRS', 'FONTCONFIG_FILE', 'PANGO_LANGUAGE', 'XCURSOR_THEME', 'XCURSOR_SIZE',
                                           'FCITX_CONFIG_HOME', 'FCITX_CONFIG_DIRS')})
    for name in plugins:
        assert hypr('plugin', 'load', BASE / f'.build/compositor/regulus-{name}.so') == 'ok', f'{name} 插件未能装载'
        os.environ[f'REGULUS_{name.upper()}'] = '1'
    os.environ['REGULUS_EVAL'] = '1'
    # 部署工具在真实环境中建立同样的样式链接
    for name in ('4', '3'):
        link = Path.home() / f'.config/gtk-{name}.0/gtk.css'
        link.parent.mkdir(parents=True, exist_ok=True)
        if not link.is_symlink():
            link.symlink_to(Path(os.environ['XDG_RUNTIME_DIR']) / f'regulus/gtk{name}.css')
    run(BASE / 'look/apply', 'auto')
    proc = start('quickshell', '-p', SHELL)
    until(lambda: 'regulus-glass-dock' in hypr('layers'), '外壳没有出现', 10)
    time.sleep(.6)
    hypr('dismissnotify')
    return proc


def probe(code):
    """在外壳中求值，仅隔离环境可用。"""
    return ipc('probe', code)


def ipc(*args):
    return run('quickshell', '-p', SHELL, 'ipc', 'call', 'regulus', *args)


def state():
    return json.loads(ipc('state'))


def put(key, value):
    run(BASE / 'bridge.py', 'test ' + json.dumps({'key': key, 'value': value}))


def ime():
    """独立的拼音输入法，配置只写入临时 HOME。"""
    folder = Path.home() / '.config/fcitx5'
    folder.mkdir(parents=True, exist_ok=True)
    (folder / 'profile').write_text('[Groups/0]\nName=Default\nDefault Layout=us\nDefaultIM=pinyin\n\n[Groups/0/Items/0]\nName=keyboard-us\nLayout=\n\n'
                                    '[Groups/0/Items/1]\nName=pinyin\nLayout=\n\n[GroupOrder]\n0=Default\n')
    (folder / 'config').write_text('[Hotkey]\nEnumerateWithTriggerKeys=True\nModifierOnlyKeyTimeout=250\n[Hotkey/TriggerKeys]\n0=Control+space\n1=Shift_L\n'
                                   '[Hotkey/PrevPage]\n0=minus\n1=Page_Up\n[Hotkey/NextPage]\n0=equal\n1=Page_Down\n[Behavior]\nDefaultPageSize=7\nShowInputMethodInformation=False\n')
    proc = start('fcitx5', '-D', '--disable', 'cloudpinyin,clipboard,quickphrase,notifications')
    until(lambda: sp.run(['fcitx5-remote', '--check'], capture_output=True).returncode == 0, '输入法没有启动')
    time.sleep(.3)
    return proc


def chinese(on=True):
    """直接切换状态，不经过应用。"""
    want = 'pinyin' if on else 'keyboard-us'

    def ready():
        run('fcitx5-remote', '-s', want)
        time.sleep(.12)
        return run('fcitx5-remote', '-n') == want
    until(ready, f'输入法没有切换到 {want}', 3)
    time.sleep(.15)
