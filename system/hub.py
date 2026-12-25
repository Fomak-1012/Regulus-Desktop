"""各模块共用的会话信息：目录、权限、放行的文件与事件出口。"""

import fcntl
import os
from collections import OrderedDict
from pathlib import Path

from .module import Loop, Refused


class Hub:
    def __init__(self, root, post, test, home=None, runtime=None, state=None, permit=None, sample=None):
        self.root = Path(root)
        self.post = post
        self.test = test
        self.home = Path(home or Path.home())
        self.runtime = Path(runtime or os.environ['XDG_RUNTIME_DIR']) / 'regulus'
        self.state = Path(state) if state else Path(os.getenv('XDG_STATE_HOME') or self.home / '.local/state') / 'regulus'
        self.loop = Loop()
        self.modules = []
        self.lock = None
        self._permit = permit or (lambda: test)
        self.sample = sample or (lambda: None)
        self._granted = OrderedDict()

    def permit(self):
        """设备类操作只在本机活动的 Regulus 会话中放行，测试使用合成设备。"""
        if not self._permit():
            raise Refused('仅可在本机活动的 Regulus 独立会话中调节设备')

    def locked(self):
        """session lock 在锁屏期间持有文件锁。"""
        if self.lock is not None:
            return self.lock
        signature = os.getenv('HYPRLAND_INSTANCE_SIGNATURE')
        if not signature:
            return False
        try:
            with open(self.runtime.parent / 'hypr' / signature / 'regulus-lock') as f:
                fcntl.flock(f, fcntl.LOCK_SH | fcntl.LOCK_NB)
            return False
        except BlockingIOError:
            return True
        except OSError:
            return False

    def grant(self, path):
        """用户在文件管理器中选中、或由本机生成的文件，允许后续打开与预览。"""
        self._granted[str(path)] = True
        self._granted.move_to_end(str(path))
        while len(self._granted) > 400:
            self._granted.popitem(last=False)

    def accept(self, value):
        """核对外壳传来的路径。范围外、含链接或不存在的一律拒绝。"""
        from .files import inside, roots
        if not isinstance(value, str) or not value or len(value) > 4096 or '\0' in value:
            raise Refused('文件路径无效')
        path = Path(value)
        if value not in self._granted and not inside(path, roots(self.home)):
            raise Refused('只能使用文稿、下载、桌面与科研文件夹中的文件')
        if not path.exists():
            raise Refused('文件已被移动或删除')
        return path

    def changed(self, topic):
        for module in self.modules:
            notice = getattr(module, 'noticed', None)
            if notice:
                module.worker.submit(notice, topic, key='noticed')
