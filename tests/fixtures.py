#!/usr/bin/python3
"""生成合成的「科研」目录。全部内容由本脚本现场绘制，不读取任何个人文件。"""
import csv
import math
import os
import random
import sys
from pathlib import Path

import cairo

FONT = 'Noto Sans CJK SC'


def text(c, x, y, s, size=12, bold=False, color=(.13, .15, .19)):
    c.select_font_face(FONT, cairo.FONT_SLANT_NORMAL,
                       cairo.FONT_WEIGHT_BOLD if bold else cairo.FONT_WEIGHT_NORMAL)
    c.set_font_size(size)
    c.set_source_rgb(*color)
    c.move_to(x, y)
    c.show_text(s)


def spectrum(x):
    """三个合成高斯峰，单位任意。"""
    return sum(a * math.exp(-((x - m) / w) ** 2) for a, m, w in
               ((.51, 482, 25), (.98, 579, 36), (.72, 693, 23)))


def plot(c, x, y, w, h, color=(.04, .45, .85)):
    c.save()
    c.set_line_width(.6)
    c.set_source_rgb(.82, .85, .89)
    for i in range(5):
        c.move_to(x, y + h * i / 4)
        c.line_to(x + w, y + h * i / 4)
    c.stroke()
    c.set_line_width(1.8)
    c.set_source_rgb(*color)
    for i in range(241):
        nm = 380 + 400 * i / 240
        c.line_to(x + w * i / 240, y + h * (1 - spectrum(nm) / 1.05))
    c.stroke()
    c.restore()
    for i in range(5):
        text(c, x + w * i / 4 - 9, y + h + 15, str(380 + 100 * i), 8.5, color=(.4, .43, .48))


def paper(path, title, pages=4):
    s = cairo.PDFSurface(str(path), 595, 842)
    s.set_metadata(cairo.PDF_METADATA_TITLE, title)
    s.set_metadata(cairo.PDF_METADATA_AUTHOR, '合成样例')
    c = cairo.Context(s)
    body = ['本文档由测试脚本生成，用于验证预览、定位页码和摘录来源。', '数据均为合成高斯峰，不对应任何真实样品或观测。',
            '第一峰位于 482 nm，半高宽 42.1 nm。', '第二峰位于 579 nm，强度最高。', '第三峰位于 693 nm，与第一峰的强度比为 1.41。']
    for n in range(1, pages + 1):
        c.set_source_rgb(1, 1, 1)
        c.paint()
        if n == 1:
            text(c, 70, 120, title, 24, True)
            text(c, 70, 150, '合成样例 · 仅供本机测试', 11, color=(.42, .45, .5))
            plot(c, 80, 200, 430, 210)
            for i, line in enumerate(body):
                text(c, 70, 480 + i * 26, line, 12.5)
        else:
            text(c, 70, 100, f'{n}  ' + ('方法', '结果', '参考')[(n - 2) % 3], 18, True)
            for i in range(17):
                text(c, 70, 140 + i * 24, body[(i + n) % len(body)], 12)
            plot(c, 80, 590, 430, 130, (.86, .33, .25) if n % 2 else (.18, .6, .42))
        text(c, 292, 806, str(n), 9.5, color=(.45, .48, .52))
        c.show_page()
    s.finish()


def picture(path, seed=7, size=(1600, 1000)):
    random.seed(seed)
    w, h = size
    s = cairo.ImageSurface(cairo.FORMAT_RGB24, w, h)
    c = cairo.Context(s)
    g = cairo.LinearGradient(0, 0, w, h)
    g.add_color_stop_rgb(0, .04, .12, .24)
    g.add_color_stop_rgb(1, .05, .34, .42)
    c.set_source(g)
    c.paint()
    for _ in range(160):
        x, y, r = random.random() * w, random.random() * h, 8 + random.random() ** 3 * 78
        g = cairo.RadialGradient(x - r * .3, y - r * .3, r * .1, x, y, r)
        hue = random.random()
        g.add_color_stop_rgba(0, .55 + .4 * hue, .92, .82, .85)
        g.add_color_stop_rgba(1, .1, .45 + .3 * hue, .6, .14)
        c.set_source(g)
        c.arc(x, y, r, 0, 7)
        c.fill()
    s.write_to_png(str(path))


def main(root):
    root = Path(root)
    for name in ('实验数据', '论文', '图表', '代码', '组会'):
        (root / name).mkdir(parents=True, exist_ok=True)
    paper(root / '光谱分析.pdf', '合成光谱的峰形分析')
    paper(root / '论文' / '峰形拟合方法.pdf', '峰形拟合方法', 6)
    paper(root / '论文' / '观测综述.pdf', '观测综述', 3)
    picture(root / '样品图像.png')
    for i in range(3):
        picture(root / '图表' / f'样品-{i+1}.png', 20 + i, (1200, 900))
    with (root / '观测记录.csv').open('w', newline='', encoding='utf-8') as f:
        out = csv.writer(f)
        out.writerow(['波长 (nm)', '强度', '标准差', '备注'])
        for i in range(160):
            nm = 380 + i * 2.5
            out.writerow([f'{nm:.1f}', f'{spectrum(nm):.4f}', f'{.004 + .002 * math.sin(i):.4f}', '峰值' if i in (41, 80, 125) else ''])
    (root / '实验笔记.md').write_text('# 实验笔记\n\n- 样品编号：aurora-07（合成）\n- 波段：380–780 nm\n- 下一步：重复测量第二峰，检查基线漂移。\n\n'
                                  '```python\npeaks = fit(spectrum, model="gaussian")\nprint(peaks.summary())\n```\n', encoding='utf-8')
    (root / '引用.bib').write_text('@misc{synthetic2026,\n  title = {合成光谱的峰形分析},\n  note = {测试样例},\n  year = {2026}\n}\n', encoding='utf-8')
    (root / '代码' / 'analyze.py').write_text('"""合成示例"""\nimport math\n\nprint(math.exp(-1))\n', encoding='utf-8')


if __name__ == '__main__':
    if len(sys.argv) != 2:
        sys.exit('用法：fixtures.py 目录')
    os.umask(0o077)
    main(sys.argv[1])
