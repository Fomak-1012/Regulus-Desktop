"""限定范围内的文件查找、最近使用与打开。不跟随链接，不进入隐藏目录。"""

import os
import re
import stat
import time
from pathlib import Path

from .module import Gio, GLib, Module, Refused, spawn

KINDS = {
    'pdf': '.pdf',
    'image': '.png .jpg .jpeg .gif .bmp .webp .svg .tif .tiff .heic .heif .avif .jxl .ico',
    'table': '.csv .tsv',
    'text': '.txt .md .markdown .rst .log .bib .tex .org .srt .nfo',
    'code': '.py .c .h .cc .cpp .hpp .cu .rs .go .js .ts .tsx .jsx .java .kt .sh .zsh .bash .fish .lua .r .jl .m .f90 .f '
            '.sql .html .css .scss .xml .json .jsonl .yaml .yml .toml .ini .cfg .conf .qml .cmake .mk .diff .patch .ipynb',
    'document': '.docx .doc .odt .rtf .pages .epub',
    'sheet': '.xlsx .xls .ods .numbers',
    'slides': '.pptx .ppt .odp .key',
    'archive': '.zip .tar .gz .tgz .xz .bz2 .zst .7z .rar .deb .iso .appimage',
    'audio': '.mp3 .flac .wav .ogg .opus .m4a .aac',
    'video': '.mp4 .mkv .webm .mov .avi .m4v',
}
SUFFIX = {ext: kind for kind, items in KINDS.items() for ext in items.split()}
NAMED = {'makefile': 'code', 'dockerfile': 'code', 'readme': 'text', 'license': 'text', 'copying': 'text', 'authors': 'text'}
SKIP = {'node_modules', '__pycache__', 'site-packages'}
DEPTH = 3
LIMIT = 20000
FRESH = 20


def kind_of(path, folder=False):
    if folder:
        return 'folder'
    name = Path(path).name.lower()
    return SUFFIX.get(Path(name).suffix) or NAMED.get(name) or 'other'


def natural(name):
    """样品-2 排在样品-10 之前。"""
    return [int(p) if p.isdigit() else p for p in re.split(r'(\d+)', name.casefold())]


def entry(path, info=None):
    path = Path(path)
    info = info or path.stat()
    folder = stat.S_ISDIR(info.st_mode)
    return dict(path=str(path), name=path.name, folder=path.parent.name, kind=kind_of(path, folder),
                size=None if folder else info.st_size, time=int(info.st_mtime))


def roots(home):
    """文稿、下载、桌面与科研目录。家目录内的同名链接不采用。"""
    home = Path(home)
    found = []
    named = [('DIRECTORY_DOCUMENTS', ('Documents', '文档', '文稿')), ('DIRECTORY_DOWNLOAD', ('Downloads', '下载')),
             ('DIRECTORY_DESKTOP', ('Desktop', '桌面')), (None, ('Research', '科研'))]
    for key, names in named:
        special = GLib.get_user_special_dir(getattr(GLib.UserDirectory, key)) if GLib and key else None
        for path in ([Path(special)] if special else []) + [home / n for n in names]:
            if (path != home and path.is_relative_to(home) and path not in found
                    and path.is_dir() and not any(p.is_symlink() for p in (path, *path.parents) if p.is_relative_to(home) and p != home)):
                found.append(path)
    return found


def scan(base, limit=LIMIT, seconds=6):
    """广度优先列出可见条目，先浅后深。数量与时间都有上限，返回条目与是否读完。"""
    result, queue = [], [(Path(b), 1) for b in base]
    stop = time.monotonic() + seconds
    while queue and len(result) < limit and time.monotonic() < stop:
        folder, depth = queue.pop(0)
        try:
            with os.scandir(folder) as items:
                for item in items:
                    if item.name.startswith('.') or item.name.endswith('~') or item.is_symlink():
                        continue
                    try:
                        info = item.stat(follow_symlinks=False)
                    except OSError:
                        continue
                    if stat.S_ISDIR(info.st_mode):
                        if item.name in SKIP:
                            continue
                        if depth < DEPTH:
                            queue.append((Path(item.path), depth + 1))
                    elif not stat.S_ISREG(info.st_mode):
                        continue
                    result.append(entry(item.path, info))
                    if len(result) >= limit:
                        break
        except OSError:
            continue
    return result, not queue or len(result) >= limit


def rank(rows, query, limit=12):
    """所有词都出现才算匹配。开头匹配优先，其次词首，再按时间。"""
    words = query.casefold().split()
    if not words:
        return []
    found = []
    for row in rows:
        name = row['name'].casefold()
        if not all(w in name for w in words):
            continue
        first = words[0]
        place = 0 if name.startswith(first) else 1 if re.search(r'(?:^|[\s_\-.(（])' + re.escape(first), name) else 2
        found.append((place, row['kind'] == 'other', -row['time'], row['name'], row))
    found.sort(key=lambda item: item[:4])
    return [item[4] for item in found[:limit]]


def exists(rows):
    return [r for r in rows if os.path.lexists(r['path'])]


def recent(rows, limit=8):
    rows = [r for r in rows if r['kind'] not in ('folder', 'other', 'archive')]
    return exists(sorted(rows, key=lambda r: -r['time'])[:limit])


def inside(path, base):
    """路径确实位于允许范围内，中途没有链接或上级跳转。"""
    path = Path(path)
    if not path.is_absolute() or '..' in path.parts:
        return False
    for root in base:
        if path.is_relative_to(root):
            step = path
            while step != root:
                if step.is_symlink():
                    return False
                step = step.parent
            return True
    return False


class Files(Module):
    name = 'files'
    actions = ('files', 'recent', 'open', 'reveal', 'pick.image')
    offered = None      # 隔离测试中代替门户返回的地址
    trouble = '无法读取文件，请检查文件夹权限'

    def __init__(self, hub):
        super().__init__(hub)
        self.rows = []
        self.time = -FRESH

    def _index(self, quick):
        """首次读取限时完成，未读完的部分稍后补齐。返回条目与是否需要更新。"""
        old = time.monotonic() - self.time > FRESH
        if quick and self.rows:
            return self.rows, old
        if old:
            self.rows, whole = scan(roots(self.hub.home), seconds=.6 if quick else 6)
            self.time = time.monotonic() if whole or not quick else -FRESH
        return self.rows, time.monotonic() - self.time > FRESH

    def _answer(self, pick, send):
        """先用现有索引答复，过期或未读完时更新后再发一次。"""
        rows, stale = self._index(True)
        first = pick(rows)
        send(first)
        if stale:
            second = pick(self._index(False)[0])
            if second != first:
                send(second)

    def handle(self, key, value):
        if key == 'files':
            query = value if isinstance(value, str) else ''
            self._answer(lambda rows: exists(rank(rows, query[:200])), lambda found: self.hub.post(files=found, query=value))
        elif key == 'recent':
            self._answer(recent, lambda found: self.hub.post(recent=found))
        elif key == 'pick.image':
            self.choose(value if isinstance(value, str) else '选择图片')
        else:
            path = self.hub.accept(value)
            self.open(path) if key == 'open' else self.reveal(path)

    def open(self, path):
        kind = kind_of(path, path.is_dir())
        if kind in ('document', 'sheet', 'slides'):
            spawn([self.hub.root / 'workflow/run', 'document', path])
        else:
            spawn(['/usr/bin/gio', 'open', path])

    def reveal(self, path):
        bus = self.hub.loop.session()
        bus.call_sync('org.freedesktop.FileManager1', '/org/freedesktop/FileManager1', 'org.freedesktop.FileManager1',
                      'ShowItems', GLib.Variant('(ass)', ([path.as_uri()], '')), None, Gio.DBusCallFlags.NONE, 8000, None)

    def choose(self, title):
        """经桌面门户打开系统的选择窗口，只取回用户选定的一个地址。"""
        if self.hub.test:
            self.hub.post(picked=self.offered)
            return
        bus = self.hub.loop.session()
        token = f'regulus{os.getpid()}_{time.monotonic_ns()}'
        name = '/org/freedesktop/portal/desktop/request/' + bus.get_unique_name()[1:].replace('.', '_') + '/' + token
        portal = 'org.freedesktop.portal.Desktop'

        def answered(_bus, _sender, _path, _face, _signal, args):
            bus.signal_unsubscribe(watch)
            code, info = args.unpack()
            if code == 0 and info.get('uris'):
                self.hub.post(picked=info['uris'][0])
        watch = self.hub.loop.call(lambda: bus.signal_subscribe(portal, 'org.freedesktop.portal.Request', 'Response', name, None,
                                                                Gio.DBusSignalFlags.NONE, answered))
        kinds = GLib.Variant('a(sa(us))', [('图片', [(1, 'image/png'), (1, 'image/jpeg'), (1, 'image/webp')])])
        try:
            bus.call_sync(portal, '/org/freedesktop/portal/desktop', 'org.freedesktop.portal.FileChooser', 'OpenFile',
                          GLib.Variant('(ssa{sv})', ('', title, dict(handle_token=GLib.Variant('s', token), filters=kinds,
                                                                     modal=GLib.Variant('b', False)))), None, Gio.DBusCallFlags.NONE, 5000, None)
        except GLib.Error:
            bus.signal_unsubscribe(watch)
            raise Refused('无法打开选择窗口，可把图片直接拖到壁纸设置中')

    def simulate(self, value):
        self.offered = value.get('pick', self.offered)

    def allowed(self, path):
        return inside(path, roots(self.hub.home))
