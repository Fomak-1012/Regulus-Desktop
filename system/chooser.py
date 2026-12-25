"""打开与存储面板。桌面门户的文件选择后端，界面由外壳绘制。

应用经门户请求一个位置，这里只返回用户选定的地址，读写仍由应用自己完成。重名时默认不覆盖。
外壳没有运行、或没能显示面板时，请求原样转交系统自带的对话框。
直接运行本模块即为转交进程，由会话总线在外壳缺席时按需启动。
"""

import fnmatch
import os
import re
import stat
import time
from pathlib import Path

from .files import SUFFIX, kind_of, natural
from .module import ERRORS, Gio, GLib, Module, Refused

NAME = 'org.freedesktop.impl.portal.desktop.regulus'
STOCK = 'org.freedesktop.impl.portal.desktop.gtk'
PATH = '/org/freedesktop/portal/desktop'
FACE = 'org.freedesktop.impl.portal.FileChooser'
REQUEST = 'org.freedesktop.impl.portal.Request'
ARGS = ('<arg type="o" name="handle" direction="in"/><arg type="s" name="app_id" direction="in"/><arg type="s" name="parent_window" direction="in"/>'
        '<arg type="s" name="title" direction="in"/><arg type="a{sv}" name="options" direction="in"/>'
        '<arg type="u" name="response" direction="out"/><arg type="a{sv}" name="results" direction="out"/>')
XML = (f'<node><interface name="{FACE}">' + ''.join(f'<method name="{m}">{ARGS}</method>' for m in ('OpenFile', 'SaveFile', 'SaveFiles'))
       + f'</interface><interface name="{REQUEST}"><method name="Close"/></interface></node>')
DONE, CANCELLED, ENDED = 0, 1, 2
SEEN = 3            # 外壳应在这一秒数内确认已显示，否则改用系统对话框
LIMIT = 4000
LOW = 1 << 20       # 可用空间低于此值时先提醒

TYPES = {
    'pdf': 'PDF 文稿', 'png': 'PNG 图像', 'jpg': 'JPEG 图像', 'jpeg': 'JPEG 图像', 'svg': 'SVG 图像', 'webp': 'WebP 图像', 'gif': 'GIF 图像',
    'tif': 'TIFF 图像', 'tiff': 'TIFF 图像', 'txt': '纯文本', 'md': 'Markdown 文稿', 'csv': 'CSV 表格', 'tsv': 'TSV 表格', 'bib': '参考文献', 'tex': 'LaTeX 文稿',
    'docx': 'Word 文稿', 'doc': 'Word 文稿', 'odt': '文稿', 'xlsx': 'Excel 表格', 'xls': 'Excel 表格', 'ods': '表格', 'pptx': 'PowerPoint 演示', 'ppt': 'PowerPoint 演示',
    'odp': '演示文稿', 'py': 'Python 脚本', 'ipynb': 'Jupyter 笔记本', 'json': 'JSON 文稿', 'html': 'HTML 文稿', 'zip': 'ZIP 归档', 'log': '日志',
}
KIND = {'folder': '文件夹', 'image': '图像', 'table': '表格', 'text': '文本', 'code': '源代码', 'document': '文稿', 'sheet': '表格', 'slides': '演示文稿',
        'archive': '归档', 'audio': '音频', 'video': '视频', 'pdf': 'PDF 文稿', 'other': '文稿'}


def text_of(value):
    """字节数组形式的路径或名称，末尾带零。"""
    data = bytes(value) if not isinstance(value, bytes) else value
    return os.fsdecode(data.rstrip(b'\0'))


def spare(path):
    """同名时在扩展名之前加序号，返回第一个空闲的位置。"""
    stem, tail = path.name, ''
    match = re.fullmatch(r'(.+?)((?:\.tar)?\.[^.\s]{1,12})', path.name)
    if match:
        stem, tail = match.groups()
    counted = re.fullmatch(r'(.*\S) (\d{1,4})', stem)
    stem, number = (counted[1], int(counted[2]) + 1) if counted else (stem, 2)
    while os.path.lexists(path.with_name(f'{stem} {number}{tail}')):
        number += 1
    return path.with_name(f'{stem} {number}{tail}')


def fits(name, rules, sniff=None):
    """文件是否符合应用给出的格式。规则为通配名称或内容类型。"""
    if not rules:
        return True
    low, kind = name.lower(), None
    for form, pattern in rules:
        if form == 0:
            if fnmatch.fnmatchcase(low, pattern.lower()):
                return True
            continue
        if pattern in ('*/*', 'application/octet-stream'):
            return True
        if kind is None:
            kind, unsure = Gio.content_type_guess(name, None)
            if unsure and sniff:
                kind = sniff() or kind
        if pattern.endswith('/*') and kind.startswith(pattern[:-1]) or Gio.content_type_is_a(kind, pattern):
            return True
    return False


class Relay:
    """把请求连同取消动作一并交给系统自带的对话框。"""

    def __init__(self, bus):
        self.bus = bus

    def forward(self, method, args, reply):
        def answered(bus, result):
            try:
                reply.return_value(bus.call_finish(result))
            except GLib.Error as error:
                reply.return_dbus_error('org.freedesktop.portal.Error.Failed', error.message)
        self.bus.call(STOCK, PATH, FACE, method, args, GLib.VariantType('(ua{sv})'), Gio.DBusCallFlags.NONE, (1 << 31) - 1, None, answered)

    def close(self, handle):
        self.bus.call(STOCK, handle, REQUEST, 'Close', None, None, Gio.DBusCallFlags.NONE, 2000, None, None)


class Ask:
    """一次尚未答复的请求。"""

    def __init__(self, number, method, args, reply):
        self.number, self.method, self.args, self.reply = number, method, args, reply
        self.handle, self.app, _, self.title, self.options = args.unpack()
        self.object = 0         # 取消动作的总线对象
        self.shown = False
        self.relayed = False
        o = self.options
        self.kind = 'files' if method == 'SaveFiles' else 'save' if method == 'SaveFile' else 'folder' if o.get('directory') else 'open'
        self.filters = [(name, [tuple(rule) for rule in rules]) for name, rules in o.get('filters', [])]
        current = o.get('current_filter')
        if current:
            current = (current[0], [tuple(rule) for rule in current[1]])
            if current not in self.filters:
                self.filters.insert(0, current)
        self.filter = self.filters.index(current) if current else 0
        self.names = [text_of(n) for n in o.get('files', [])]

    def place(self, fallback):
        """应用指定的位置优先，其次为这个应用上次使用的文件夹。"""
        folder, file, name = self.options.get('current_folder'), self.options.get('current_file'), self.options.get('current_name', '')
        if file:
            file = Path(text_of(file))
            folder, name = file.parent, file.name
        elif folder:
            folder = Path(text_of(folder))
        if not folder or not folder.is_absolute() or not folder.is_dir():
            folder = fallback
        return folder, name.replace('/', '-')

    def describe(self):
        o = self.options
        choices = [dict(id=key, label=label.replace('_', ''), value=value, options=[dict(value=k, text=t) for k, t in options])
                   for key, label, options, value in o.get('choices', [])]
        return dict(id=self.number, kind=self.kind, title=self.title, app=self.app, label=o.get('accept_label', '').replace('_', ''),
                    multiple=bool(o.get('multiple')), filters=[name for name, _ in self.filters], filter=self.filter, choices=choices, names=self.names)


class Chooser(Module):
    name = 'ask'
    actions = ('ask.shown', 'ask.list', 'ask.done', 'ask.cancel', 'ask.folder', 'ask.peek')
    trouble = '无法读取这个文件夹，请选择其他位置'

    def __init__(self, hub):
        super().__init__(hub)
        self.asks = {}
        self.last = {}          # 应用标识 → 上次使用的文件夹，只在内存
        self.count = 0
        self.owner = 0
        self.number = 0
        self.bus = self.relay = None
        self.mark = f'{int(time.time())}'

    def start(self):
        if GLib and (not self.hub.test or os.getenv('REGULUS_LAB') == 'inside'):
            self.worker.submit(self._serve)

    # —— 总线 ——
    def _serve(self):
        self.bus = self.hub.loop.session()
        self.relay = Relay(self.bus)
        self.hub.loop.call(self._register)

    def _register(self):
        faces = Gio.DBusNodeInfo.new_for_xml(XML)
        self.closer = faces.lookup_interface(REQUEST)
        self.number = self.bus.register_object(PATH, faces.lookup_interface(FACE), self._asked, None, None)
        # 外壳缺席期间由转交进程占用名称，恢复后收回
        self.owner = Gio.bus_own_name_on_connection(self.bus, NAME, Gio.BusNameOwnerFlags.REPLACE, None, None)

    def _asked(self, bus, sender, path, face, method, args, reply):
        self.count += 1
        ask = Ask(f'{self.mark}-{self.count}', method, args, reply)
        self.asks[ask.number] = ask

        def close(_bus, _sender, _path, _face, _method, _args, answer):
            answer.return_value(None)
            if ask.relayed:
                self.relay.close(ask.handle)
            else:
                self._answer(ask, ENDED, {})
        ask.object = bus.register_object(ask.handle, self.closer, close, None, None)
        self.worker.submit(self._begin, ask)

    def _begin(self, ask):
        folder, name = ask.place(self._usual(ask.app))
        self.hub.post(ask=dict(ask.describe(), folder=str(folder), name=name, places=self._places()))
        self.worker.submit(self._unseen, ask, key='seen' + ask.number, delay=SEEN)

    def _unseen(self, ask):
        """面板没有出现，不让应用空等。"""
        if ask.number not in self.asks or ask.shown:
            return
        del self.asks[ask.number]
        ask.relayed = True
        self.hub.post(ask=dict(id=ask.number, closed=True))
        self.hub.loop.call(self.relay.forward, ask.method, ask.args, ask.reply)

    def _answer(self, ask, code, results):
        """在总线线程内答复，一次请求只答复一次。"""
        if self.asks.pop(ask.number, None):
            self.bus.unregister_object(ask.object)
            ask.reply.return_value(GLib.Variant('(ua{sv})', (code, results)))
            self.hub.post(ask=dict(id=ask.number, closed=True))

    # —— 位置 ——
    def _usual(self, app):
        home = self.hub.home
        for folder in (self.last.get(app), self.last.get(''), home / 'Documents', home / '文档', home):
            if folder and folder.is_dir():
                return folder
        return Path('/')

    def _places(self):
        """边栏：常用文件夹、文件管理器中的书签与已挂载的磁盘。"""
        home = self.hub.home
        rows, seen = [], set()

        def add(path, name, symbol, group):
            if path and str(path) not in seen and Path(path).is_dir():
                seen.add(str(path))
                rows.append(dict(path=str(path), name=name, symbol=symbol, group=group))
        add(home, '个人', 'home', 'mine')
        for key, usual, name, symbol in (('DESKTOP', 'Desktop', '桌面', 'display'), ('DOCUMENTS', 'Documents', '文稿', 'doc'),
                                         ('DOWNLOAD', 'Downloads', '下载', 'download'), ('PICTURES', 'Pictures', '图片', 'photo')):
            add(GLib.get_user_special_dir(getattr(GLib.UserDirectory, 'DIRECTORY_' + key)) or home / usual, name, symbol, 'mine')
        for name in ('Research', '科研'):
            add(home / name, '科研', 'flask', 'mine')
        try:
            marks = (home / '.config/gtk-3.0/bookmarks').read_text(errors='replace').splitlines()[:30]
        except OSError:
            marks = []
        for line in marks:
            uri, _, name = line.partition(' ')
            path = Gio.File.new_for_uri(uri).get_path()
            if path:
                add(path, name or Path(path).name, 'folder', 'mine')
        add('/', '电脑', 'laptop', 'disk')
        for base in (Path('/media') / home.name, Path('/run/media') / home.name):
            try:
                for item in sorted(base.iterdir()):
                    if os.path.ismount(item):
                        add(item, item.name, 'archive', 'disk')
            except OSError:
                pass
        return rows

    # —— 外壳的请求 ——
    def request(self, key, value):
        self.worker.submit(self.handle, key, value, key='ask.list' if key == 'ask.list' else None)

    def handle(self, key, value):
        if not isinstance(value, dict) or value.get('id') not in self.asks:
            return
        ask = self.asks[value['id']]
        if key == 'ask.shown':
            ask.shown = True
        elif key == 'ask.cancel':
            self.hub.loop.call(self._answer, ask, CANCELLED, {})
        elif key == 'ask.list':
            self._list(ask, value)
        elif key == 'ask.folder':
            self._make(ask, value)
        elif key == 'ask.peek':
            self.hub.grant(value['path'])
            next(m for m in self.hub.modules if m.name == 'preview').request('preview', value['path'])
        else:
            self._settle(ask, value)

    def _tell(self, ask, **data):
        self.hub.post(verdict=dict(id=ask.number, **data))

    def _list(self, ask, value):
        """列出一个文件夹。也接受手动输入的路径，指向文件时定位到它所在的文件夹。"""
        text = str(value['path'])
        path = Path(os.path.normpath(self.hub.home / text[2:] if text.startswith('~/') else self.hub.home if text == '~' else text))
        pick = ''
        if path.is_absolute() and path.is_file():
            path, pick = path.parent, path.name
        result = dict(id=ask.number, path=str(path), name=path.name or '电脑', rows=[], error='', pick=pick, typed=bool(value.get('typed')))
        rules = ask.filters[int(value.get('filter', 0))][1] if ask.filters else []
        rows = []
        try:
            if not path.is_absolute():
                raise FileNotFoundError
            with os.scandir(path) as items:
                for item in items:
                    if item.name.startswith('.') and not value.get('hidden') or item.name.endswith('~'):
                        continue
                    try:
                        info = item.stat()
                    except OSError:
                        continue
                    folder = stat.S_ISDIR(info.st_mode)
                    if not folder and not stat.S_ISREG(info.st_mode):
                        continue
                    kind = kind_of(item.name, folder)
                    tail = Path(item.name).suffix[1:].lower()
                    fit = folder or ask.kind in ('open', 'save') and fits(item.name, rules, lambda: self._sniff(item.path))
                    rows.append(dict(path=item.path, name=item.name, kind=kind, folder=folder, size=None if folder else info.st_size, time=int(info.st_mtime),
                                     type=KIND['folder'] if folder else TYPES.get(tail) or (KIND[kind] if tail in {s[1:] for s in SUFFIX} else f'{tail.upper()} 文稿' if 0 < len(tail) < 6 else '文稿'),
                                     fit=bool(fit)))
                    if len(rows) >= LIMIT:
                        break
        except PermissionError:
            result['error'] = '没有查看这个文件夹的权限'
        except (FileNotFoundError, NotADirectoryError):
            result['error'] = '找不到这个位置'
        except OSError:
            result['error'] = self.trouble
        rows.sort(key=lambda r: natural(r['name']))
        result['rows'] = rows
        result['writable'] = not result['error'] and os.access(path, os.W_OK | os.X_OK)
        chain = [dict(path=str(p), name='电脑' if p == Path('/') else '个人' if p == self.hub.home else p.name) for p in (path, *path.parents)]
        self.hub.post(listing=dict(result, chain=chain))

    @staticmethod
    def _sniff(path):
        """没有扩展名的文件按内容判断。"""
        try:
            return Gio.File.new_for_path(path).query_info('standard::content-type', Gio.FileQueryInfoFlags.NONE, None).get_content_type()
        except GLib.Error:
            return None

    def _make(self, ask, value):
        """新建文件夹。同名时加序号。"""
        base, name = Path(value['path']), str(value['name']).strip()
        fault = self._misnamed(name)
        if fault:
            self._tell(ask, state='name', text=fault)
            return
        path = base / name
        if os.path.lexists(path):
            path = spare(path)
        try:
            path.mkdir()
        except OSError:
            self._tell(ask, state='refused', text=f'无法在“{base.name or "电脑"}”中新建文件夹', detail='这个文件夹是只读的，或磁盘空间不足。请选择其他位置。')
            return
        self._list(ask, dict(path=str(path)))

    @staticmethod
    def _misnamed(name):
        if not name or name in ('.', '..'):
            return '请输入名称'
        if '/' in name or '\0' in name:
            return '名称不能包含“/”'
        if len(os.fsencode(name)) > 255:
            return '名称过长，请缩短'
        return ''

    def _settle(self, ask, value):
        """核对选择。出现问题时只提示，面板与已输入的内容保持不变。"""
        if ask.kind == 'open':
            paths = [Path(p) for p in value['paths']][:1000 if ask.options.get('multiple') else 1]
            lost = next((p for p in paths if not p.exists()), None)
            shut = next((p for p in paths if not os.access(p, os.R_OK)), None)
            if not paths or lost or shut:
                text = '请选择一个文件' if not paths else f'找不到“{lost.name}”' if lost else f'没有打开“{shut.name}”的权限'
                self._tell(ask, state='refused', text=text, detail='文件可能已被移动或删除。' if lost else '')
                return
            self._finish(ask, value, paths, paths[0].parent)
            return
        folder = Path(value['paths'][0] if value.get('paths') else value['folder'])
        if not folder.is_dir():
            self._tell(ask, state='refused', text=f'找不到文件夹“{folder.name}”', detail='它可能已被移动或删除。请选择其他位置。')
            return
        if ask.kind == 'folder':
            self._finish(ask, value, [folder], folder)
            return
        title = folder.name or '电脑'
        if ask.kind == 'files':
            names = ask.names
        else:
            name = str(value['name']).strip()
            fault = self._misnamed(name)
            if fault:
                self._tell(ask, state='name', text=fault)
                return
            names = [name]
        if not os.access(folder, os.W_OK | os.X_OK):
            self._tell(ask, state='refused', text=f'不能在“{title}”中存储', detail='这个文件夹是只读的。请选择其他位置，已输入的名称会保留。')
            return
        room = os.statvfs(folder)
        free = room.f_bavail * room.f_frsize
        if free < LOW and not value.get('low'):
            self._tell(ask, state='low', text='磁盘空间不足', detail=f'“{title}”所在的磁盘只剩 {free // 1024} KB 可用，文件可能无法完整存储。')
            return
        paths = []
        for name in names:
            path = folder / name
            if os.path.lexists(path) or path in paths:
                if ask.kind == 'files' or value.get('keep'):
                    path = spare(path)
                elif path.is_dir():
                    self._tell(ask, state='refused', text=f'“{name}”是一个文件夹', detail='请换一个名称。')
                    return
                elif not value.get('replace'):
                    self._tell(ask, state='exists', text=f'“{name}”已经存在', detail=f'“{title}”中有同名的文件。替换后，原来的内容会被覆盖。', spare=spare(path).name)
                    return
                elif not os.access(path, os.W_OK):
                    self._tell(ask, state='refused', text=f'不能替换“{name}”', detail='这个文件已锁定或为只读。可以保留两者，或换一个名称。')
                    return
            paths.append(path)
        self._finish(ask, value, paths, folder)

    def _finish(self, ask, value, paths, folder):
        self.last[ask.app] = self.last[''] = folder
        while len(self.last) > 60:
            self.last.pop(next(iter(self.last)))
        results = dict(uris=GLib.Variant('as', [p.as_uri() for p in paths]))
        given = value.get('choices') or {}
        if ask.options.get('choices'):
            results['choices'] = GLib.Variant('a(ss)', [(key, str(given.get(key, first))) for key, _, _, first in ask.options['choices']])
        if ask.filters:
            results['current_filter'] = GLib.Variant('(sa(us))', ask.filters[int(value.get('filter', ask.filter))])
        if ask.kind == 'open':
            results['writable'] = GLib.Variant('b', True)
        self.hub.loop.call(self._answer, ask, DONE, results)

    def close(self):
        super().close()
        if not self.bus:
            return
        try:
            # 外壳退出时不让应用空等。面板已经不在，按取消答复
            def leave():
                for ask in list(self.asks.values()):
                    self._answer(ask, ENDED, {})
                Gio.bus_unown_name(self.owner)
                self.bus.unregister_object(self.number)
                self.bus.flush_sync(None)
            self.hub.loop.call(leave)
        except ERRORS:
            pass


def stand_in():
    """外壳缺席时的转交进程。外壳恢复后让出名称，手头的请求结束即退出。"""
    bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
    loop, relay, faces = GLib.MainLoop(), Relay(bus), Gio.DBusNodeInfo.new_for_xml(XML)
    state = dict(busy=0, lost=False)

    def asked(_bus, _sender, _path, _face, method, args, reply):
        handle = args.unpack()[0]
        state['busy'] += 1
        number = bus.register_object(handle, faces.lookup_interface(REQUEST), lambda *a: (relay.close(handle), a[-1].return_value(None)), None, None)

        def ended(_connection, result):
            bus.unregister_object(number)
            try:
                reply.return_value(bus.call_finish(result))
            except GLib.Error as error:
                reply.return_dbus_error('org.freedesktop.portal.Error.Failed', error.message)
            state['busy'] -= 1
            leave()
        bus.call(STOCK, PATH, FACE, method, args, GLib.VariantType('(ua{sv})'), Gio.DBusCallFlags.NONE, (1 << 31) - 1, None, ended)

    def leave():
        if state['lost'] and not state['busy']:
            loop.quit()

    def lost(*_):
        state['lost'] = True
        leave()
    bus.register_object(PATH, faces.lookup_interface(FACE), asked, None, None)
    Gio.bus_own_name_on_connection(bus, NAME, Gio.BusNameOwnerFlags.ALLOW_REPLACEMENT | Gio.BusNameOwnerFlags.DO_NOT_QUEUE, None, lost)
    loop.run()


if __name__ == '__main__':
    stand_in()
