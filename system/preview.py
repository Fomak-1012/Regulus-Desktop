"""空格快速预览。文件管理器把实际选中的文件交给会话总线上的预览服务，桥接负责解析内容。"""

import csv
import hashlib
import io
import os
import re
import struct
import subprocess
import zlib
from pathlib import Path

from .files import entry, kind_of, natural
from .module import ERRORS, Gio, GLib, Module, Refused, Worker, private, run

TEXT_LIMIT = 256 << 10
TABLE_LIMIT = 4 << 20
LINE_LIMIT = 4000
ROWS, COLUMNS, CELL = 500, 50, 300
NATIVE = {'.png', '.jpg', '.jpeg', '.gif', '.bmp', '.svg', '.ico', '.xbm', '.xpm', '.ppm'}
PIXELS = 48_000_000
CACHE = 64

NAME = 'org.gnome.NautilusPreviewer'
PATH = '/org/gnome/NautilusPreviewer'
FACE = 'org.gnome.NautilusPreviewer2'
XML = f'''<node><interface name="{FACE}">
<method name="ShowFile"><arg type="s" name="uri"/><arg type="s" name="windowHandle"/>
<arg type="b" name="closeIfAlreadyShown"/><arg type="s" name="activationToken"/></method>
<method name="Close"/>
<signal name="SelectionEvent"><arg type="u" name="direction"/></signal>
<property name="Visible" type="b" access="read"/><property name="ParentHandle" type="s" access="read"/>
</interface></node>'''
# GtkDirectionType。文件管理器收到后自行移动选中项，再次调用 ShowFile。
DIRECTION = {'up': 2, 'down': 3, 'left': 4, 'right': 5, -1: 4, 1: 5}


def decode(data, partial=False):
    """识别常见编码。返回文本，内容不是文本时返回 None。"""
    for mark, code in ((b'\xef\xbb\xbf', 'utf-8'), (b'\xff\xfe', 'utf-16-le'), (b'\xfe\xff', 'utf-16-be')):
        if data.startswith(mark):
            return data[len(mark):].decode(code, 'replace')
    if b'\0' in data[:4096]:
        half = data[:4096]
        for code, odd in (('utf-16-le', half[1::2]), ('utf-16-be', half[::2])):
            if len(half) > 3 and odd.count(0) > .6 * len(odd):
                return data[:len(data) // 2 * 2].decode(code, 'replace')
        return None
    for code in ('utf-8', 'gb18030'):
        # 截断处可能落在一个字的中间，最多舍去 3 个字节。
        for cut in range(4 if partial else 1):
            try:
                text = data[:len(data) - cut].decode(code)
            except UnicodeDecodeError:
                continue
            strange = sum(c < ' ' and c not in '\t\n\r\f\x1b' for c in text[:4096])
            return None if strange > 8 + len(text[:4096]) * .02 else text
    return data.decode('latin-1')


def text_of(path, limit=TEXT_LIMIT):
    with open(path, 'rb') as f:
        data = f.read(limit + 1)
    cut = len(data) > limit
    text = decode(data[:limit], cut)
    if text is None:
        raise Refused('这个文件不是可以预览的文本')
    lines = text.replace('\r\n', '\n').replace('\r', '\n').split('\n')
    long = any(len(line) > LINE_LIMIT for line in lines)
    if long:
        # 极长的单行会拖慢排版，只截断显示内容。
        lines = [line if len(line) <= LINE_LIMIT else line[:LINE_LIMIT] + ' …' for line in lines]
    return '\n'.join(lines), cut or long


def table_of(path):
    with open(path, 'rb') as f:
        data = f.read(TABLE_LIMIT + 1)
    cut = len(data) > TABLE_LIMIT
    text = decode(data[:TABLE_LIMIT], cut)
    if text is None:
        raise Refused('这个文件不是可以预览的表格')
    head = '\n'.join(text.splitlines()[:20])
    if path.suffix.lower() == '.tsv':
        mark = '\t'
    else:
        try:
            mark = csv.Sniffer().sniff(head, ',;\t|').delimiter
        except csv.Error:
            mark = ','
    rows = []
    try:
        for row in csv.reader(io.StringIO(text, newline=''), delimiter=mark):
            if len(rows) > ROWS:
                cut = True
                break
            if row:
                cut |= len(row) > COLUMNS or any(len(c) > CELL for c in row[:COLUMNS])
                rows.append([c if len(c) <= CELL else c[:CELL] + '…' for c in row[:COLUMNS]])
    except csv.Error:
        raise Refused('表格格式有误，可以用文本编辑器打开检查') from None
    width = max(map(len, rows), default=0)
    rows = [row + [''] * (width - len(row)) for row in rows]
    return (rows[0] if rows else []), rows[1:], cut


def orientation(path):
    """JPEG 的拍摄方向，用于预先得到正确的宽高比。"""
    with open(path, 'rb') as f:
        data = f.read(65536)
    if data[:2] != b'\xff\xd8':
        return 1
    at = 2
    while at + 4 < len(data) and data[at] == 0xff:
        size = struct.unpack('>H', data[at + 2:at + 4])[0]
        if data[at + 1] == 0xe1 and data[at + 4:at + 10] == b'Exif\0\0':
            base = at + 10
            order = '<' if data[base:base + 2] == b'II' else '>'
            try:
                start = base + struct.unpack(order + 'I', data[base + 4:base + 8])[0]
                for i in range(struct.unpack(order + 'H', data[start:start + 2])[0]):
                    tag, _, _, value = struct.unpack(order + 'HHIH', data[start + 2 + i * 12:start + 12 + i * 12])
                    if tag == 0x112:
                        return value
            except struct.error:
                return 1
        at += 2 + size
    return 1


def png(data):
    """把 PPM 编为低压缩率 PNG，比 pdftoppm 自带的编码快数倍且无损。"""
    head = re.match(rb'P6\s+(\d+)\s+(\d+)\s+255\s', data)
    width, height = int(head[1]), int(head[2])
    row, start = width * 3, head.end()
    raw = b''.join(b'\0' + data[start + i * row:start + (i + 1) * row] for i in range(height))
    part = lambda kind, body: struct.pack('>I', len(body)) + kind + body + struct.pack('>I', zlib.crc32(kind + body))
    return (b'\x89PNG\r\n\x1a\n' + part(b'IHDR', struct.pack('>IIBBBBB', width, height, 8, 2, 0, 0, 0))
            + part(b'IDAT', zlib.compress(raw, 1)) + part(b'IEND', b'')), width, height


def pdf_info(path):
    result = subprocess.run(['/usr/bin/pdfinfo', str(path)], capture_output=True, timeout=6,
                            env={**os.environ, 'LC_ALL': 'C.UTF-8'})
    text = result.stdout.decode('utf-8', 'replace')
    fault = result.stderr.decode('utf-8', 'replace')
    pages = re.search(r'^Pages:\s+(\d+)', text, re.M)
    if 'Incorrect password' in fault:
        raise Refused('文件受密码保护，请用阅读器打开')
    if result.returncode or not pages or not int(pages[1]):
        raise Refused('文件已损坏或不是有效的 PDF')
    size = re.search(r'^Page size:\s+([\d.]+) x ([\d.]+)', text, re.M)
    turn = re.search(r'^Page rot:\s+(\d+)', text, re.M)
    width, height = (float(size[1]), float(size[2])) if size else (595, 842)
    if turn and int(turn[1]) % 180:
        width, height = height, width
    title = re.search(r'^Title:\s+(.+)$', text, re.M)
    return int(pages[1]), round(width), round(height), title[1].strip() if title else ''


class Service:
    """替代默认预览器的会话总线服务。文件管理器只在按空格时调用，输入文字不受影响。"""

    def __init__(self, module):
        self.module = module
        self.visible = False
        self.handle = ''
        self.bus = None
        self._ids = ()

    def start(self):
        self.bus = self.module.hub.loop.session()
        self.module.hub.loop.call(self._register)

    def _register(self):
        face = Gio.DBusNodeInfo.new_for_xml(XML).interfaces[0]
        number = self.bus.register_object(PATH, face, self._method, self._property, None)
        owner = Gio.bus_own_name_on_connection(self.bus, NAME, Gio.BusNameOwnerFlags.NONE, None, None)
        self._ids = number, owner

    def _method(self, bus, sender, path, face, method, args, reply):
        if method == 'ShowFile':
            uri, handle, toggle, _ = args.unpack()
            self.handle = handle
            self.module.worker.submit(self.module.selected, uri, toggle, key='selected')
        else:
            self.module.worker.submit(self.module.dismiss, True, key='selected')
        reply.return_value(None)

    def _property(self, bus, sender, path, face, name):
        return GLib.Variant('b', self.visible) if name == 'Visible' else GLib.Variant('s', self.handle)

    def show(self, visible):
        """文件管理器据此决定选中项变化时是否继续发送。"""
        if self.bus and visible != self.visible:
            self.visible = visible
            self.bus.emit_signal(None, PATH, 'org.freedesktop.DBus.Properties', 'PropertiesChanged',
                                 GLib.Variant('(sa{sv}as)', (FACE, {'Visible': GLib.Variant('b', visible)}, [])))

    def step(self, direction):
        self.bus.emit_signal(None, PATH, FACE, 'SelectionEvent', GLib.Variant('(u)', (DIRECTION[direction],)))

    def stop(self):
        if self._ids:
            number, owner = self._ids
            self._ids = ()
            self.module.hub.loop.call(lambda: (Gio.bus_unown_name(owner), self.bus.unregister_object(number)))


class Preview(Module):
    name = 'preview'
    actions = ('preview', 'preview.page', 'preview.step', 'preview.close')
    trouble = '无法预览这个文件，请检查文件是否仍在原处以及读取权限'

    def __init__(self, hub):
        super().__init__(hub)
        self.current = None
        self.manager = False        # 当前文件是否来自文件管理器
        self.service = Service(self)
        self.pages = Worker('pages', self.failed)
        self._folder = None

    def start(self):
        if GLib and (not self.hub.test or os.getenv('REGULUS_LAB') == 'inside'):
            self.worker.submit(self.service.start)

    @property
    def folder(self):
        if not self._folder:
            self._folder = private(private(self.hub.runtime) / 'preview')
        return self._folder

    def request(self, key, value):
        if key == 'preview.page':
            tag = f"{value.get('path')} {value.get('page')}" if isinstance(value, dict) else ''
            self.pages.submit(self.page, value, key=tag)
        else:
            self.worker.submit(self.handle, key, value, key=key if key != 'preview.step' else None)

    def handle(self, key, value):
        if key == 'preview':
            self.manager = False
            self.show(self.hub.accept(value))
        elif key == 'preview.close':
            self.dismiss(False)
        elif value in DIRECTION:
            self.step(value)

    def selected(self, uri, toggle):
        path = Gio.File.new_for_uri(uri).get_path()
        self.manager = True
        if not path:
            self.current = None
            self.service.show(True)
            name = Gio.File.new_for_uri(uri).get_basename() or '这个项目'
            self.hub.post(command='preview', preview=dict(path='', name=name, kind='other', size=None, time=0,
                                                          origin='manager', error='只能预览保存在本机的文件'))
            return
        if toggle and self.current == Path(path) and self.service.visible:
            self.dismiss(True)
            return
        self.hub.grant(path)
        self.show(Path(path), command='preview')

    def dismiss(self, tell):
        """关闭预览。tell 表示由文件管理器发起，需要通知外壳。"""
        self.current = None
        self.service.show(False)
        if tell:
            self.hub.post(preview=None)

    def show(self, path, **extra):
        self.current = path
        self.service.show(True)
        self.hub.post(preview={**self.load(path), 'origin': 'manager' if self.manager else 'shell'}, **extra)

    def load(self, path):
        """读取文件信息与可显示内容。失败时仍返回名称和原因。"""
        info = dict(path=str(path), name=path.name, kind=kind_of(path), size=None, time=0)
        try:
            info.update(entry(path))
            info.update(self.content(path, info))
        except Refused as error:
            info['error'] = str(error)
        except FileNotFoundError:
            info['error'] = '文件已被移动或删除'
        except PermissionError:
            info['error'] = '没有读取这个文件的权限'
        except subprocess.TimeoutExpired:
            info['error'] = '读取时间过长，请用对应应用打开'
        except ERRORS:
            info['error'] = '文件已损坏或格式不受支持'
        return info

    def content(self, path, info):
        kind = info['kind']
        if kind == 'folder':
            with os.scandir(path) as items:
                return dict(count=sum(not i.name.startswith('.') for i in items))
        if not path.is_file():
            raise Refused('这不是普通文件，无法预览')
        if info['size'] == 0:
            raise Refused('文件是空的')
        if kind == 'pdf':
            pages, width, height, title = pdf_info(path)
            return dict(pages=pages, width=width, height=height, title=title)
        if kind == 'image':
            return self.image(path)
        if kind == 'table':
            columns, rows, cut = table_of(path)
            return dict(columns=columns, rows=rows, truncated=cut)
        if kind in ('text', 'code'):
            text, cut = text_of(path)
            return dict(text=text, truncated=cut)
        if kind == 'other':
            # 没有扩展名的小文件常是配置或日志，确认为文本后按文本显示。
            try:
                text, cut = text_of(path)
            except Refused:
                return {}
            return dict(kind='text', text=text, truncated=cut)
        return {}

    def image(self, path):
        import gi
        gi.require_version('GdkPixbuf', '2.0')
        from gi.repository import GdkPixbuf
        form, width, height = GdkPixbuf.Pixbuf.get_file_info(str(path))
        if not form or not width or not height:
            raise Refused('图片已损坏或格式不受支持')
        if path.suffix.lower() in ('.jpg', '.jpeg') and orientation(path) in (5, 6, 7, 8):
            width, height = height, width
        shown = path
        if path.suffix.lower() not in NATIVE or (width * height > PIXELS and path.suffix.lower() != '.svg'):
            shown = self.cached(path, 'image')
            if not shown.is_file():
                size = min(2880, max(width, height))
                pixbuf = GdkPixbuf.Pixbuf.new_from_file_at_scale(str(path), size, size, True)
                part = shown.with_suffix('.part')
                pixbuf.savev(str(part), 'png', ['compression'], ['1'])
                part.rename(shown)
                self.prune()
        return dict(width=width, height=height, image=str(shown))

    def cached(self, path, tag):
        info = path.stat()
        name = hashlib.sha256(f'{path}\0{info.st_mtime_ns}\0{info.st_size}'.encode('utf-8', 'surrogateescape')).hexdigest()[:20]
        return self.folder / f'{name}-{tag}.png'

    def prune(self):
        files = sorted(self.folder.glob('*.png'), key=lambda f: f.stat().st_mtime_ns)
        for file in files[:-CACHE]:
            file.unlink(missing_ok=True)

    def page(self, value):
        """栅格化一页。宽度为物理像素，按 80 取整以便缩放时复用。"""
        path = self.hub.accept(value['path'])
        number, width = int(value['page']), min(3200, max(160, -(-int(value['width']) // 80) * 80))
        if number < 1:
            raise ValueError
        file = self.cached(path, f'{number}-{width}')
        result = dict(path=str(path), page=number)
        if file.is_file():
            with file.open('rb') as f:
                size = struct.unpack('>II', f.read(24)[16:])
            os.utime(file)
            self.hub.post(page={**result, 'image': str(file), 'width': size[0], 'height': size[1]})
            return
        try:
            data = run(['/usr/bin/pdftoppm', '-f', number, '-l', number, '-scale-to-x', width, '-scale-to-y', -1,
                        '-singlefile', path], timeout=15, text=False)
            body, wide, high = png(data)
        except subprocess.TimeoutExpired:
            self.hub.post(page={**result, 'error': '这一页渲染时间过长'})
            return
        except (*ERRORS, struct.error):
            self.hub.post(page={**result, 'error': '这一页无法显示'})
            return
        part = file.with_suffix('.part')
        part.write_bytes(body)
        part.rename(file)
        self.prune()
        self.hub.post(page={**result, 'image': str(file), 'width': wide, 'height': high})

    def step(self, direction):
        """文件管理器内的选中项由它自己移动，其他来源按同一文件夹的名称顺序切换。"""
        if self.manager and self.service.bus:
            self.service.step(direction)
            return
        if not self.current:
            return
        ahead = direction in (1, 'right', 'down')
        rows = sorted((p for p in self.current.parent.iterdir()
                       if not p.name.startswith('.') and not p.is_symlink() and p.is_file()), key=lambda p: natural(p.name))
        if self.current in rows:
            at = rows.index(self.current) + (1 if ahead else -1)
            if 0 <= at < len(rows):
                self.hub.grant(rows[at])
                self.show(rows[at])

    def close(self):
        self.pages.close()
        super().close()
        try:
            self.service.stop()
        except ERRORS:
            pass
        if self._folder:
            for file in self._folder.glob('*'):
                file.unlink(missing_ok=True)
