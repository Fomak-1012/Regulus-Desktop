"""在 PDF 中查找文字，并用阅读器打开到指定页。使用 PDF 自带的文字层，不改动原文。"""

import re
import subprocess

from .module import Module, Refused, run, spawn
from .preview import pdf_info

HITS = 60


def flat(text):
    """合并断行。行尾连字符后的英文单词接回，中文之间不留空格。"""
    text = re.sub(r'(?<=[A-Za-z])-\s*\n\s*(?=[a-z])', '', text)
    text = re.sub(r'\s+', ' ', text)
    return re.sub(r'(?<=[\u3400-\u9fff，。、；：）]) (?=[\u3400-\u9fff（])', '', text).strip()


def find(pages, query):
    """逐页查找，忽略大小写与断行。返回页码与上下文。"""
    query = flat(query).casefold()
    found = []
    if not query:
        return found
    for number, page in enumerate(pages, 1):
        text = flat(page)
        low = text.casefold()
        at = low.find(query)
        while at >= 0 and len(found) < HITS:
            start, end = max(0, at - 24), min(len(text), at + len(query) + 40)
            found.append(dict(page=number, excerpt=('…' if start else '') + text[start:end] + ('…' if end < len(text) else ''),
                              at=[at - start + (1 if start else 0), len(query)]))
            at = low.find(query, at + len(query))
    return found


class Paper(Module):
    name = 'paper'
    actions = ('paper.find', 'paper.open')
    trouble = '无法读取这份文稿，请确认文件完好'

    def __init__(self, hub):
        super().__init__(hub)
        self._text = {}
        self._readers = {}

    def pages(self, path):
        info = path.stat()
        key = str(path), info.st_mtime_ns
        if key not in self._text:
            text = run(['/usr/bin/pdftotext', '-enc', 'UTF-8', path, '-'], timeout=30, text=False).decode('utf-8', 'replace')
            pages = text.split('\f')
            self._text = {key: pages[:-1] if len(pages) > 1 and not pages[-1].strip() else pages}
        return self._text[key]

    def paper(self, value):
        path = self.hub.accept(value['path'])
        if path.suffix.lower() != '.pdf':
            raise Refused('只支持 PDF 文稿')
        return path

    def handle(self, key, value):
        path = self.paper(value)
        if key == 'paper.find':
            pages = self.pages(path)
            query = str(value['text'])[:200]
            self.hub.post(found=find(pages, query), path=str(path), text=query,
                          readable=any(p.strip() for p in pages))
        else:
            total = pdf_info(path)[0]
            page = min(total, max(1, int(value.get('page') or 1)))
            self.open(path, page)

    def open(self, path, page):
        """用已有阅读器打开到指定页，页码从 1 起。

        阅读器不提供跳页接口。同一篇再次打开时，先正常关闭上次由这里打开的窗口，
        有未保存的批注会由阅读器询问，用户自行打开的窗口不受影响。
        """
        old = self._readers.pop(path, None)
        if old and old.poll() is None:
            run(['/usr/bin/hyprctl', 'dispatch', 'closewindow', f'pid:{old.pid}'], check=False)
            try:
                old.wait(2)     # 等它退出，否则新窗口可能交给正在关闭的进程。询问批注时不再等待
            except subprocess.TimeoutExpired:
                pass
        self._readers[path] = spawn(['/usr/bin/papers', f'--page-index={page}', path])
