"""截图、标注与脱敏导出。导出为单层 PNG，遮盖处写入实色并在保存后逐像素核对。"""

import datetime
import json
import math
import os
import re
import struct
import subprocess
import tempfile
import time
from pathlib import Path

from .module import GLib, Module, Refused, private, run, tool

KEEP = 8
CHUNKS = {b'IHDR', b'PLTE', b'tRNS', b'sRGB', b'gAMA', b'cHRM', b'sBIT', b'bKGD', b'pHYs', b'IDAT', b'IEND'}


def color(value, default='#ff3b30'):
    text = value if isinstance(value, str) and re.fullmatch(r'#[0-9a-fA-F]{6}', value) else default
    return tuple(int(text[i:i + 2], 16) / 255 for i in (1, 3, 5))


def numbers(values, count):
    if not isinstance(values, (list, tuple)) or len(values) != count:
        raise ValueError
    result = [float(v) for v in values]
    if not all(math.isfinite(v) and abs(v) < 1e5 for v in result):
        raise ValueError
    return result


def cover(rect, width, height):
    """遮盖范围向外取整到完整像素，边缘不会残留半透明内容。"""
    x, y, w, h = numbers(rect, 4)
    if w < 0:
        x, w = x + w, -w
    if h < 0:
        y, h = y + h, -h
    left, top = max(0, math.floor(x)), max(0, math.floor(y))
    right, bottom = min(width, math.ceil(x + w)), min(height, math.ceil(y + h))
    return left, top, right - left, bottom - top


def block(surface, x, y, w, h):
    """取出区域内出现过的像素值，忽略未使用的填充字节。"""
    data, stride = surface.get_data(), surface.get_stride()
    seen = set()
    for row in range(y, y + h):
        line = bytes(data[row * stride + x * 4:row * stride + (x + w) * 4])
        seen.update(zip(line[::4], line[1::4], line[2::4]))
        if len(seen) > 1:
            break
    return seen


def draw(surface, marks):
    """按顺序绘制标注。遮盖完成后立即核对，未完全覆盖时拒绝导出。"""
    import cairo
    c = cairo.Context(surface)
    c.set_line_cap(cairo.LINE_CAP_ROUND)
    c.set_line_join(cairo.LINE_JOIN_ROUND)
    width, height = surface.get_width(), surface.get_height()
    for mark in marks:
        kind = mark['kind']
        thick = min(80, max(1, float(mark.get('width') or 6)))
        c.save()
        c.new_path()  # 文字会留下当前点，不清空时下一条弧线会与它相连
        c.set_line_width(thick)
        if kind == 'redact':
            x, y, w, h = cover(mark['rect'], width, height)
            if w > 0 and h > 0:
                c.set_antialias(cairo.ANTIALIAS_NONE)
                c.set_operator(cairo.OPERATOR_SOURCE)
                c.set_source_rgb(*color(mark.get('color'), '#1c1c1e'))
                c.rectangle(x, y, w, h)
                c.fill()
                surface.flush()
                if len(block(surface, x, y, w, h)) != 1:
                    raise Refused('遮盖未完整生效，已停止导出')
        elif kind == 'arrow':
            c.set_source_rgb(*color(mark.get('color')))
            (x0, y0), (x1, y1) = numbers(mark['from'], 2), numbers(mark['to'], 2)
            length = math.hypot(x1 - x0, y1 - y0)
            if length > 1:
                a = math.atan2(y1 - y0, x1 - x0)
                head = min(length * .6, thick * 4.6 + 10)
                c.move_to(x0, y0)
                c.line_to(x1 - math.cos(a) * head * .7, y1 - math.sin(a) * head * .7)
                c.stroke()
                c.set_line_width(thick * .35)
                c.move_to(x1, y1)
                for turn in (.46, -.46):
                    c.line_to(x1 - math.cos(a + turn) * head, y1 - math.sin(a + turn) * head)
                c.close_path()
                c.fill_preserve()
                c.stroke()
        elif kind in ('box', 'ellipse'):
            c.set_source_rgb(*color(mark.get('color')))
            x, y, w, h = numbers(mark['rect'], 4)
            x, y, w, h = min(x, x + w), min(y, y + h), abs(w), abs(h)
            if w > 1 and h > 1:
                if kind == 'ellipse':
                    c.save()
                    c.translate(x + w / 2, y + h / 2)
                    c.scale(w / 2, h / 2)
                    c.arc(0, 0, 1, 0, math.tau)
                    c.restore()
                else:
                    r = min(w / 2, h / 2, float(mark.get('radius') or thick * 1.5))
                    for px, py, start in ((x + w - r, y + r, -.25), (x + w - r, y + h - r, 0), (x + r, y + h - r, .25), (x + r, y + r, .5)):
                        c.arc(px, py, r, start * math.tau, (start + .25) * math.tau)
                    c.close_path()
                c.stroke()
        elif kind == 'pen':
            c.set_source_rgb(*color(mark.get('color')))
            points = [numbers(p, 2) for p in mark['points'][:20000]]
            if points:
                c.move_to(*points[0])
                if len(points) == 1:
                    c.line_to(*points[0])
                for a, b in zip(points[1:], points[2:] + points[-1:]):
                    # 经过中点的二次曲线，与编辑时的平滑效果一致。
                    mid = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2)
                    now = c.get_current_point()
                    c.curve_to(now[0] + (a[0] - now[0]) * 2 / 3, now[1] + (a[1] - now[1]) * 2 / 3,
                               mid[0] + (a[0] - mid[0]) * 2 / 3, mid[1] + (a[1] - mid[1]) * 2 / 3, *mid)
                c.stroke()
        elif kind == 'text':
            words(c, mark)
        else:
            raise ValueError
        c.restore()
    surface.flush()


def words(c, mark):
    """文字以左上角定位。字体与外壳标注层一致，中英文同一字族，无需字体回落。"""
    import cairo
    x, y = numbers(mark['at'], 2)
    c.select_font_face('Noto Sans CJK SC', cairo.FONT_SLANT_NORMAL, cairo.FONT_WEIGHT_BOLD)
    c.set_font_size(min(400, max(8, float(mark.get('size') or 36))))
    ascent, descent = c.font_extents()[:2]
    limit = numbers([mark['wrap']], 1)[0] if mark.get('wrap') else math.inf
    lines = []
    for line in str(mark.get('text') or '')[:2000].replace('\t', '    ').split('\n'):
        part = ''
        for char in line:
            if part and c.text_extents(part + char).x_advance > limit:
                lines.append(part)
                part = ''
            part += char
        lines.append(part)
    c.set_source_rgb(*color(mark.get('color')))
    for number, line in enumerate(lines):
        c.move_to(x, y + ascent + number * (ascent + descent))
        c.show_text(line)


def chunks(path):
    """PNG 数据块名称，用于确认没有附带元数据。"""
    names, at = [], 8
    data = Path(path).read_bytes()
    if data[:8] != b'\x89PNG\r\n\x1a\n':
        raise ValueError
    while at + 8 <= len(data):
        size, kind = struct.unpack('>I4s', data[at:at + 8])
        names.append(kind)
        at += 12 + size
    return names


def flatten(source, marks, crop, target):
    """生成扁平图片并核对落盘结果与内存一致。"""
    import cairo
    base = cairo.ImageSurface.create_from_png(str(source))
    width, height = base.get_width(), base.get_height()
    surface = cairo.ImageSurface(cairo.FORMAT_RGB24, width, height)
    c = cairo.Context(surface)
    c.set_source_surface(base, 0, 0)
    c.set_operator(cairo.OPERATOR_SOURCE)
    c.paint()
    surface.flush()
    base.finish()
    draw(surface, marks)
    if crop:
        x, y, w, h = cover(crop, width, height)
        if w < 1 or h < 1:
            raise Refused('裁剪范围为空')
        part = cairo.ImageSurface(cairo.FORMAT_RGB24, w, h)
        c = cairo.Context(part)
        c.set_source_surface(surface, -x, -y)
        c.set_operator(cairo.OPERATOR_SOURCE)
        c.paint()
        part.flush()
        surface = part
    surface.write_to_png(str(target))
    check = cairo.ImageSurface.create_from_png(str(target))
    same = (check.get_width(), check.get_height()) == (surface.get_width(), surface.get_height())
    same = same and rows(check) == rows(surface)
    if not same or set(chunks(target)) - CHUNKS:
        raise Refused('导出结果核对未通过，未保存')
    return surface.get_width(), surface.get_height()


def rows(surface):
    """去掉行尾填充与未使用字节后的像素数据。"""
    data, stride, width = surface.get_data(), surface.get_stride(), surface.get_width()
    body = bytearray()
    for y in range(surface.get_height()):
        line = bytearray(data[y * stride:y * stride + width * 4])
        line[3::4] = bytes(width)
        body += line
    return bytes(body)


def folder(home):
    """截图默认位置，跟随系统的图片目录。"""
    chinese = home / '图片'
    if chinese.is_dir() and not chinese.is_symlink():
        return chinese / '截图'
    special = GLib.get_user_special_dir(GLib.UserDirectory.DIRECTORY_PICTURES) if GLib else None
    base = Path(special) if special and Path(special) != home and Path(special).is_relative_to(home) else home / 'Pictures'
    return base / 'Screenshots'


def place(part, directory, stem):
    """放入目标目录。重名时加序号，绝不覆盖。"""
    for number in range(1, 1000):
        target = directory / (stem + (f' ({number})' if number > 1 else '') + '.png')
        try:
            os.link(part, target)  # 目标存在时必然失败，不存在先查后写的空隙
        except FileExistsError:
            continue
        except OSError:
            with open(target, 'xb') as f:  # 不支持硬链接的位置
                f.write(Path(part).read_bytes())
        return target
    raise Refused('同名截图过多，请整理截图文件夹')


class Capture(Module):
    name = 'capture'
    actions = ('capture', 'capture.windows', 'capture.export', 'capture.discard')
    trouble = '截图没有完成，请稍后再试'

    def __init__(self, hub):
        super().__init__(hub)
        self.ready = not hub.test or os.getenv('REGULUS_LAB') == 'inside'
        self.made = {}

    @property
    def folder(self):
        return private(private(self.hub.runtime) / 'capture')

    def request(self, key, value):
        self.worker.submit(self.handle, key, value, key='windows' if key == 'capture.windows' else None)

    def handle(self, key, value):
        if key == 'capture.export':
            self.hub.post(exported=self.export(value))
        elif key == 'capture.discard':
            Path(self._own(value)).unlink(missing_ok=True)
            self.made.pop(value, None)
        elif not self.ready:
            raise Refused('测试环境不截取当前桌面')
        elif key == 'capture.windows':
            self.hub.post(windows=self.windows())
        else:
            self.hub.post(capture=self.take(value or {}))

    def windows(self):
        """当前工作区可见窗口，按前后次序排列。"""
        hypr = lambda kind: json.loads(run(['/usr/bin/hyprctl', '-j', kind]))
        shown = {m['activeWorkspace']['id'] for m in hypr('monitors')} | {m['specialWorkspace']['id'] for m in hypr('monitors')}
        rows = [c for c in hypr('clients') if c['mapped'] and not c['hidden'] and c['workspace']['id'] in shown]
        rows.sort(key=lambda c: (c['workspace']['id'] > 0, not c.get('fullscreen'), not c['floating'], c['focusHistoryID']))
        # 标题栏由合成器插件补画，不在客户端尺寸之内，截取窗口时一并包含
        bar = lambda c: 32 if any(t.startswith('regulus-bar') for t in c.get('tags', [])) else 0
        return [dict(address=c['address'], title=c['title'][:200], **{'class': c['class']},
                     full=bool(c.get('fullscreen')),
                     rect=[c['at'][0], c['at'][1] - bar(c), c['size'][0], c['size'][1] + bar(c)]) for c in rows]

    def take(self, value):
        grim = tool('grim', self.hub.root)
        if not grim:
            raise Refused('缺少截图组件 grim')
        mode = value.get('mode', 'screen')
        args = [grim, '-l', '1']
        if value.get('cursor'):
            args.append('-c')
        size = None
        if mode in ('region', 'window'):
            x, y, w, h = (round(v) for v in numbers(value['rect'], 4))
            if w < 1 or h < 1:
                raise Refused('选区为空')
            size = w
            args += ['-g', f'{x},{y} {w}x{h}']
        elif mode == 'screen':
            if value.get('output'):
                if not re.fullmatch(r'[\w-]{1,64}', str(value['output'])):
                    raise ValueError
                args += ['-o', value['output']]
        else:
            raise ValueError
        time.sleep(min(10, max(0, float(value.get('delay') or 0))))
        file = self.folder / f'{time.strftime("%Y%m%d-%H%M%S")}-{time.monotonic_ns() % 10**6:06d}.png'
        try:
            run([*args, file], timeout=8)
        except subprocess.SubprocessError:
            file.unlink(missing_ok=True)
            raise Refused('截图没有完成，请稍后再试') from None
        os.chmod(file, 0o600)
        with file.open('rb') as f:
            width, height = struct.unpack('>II', f.read(24)[16:])
        self.made[str(file)] = time.time()
        for old in sorted(self.made, key=self.made.get)[:-KEEP]:
            Path(old).unlink(missing_ok=True)
            del self.made[old]
        return dict(path=str(file), width=width, height=height, mode=mode, scale=round(width / size, 3) if size else None)

    def _own(self, path):
        """只处理本次会话的截图原件，防止覆盖或删除其他文件。"""
        if path not in self.made:
            raise Refused('这张截图已经过期，请重新截取')
        return path

    def export(self, value):
        source = Path(self._own(value['path']))
        to = value.get('to', 'file')
        if to not in ('file', 'clipboard', 'both'):
            raise ValueError
        marks = value.get('marks') or []
        part = Path(tempfile.mkstemp(dir=self.folder, suffix='.part')[1])
        try:
            width, height = flatten(source, marks, value.get('crop'), part)
            os.chmod(part, 0o644)
            result = dict(file=None, width=width, height=height, clipboard=False)
            if to != 'clipboard':
                result['file'] = str(self._save(part))
                self.hub.grant(result['file'])
            if to != 'file':
                self._copy(part)
                result['clipboard'] = True
            return result
        finally:
            part.unlink(missing_ok=True)

    def _save(self, part):
        directory = folder(self.hub.home)
        stem = '截图 ' + datetime.datetime.now().strftime('%Y-%m-%d %H.%M.%S')
        hold = None
        try:
            directory.mkdir(parents=True, exist_ok=True)
            # 先完整写到同一分区，再原子放入，磁盘不足时不会留下残缺文件。
            handle, hold = tempfile.mkstemp(dir=directory, prefix='.regulus-')
            with os.fdopen(handle, 'wb') as f:
                f.write(part.read_bytes())
                f.flush()
                os.fsync(f.fileno())
            os.chmod(hold, 0o644)
            return place(hold, directory, stem)
        except PermissionError:
            raise Refused(f'“{directory.name}”文件夹只读，截图未保存。可以改为拷贝到剪贴板') from None
        except OSError as error:
            reason = '磁盘空间不足' if error.errno in (28, 122) else '写入失败'
            raise Refused(reason + '，截图未保存。标注仍然保留，可以重试或拷贝到剪贴板') from None
        finally:
            if hold:
                Path(hold).unlink(missing_ok=True)

    def _copy(self, part):
        copy = tool('wl-copy', self.hub.root)
        if not copy:
            raise Refused('缺少 wl-clipboard，无法拷贝到剪贴板')
        with part.open('rb') as f:
            subprocess.run([copy, '--type', 'image/png'], stdin=f, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                           timeout=6, check=True)

    def close(self):
        super().close()
        for path in self.made:
            Path(path).unlink(missing_ok=True)
