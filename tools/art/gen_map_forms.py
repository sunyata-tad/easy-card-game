# -*- coding: utf-8 -*-
"""地图形式样张 A/B/C（当前地点为主 + 8 方位 + 镜头平移），全部为设计样张，非实机。

画布仍是 576x324 设计像素（dw），最后整体 2x 最近邻放大到 1152x648。
尺寸按 doc/map-ui-spec.md：中心地点 120x70 dw、邻居 24x24 dw、半径 100 dw、连线 2 dw。
背景用暗版星云（压到 20% 亮度），和战斗调性一致。
"""
import math
import os
import sys

from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
PROJECT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)

from gen_map_mock import ICONS, INK, PANEL, FACE, GOLD_D, GOLD, GOLD_L, MUTED_D, state_colors  # noqa: E402

NEBULA = os.path.join(PROJECT, "assets", "Large 1024x1024", "Blue Nebula", "Blue_Nebula_02-1024x1024.png")
FONT = os.path.join(PROJECT, "assets", "fonts", "zpix.ttf")
DRAFT = os.path.join(PROJECT, "assets", "draft")

DW_W, DW_H = 576, 324
CX, CY = 288, 162          # 中心地点屏幕中心（dw）
CARD_W, CARD_H = 120, 70   # 中心地点卡片（dw）
NODE = 24                  # 邻居节点（dw）
RADIUS = 100               # 邻居半径（dw）
DIM = 0.20                 # 星云背景压到 20%

# 8 方位 → dw 偏移（半径 100；斜向取 70 保持偶数网格）
DIRS = {
    "n":  (0, -RADIUS), "s": (0, RADIUS), "e": (RADIUS, 0), "w": (-RADIUS, 0),
    "ne": (70, -70), "nw": (-70, -70), "se": (70, 70), "sw": (-70, 70),
}


def rect(d, x, y, w, h, c):
    d.rectangle([x, y, x + w - 1, y + h - 1], fill=c)


def outline(d, x, y, w, h, c, t=1):
    for i in range(t):
        d.rectangle([x + i, y + i, x + w - 1 - i, y + h - 1 - i], outline=c)


def dashed(d, a, b, color, on=6, off=6, width=2):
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


def edge_point(cx, cy, w, h, px, py):
    """从矩形中心朝 (px,py) 方向、落到矩形边缘的点。"""
    dx, dy = px - cx, py - cy
    if dx == 0 and dy == 0:
        return cx, cy
    tx = (w / 2) / abs(dx) if dx else 1e9
    ty = (h / 2) / abs(dy) if dy else 1e9
    t = min(tx, ty)
    return cx + dx * t, cy + dy * t


def draw_center(layer, kind, state, ox, oy, dim_level=1.0):
    col = state_colors[state]
    x, y = CX + ox - CARD_W // 2, CY + oy - CARD_H // 2
    d = ImageDraw.Draw(layer)
    rect(d, x, y, CARD_W, CARD_H, col["fill"])
    outline(d, x, y, CARD_W, CARD_H, col["border"], 2)
    # 大图标 32x32 dw（左上）
    ix, iy = x + 8, y + 8
    rect(d, ix, iy, 32, 32, (col["fill"][0] + 6, col["fill"][1] + 6, col["fill"][2] + 8))
    ICONS[kind](d, ix + 4, iy + 4, col["icon"])
    # 当前：四角角标
    if state == "current":
        for bx, by in ((x - 4, y - 4), (x + CARD_W, y - 4), (x - 4, y + CARD_H), (x + CARD_W, y + CARD_H)):
            rect(d, bx, by, 4, 4, GOLD_L)


def draw_neighbor(layer, kind, state, ox, oy, dir_key):
    dx, dy = DIRS[dir_key]
    col = state_colors[state]
    cx, cy = CX + ox + dx, CY + oy + dy
    x, y = int(cx) - NODE // 2, int(cy) - NODE // 2
    x -= x % 2
    y -= y % 2
    d = ImageDraw.Draw(layer)
    rect(d, x, y, NODE, NODE, col["fill"])
    outline(d, x, y, NODE, NODE, col["border"], 2 if state in ("reachable", "current") else 1)
    ICONS[kind](d, x, y, col["icon"])
    if state == "visited":
        d.line([x + 14, y + 27, x + 18, y + 31], fill=(150, 170, 140), width=2)
        d.line([x + 18, y + 31, x + 27, y + 20], fill=(150, 170, 140), width=2)


def draw_link(layer, ox, oy, dir_key, style):
    dx, dy = DIRS[dir_key]
    d = ImageDraw.Draw(layer)
    a = edge_point(CX + ox, CY + oy, CARD_W, CARD_H, CX + ox + dx, CY + oy + dy)
    b = edge_point(CX + ox + dx, CY + oy + dy, NODE, NODE, CX + ox, CY + oy)
    if style == "solid":
        d.line([a, b], fill=(186, 176, 150), width=2)
    elif style == "active":
        dashed(d, a, b, GOLD, 6, 6, 2)
    else:
        dashed(d, a, b, MUTED_D, 4, 6, 2)


def draw_chrome(layer, layer_no):
    """顶部：层数 + 细状态条；左下：探索日志框（dw）。"""
    d = ImageDraw.Draw(layer)
    # 顶部条
    rect(d, 0, 0, DW_W, 1, (40, 40, 52))
    rect(d, 0, DW_H - 60, 150, 60, (10, 10, 14))
    outline(d, 0, DW_H - 60, 150, 60, (44, 44, 56), 1)
    # 细状态条（血/进度示意）
    rect(d, 24, 26, 200, 2, (30, 30, 40))
    rect(d, 24, 26, 128, 2, GOLD_D)


def dim_nebula():
    """暗版星云：压到 20% 亮度 + 轻微偏冷（和战斗调性一致）。样张与变体共用这一份。"""
    bg = Image.open(NEBULA).convert("RGB")
    scale = 1152 / bg.width
    bg = bg.resize((1152, int(bg.height * scale)), Image.LANCZOS)
    top = (bg.height - 648) // 2
    bg = bg.crop((0, top, 1152, top + 648))
    px = bg.load()
    for yy in range(bg.height):
        for xx in range(0, bg.width, 2):
            r, g, b = px[xx, yy]
            px[xx, yy] = (int(r * DIM * 0.85), int(g * DIM * 0.95), int(b * DIM * 1.15))
    return bg


def render(form, pan_dw=(0, 0), out_name="map_form.png", titles=None):
    bg = dim_nebula()

    layer = Image.new("RGBA", (DW_W, DW_H), (0, 0, 0, 0))
    ox, oy = pan_dw
    for dir_key, style in form["links"]:
        draw_link(layer, ox, oy, dir_key, style)
    draw_center(layer, form["kind"], form["state"], ox, oy)
    for dir_key, kind, state in form["neighbors"]:
        draw_neighbor(layer, kind, state, ox, oy, dir_key)
    draw_chrome(layer, form.get("layer", 1))

    out = bg.convert("RGBA")
    out.alpha_composite(layer.resize((DW_W * 2, DW_H * 2), Image.NEAREST))

    d = ImageDraw.Draw(out)
    f12 = ImageFont.truetype(FONT, 12)
    f24 = ImageFont.truetype(FONT, 24)
    # 中心卡片文字（屏幕坐标）
    cx_s, cy_s = (CX + ox) * 2, (CY + oy) * 2
    name_x = cx_s - CARD_W + 96
    d.text((name_x, cy_s - 58), form["name"], font=f24, fill=(int(0.98 * 255), int(0.95 * 255), int(0.88 * 255)))
    d.text((name_x, cy_s - 26), form["type"], font=f12, fill=(int(0.72 * 255), int(0.70 * 255), int(0.66 * 255)))
    d.text((cx_s - CARD_W + 16, cy_s + 6), form["desc"], font=f12, fill=(int(0.72 * 255), int(0.70 * 255), int(0.66 * 255)))
    # 顶栏：层数
    d.text((24, 6), "第 %d 层" % form.get("layer", 1), font=f12, fill=(220, 220, 230))
    # 左下日志
    d.text((10, DW_H * 2 - 116), "探索日志", font=f12, fill=(int(0.72 * 255), int(0.70 * 255), int(0.66 * 255)))
    for i, line in enumerate(form["log"]):
        d.text((10, DW_H * 2 - 96 + i * 18), line, font=f12, fill=(int(0.6 * 255), int(0.6 * 255), int(0.62 * 255)))
    # 邻居标签
    for dir_key, kind, state in form["neighbors"]:
        dx, dy = DIRS[dir_key]
        tx = (CX + ox + dx) * 2 - 12
        ty = (CY + oy + dy) * 2 + 30
        d.text((tx, ty), form.get("labels", {}).get(dir_key, ""), font=f12, fill=(210, 210, 220))
    if titles:
        d.text((300, 6), titles, font=f12, fill=(160, 200, 255))

    path = os.path.join(DRAFT, out_name)
    out.convert("RGB").save(path)
    print("saved", path, out.size)


def main():
    A = {
        "kind": "battle", "state": "current", "name": "试炼之塔", "type": "战斗",
        "desc": "哥布林挡在了前方！",
        "links": [("e", "active")],
        "neighbors": [("e", "battle", "reachable")],
        "labels": {"e": "第2层"},
        "log": ["你进入了第1层", "与第1层敌人交战"],
        "layer": 1,
    }
    B = {
        "kind": "camp", "state": "current", "name": "营地", "type": "营地",
        "desc": "篝火亮着，可以休息。",
        "links": [("n", "active"), ("e", "active"), ("s", "active")],
        "neighbors": [("n", "elite", "reachable"), ("e", "battle", "reachable"), ("s", "event", "reachable")],
        "labels": {"n": "精英", "e": "战斗", "s": "事件"},
        "log": ["你在营地休息", "选择下一个方向"],
        "layer": 2,
    }
    C = dict(A)
    C["desc"] = "正在前往：第2层"
    C["labels"] = {"e": "第2层"}
    C["log"] = ["你进入了第1层", "→ 前往 第2层…"]

    render(A, (0, 0), "map_form_A_single.png", "形式样张 A（单出口）· 非实机")
    render(B, (0, 0), "map_form_B_fork.png", "形式样张 B（三岔口）· 非实机")
    render(C, (-50, 0), "map_form_C_pan.png", "形式样张 C（平移中途帧）· 非实机")


if __name__ == "__main__":
    main()
