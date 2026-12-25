"""音量、亮度与麦克风按键。连续按键合并为一个目标值，只写入和提示最终结果。"""

import threading

STEP = 5
KEYS = {'vol+': 'volume', 'vol-': 'volume', 'mute': 'volume',
        'bright+': 'brightness', 'bright-': 'brightness', 'mic': 'mic'}


def apply(value, muted, key):
    """单次按键的效果。调高音量会解除静音，调到零不等于静音。"""
    if key in ('mute', 'mic'):
        return value, not muted
    value = min(100, max(1 if key.startswith('bright') else 0, value + (STEP if key[-1] == '+' else -STEP)))
    return value, muted and key != 'vol+'


class Keys:
    def __init__(self, backend, submit, post):
        self._backend = backend
        self._submit = submit
        self._post = post
        self._lock = threading.Lock()
        self._waiting = []
        self._busy = False

    def press(self, key):
        """主循环调用，立即返回。处理期间到达的按键一并计入下一次写入。"""
        with self._lock:
            self._waiting.append(key)
            if self._busy:
                return
            self._busy = True
        self._submit(self._flush)

    def _flush(self):
        try:
            while True:
                with self._lock:
                    keys, self._waiting = self._waiting, []
                    if not keys:
                        self._busy = False
                        return
                for kind in dict.fromkeys(KEYS[key] for key in keys):
                    self._settle(kind, [key for key in keys if KEYS[key] == kind])
        except BaseException:
            with self._lock:
                self._busy = False
                self._waiting.clear()
            raise

    def _settle(self, kind, keys):
        try:
            value, muted = self._backend.device.level(kind)
        except Exception:
            self._post(message={'volume': '没有可用的声音输出', 'mic': '没有可用的麦克风'}.get(kind, '未找到可调节的屏幕背光'))
            return
        before = value, muted
        for key in keys:
            value, muted = apply(value, muted, key)
        error = ''
        if value != before[0]:
            error = self._backend.action(kind, value)
        if muted != before[1] and not error:
            error = self._backend.action('mic' if kind == 'mic' else 'muted', muted)
        self._post(**(dict(message=error) if error else dict(hud=dict(kind=kind, value=value, muted=muted))))
