# -*- coding: utf-8 -*-
"""布局 v7：新像素背景 + 顶栏只留地图名 + 九宫格画像素路。

路：2dw（=4 屏幕 px）宽、暗金、节点边缘到节点边缘、中间给 4px 折点（"像地图"），
    节点后画、自然盖住线头；走不通的方向不画。
另外导出两张局部放大：map_links_full.png（米字八方向全连）/ map_links_partial.png（只有南北 + 一个东）。
"""
import os
import sys

from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
FONT = os.path.join(ROOT, "assets", "fonts", "zpix.ttf")
DRAFT = os.path.join(ROOT, "assets", "draft")
BG = os.path.join(DRAFT, "map_bg_v1.png")
W, H = 1152, 648

INK = (12, 11, 16)
PANEL = (20, 18, 26)
FACE = (44, 38, 58)
GOLD_D = (110, 92, 54)
ROAD = (86, 72, 44)          # 比节点边框（GOLD_D 110,92,54）暗一档
GOLD = (200, 165, 90)
TEXT = (222, 218, 208)
MUTED = (150, 146, 138)

MARGIN = 40
CONTENT_W = W - MARGIN * 2
BTN_W, BTN_H = 100, 34
STEP_X, STEP_Y = 140, 64
GRID_CX, GRID_CY = 576, 297
MAP_NAME = "试炼之塔"

DESCRIPTION = (
    "这里是一座试炼之塔，据说向上是无穷无尽的楼层，从来没有人走到顶端，即便如此其中的财宝也吸引着许多探险者。"
    "越往上的楼层越安静，只有风从破损的窗子里穿过去的声音；墙上留着前人刻下的记号，有些是新添的，"
    "有些已经看不出是什么字了。脚下这条石阶被磨得发亮，说明在很久以前，走上来的人比现在多得多。"
)


def box(d, x, y, w, h, fill=PANEL, border=GOLD_D, t=2):
    d.rectangle([x, y, x + w - 1, y + h - 1], fill=fill)
    for i in range(t):
        d.rectangle([x + i, y + i, x + w - 1 - i, y + h - 1 - i], outline=border)


def wrap(d, text, font, max_w):
    lines, cur = [], ""
    for ch in text:
        if d.textlength(cur + ch, font=font) > max_w and cur:
            lines.append(cur)
            cur = ch
        else:
            cur += ch
    if cur:
        lines.append(cur)
    return lines


def rect_edge(cx, cy, w, h, tx, ty):
    """矩形中心 → (tx,ty) 方向与矩形边缘的交点"""
    dx, dy = tx - cx, ty - cy
    if dx == 0 and dy == 0:
        return cx, cy
    t = min((w / 2) / abs(dx) if dx else 1e9, (h / 2) / abs(dy) if dy else 1e9)
    return cx + dx * t, cy + dy * t


def draw_road(d, a, b):
    """从 a 到 b 的像素路：4px 宽，中间偏一点点折一下（别做成波浪）。
    正交方向（南北/东西）跨度只有 ~34px，折点给 2px；斜向给 4px。"""
    ax, ay = a
    bx, by = b
    dx, dy = bx - ax, by - ay
    L = max((dx * dx + dy * dy) ** 0.5, 1.0)
    kink = 2 if (abs(dx) < 1 or abs(dy) < 1) else 4
    px, py = -dy / L, dx / L
    kx = (ax + bx) / 2 + px * kink
    ky = (ay + by) / 2 + py * kink
    # 折点对齐到 2px 网格
    kx, ky = round(kx / 2) * 2, round(ky / 2) * 2
    d.line([a, (kx, ky)], fill=ROAD, width=4)
    d.line([(kx, ky), b], fill=ROAD, width=4)


def node_pos(col, row):
    return GRID_CX + col * STEP_X, GRID_CY + row * STEP_Y


def draw_grid(d, offsets):
    """offsets: 要连的方向（col,row 偏移）列表。先画路，再画节点。"""
    cx, cy = node_pos(0, 0)
    for (oc, orow) in offsets:
        nx, ny = node_pos(oc, orow)
        a = rect_edge(cx, cy, BTN_W, BTN_H, nx, ny)
        b = rect_edge(nx, ny, BTN_W, BTN_H, cx, cy)
        draw_road(d, a, b)
    for row in (-1, 0, 1):
        for col in (-1, 0, 1):
            x, y = node_pos(col, row)
            x0, y0 = x - BTN_W // 2, y - BTN_H // 2
            is_center = (row == 0 and col == 0)
            box(d, x0, y0, BTN_W, BTN_H, FACE if is_center else PANEL,
                GOLD if is_center else GOLD_D)
            txt = "当前" if is_center else "占位"
            f12 = ImageFont.truetype(FONT, 12)
            tw = d.textlength(txt, font=f12)
            d.text((x0 + (BTN_W - tw) / 2, y0 + 10), txt, font=f12,
                   fill=GOLD if is_center else TEXT)


FULL = [(-1, -1), (0, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (0, 1), (1, 1)]
PARTIAL = [(0, -1), (0, 1), (1, 0)]


def base_canvas():
    return Image.open(BG).convert("RGBA")


def render_layout():
    out = base_canvas()
    d = ImageDraw.Draw(out)
    f12 = ImageFont.truetype(FONT, 12)
    f24 = ImageFont.truetype(FONT, 24)

    # 顶栏：只留地图名（层数完全不显示）
    d.rectangle([0, 0, W - 1, 39], fill=PANEL)
    d.rectangle([0, 38, W - 1, 39], fill=GOLD_D)
    box(d, 12, 4, 64, 32, FACE, GOLD_D)
    box(d, 84, 4, 64, 32, FACE, GOLD_D)
    box(d, W - 148, 4, 64, 32, FACE, GOLD_D)
    box(d, W - 76, 4, 64, 32, FACE, GOLD_D)
    tw = d.textlength(MAP_NAME, font=f24)
    d.text(((W - tw) / 2, 6), MAP_NAME, font=f24, fill=GOLD)

    # 散文满宽
    y = 56
    for line in wrap(d, DESCRIPTION, f12, CONTENT_W):
        d.text((MARGIN, y), line, font=f12, fill=TEXT)
        y += 20
    y += 4

    # 分隔线
    sep_y = y + 6
    d.rectangle([MARGIN, sep_y, W - MARGIN - 1, sep_y + 1], fill=GOLD_D)

    # 这里有：+ 单位按钮
    row_y = sep_y + 14
    d.text((MARGIN, row_y + 8), "这里有：", font=f12, fill=MUTED)
    bx = MARGIN + 64
    for i in range(3):
        box(d, bx, row_y, 96, 32, FACE, GOLD_D)
        d.rectangle([bx + 8, row_y + 8, bx + 23, row_y + 23], outline=GOLD, width=1)
        d.text((bx + 30, row_y + 8), "单位 %d" % (i + 1), font=f12, fill=TEXT)
        bx += 96 + 12

    # 九宫格 + 路（全连接）
    draw_grid(d, FULL)

    # 日志
    box(d, 12, 496, 420, 60, INK, GOLD_D)
    d.text((24, 502), "探索日志", font=f12, fill=MUTED)
    d.text((24, 522), "你进入了第 1 层。", font=f12, fill=TEXT)
    d.text((24, 538), "你与第 1 层的敌人展开战斗！", font=f12, fill=TEXT)

    d.text((W - 60, H - 36), "V7", font=f24, fill=(255, 140, 120))
    p = os.path.join(DRAFT, "map_layout_v7.png")
    out.convert("RGB").save(p)
    print("saved", p)


def render_links(offsets, name, label):
    out = base_canvas()
    d = ImageDraw.Draw(out)
    draw_grid(d, offsets)
    f12 = ImageFont.truetype(FONT, 12)
    d.text((336, 192), label, font=f12, fill=(140, 200, 255))
    crop = out.crop((320, 186, 840, 410))          # 九宫格区域
    crop = crop.resize((crop.width * 2, crop.height * 2), Image.NEAREST)
    p = os.path.join(DRAFT, name)
    crop.convert("RGB").save(p)
    print("saved", p, crop.size)


if __name__ == "__main__":
    render_layout()
    render_links(FULL, "map_links_full.png", "全连接（八方向）：8 条路")
    render_links(PARTIAL, "map_links_partial.png", "部分连接：只有南北 + 一个东")
