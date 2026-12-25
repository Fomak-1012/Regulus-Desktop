"""正在播放的内容。通过会话总线的 MPRIS 接口，只在面板显示时订阅。"""

from pathlib import Path
from urllib.parse import unquote, urlparse

from .module import ERRORS, Gio, GLib, Module, Refused

PREFIX = 'org.mpris.MediaPlayer2.'
OBJECT = '/org/mpris/MediaPlayer2'
PLAYER = 'org.mpris.MediaPlayer2.Player'
PROPS = 'org.freedesktop.DBus.Properties'
DAEMON = ('org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus')


def cover(url):
    """只接受本机图片，不为封面联网。"""
    parts = urlparse(str(url or ''))
    if parts.scheme != 'file' or parts.netloc not in ('', 'localhost'):
        return None
    file = Path(unquote(parts.path))
    try:
        return str(file) if file.is_file() and file.stat().st_size < 20 << 20 else None
    except OSError:
        return None


def describe(player, app):
    data = player.get('Metadata') or {}
    artist = data.get('xesam:artist') or []
    if isinstance(artist, str):
        artist = [artist]
    title = str(data.get('xesam:title') or '').strip()
    if not title and data.get('xesam:url'):
        title = unquote(Path(urlparse(str(data['xesam:url'])).path).name)
    if not title and player.get('PlaybackStatus') != 'Playing':
        return None
    return dict(app=app, title=(title or '未命名内容')[:200], artist='、'.join(map(str, artist))[:200],
                playing=player.get('PlaybackStatus') == 'Playing', art=cover(data.get('mpris:artUrl')),
                next=bool(player.get('CanGoNext')), previous=bool(player.get('CanGoPrevious')))


class Media(Module):
    name = panel = 'media'
    actions = ('media',)
    trouble = '正在播放的应用没有响应'

    def __init__(self, hub):
        super().__init__(hub)
        self._signals = []
        self._sim = None
        self._current = None

    def _ask(self, name, path, interface, method, signature='()', *args):
        return self.hub.loop.session().call_sync(name, path, interface, method, GLib.Variant(signature, args), None,
                                                 Gio.DBusCallFlags.NO_AUTO_START, 700, None).unpack()

    def read(self):
        if self._sim is not None:
            return dict(self._sim) or None
        found = []
        for name in self._ask(*DAEMON, 'ListNames')[0]:
            if not name.startswith(PREFIX):
                continue
            try:
                player = self._ask(name, OBJECT, PROPS, 'GetAll', '(s)', PLAYER)[0]
                app = self._ask(name, OBJECT, PROPS, 'GetAll', '(s)', PREFIX[:-1])[0].get('Identity')
                info = describe(player, app or name[len(PREFIX):].split('.')[0])
            except ERRORS:
                continue  # 播放器刚退出或没有响应
            if info:
                found.append((not info['playing'], name != self._current, name, info))
        if not found:
            self._current = None
            return None
        _, _, self._current, info = min(found, key=lambda item: item[:3])
        return info

    def opened(self):
        self.refresh()
        if self._signals or not self.watched or self._sim is not None:
            return
        bus = self.hub.loop.session()
        flags = Gio.DBusSignalFlags

        def subscribe():
            return [bus.signal_subscribe(None, PROPS, 'PropertiesChanged', OBJECT, None, flags.NONE,
                                         lambda *_: self.nudge(.08)),
                    bus.signal_subscribe(DAEMON[0], DAEMON[2], 'NameOwnerChanged', DAEMON[1], PREFIX[:-1],
                                         flags.MATCH_ARG0_NAMESPACE, lambda *_: self.nudge(.15))]

        self._signals = self.hub.loop.call(subscribe)

    def closed(self):
        super().closed()
        signals, self._signals = self._signals, []
        for number in signals:
            self.hub.loop.call(self.hub.loop.session().signal_unsubscribe, number)

    def handle(self, key, value):
        method = {'toggle': 'PlayPause', 'next': 'Next', 'previous': 'Previous'}.get(value)
        if not method:
            raise ValueError
        if self._sim is not None:
            if value == 'toggle':
                self._sim['playing'] = not self._sim.get('playing')
            self.refresh()
            return
        if not self._current:
            self.read()
        if not self._current:
            raise Refused('没有正在播放的内容')
        self._ask(self._current, OBJECT, PLAYER, method)
        self.nudge(.15)

    def simulate(self, value):
        self._sim = value
        self.nudge(0)
