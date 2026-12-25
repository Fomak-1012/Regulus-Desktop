"""单色符号的原创线条定义。画布 16×16，活动区约 1–15，常规线宽 1.3，圆头圆角。"""
W = 1.3


def S(d, w=W): return ('S', w, d)
def F(d): return ('F', d)
def K(d, w=W): return ('K', w, d)
def X(d): return ('X', d)
def ring(cx, cy, r):
    # 起点避开坐标轴，防止布尔运算遇到重合的极值点
    x, y = r * .9211, r * .3894
    return f'M{cx + x} {cy + y}A{r} {r} 0 1 1 {cx - x} {cy - y}A{r} {r} 0 1 1 {cx + x} {cy + y}Z'
def oval(cx, cy, a, b, t=0): return f'M{cx - a} {cy}A{a} {b} {t} 1 1 {cx + a} {cy}A{a} {b} {t} 1 1 {cx - a} {cy}Z'
def C(cx, cy, r, w=W): return S(ring(cx, cy, r), w)
def D(cx, cy, r): return F(ring(cx, cy, r))


def box(x, y, w, h, r):
    r = min(r, w / 2, h / 2)
    k = r * .62  # 略收的控制点，圆角更接近连续曲率
    return (f'M{x + r} {y}H{x + w - r}c{k} 0 {r} {r - k} {r} {r}V{y + h - r}c0 {k} {k - r} {r} {-r} {r}'
            f'H{x + r}c{-k} 0 {-r} {k - r} {-r} {-r}V{y + r}c0 {-k} {r - k} {-r} {r} {-r}Z')


def R(x, y, w, h, r, sw=W): return S(box(x, y, w, h, r), sw)
def B(x, y, w, h, r): return F(box(x, y, w, h, r))


PAGE = 'M9.1 1.65H4.7C3.7 1.65 3 2.35 3 3.35v9.3c0 1 .7 1.7 1.7 1.7h6.6c1 0 1.7-.7 1.7-1.7V5.6z'
FOLD = 'M9 1.8v2.75c0 .7.45 1.15 1.15 1.15h2.7'
FOLDER = ('M1.6 4.55c0-1 .65-1.65 1.65-1.65h2.4c.5 0 .85.15 1.2.5l.75.75c.3.3.65.45 1.1.45h4.05c1 0 1.65.65 1.65 1.65'
          'v5.2c0 1-.65 1.65-1.65 1.65h-9.5c-1 0-1.65-.65-1.65-1.65z')
TRASH = [S('M2.5 4.15h11'), S('M5.9 4V2.85c0-.6.4-1 1-1h2.2c.6 0 1 .4 1 1V4'),
         S('M3.75 4.3l.55 8.5c.05.95.7 1.55 1.6 1.55h4.2c.9 0 1.55-.6 1.6-1.55l.55-8.5'),
         S('M6.25 6.7l.2 5.1M8 6.7v5.1M9.75 6.7l-.2 5.1', .95)]
LENS = [C(6.7, 6.7, 4.85, 1.4), S('M10.35 10.35L14.1 14.1', 1.75)]
STAR = 'M8 1.75l1.9 4 4.35.55-3.2 3 .85 4.3L8 11.45 4.1 13.6l.85-4.3-3.2-3 4.35-.55z'
GLOBE = [C(8, 8, 6.3), S(oval(8, 8, 2.75, 6.3), 1.1), S('M2.05 6h11.9M2.05 10h11.9', 1.1)]
SHIELD = 'M8 14.4c-3.3-1.3-5.2-3.4-5.2-6.6V4.1L8 2l5.2 2.1v3.7c0 3.2-1.9 5.3-5.2 6.6z'
TRAY = S('M5.1 5.9H4.2C3.1 5.9 2.4 6.6 2.4 7.7v4.75c0 1.1.7 1.8 1.8 1.8h7.6c1.1 0 1.8-.7 1.8-1.8V7.7c0-1.1-.7-1.8-1.8-1.8h-.9')
SPEAKER = 'M1.7 6.5c0-.55.35-.9.9-.9h1.55c.3 0 .5-.08.72-.27L7.3 3.2c.55-.47 1.15-.2 1.15.5v8.6c0 .7-.6.97-1.15.5L4.87 10.67c-.22-.19-.42-.27-.72-.27H2.6c-.55 0-.9-.35-.9-.9z'
GEAR = [S('M8 1.5v1.7M8 12.8v1.7M1.5 8h1.7M12.8 8h1.7M3.4 3.4l1.2 1.2M11.4 11.4l1.2 1.2M12.6 3.4l-1.2 1.2M4.6 11.4l-1.2 1.2', 1.7),
        C(8, 8, 4.4), C(8, 8, 1.6, 1.1)]

SHAPES = {
    # 方向
    'go-previous': [S('M10.5 2.5L5 8l5.5 5.5', 1.65)],
    'go-next': [S('M5.5 2.5L11 8l-5.5 5.5', 1.65)],
    'go-up': [S('M2.5 10.6L8 5.1l5.5 5.5', 1.65)],
    'go-down': [S('M2.5 5.4L8 10.9l5.5-5.5', 1.65)],
    'pan-down': [S('M4.4 6.3L8 9.9l3.6-3.6', 1.6)],
    'pan-up': [S('M4.4 9.7L8 6.1l3.6 3.6', 1.6)],
    'pan-end': [S('M6.3 4.4L9.9 8l-3.6 3.6', 1.6)],
    'pan-start': [S('M9.7 4.4L6.1 8l3.6 3.6', 1.6)],
    'go-top': [S('M3 2.6h10M4.2 8.2L8 4.4l3.8 3.8M8 4.8v9', 1.4)],
    'go-bottom': [S('M3 13.4h10M4.2 7.8L8 11.6l3.8-3.8M8 11.2v-9', 1.4)],
    'go-first': [S('M2.6 3v10M8.2 4.2L4.4 8l3.8 3.8M4.8 8h9', 1.4)],
    'go-last': [S('M13.4 3v10M7.8 4.2L11.6 8l-3.8 3.8M11.2 8h-9', 1.4)],
    'go-jump': [S('M2.6 3.4v3.2c0 1.7 1 2.7 2.7 2.7h7.6M9.9 5.9l3.5 3.4-3.5 3.4', 1.4)],
    # 视图
    'view-grid': [R(1.75, 1.75, 5, 5, 1.45), R(9.25, 1.75, 5, 5, 1.45), R(1.75, 9.25, 5, 5, 1.45), R(9.25, 9.25, 5, 5, 1.45)],
    'view-list': [D(2.05, 3.4, .95), D(2.05, 8, .95), D(2.05, 12.6, .95), S('M5.4 3.4h9M5.4 8h9M5.4 12.6h9', 1.4)],
    'view-more-horizontal': [D(2.9, 8, 1.35), D(8, 8, 1.35), D(13.1, 8, 1.35)],
    'view-refresh': [S('M13.45 8.2a5.5 5.5 0 1 1-1.75-4.25', 1.4), S('M12.35 1.35v3.2H9.15', 1.4)],
    'view-fullscreen': [S('M9.2 2.2h4.6v4.6M13.5 2.5L9.3 6.7M6.8 13.8H2.2V9.2M2.5 13.5l4.2-4.2', 1.4)],
    'view-restore': [S('M9.4 2v4.6H14M9.7 6.3l4.1-4.1M6.6 14V9.4H2M6.3 9.7l-4.1 4.1', 1.4)],
    'view-reveal': [S('M1.4 8C2.9 5.1 5.2 3.6 8 3.6S13.1 5.1 14.6 8C13.1 10.9 10.8 12.4 8 12.4S2.9 10.9 1.4 8z'), C(8, 8, 2.1)],
    'view-conceal': [S('M1.4 8C2.9 5.1 5.2 3.6 8 3.6S13.1 5.1 14.6 8C13.1 10.9 10.8 12.4 8 12.4S2.9 10.9 1.4 8z'), C(8, 8, 2.1),
                     K('M3 2.2l10.6 10.6', 3.2), S('M2.7 2.7l10.6 10.6')],
    'view-sort-descending': [S('M2 3.8h12M4 8h8M6.2 12.2h3.6', 1.4)],
    'view-dual': [R(1.5, 2.9, 13, 10.2, 2), S('M8 3v10')],
    'sidebar-show': [R(1.5, 2.9, 13, 10.2, 2.1), S('M6.1 3v10'), S('M3.3 5.6h1.1M3.3 7.6h1.1M3.3 9.6h1.1', 1)],
    'zoom-in': [*LENS, S('M4.7 6.7h4M6.7 4.7v4', 1.25)],
    'zoom-out': [*LENS, S('M4.7 6.7h4', 1.25)],
    'zoom-fit-best': [S('M2 5.6V3.7C2 2.7 2.7 2 3.7 2h1.9M10.4 2h1.9c1 0 1.7.7 1.7 1.7v1.9M14 10.4v1.9c0 1-.7 1.7-1.7 1.7h-1.9M5.6 14H3.7c-1 0-1.7-.7-1.7-1.7v-1.9'),
                      R(5, 5.6, 6, 4.8, 1.1, 1.1)],
    'zoom-original': [R(1.5, 2.9, 13, 10.2, 2.1), S('M4.6 6.1l1.2-.75v5.3M11.1 6.1l1.2-.75v5.3', 1.2), D(8.6, 6.7, .75), D(8.6, 9.5, .75)],
    # 查找与编辑
    'edit-find': LENS,
    'edit-find-replace': [C(5.6, 5.6, 3.75), S('M8.4 8.4l1.3 1.3', 1.6), S('M7.4 13.4h6M11.6 11.4l2 2-2 2', 1.25)],
    'edit-copy': [R(5.35, 1.65, 8.7, 9.5, 1.9), X(box(.6, 3.5, 11.3, 12.1, 3)), R(1.95, 4.85, 8.7, 9.5, 1.9)],
    'edit-cut': [C(4.1, 12.1, 2.05), C(11.9, 12.1, 2.05), S('M5.2 10.35L11.1 1.75M10.8 10.35L4.9 1.75')],
    'edit-paste': [S('M5.3 2.9H4.5c-1 0-1.7.7-1.7 1.7v8c0 1 .7 1.7 1.7 1.7h7c1 0 1.7-.7 1.7-1.7v-8c0-1-.7-1.7-1.7-1.7h-.8'),
                   R(5.3, 1.6, 5.4, 2.6, 1.1), S('M5.6 7.7h4.8M5.6 10.6h3.2', 1.1)],
    'edit-clear': [D(8, 8, 6.7), K('M5.65 5.65l4.7 4.7M10.35 5.65l-4.7 4.7', 1.35)],
    'edit-undo': [S('M5.5 2.4L2.1 5.8l3.4 3.4M2.4 5.8h7a4.1 4.1 0 0 1 0 8.2H6.3', 1.45)],
    'edit-redo': [S('M10.5 2.4l3.4 3.4-3.4 3.4M13.6 5.8h-7a4.1 4.1 0 0 0 0 8.2h3.1', 1.45)],
    'edit-select-all': [S('M2 5.2V4c0-1.2.8-2 2-2h1.2M7 2h2M10.8 2H12c1.2 0 2 .8 2 2v1.2M14 7v2M14 10.8V12c0 1.2-.8 2-2 2h-1.2M9 14H7M5.2 14H4c-1.2 0-2-.8-2-2v-1.2M2 9V7', 1.2),
                        S('M5.6 8.3l1.7 1.8 3.2-4.1', 1.3)],
    'object-select': [S('M3 8.7l3.2 3.5L13 3.9', 1.75)],
    'list-add': [S('M8 2.4v11.2M2.4 8h11.2', 1.5)],
    'list-remove': [S('M2.4 8h11.2', 1.5)],
    'list-drag-handle': [S('M2.6 5.4h10.8M2.6 8h10.8M2.6 10.6h10.8', 1.15)],
    'funnel-outline': [S('M2 4.2h12M4.3 8h7.4M6.6 11.8h2.8', 1.4)],
    'controls': [S('M1.8 4.7h7M12.8 4.7h1.4M1.8 11.3h1.4M7.2 11.3h7'), C(10.8, 4.7, 1.8), C(5.2, 11.3, 1.8)],
    # 文稿
    'document-open-recent': [C(8, 8, 6.3), S('M8 4.3V8.25H5.2')],
    'document-new': [S(PAGE), S(FOLD, 1.2), X(ring(12, 12, 3.9)), S('M12 9.9v4.2M9.9 12h4.2', 1.4)],
    'document-open': [S('M1.6 11.1V4.55c0-1 .65-1.65 1.65-1.65h2.4c.5 0 .85.15 1.2.5l.75.75c.3.3.65.45 1.1.45h3.2c1 0 1.65.65 1.65 1.65v.55'),
                      S('M1.7 11.4l1.85-3.9c.25-.5.6-.75 1.15-.75h8.6c.85 0 1.3.6.95 1.4l-1.65 4c-.3.7-.8 1.05-1.55 1.05H3.2c-1 0-1.6-.7-1.5-1.8z')],
    'document-save': [TRAY, S('M8 1.7v7.7M5.3 6.9L8 9.6l2.7-2.7')],
    'document-send': [TRAY, S('M8 9.5V1.8M5.3 4.5L8 1.8l2.7 2.7')],
    'document-edit': [S('M8.4 2.6H4.2c-1.1 0-1.8.7-1.8 1.8v7.4c0 1.1.7 1.8 1.8 1.8h7.4c1.1 0 1.8-.7 1.8-1.8V7.6'),
                      S('M6.4 9.6l.5-2 5.5-5.5c.45-.45 1.05-.45 1.5 0s.45 1.05 0 1.5L8.4 9.1z', 1.15)],
    'document-print': [S('M4.4 5.2V2.9c0-.7.45-1.15 1.15-1.15h4.9c.7 0 1.15.45 1.15 1.15v2.3'),
                       S('M4.2 11.7h-.9c-1.05 0-1.75-.7-1.75-1.75V7c0-1.05.7-1.75 1.75-1.75h9.4c1.05 0 1.75.7 1.75 1.75v2.95c0 1.05-.7 1.75-1.75 1.75h-.9'),
                       R(4.4, 9.1, 7.2, 5.2, 1.15), D(12.1, 7.3, .65)],
    'document-properties': [S(PAGE), S(FOLD, 1.2), S('M5.6 8.2h4.8M5.6 10.9h3.2', 1.1)],
    'rich-text': [S('M2 3.4h12M2 6.5h12M2 9.5h12M2 12.6h6.5', 1.25)],
    'text-x-generic': [S(PAGE), S(FOLD, 1.2), S('M5.6 8.2h4.8M5.6 10.9h4.8', 1.1)],
    'x-office-spreadsheet': [R(1.75, 2.4, 12.5, 11.2, 2.1), S('M1.9 6.1h12.2M1.9 9.85h12.2M6 6.1v7.4', 1.1)],
    'x-office-calendar': [R(1.75, 2.6, 12.5, 11.6, 2.3), S('M1.9 6.1h12.2M5 1.5v2M11 1.5v2'), D(5.1, 8.7, .8), D(8, 8.7, .8), D(10.9, 8.7, .8), D(5.1, 11.4, .8), D(8, 11.4, .8)],
    # 位置
    'user-home': [S('M1.5 8.1L7.2 2.9c.5-.45 1.1-.45 1.6 0l5.7 5.2'), S('M3.35 6.8v5.9c0 .9.55 1.45 1.45 1.45h6.4c.9 0 1.45-.55 1.45-1.45V6.8'),
                  S('M12 4.9V2.9', 1.6), F('M6.35 14V10.6c0-.55.35-.9.9-.9h1.5c.55 0 .9.35.9.9V14z')],
    'user-desktop': [R(1.5, 2.9, 13, 10.2, 2.1), S('M1.7 5.35h12.6', 1.1), B(4.5, 9.75, 7, 1.6, .55)],
    'folder-documents': [S(PAGE), S(FOLD, 1.2)],
    'folder-download': [C(8, 8, 6.3), S('M8 4.6v6.2M5.35 8.3L8 10.95l2.65-2.65')],
    'folder-music': [S('M6 11.9V4.25c0-.55.3-.9.85-1.02l5.3-1.15c.65-.14 1.05.17 1.05.82V10.4', 1.25), S('M6.1 6.1l7-1.5', 1.25),
                     F(oval(4.35, 12.15, 2.15, 1.75, -18)), F(oval(11.55, 10.65, 2.15, 1.75, -18))],
    'folder-pictures': [R(1.5, 2.7, 13, 10.6, 2.1), C(5.2, 6.1, 1.15, 1.1),
                        S('M1.9 11.6l2.75-2.5c.45-.4.95-.4 1.4 0l1.7 1.5 2.6-2.75c.45-.45 1-.45 1.45 0l2.5 2.5', 1.2)],
    'folder-videos': [R(1.5, 2.7, 13, 10.6, 2), S('M4.6 2.8v10.4M11.4 2.8v10.4M4.6 8h6.8', 1.1), S('M1.7 6.15h2.8M1.7 9.85h2.8M11.5 6.15h2.8M11.5 9.85h2.8', 1.1)],
    'folder-publicshare': [C(8, 4.9, 2.65), S('M2.75 13.9c.2-3.1 2.2-4.75 5.25-4.75s5.05 1.65 5.25 4.75z')],
    'folder-templates': [S('M5.2 4V3.2c0-1 .65-1.6 1.6-1.6h3.6l3.6 3.5v5c0 1-.65 1.6-1.6 1.6h-.7'), S('M10.2 1.8v2.3c0 .65.4 1.05 1.05 1.05h2.6', 1.1),
                         R(2, 4.5, 8.6, 9.8, 1.8)],
    'folder': [S(FOLDER), S('M1.8 6.95h12.4', 1.1)],
    'folder-new': [S(FOLDER), S('M1.8 6.95h12.4', 1.1), X(ring(12.2, 11.7, 3.9)), S('M12.2 9.6v4.2M10.1 11.7h4.2', 1.4)],
    'network-workgroup': GLOBE,
    'network-server': [R(1.9, 2.2, 12.2, 5, 1.7), R(1.9, 8.8, 12.2, 5, 1.7), D(4.7, 4.7, .85), D(4.7, 11.3, .85), S('M7.6 4.7h3.8M7.6 11.3h3.8', 1.1)],
    'network-computer': [R(1.5, 2.5, 13, 8.7, 1.9), S('M8 11.4v2.3M5.4 13.9h5.2')],
    'user-trash': TRASH,
    'drive-harddisk': [S('M1.6 9.3l1.75-5.1c.25-.7.75-1.05 1.5-1.05h6.3c.75 0 1.25.35 1.5 1.05l1.75 5.1'),
                       S('M3.2 8.6h9.6c1 0 1.65.65 1.65 1.65v1c0 1-.65 1.65-1.65 1.65H3.2c-1 0-1.65-.65-1.65-1.65v-1c0-1 .65-1.65 1.65-1.65z'),
                       S('M8.7 10.75h.02M10.3 10.75h.02M11.9 10.75h.02', 1.15)],
    'drive-removable-media': [S('M5.1 6.4V2.8c0-.65.4-1.05 1.05-1.05h3.7c.65 0 1.05.4 1.05 1.05v3.6'), R(3.6, 6.4, 8.8, 7.9, 2), S('M7 3.9v.8M9 3.9v.8', 1.1)],
    'drive-optical': [C(8, 8, 6.3), C(8, 8, 1.7, 1.2)],
    'media-eject': [S('M8 2.9l5.1 5.5c.3.35.15.75-.3.75H3.2c-.45 0-.6-.4-.3-.75z'), S('M3 12.7h10', 1.5)],
    'starred': [S(STAR, 1.2), F(STAR)],
    'non-starred': [S(STAR, 1.25)],
    'semi-starred': [S(STAR, 1.25), F('M8 1.75v9.7L4.1 13.6l.85-4.3-3.2-3 4.35-.55z')],
    'bookmark-new': [S('M4 3.3c0-1 .65-1.65 1.65-1.65h4.7c1 0 1.65.65 1.65 1.65v10.9L8 11.3l-4 2.9z')],
    # 窗口与标签
    'window-close': [S('M3.4 3.4l9.2 9.2M12.6 3.4l-9.2 9.2', 1.5)],
    'window-minimize': [S('M3 8h10', 1.6)],
    'window-maximize': [R(2.9, 2.9, 10.2, 10.2, 2.2, 1.4)],
    'window-restore': [S('M5.6 3.4c.25-.7.8-1.1 1.6-1.1h4.6c1.2 0 1.9.7 1.9 1.9v4.6c0 .8-.4 1.35-1.1 1.6'), R(2.3, 5.1, 8.6, 8.6, 1.9)],
    'window-new': [R(1.5, 2.9, 13, 10.2, 2.1), S('M1.7 5.6h12.6', 1.1), S('M8 7.3v3.8M6.1 9.2h3.8', 1.25)],
    'tab-overflow': [S('M4 6.2L8 10.2l4-4', 1.6)],
    # 状态
    'dialog-information': [C(8, 8, 6.3), D(8, 4.9, .95), S('M6.9 7.4h1.2v3.8M6.6 11.3h3', 1.25)],
    'dialog-question': [C(8, 8, 6.3), S('M6.1 6.2c.1-1.1.85-1.75 1.95-1.75s1.9.7 1.9 1.65c0 1.45-1.9 1.4-1.9 2.9'), D(8.05, 11.15, .9)],
    'dialog-warning': [S('M6.75 2.75c.55-1 1.95-1 2.5 0l4.95 8.8c.55 1-.1 2.15-1.25 2.15h-9.9c-1.15 0-1.8-1.15-1.25-2.15z'), S('M8 6v3.2', 1.45), D(8, 11.3, .9)],
    'dialog-error': [C(8, 8, 6.3), S('M8 4.6v4.1', 1.5), D(8, 11.1, .95)],
    'dialog-password': [R(3, 7, 10, 7.2, 1.9), S('M5 6.9V5a3 3 0 0 1 6 0v1.9'), D(8, 10.1, 1), S('M8 10.4v1.4', 1.1)],
    'changes-prevent': [R(3, 7, 10, 7.2, 1.9), S('M5 6.9V5a3 3 0 0 1 6 0v1.9')],
    'changes-allow': [R(3, 7, 10, 7.2, 1.9), S('M5 6.9V4.8a3 3 0 0 1 5.85-.95')],
    'emblem-shared': [C(5.6, 5.2, 2.3), S('M1.2 13.3c.1-2.7 1.8-4.1 4.4-4.1s4.3 1.4 4.4 4.1z'), S('M10.2 3a2.3 2.3 0 0 1 0 4.4M12.1 9.4c1.65.55 2.6 1.9 2.7 3.9')],
    'external-link': [S('M8.2 3H4.7C3.6 3 2.9 3.7 2.9 4.8v6.5c0 1.1.7 1.8 1.8 1.8h6.5c1.1 0 1.8-.7 1.8-1.8V7.8'), S('M7.2 8.8l6.3-6.3M9.8 2.2h4v4')],
    'link': [S('M4.2 11.8l7.4-7.4M6 4.2h5.8V10', 1.5)],
    'emblem-system': GEAR,
    'security': [S(SHIELD), S('M5.6 8.2l1.7 1.8 3.2-3.9', 1.3)],
    'process-stop': [C(8, 8, 6.3), S('M5.9 5.9l4.2 4.2M10.1 5.9l-4.2 4.2')],
    'emblem-ok': [C(8, 8, 6.3), S('M5.2 8.2l2 2.2 3.7-4.6', 1.4)],
    'network-offline': [S('M12.45 12.45A6.3 6.3 0 0 1 3.55 3.55M5.3 2.3a6.3 6.3 0 0 1 8.4 8.4', 1.3), S('M2.4 2.4l11.2 11.2')],
    # 媒体
    'media-playback-start': [S('M4.6 3.6v8.8c0 .7.7 1.1 1.3.75l7-4.4c.55-.35.55-1.15 0-1.5l-7-4.4c-.6-.35-1.3.05-1.3.75z', 1.1), F('M4.6 3.6v8.8c0 .7.7 1.1 1.3.75l7-4.4c.55-.35.55-1.15 0-1.5l-7-4.4c-.6-.35-1.3.05-1.3.75z')],
    'media-playback-pause': [B(3.7, 2.5, 3.1, 11, 1), B(9.2, 2.5, 3.1, 11, 1)],
    'media-playback-stop': [B(3.2, 3.2, 9.6, 9.6, 1.8)],
    'media-skip-forward': [F('M2.2 4v8c0 .65.6 1 1.15.65L8.1 9.4V12c0 .65.6 1 1.15.65l5.6-3.9c.5-.35.5-1.15 0-1.5l-5.6-3.9C8.7 3 8.1 3.35 8.1 4v2.6L3.35 3.35C2.8 3 2.2 3.35 2.2 4z')],
    'media-skip-backward': [F('M13.8 4v8c0 .65-.6 1-1.15.65L7.9 9.4V12c0 .65-.6 1-1.15.65l-5.6-3.9c-.5-.35-.5-1.15 0-1.5l5.6-3.9C7.3 3 7.9 3.35 7.9 4v2.6l4.75-3.25C13.2 3 13.8 3.35 13.8 4z')],
    'media-record': [C(8, 8, 6.3), D(8, 8, 3.9)],
    'media-playlist-repeat': [S('M10.6 1.6l2.6 2.4-2.6 2.4M13 4H5.6C3.6 4 2.4 5.2 2.4 7.2v.4M5.4 14.4L2.8 12l2.6-2.4M3 12h7.4c2 0 3.2-1.2 3.2-3.2v-.4')],
    'audio-volume-high': [S(SPEAKER, 1.2), S('M10.6 5.9a3 3 0 0 1 0 4.2M12.5 4.2a5.5 5.5 0 0 1 0 7.6')],
    'audio-volume-low': [S(SPEAKER, 1.2), S('M10.9 5.9a3 3 0 0 1 0 4.2')],
    'audio-volume-muted': [S(SPEAKER, 1.2), S('M11 6.2l3.5 3.6M14.5 6.2L11 9.8')],
    'camera-photo': [S('M5.2 4.3l.6-1.1c.3-.55.7-.8 1.3-.8h1.8c.6 0 1 .25 1.3.8l.6 1.1h1.95c1.05 0 1.75.7 1.75 1.75v5.1c0 1.05-.7 1.75-1.75 1.75h-9.5C2.2 12.9 1.5 12.2 1.5 11.15v-5.1C1.5 5 2.2 4.3 3.25 4.3z'), C(8, 8.45, 2.35)],
    'camera-video': [R(1.4, 3.9, 9, 8.2, 2), S('M10.5 7.3l3-2c.5-.33 1.05-.05 1.05.55v4.3c0 .6-.55.88-1.05.55l-3-2')],
    'audio-input-microphone': [R(5.6, 1.6, 4.8, 8, 2.4), S('M3.3 7.6a4.7 4.7 0 0 0 9.4 0M8 12.4v2M5.6 14.4h4.8')],
    'input-keyboard': [R(1.2, 3.9, 13.6, 8.2, 1.9), S('M3.8 6.5h.02M6 6.5h.02M8.2 6.5h.02M10.4 6.5h.02M12.4 6.5h.02M3.8 8.4h.02M6 8.4h.02M8.2 8.4h.02M10.4 8.4h.02M12.4 8.4h.02M5.4 10.3h5.2', 1.05)],
    'caps-lock': [S('M8 1.9l5.3 5.6H10.6v2.8H5.4V7.5H2.7z'), S('M5.6 13.6h4.8', 1.4)],
    'help-browser': [S('M8 4.3C6.8 3.1 4.8 2.7 2.2 2.9v9.2c2.6-.2 4.6.2 5.8 1.4 1.2-1.2 3.2-1.6 5.8-1.4V2.9C11.2 2.7 9.2 3.1 8 4.3zM8 4.4v8.9')],
    'preferences-font': [S('M1.6 12.6L5.4 3.4l3.8 9.2M2.9 9.6h5', 1.35), C(12.1, 10.2, 2.35, 1.25), S('M14.45 7.6v5', 1.25)],
    'weather-night': [S('M13.7 9.6A6.1 6.1 0 1 1 6.4 2.3a5 5 0 0 0 7.3 7.3z')],
    'weather-sun': [C(8, 8, 2.9), S('M8 1.5v1.2M8 13.3v1.2M1.5 8h1.2M13.3 8h1.2M3.4 3.4l.85.85M11.75 11.75l.85.85M12.6 3.4l-.85.85M4.25 11.75l-.85.85')],
    'object-rotate-right': [S('M2.6 8.6a5.4 5.4 0 1 0 1.7-4.3', 1.4), S('M3.7 1.6v3.1h3.1', 1.4)],
}

# 同一形状的其他标准名称
SAME = {alias: name for name, aliases in {
    'go-previous': ['arrow-previous', 'adw-go-previous'], 'go-next': ['arrow-next'],
    'pan-down': ['adw-expander-arrow'], 'tab-overflow': ['adw-tab-overflow'],
    'view-more-horizontal': ['view-more', 'open-menu', 'nautilus-file-chooser-options', 'view-app-grid-more'],
    'edit-find': ['system-search', 'nautilus-folder-search', 'find-location-search'],
    'sidebar-show': ['adw-sidebar', 'sidebar-show-right-rtl'],
    'edit-clear': ['edit-clear-rtl', 'edit-clear-all'],
    'object-select': ['checkmark', 'emblem-default', 'adw-entry-apply'],
    'list-add': ['tab-new', 'adw-tab-new', 'value-increase', 'contact-new'],
    'list-remove': ['value-decrease'],
    'controls': ['nautilus-search-filters', 'preferences-other', 'emblem-synchronizing-options'],
    'document-edit': ['adw-entry-edit', 'edit-rename'],
    'document-save': ['document-save-as'], 'document-send': ['send-to', 'emblem-publicshare'],
    'document-print': ['image-print', 'printer'],
    'document-properties': ['accessories-text-editor'],
    'text-x-generic': ['x-office-document'],
    'document-open': ['folder-open', 'folder-drag-accept'],
    'folder': ['folder-visiting', 'inode-directory'],
    'folder-publicshare': ['avatar-default', 'adw-avatar-default', 'user-info', 'system-users'],
    'folder-pictures': ['image-x-generic', 'emblem-photos'],
    'folder-videos': ['video-x-generic'], 'folder-music': ['audio-x-generic'],
    'folder-documents': ['emblem-documents'], 'folder-download': ['emblem-downloads'],
    'network-workgroup': ['folder-remote', 'web-browser', 'network-wired'],
    'network-server': ['network-server-connected'],
    'network-computer': ['computer', 'video-display'],
    'user-trash': ['user-trash-full', 'edit-delete'],
    'drive-harddisk': ['drive-harddisk-system', 'drive-harddisk-usb', 'drive-multidisk', 'drive-harddisk-solidstate'],
    'drive-removable-media': ['media-removable', 'media-flash', 'drive-harddisk-ieee1394'],
    'drive-optical': ['media-optical'],
    'starred': ['emblem-favorite', 'user-bookmarks'],
    'process-stop': ['cancel-operation', 'file-operation-cancelled'],
    'emblem-ok': ['file-operation-finished', 'adw-ok'],
    'dialog-information': ['info-outline', 'help-about'], 'dialog-question': ['help-faq'],
    'dialog-error': ['emblem-important'],
    'changes-prevent': ['emblem-readonly', 'system-lock-screen'],
    'link': ['emblem-symbolic-link'], 'external-link': ['adw-external-link'],
    'emblem-system': ['preferences-system', 'application-x-executable', 'system-run', 'applications-system'],
    'security': ['security-high'],
    'audio-volume-high': ['audio-volume-medium', 'audio-speakers', 'audio-volume-overamplified'],
    'camera-photo': ['camera-web', 'adw-screenshot'],
    'help-browser': ['help-contents'], 'preferences-font': ['preferences-desktop-font', 'font-x-generic', 'font-select'],
    'view-restore': ['adw-view-restore'],
    'object-rotate-right': ['object-rotate-left-rtl', 'adw-rotate-cw'],
    'bookmark-new': ['emblem-bookmark'],
}.items() for alias in aliases}
