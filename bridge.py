#!/usr/bin/python3
"""Quickshell 的会话桥接。主循环只分发事件，较慢的读写由各模块线程完成。接口见 docs/interface.md。"""
import json, os, re, selectors, signal, socket, sys, time
from pathlib import Path
from queue import Empty, SimpleQueue

root = Path(__file__).resolve().parent
home = Path.home()
private = Path(os.getenv('XDG_STATE_HOME') or home/'.local/state')/'regulus'
runtime = Path(os.environ['XDG_RUNTIME_DIR'])
signature = os.environ['HYPRLAND_INSTANCE_SIGNATURE']
addr = str(runtime/('rg-' + signature[-32:] + '.sock'))
prefs = private/'settings.json'
test = os.getenv('REGULUS_TEST') == '1'
# 其余动作由外壳处理，原样转为 command 事件，外壳忽略不认识的名字。
action = re.compile(r'[a-z][a-z-]{0,31}')
keys = ('vol+','vol-','mute','bright+','bright-','mic')
players = {'play':'toggle','next':'next','previous':'previous'}
devices = ('profile','wifi','bluetooth','volume','brightness','muted','mic','full')
def emit(**data):
    print(json.dumps(data, ensure_ascii=False), flush=True)

def notify(command):
    sock = socket.socket(socket.AF_UNIX,socket.SOCK_DGRAM)
    sock.sendto(command.encode(),addr)

def shade(source):
    """自选壁纸上缘的明暗，0–1。菜单栏据此选用深色或浅色文字。"""
    from gi.repository import GdkPixbuf
    from urllib.parse import unquote,urlparse
    image=GdkPixbuf.Pixbuf.new_from_file_at_scale(unquote(urlparse(source).path),64,64,True)
    n,row,data=image.get_n_channels(),image.get_rowstride(),image.get_pixels()
    rows=range(max(1,round(image.get_height()*.05)))
    spots=[y*row+x*n for y in rows for x in range(image.get_width())]
    return round(sum(.2126*data[i]+.7152*data[i+1]+.0722*data[i+2] for i in spots)/len(spots)/255,3)

def settings(post, applied):
    """返回写入函数。文件损坏时只读默认值，绝不覆盖原件。"""
    from system.backend import save_state
    from system.preferences import accepts, defaults, valid
    info = defaults()
    if test: info['terminal']='match'
    try:
        if prefs.is_symlink(): raise ValueError
        original=prefs.read_bytes() if prefs.is_file() else None
        if prefs.exists():
            p = json.loads(prefs.read_text())
            if not valid(p):
                raise ValueError
            # 早先版本保存时会写入全部默认值，其中“放大”默认关闭。尚无 minIcon 的文件按新默认处理，之后以用户的选择为准
            if 'minIcon' not in p: p.pop('zoom', None)
            info.update(p)
    except (OSError, ValueError):
        post(message='设置文件损坏，请用 regulus doctor 检查')
        return info, None
    def change(k,v):
        nonlocal original
        if prefs.is_symlink() or (prefs.read_bytes() if prefs.exists() else None)!=original:
            post(message='外观文件已被修改，请重启外壳后再保存')
            return
        if k=='wallpaper' and v:
            from gi.repository import GdkPixbuf
            from urllib.parse import urlparse,unquote
            image=Path(unquote(urlparse(v).path)).expanduser().resolve()
            if not image.is_file() or not GdkPixbuf.Pixbuf.get_file_info(str(image))[0]:
                post(message='无法读取这张图片，请选择本地 PNG 或 JPEG')
                return
            v=image.as_uri()
        elif not accepts(k,v): return
        save_state(prefs, {**info,k:v})
        original=prefs.read_bytes()
        info[k]=v
        post(settings=dict(info))
        if k=='wallpaper': post(shade=shade(v) if v else None)
        applied(k,v)
    return info, change

def serve():
    from system.audio import Audio
    from system.backend import Backend
    from system.bluetooth import Bluetooth
    from system.capture import Capture
    from system.chooser import Chooser
    from system.clipboard import Clipboard
    from system.displays import Displays
    from system.files import Files
    from system.frame import FrameHints
    from system.hub import Hub
    from system.keys import Keys
    from system.media import Media
    from system.module import Refused, Worker
    from system.network import Network
    from system.paper import Paper
    from system.preview import Preview
    from system.release import Release
    from system.sensors import Sensors
    from system.uevent import PowerEvents
    os.umask(0o077)
    sel=selectors.DefaultSelector()
    sock=socket.socket(socket.AF_UNIX,socket.SOCK_DGRAM)
    if os.path.lexists(addr):
        try:
            notify('refresh')
            return
        except ConnectionRefusedError:
            os.unlink(addr)
    sock.bind(addr)
    read,write=socket.socketpair()
    read.setblocking(False)
    write.setblocking(False)
    sel.register(sock,1)
    sel.register(sys.stdin,1)
    sel.register(read,1)
    queue=SimpleQueue()
    def post(**data):
        """任意线程可用。只由主循环写标准输出，行与行不会交错。"""
        queue.put(data)
        try: write.send(b'.')
        except OSError: pass
    def flush():
        while True:
            try: emit(**queue.get_nowait())
            except Empty: return
    hub=Hub(root,post,test)
    modules=hub.modules
    for kind in (Audio,Network,Bluetooth,Media,Displays,Files,Preview,Paper,Chooser,Clipboard,Capture,Release,Sensors):
        try:
            module=kind(hub)
            module.start()
            modules.append(module)
        except Exception as error: post(message=str(error) if isinstance(error,Refused) else kind.trouble)
    actions={name:m for m in modules for name in m.actions}
    named={m.panel or m.name:m for m in modules}
    named.update({m.name:m for m in modules})
    def applied(k,v):
        module=named.get('clip') if k=='clipboard' else None
        if module: module.configure(v)
        if k=='still' and v: hardware.submit(frames.release,key='release')
    saving=Worker('settings',lambda error:post(message='无法保存或读取设置，请检查文件和权限'))
    state,change=settings(post,applied)
    post(settings=dict(state))
    if test and os.environ.get('REGULUS_READONLY')=='1':
        # 只读取真实硬件。随后恢复标记，由桥接启动的程序仍处于测试环境。
        os.environ.pop('REGULUS_LIVE',None)
        os.environ.pop('REGULUS_TEST',None)
        device=Backend()
        os.environ['REGULUS_TEST']='1'
    else: device=Backend()
    hub._permit=device._ready
    hardware=Worker('hardware',lambda error:post(message='设备服务未响应，请用 regulus doctor 检查'))
    frames=FrameHints(device,hardware,lambda: state['still'] or hub.locked())
    last={}
    def sample(k=None,v=None):
        err=device.action(k,v) if k else device.tick()
        info=device.snapshot()
        frames.update(info)
        if info!=last.get('info'):
            last['info']=info
            post(hardware=info)
        # 持续存在的故障只提示一次，主动操作的失败每次都提示。
        if err and (k or err!=last.get('error')): post(message=err)
        last['error']=err
    def refresh(): hardware.submit(sample,key='sample')
    hub.sample=refresh
    def finished(**data):
        post(**data)
        hardware.submit(sample,key='sample',delay=.2)
    pressed=Keys(device,lambda job:hardware.submit(job),finished)
    def simulate(name,value):
        if name=='hardware':
            def step():
                device.device.data.update(value)
                sample()
            hardware.submit(step)
        elif name in named: named[name].worker.submit(named[name].simulate,value)
    def handle(obj):
        key=obj.get('key','')
        val=obj.get('value')
        if key=='refresh': refresh()
        elif key=='window-motion' and not state['still']: frames.request(window=True)
        elif key in state:
            if change: saving.submit(change,key,val,key=key)
            else: post(message='请先恢复损坏的设置文件')
        elif key=='watch':
            wanted=set(val) if isinstance(val,list) else set()
            for m in modules:
                if m.panel: m.watch(m.panel in wanted)
        elif key=='key':
            if val in keys: pressed.press(val)
            elif val in players: handle(dict(key='media',value=players[val]))
        elif key in devices: hardware.submit(sample,key,val,key=key)
        elif key in actions: actions[key].request(key,val)
        elif test and key=='simulate': simulate('hardware',val)
        elif test and key.startswith('simulate.'): simulate(key[9:],val)
    def quit_signal(*_): raise SystemExit
    signal.signal(signal.SIGTERM,quit_signal)
    applied('clipboard',state['clipboard'])
    if state['wallpaper']: saving.submit(lambda:post(shade=shade(state['wallpaper'])),key='shade',delay=.3)
    due=tick=0
    buf=b''
    pending=None
    power=PowerEvents(sel,device._live)
    try:
        while True:
            flush()
            now=time.monotonic()
            if power.ready(now) or now>=tick: refresh()
            if now>=tick:
                # 复用会话文件锁，菜单锁屏退出后也能恢复通知。测试由合成事件驱动。
                if not test:
                    locked=hub.locked()
                    if locked!=last.get('locked'):
                        hub.changed('locked')
                        last['locked']=locked
                    emit(command='locked' if locked else 'unlocked')
                tick=now+10
            if pending and now>=due:
                emit(gesture=pending)
                due=now+1/60
                pending=None
            for event,_ in sel.select(max(0,min(tick,due if pending else tick,power.due)-now)):
                if event.fileobj==sock:
                    s=sock.recv(65536).decode(errors='replace')
                    if s in keys: pressed.press(s)
                    elif s=='refresh': refresh()
                    elif s in players: handle(dict(key='media',value=players[s]))
                    elif test and s.startswith('test '):
                        try: handle(json.loads(s[5:]))
                        except (ValueError,TypeError,AttributeError): emit(message='测试指令格式有误')
                    elif action.fullmatch(s):
                        if s=='locked': hardware.submit(frames.release,key='release')
                        if s in ('locked','unlocked'): hub.changed('locked')
                        if s!='grid' or test: emit(command=s)
                    else:
                        a=s.split()
                        if len(a)!=3 or a[0] not in ('top','dock','overview','workspace') or a[2] not in ('begin','move','end','cancel'): continue
                        try: a[1]=max(-1,min(1,float(a[1])))
                        except ValueError: continue
                        if a[2] in ('begin','move') and not state['still']: frames.request()
                        if a[2]=='move': pending=a
                        else:
                            pending=None
                            emit(gesture=a)
                elif event.fileobj==read:
                    read.recv(4096)
                elif event.fileobj is power.sock:
                    power.receive()
                else:
                    chunk=os.read(0,65536)
                    if not chunk: return
                    buf+=chunk
                    while b'\n' in buf:
                        line,buf=buf.split(b'\n',1)
                        try: handle(json.loads(line))
                        except (OSError,ValueError,TypeError,AttributeError): emit(message='无法保存或读取设置，请检查文件和权限')
    finally:
        power.close()
        Path(addr).unlink(missing_ok=True)
        # 先还原设备，再停止各模块，未完成的读取不拖延退出。
        hardware.close(1.5)
        frames.release()
        device.close()
        for m in modules:
            try: m.close()
            except Exception: pass
        saving.close()
        hub.loop.close()
if __name__=='__main__':
    if len(sys.argv)>1: notify(' '.join(sys.argv[1:]))
    else: serve()
