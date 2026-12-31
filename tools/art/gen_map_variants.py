# -*- coding: utf-8 -*-
"""地图形式四变体（V1~V4），同一处内容、同一背景、同一套图标，只换表现形式。

内容固定：当前=营地；北=精英、东=战斗、南=事件（三个邻居都是"可达"）。
所有尺寸仍按 2 dw 网格、整数坐标；输出 1152x648（2x），四格拼图 2304x1296。
"""
import math
import os
import sys

from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
PROJECT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)

from gen_map_mock import ICONS, INK, PANEL, FACE, FACE_L, GOLD_D, GOLD, GOLD_L, MUTED_D, state_colors  # noqa: E402
from gen_map_forms import DIRS, dim_nebula, dashed, edge_point, outline, rect  # noqa: E402

FONT = os.path.join(PROJECT, "assets", "fonts", "zpix.ttf")
DRAFT = os.path.join(PROJECT, "assets", "draft")
DW_W, DW_H = 576, 324
CX, CY = 288, 162
CARD_W, CARD_H = 120, 70
NODE = 24
RADIUS = 100

NAME, TYPE, DESC = "营地", "营地", "篝火亮着，可以休息。"
NEIGHBORS = [("n", "elite", "精英"), ("e", "battle", "战斗"), ("s", "event", "事件")]


def bg():
    return dim_nebula()


def label(d, text, xy, size=12, color=(210, 210, 220)):
    f = ImageFont.truetype(FONT, size)
    d.text(xy, text, font=f, fill=color)


def chip(d, x, y, w, h, kind, state):
    """小节点：24x24 dw。"""
    col = state_colors[state]
    rect(d, x, y, w, h, col["fill"])
    outline(d, x, y, w, h, col["border"], 2 if state in ("reachable", "current") else 1)
    ICONS[kind](d, x + max(0, (w - NODE) // 2), y + max(0, (h - NODE) // 2), col["icon"])


def v1(layer):
    """卡片版（对照 = 现方案 B）。"""
    d = ImageDraw.Draw(layer)
    x, y = CX - CARD_W // 2, CY - CARD_H // 2
    rect(d, x, y, CARD_W, CARD_H, FACE)
    outline(d, x, y, CARD_W, CARD_H, GOLD, 2)
    for bx, by in ((x - 4, y - 4), (x + CARD_W, y - 4), (x - 4, y + CARD_H), (x + CARD_W, y + CARD_H)):
        rect(d, bx, by, 4, 4, GOLD_L)
    rect(d, x + 8, y + 8, 32, 32, (52, 45, 66))
    ICONS["camp"](d, x + 12, y + 12, GOLD_L)
    for key, kind, nm in NEIGHBORS:
        dx, dy = DIRS[key]
        nx, ny = CX + dx - NODE // 2, CY + dy - NODE // 2
        a = edge_point(CX, CY, CARD_W, CARD_H, CX + dx, CY + dy)
        b = edge_point(CX + dx, CY + dy, NODE, NODE, CX, CY)
        dashed(d, a, b, GOLD, 6, 6, 2)
        chip(d, nx, ny, NODE, NODE, kind, "reachable")
    return x, y


def v2(layer):
    """等大点阵：所有节点 24x24，当前那个 36x36（1.5x）+ 金框 + 四角标；无卡片。"""
    d = ImageDraw.Draw(layer)
    for key, kind, nm in NEIGHBORS:
        dx, dy = DIRS[key]
        nx, ny = int(CX + dx - NODE // 2), int(CY + dy - NODE // 2)
        a = edge_point(CX, CY, 36, 36, CX + dx, CY + dy)
        b = edge_point(CX + dx, CY + dy, NODE, NODE, CX, CY)
        dashed(d, a, b, GOLD, 6, 6, 2)
        chip(d, nx, ny, NODE, NODE, kind, "reachable")
    # 当前：36x36 居中
    cur = 36
    x, y = CX - cur // 2, CY - cur // 2
    rect(d, x, y, cur, cur, FACE)
    outline(d, x, y, cur, cur, GOLD, 2)
    ICONS["camp"](d, x + 8, y + 8, GOLD_L)
    for bx, by in ((x - 4, y - 4), (x + cur, y - 4), (x - 4, y + cur), (x + cur, y + cur)):
        rect(d, bx, by, 4, 4, GOLD_L)
    return None


def v3(layer):
    """房间/门：中间是房间地面剪影（不是面板框），出口做成门洞贴在房间边缘。"""
    d = ImageDraw.Draw(layer)
    rw, rh = 150, 84
    x, y = CX - rw // 2, CY - rh // 2
    # 地面梯形（近大远小），不是方框
    d.polygon([(x, y + rh), (x + rw, y + rh), (x + rw - 16, y + 14), (x + 16, y + 14)], fill=(26, 24, 34))
    # 后墙线 + 地缝
    rect(d, x + 16, y + 12, rw - 32, 2, (58, 52, 44))
    for i in range(1, 4):
        yy = y + 14 + i * 18
        rect(d, x + 16 - i * 4, yy, rw - 32 + i * 8, 1, (34, 31, 42))
    # 房间中央的图例（一个小篝火，不占满）
    ICONS["camp"](d, CX - 10, CY - 4, GOLD)
    # 门洞：北/东/南三个，贴在房间边缘
    doors = {"n": (CX - 8, y + 6), "e": (x + rw - 22, CY - 8), "s": (CX - 8, y + rh - 6)}
    for key, kind, nm in NEIGHBORS:
        dx, dy = DIRS[key]
        px, py = doors[key]
        # 拱门：2dw 门框 + 深色门内
        rect(d, px, py, 16, 18, GOLD_D)
        rect(d, px + 2, py + 2, 12, 14, (14, 13, 18))
        rect(d, px + 2, py + 2, 12, 3, GOLD_D)
        # 从门向外一条直线（到邻居图标）
        nx, ny = CX + dx, CY + dy
        a = edge_point(px + 8, py + 9, 16, 18, nx, ny)
        b = edge_point(nx, ny, NODE, NODE, px + 8, py + 9)
        d.line([a, b], fill=(150, 142, 120), width=2)
        chip(d, int(nx - NODE // 2), int(ny - NODE // 2), NODE, NODE, kind, "reachable")
    return None


def v4(layer):
    """极简：中间一个大图标（80x80 dw = 20dw 图标 x4），四周只有方向箭头 + 16dw 小图标。"""
    d = ImageDraw.Draw(layer)
    big = 80
    bx, by = CX - big // 2, CY - big // 2
    # 大图标：把 20dw 的图形按 4x 整数放大（保持硬边）
    tmp = Image.new("RGBA", (NODE, NODE), (0, 0, 0, 0))
    ICONS["camp"](ImageDraw.Draw(tmp), 0, 0, GOLD_L)
    layer.alpha_composite(tmp.resize((big, big), Image.NEAREST), (bx, by))
    for key, kind, nm in NEIGHBORS:
        dx, dy = DIRS[key]
        nx, ny = CX + dx, CY + dy
        # 方向箭头（像素三角），指向邻居
        ux, uy = dx / math.hypot(dx, dy), dy / math.hypot(dx, dy)
        tipx, tipy = CX + ux * 64, CY + uy * 64
        d.polygon([(tipx + ux * 8, tipy + uy * 8),
                   (tipx - uy * 6, tipy + ux * 6),
                   (tipx + uy * 6, tipy - ux * 6)], fill=GOLD_D)
        # 16dw 位置、图标按 20dw 原尺寸放（不缩放：1.33x 会破坏 2px 网格）
        small = Image.new("RGBA", (NODE, NODE), (0, 0, 0, 0))
        ICONS[kind](ImageDraw.Draw(small), 0, 0, state_colors["reachable"]["icon"])
        layer.alpha_composite(small, (int(nx - NODE // 2), int(ny - NODE // 2)))
    return None


VARIANTS = [
    ("V1", v1, "card", "V1 卡片版（对照）：中心 240x140 信息卡 + 48x48 邻居"),
    ("V2", v2, "top", "V2 等大点阵：全部 24x24，当前 1.5x + 金框，无卡片"),
    ("V3", v3, "top", "V3 房间/门：房间地面剪影 + 门洞出口，无方框节点"),
    ("V4", v4, "under", "V4 极简：中心大图标 80x80 + 方向箭头 + 小图标，无连线"),
]


def render_variant(fn, text_mode, title, path):
    out = bg().convert("RGBA")
    layer = Image.new("RGBA", (DW_W, DW_H), (0, 0, 0, 0))
    fn(layer)
    out.alpha_composite(layer.resize((DW_W * 2, DW_H * 2), Image.NEAREST))
    d = ImageDraw.Draw(out)
    f12 = ImageFont.truetype(FONT, 12)
    f24 = ImageFont.truetype(FONT, 24)
    d.text((16, 10), title, font=f12, fill=(160, 200, 255))
    bright = (int(0.98 * 255), int(0.95 * 255), int(0.88 * 255))
    mid = (int(0.72 * 255), int(0.70 * 255), int(0.66 * 255))
    if text_mode == "card":
        d.text((CX * 2 - CARD_W + 24, CY * 2 - 46), NAME, font=f24, fill=bright)
        d.text((CX * 2 - CARD_W + 24, CY * 2 - 14), TYPE, font=f12, fill=mid)
        d.text((CX * 2 - CARD_W + 16, CY * 2 + 2), DESC, font=f12, fill=mid)
    elif text_mode == "top":
        d.text((16, 30), "%s · %s" % (NAME, DESC), font=f24, fill=bright)
    else:  # under
        d.text((CX * 2 - 110, CY * 2 + 56), "%s · %s" % (NAME, DESC), font=f12, fill=mid)
    for key, kind, nm in NEIGHBORS:
        dx, dy = DIRS[key]
        d.text((CX * 2 + dx * 2 - 12, CY * 2 + dy * 2 + 26), nm, font=f12, fill=(210, 210, 220))
    out.convert("RGB").save(path)
    return out.convert("RGB")


def main():
    tiles = []
    for tag, fn, text_mode, title in VARIANTS:
        p = os.path.join(DRAFT, "map_form_variant_%s.png" % tag[1])
        img = render_variant(fn, text_mode, title, p)
        tiles.append(img)
        print("saved", p)
    grid = Image.new("RGB", (1152 * 2, 648 * 2), (8, 8, 10))
    for i, t in enumerate(tiles):
        grid.paste(t, ((i % 2) * 1152, (i // 2) * 648))
    gp = os.path.join(DRAFT, "map_form_variants.png")
    grid.save(gp)
    print("saved", gp, grid.size)


if __name__ == "__main__":
    main()
