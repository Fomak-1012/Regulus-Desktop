"""后端模块的公共部分。每个模块一条线程，慢操作串行执行且互不影响。"""

import os
import shutil
import stat
import subprocess
import tempfile
import threading
import time
from pathlib import Path

try:
    from gi.repository import Gio, GLib
except ImportError:
    Gio = GLib = None

ERRORS = (OSError, ValueError, KeyError, TypeError, IndexError, RuntimeError, subprocess.SubprocessError)
if GLib:
    ERRORS += (GLib.Error,)


UNSENT = object()  # 与任何内容都不相等，面板打开后首次读取必定发送


class Refused(RuntimeError):
    """可以直接展示给用户的失败原因。"""


class Worker:
    """按到期时间执行任务。相同 key 只保留最后一次参数，不排长队。"""

    def __init__(self, name, failed=None):
        self.name = name
        self._failed = failed or (lambda error: None)
        self._cond = threading.Condition()
        self._jobs = []
        self._thread = None
        self._stopped = False

    def submit(self, job, *args, key=None, delay=0):
        due = time.monotonic() + delay
        with self._cond:
            if self._stopped:
                return
            if key is not None:
                for item in self._jobs:
                    if item[1] == key:
                        item[0] = min(item[0], due)
                        item[2:] = [job, args]
                        self._cond.notify()
                        return
            self._jobs.append([due, key, job, args])
            if not self._thread:
                self._thread = threading.Thread(target=self._run, name='regulus-' + self.name, daemon=True)
                self._thread.start()
            self._cond.notify()

    def cancel(self, key):
        with self._cond:
            self._jobs = [item for item in self._jobs if item[1] != key]

    def _run(self):
        while True:
            with self._cond:
                while True:
                    if self._stopped:
                        return
                    now = time.monotonic()
                    if not self._jobs:
                        if not self._cond.wait(20) and not self._jobs:
                            self._thread = None
                            return
                        continue
                    item = min(self._jobs, key=lambda item: item[0])
                    if item[0] <= now:
                        self._jobs.remove(item)
                        break
                    self._cond.wait(item[0] - now)
            try:
                item[2](*item[3])
            except Exception as error:  # 单个模块的异常不影响其他模块
                try:
                    self._failed(error)
                except Exception:
                    pass

    def close(self, wait=.3):
        with self._cond:
            self._stopped = True
            self._jobs.clear()
            self._cond.notify()
            thread = self._thread
        if thread and thread is not threading.current_thread():
            thread.join(wait)


class Loop:
    """总线信号与文件监视使用的 GLib 线程，首次使用时启动。"""

    def __init__(self):
        self._lock = threading.Lock()
        self._context = None
        self._loop = None
        self._session = None

    def _start(self):
        with self._lock:
            if self._context:
                return
            self._context = GLib.MainContext.new()
            self._loop = GLib.MainLoop.new(self._context, False)
            ready = threading.Event()

            def run():
                self._context.push_thread_default()
                ready.set()
                self._loop.run()
                self._context.pop_thread_default()

            threading.Thread(target=run, name='regulus-bus', daemon=True).start()
            ready.wait(2)

    def call(self, job, *args):
        """在事件线程内执行并取回结果。"""
        if not GLib:
            raise Refused('缺少 python3-gi')
        self._start()
        done = threading.Event()
        result = []

        def step(*_):
            try:
                result.append((True, job(*args)))
            except Exception as error:
                result.append((False, error))
            done.set()
            return GLib.SOURCE_REMOVE

        source = GLib.idle_source_new()
        source.set_callback(step)
        source.attach(self._context)
        if not done.wait(4):
            raise Refused('会话总线未响应')
        good, value = result[0]
        if not good:
            raise value
        return value

    def attach(self, source):
        source.attach(self._context)

    def session(self):
        """会话总线连接。断开时不结束整个桥接进程。"""
        with self._lock:
            if not self._session or self._session.is_closed():
                self._session = Gio.bus_get_sync(Gio.BusType.SESSION, None)
                self._session.set_exit_on_close(False)
            return self._session

    def close(self):
        if self._loop:
            self._loop.quit()


class Module:
    """模块基类。handle 与 refresh 只在本模块线程内执行。"""

    name = ''       # 发往外壳的字段
    panel = ''      # watch 使用的名称
    actions = ()    # 处理的 key

    def __init__(self, hub):
        self.hub = hub
        self.watched = False
        self._sent = UNSENT
        self.worker = Worker(self.name or self.panel or type(self).__name__, self.failed)

    def failed(self, error):
        self.hub.post(message=str(error) if isinstance(error, Refused) else self.trouble)

    trouble = '部分功能暂时不可用，请运行 regulus doctor 检查'

    def start(self):
        pass

    def request(self, key, value):
        """主循环调用，只登记任务。默认同名请求以最后一次为准。"""
        self.worker.submit(self.handle, key, value, key=key)

    def handle(self, key, value):
        raise NotImplementedError

    def watch(self, on):
        if on != self.watched:
            self.watched = on
            if on:
                self._sent = UNSENT
                self.worker.submit(self.opened, key='opened')
            else:
                self.worker.submit(self.closed, key='opened')

    def opened(self):
        self.refresh()

    def closed(self):
        self.worker.cancel('refresh')

    def refresh(self):
        self.publish(self.read())

    def read(self):
        raise NotImplementedError

    def nudge(self, delay=.25):
        """收到变化信号后稍候再读，密集信号只读一次。"""
        if self.watched:
            self.worker.submit(self.refresh, key='refresh', delay=delay)

    def publish(self, data, force=False):
        if force or data != self._sent:
            self._sent = data
            self.hub.post(**{self.name: data})

    def simulate(self, value):
        """仅测试环境调用，改写合成数据。"""

    def close(self):
        self.worker.close()


def private(path):
    """建立仅本人可读的目录。拒绝符号链接和他人目录。"""
    path = Path(path)
    path.mkdir(mode=0o700, parents=True, exist_ok=True)
    info = path.lstat()
    if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid():
        raise Refused('私有目录不可用，请检查 ' + path.name)
    if info.st_mode & 0o077:
        path.chmod(0o700)
    return path


def write(path, data, mode=0o600):
    """先写临时文件再替换，失败时保留原件。"""
    path = Path(path)
    if path.is_symlink():
        raise ValueError
    with tempfile.NamedTemporaryFile(dir=path.parent, prefix='.', delete=False) as f:
        try:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
            os.chmod(f.name, mode)
            os.replace(f.name, path)
        finally:
            Path(f.name).unlink(missing_ok=True)


def started(pid):
    """进程的启动时刻，用于识别进程号复用。进程不存在时返回 None。"""
    try:
        text = Path(f'/proc/{int(pid)}/stat').read_text()
    except (OSError, ValueError):
        return None
    fields = text.rpartition(')')[2].split()
    return None if fields[0] in 'ZX' else int(fields[19])


def tool(name, root=None):
    """优先使用随版本安装的程序，其次为构建目录与系统路径。"""
    root = Path(root) if root else Path(__file__).resolve().parents[1]
    for folder in (root / 'bin', root / '.build/runtime/bin', root / '.build/root/usr/bin'):
        file = folder / name
        if file.is_file() and os.access(file, os.X_OK):
            return str(file)
    return shutil.which(name)


def run(args, timeout=4, data=None, env=None, check=True, text=True):
    """限时执行一次外部程序，不经过 shell。"""
    result = subprocess.run([str(a) for a in args], input=data, timeout=timeout, check=check,
                            stdin=None if data is not None else subprocess.DEVNULL,
                            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=text,
                            env={**os.environ, 'LC_ALL': 'C.UTF-8', **(env or {})})
    return result.stdout


def spawn(args, env=None):
    """启动独立程序，不继承桥接的输入输出。"""
    return subprocess.Popen([str(a) for a in args], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                            stderr=subprocess.DEVNULL, start_new_session=True, env=env)
