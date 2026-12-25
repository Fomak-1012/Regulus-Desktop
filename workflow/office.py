import hashlib
import os
from pathlib import Path
import shutil


LOCK = Path(__file__).with_name("office.lock")
BASE = Path(os.environ.get('REGULUS_OFFICE_BASE',Path.home()/'.local/opt/regulus-office'))
ROOT = BASE/('26.2-'+hashlib.sha256(LOCK.read_bytes()).hexdigest()[:10])
PROGRAM = ROOT/'usr/lib/libreoffice/program'


def environment(uno=False):
    env = os.environ.copy()
    env['LD_LIBRARY_PATH'] = ':'.join(map(str, (PROGRAM, ROOT/'usr/lib/x86_64-linux-gnu', ROOT/'usr/lib')))
    env['URE_BOOTSTRAP'] = 'vnd.sun.star.pathname:'+str(PROGRAM/'fundamentalrc')
    if uno:
        env['PYTHONPATH'] = f"{ROOT}/usr/lib/python3/dist-packages:{PROGRAM}"
    return env


def command(profile):
    return [str(PROGRAM/'soffice'), '-env:UserInstallation='+profile.as_uri(),
            '--nologo', '--nofirststartwizard']


def defaults():
    """在用户配置之下加一层只读默认值：图标随当前深浅，首次打开的窗口大小适合本机屏幕。

    自动检测在这套精简安装中总是选到深色图标。用户在 LibreOffice 里的选择写在自己的配置中，仍然优先。
    """
    look = Path(__file__).resolve().parents[1]/'look/office'
    rows = (line.partition('=') for line in (PROGRAM/'fundamentalrc').read_text().splitlines())
    layers = next((value for key,_,value in rows if key=='CONFIGURATION_LAYERS'),'')
    if ' user:' not in layers or not (look/'common').is_dir():
        return []
    from gi.repository import Gio
    dark = Gio.Settings.new('org.gnome.desktop.interface').get_string('color-scheme')=='prefer-dark'
    mine = ' '.join('xcsxcu:'+(look/name).as_uri() for name in ('common','dark' if dark else 'light'))
    return ['-env:CONFIGURATION_LAYERS='+layers.replace(' user:',f' {mine} user:',1)]


def open_document(kind, path=None):
    options = {'document': [], 'writer': ['--writer'], 'sheet':['--calc'], 'slides':['--impress'], 'draw':['--draw']}
    extra = [str(Path(path).resolve(strict=True))] if path else options[kind]
    global_suite = shutil.which('libreoffice')
    if global_suite:
        os.execv(global_suite, [global_suite, *extra])
    if not (PROGRAM/'soffice').is_file():
        raise RuntimeError("请从项目目录运行 workflow/office-build 重建文档组件")
    args = command(Path.home()/'.local/share/regulus-office/profile')+defaults()+extra
    env = environment()
    env['SAL_USE_VCLPLUGIN'] = 'gtk3'
    os.execve(args[0],args,env)
