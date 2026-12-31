# -*- coding: utf-8 -*-
"""地图像素化设计样张（非实机）：真实星云背景 + 9 个节点 + 四种状态 + 五种图标 + 三种连线。

全部按 2px 网格绘制：先在一张 576x324 的"设计像素"图层上画，最后整体 2x 最近邻放大到
1152x648 叠到星云背景上；文字用 zpix 12px 直接画在屏幕层（避免 6px dw 字看不清）。

节点尺寸：24x24 dw = 48x48 屏幕（现状是 100x34 px 的文字按钮，见 doc/map-ui-spec.md 的对比）。
"""
import os

from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
NEBULA = os.path.join(ROOT, "assets", "Large 1024x1024", "Blue Nebula", "Blue_Nebula_01-1024x1024.png")
FONT = os.path.join(ROOT, "assets", "fonts", "zpix.ttf")
OUT = os.path.join(ROOT, "assets", "draft", "map_kit_mock.png")

DW_W, DW_H = 576, 324          # 设计像素画布（= 屏幕 1152x648 的一半）
NODE = 24                      # 节点 dw 尺寸（= 屏幕 48）
INK = (12, 11, 16)
PANEL = (20, 18, 26)
FACE = (44, 38, 58)
FACE_L = (64, 54, 80)
GOLD_D = (110, 92, 54)
GOLD = (200, 165, 90)
GOLD_L = (255, 225, 140)
MUTED = (110, 110, 124)
MUTED_D = (58, 58, 68)

state_colors = {
    "locked":    {"fill": INK,     "border": MUTED_D, "icon": (86, 86, 98)},
    "reachable": {"fill": PANEL,   "border": GOLD_D,  "icon": (238, 232, 218)},
    "current":   {"fill": FACE,    "border": GOLD,    "icon": GOLD_L},
    "visited":   {"fill": (18, 17, 24), "border": (74, 66, 44), "icon": (128, 120, 104)},
}


def rect(d, x, y, w, h, c):
    d.rectangle([x, y, x + w - 1, y + h - 1], fill=c)


def outline(d, x, y, w, h, c, t=1):
    for i in range(t):
        d.rectangle([x + i, y + i, x + w - 1 - i, y + h - 1 - i], outline=c)


def icon_battle(d, x, y, c):
    # 单把剑：剑身 2dw 竖条 + 护手 8dw + 剑柄
    rect(d, x + 11, y + 4, 2, 12, c)
    rect(d, x + 13, y + 4, 2, 1, c)          # 剑尖斜角
    rect(d, x + 7, y + 15, 10, 2, c)         # 护手
    rect(d, x + 11, y + 17, 2, 4, c)         # 剑柄
    rect(d, x + 9, y + 21, 6, 2, c)          # 柄头


def icon_elite(d, x, y, c):
    # 四角星（尖角 + 粗中心），比"十字"更像个星
    rect(d, x + 10, y + 2, 4, 20, c)
    rect(d, x + 2, y + 10, 20, 4, c)
    rect(d, x + 7, y + 7, 10, 10, c)
    rect(d, x + 9, y + 9, 6, 6, INK)
    rect(d, x + 10, y + 10, 4, 4, c)


def icon_boss(d, x, y, c):
    # 骷髅：颅骨 + 两个眼窝 + 下颌牙缝
    rect(d, x + 5, y + 4, 14, 11, c)
    rect(d, x + 7, y + 15, 10, 4, c)
    rect(d, x + 8, y + 8, 3, 4, INK)         # 左眼
    rect(d, x + 13, y + 8, 3, 4, INK)        # 右眼
    rect(d, x + 11, y + 11, 1, 3, INK)       # 鼻梁
    rect(d, x + 10, y + 16, 1, 3, INK)       # 牙缝
    rect(d, x + 13, y + 16, 1, 3, INK)


def icon_camp(d, x, y, c):
    # 篝火：三角柴堆 + 上跳的火苗
    for i in range(7):
        rect(d, x + 10 - i, y + 13 + i, 2 * i + 4, 1, c)
    rect(d, x + 11, y + 3, 2, 3, c)          # 火苗
    rect(d, x + 10, y + 6, 4, 3, c)
    rect(d, x + 9, y + 9, 6, 3, c)
    rect(d, x + 10, y + 16, 4, 3, INK)       # 柴堆缺口


def icon_event(d, x, y, c):
    # 问号（3x5 点阵 x2）
    glyph = ("011", "100", "001", "000", "010")
    for ry, row in enumerate(glyph):
        for rx, ch in enumerate(row):
            if ch == "1":
                rect(d, x + 7 + rx * 3, y + 4 + ry * 3, 3, 3, c)
    rect(d, x + 10, y + 19, 3, 3, c)


ICONS = {
    "battle": icon_battle,
    "elite": icon_elite,
    "boss": icon_boss,
    "camp": icon_camp,
    "event": icon_event,
}


def draw_node(layer, cx, cy, kind, state):
    col = state_colors[state]
    x, y = int(cx) - NODE // 2, int(cy) - NODE // 2
    x -= x % 2
    y -= y % 2
    d = ImageDraw.Draw(layer)
    rect(d, x, y, NODE, NODE, col["fill"])
    outline(d, x, y, NODE, NODE, col["border"], 2 if state in ("current", "reachable") else 1)
    ICONS[kind](d, x, y, col["icon"])
    if state == "current":
        # 最亮 + 四角角标（脉动的静态表示）
        for bx, by in ((x - 4, y - 4), (x + NODE, y - 4), (x - 4, y + NODE), (x + NODE, y + NODE)):
            rect(d, bx, by, 4, 4, GOLD_L)
    if state == "visited":
        # 已走：右下打勾
        d.line([x + 14, y + 27, x + 18, y + 31], fill=(150, 170, 140), width=2)
        d.line([x + 18, y + 31, x + 27, y + 20], fill=(150, 170, 140), width=2)


def line(layer, a, b, kind):
    d = ImageDraw.Draw(layer)
    if kind == "solid":
        d.line([a, b], fill=(186, 176, 150), width=2)
    elif kind == "active":
        # 高亮虚线：每 6dw 一段
        _dashed(d, a, b, GOLD, 6, 6, 2)
    else:
        _dashed(d, a, b, MUTED_D, 4, 6, 2)


def _dashed(d, a, b, color, on, off, width):
    import math
    ax, ay = a
    bx, by = b
    length = math.hypot(bx - ax, by - ay)
    if length < 1:
        return
    ux, uy = (bx - ax) / length, (by - ay) / length
    t = 0.0
    while t < length:
        t2 = min(t + on, length)
        d.line([(ax + ux * t, ay + uy * t), (ax + ux * t2, ay + uy * t2)], fill=color, width=width)
        t = t2 + off


def main():
    # 背景：星云等比放大到 1152 宽后居中裁 648 高
    bg = Image.open(NEBULA).convert("RGB")
    scale = 1152 / bg.width
    bg = bg.resize((1152, int(bg.height * scale)), Image.LANCZOS)
    top = (bg.height - 648) // 2
    bg = bg.crop((0, top, 1152, top + 648))

    layer = Image.new("RGBA", (DW_W, DW_H), (0, 0, 0, 0))

    # 图：9 个节点（dw 坐标，均为偶数）
    nodes = {
        "n1": (80, 250, "battle", "visited"),
        "n2": (150, 200, "camp", "visited"),
        "n3": (226, 236, "battle", "current"),
        "n4": (300, 180, "event", "reachable"),
        "n5": (300, 256, "battle", "reachable"),
        "n6": (374, 214, "elite", "locked"),
        "n7": (450, 158, "boss", "locked"),
        "n8": (450, 252, "battle", "locked"),
        "n9": (140, 300, "event", "locked"),
    }
    edges = [
        ("n1", "n2", "solid"),
        ("n2", "n3", "solid"),
        ("n3", "n4", "active"),
        ("n3", "n5", "active"),
        ("n4", "n6", "dashed"),
        ("n5", "n6", "dashed"),
        ("n6", "n7", "dashed"),
        ("n6", "n8", "dashed"),
        ("n1", "n9", "dashed"),
    ]
    for a, b, kind in edges:
        line(layer, nodes[a][:2], nodes[b][:2], kind)
    for key, (cx, cy, kind, st) in nodes.items():
        draw_node(layer, cx, cy, kind, st)

    out = bg.convert("RGBA")
    out.alpha_composite(layer.resize((DW_W * 2, DW_H * 2), Image.NEAREST))

    # 文字层（屏幕坐标，zpix 12 = FONT_BODY）
    d = ImageDraw.Draw(out)
    f12 = ImageFont.truetype(FONT, 12)
    f24 = ImageFont.truetype(FONT, 24)
    d.text((24, 18), "地图设计样张（非实机）· 24dw 节点 / 2px 网格 / 星云背景", font=f12, fill=(160, 200, 255))
    d.text((24, 44), "四种状态", font=f12, fill=(200, 200, 210))
    legend = [
        ("已走", "visited", 24),
        ("当前", "current", 150),
        ("可达", "reachable", 276),
        ("未走", "locked", 402),
    ]
    for label, st, lx in legend:
        col = state_colors[st]
        d.rectangle([lx, 60, lx + 47, 89], fill=col["fill"], outline=col["border"], width=2)
        # 图例里也画图标：能同时看出"边框/填充/图标"三者的明度差
        ICONS["battle"](ImageDraw.Draw(out), lx + 12, 62, col["icon"])
        if st == "visited":
            d.line([lx + 30, 82, lx + 34, 86], fill=(150, 170, 140), width=2)
            d.line([lx + 34, 86, lx + 43, 74], fill=(150, 170, 140), width=2)
        d.text((lx + 54, 68), label, font=f12, fill=(220, 220, 230))
    d.text((560, 44), "五种关卡", font=f12, fill=(200, 200, 210))
    kinds = [("战斗", "battle"), ("精英", "elite"), ("Boss", "boss"), ("营地", "camp"), ("事件", "event")]
    for i, (label, kind) in enumerate(kinds):
        x = 560 + i * 108
        d.rectangle([x, 60, x + 23, 83], fill=PANEL, outline=GOLD_D, width=1)
        ICONS[kind](ImageDraw.Draw(out), x, 60, (238, 232, 218))
        d.text((x + 30, 66), label, font=f12, fill=(220, 220, 230))
    d.text((24, 100), "连线：实线=已走 · 金色虚线=当前可达 · 暗虚线=未走", font=f12, fill=(170, 170, 180))

    # 节点名（屏幕坐标 = dw*2，名字放节点下方）
    names = {
        "n1": "战斗", "n2": "营地", "n3": "第1层", "n4": "事件",
        "n5": "战斗", "n6": "精英", "n7": "Boss", "n8": "战斗", "n9": "事件",
    }
    for key, (cx, cy, kind, st) in nodes.items():
        d.text((cx * 2 - 12, cy * 2 + 30), names[key], font=f12, fill=(210, 210, 220))

    out.convert("RGB").save(OUT)
    print("saved", OUT, out.size)


if __name__ == "__main__":
    main()
