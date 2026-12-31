# -*- coding: utf-8 -*-
"""布局 v8：信息区标题 = 当前地点名（塔门），散文只讲这个地点；按钮换样式。

同时导出 map_buttons_options.png：
  单位按钮 a 扁平像素牌 / b 石板宽牌 / c 带角标
  顶栏按钮 d 小牌匾 / e 去方框（图标+文字）
"""
import os

from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
FONT = os.path.join(ROOT, "assets", "fonts", "zpix.ttf")
DRAFT = os.path.join(ROOT, "assets", "draft")
BG = os.path.join(DRAFT, "map_bg_v1.png")
W, H = 1152, 648

INK = (12, 11, 16)
PANEL = (20, 18, 26)
FACE = (44, 38, 58)
FACE_L = (64, 54, 80)
GOLD_D = (110, 92, 54)
ROAD = (86, 72, 44)
GOLD = (200, 165, 90)
GOLD_L = (255, 225, 140)
TEXT = (222, 218, 208)
MUTED = (150, 146, 138)

MARGIN = 40
CONTENT_W = W - MARGIN * 2
BTN_W, BTN_H = 100, 34
STEP_X, STEP_Y = 140, 64
GRID_CX, GRID_CY = 297 + 0, 297      # 占位，下面按需改

MAP_NAME = "试炼之塔"
PLACE_NAME = "塔门"
DESCRIPTION = (
    "两扇铁门半开着，门轴上的锈被磨掉了，说明最近有人推开过。门缝里透出一点暖光，"
    "还有风从里面吹出来。门楣上的字被刮花了，只看得出一个「试」字。"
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


def glyph_box(d, x, y, c=GOLD, s=16):
    """16x16 图标位：一个空心小方框 + 中间一点，代表"图标"（不画细节）"""
    d.rectangle([x, y, x + s - 1, y + s - 1], outline=c, width=1)
    d.rectangle([x + s // 2 - 2, y + s // 2 - 2, x + s // 2 + 1, y + s // 2 + 1], fill=c)


# ---------------- 单位按钮三种 ----------------
def unit_a(d, x, y, name, w=96, h=32):
    """a 扁平像素牌：2dw 边 + 深底 + 左 16x16 图标 + 12 号名字"""
    box(d, x, y, w, h, FACE, GOLD_D, 2)
    glyph_box(d, x + 8, y + 8)
    d.text((x + 30, y + 8), name, font=ImageFont.truetype(FONT, 12), fill=TEXT)


def unit_b(d, x, y, name, w=112, h=32):
    """b 石板宽牌：1dw 内亮边 + 顶部 1dw 高光"""
    d.rectangle([x, y, x + w - 1, y + h - 1], fill=FACE)
    d.rectangle([x, y, x + w - 1, y + h - 1], outline=GOLD_D, width=1)
    d.rectangle([x + 2, y + 2, x + w - 3, y + h - 3], outline=FACE_L, width=1)
    d.rectangle([x + 1, y + 1, x + w - 2, y + 1], fill=GOLD_D)
    glyph_box(d, x + 10, y + 9, GOLD)
    d.text((x + 32, y + 9), name, font=ImageFont.truetype(FONT, 12), fill=TEXT)


def unit_c(d, x, y, name, w=96, h=32):
    """c 带角标：同 a + 右上角小菱形（表示"有事件"）"""
    unit_a(d, x, y, name, w, h)
    cx, cy = x + w - 8, y + 8
    d.polygon([(cx, cy - 4), (cx + 4, cy), (cx, cy + 4), (cx - 4, cy)], fill=GOLD_L)


# ---------------- 顶栏按钮两种 ----------------
def bar_d(d, x, y, label, w=56, h=28):
    """d 小牌匾：2dw 边 + 内 1dw 高光"""
    box(d, x, y, w, h, PANEL, GOLD_D, 2)
    d.rectangle([x + 3, y + 3, x + w - 4, y + 3], fill=FACE)
    f12 = ImageFont.truetype(FONT, 12)
    d.text((x + (w - d.textlength(label, font=f12)) / 2, y + 7), label, font=f12, fill=TEXT)


def bar_e(d, x, y, w=72, h=28):
    """e 去方框：只留图标 + 文字"""
    glyph_box(d, x, y + 6, GOLD)
    d.text((x + 22, y + 7), "遗物", font=ImageFont.truetype(FONT, 12), fill=TEXT)


def draw_grid(d):
    cx, cy = W // 2, GRID_CY
    offsets = [(-1, -1), (0, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (0, 1), (1, 1)]
    for (oc, orow) in offsets:
        nx, ny = cx + oc * STEP_X, cy + orow * STEP_Y
        ax, ay = edge(cx, cy, BTN_W, BTN_H, nx, ny)
        bx, by = edge(nx, ny, BTN_W, BTN_H, cx, cy)
        dx, dy = bx - ax, by - ay
        L = max((dx * dx + dy * dy) ** 0.5, 1.0)
        kink = 2 if (abs(dx) < 1 or abs(dy) < 1) else 4
        kx = round(((ax + bx) / 2 - dy / L * kink) / 2) * 2
        ky = round(((ay + by) / 2 + dx / L * kink) / 2) * 2
        d.line([(ax, ay), (kx, ky)], fill=ROAD, width=4)
        d.line([(kx, ky), (bx, by)], fill=ROAD, width=4)
    for row in (-1, 0, 1):
        for col in (-1, 0, 1):
            x, y = cx + col * STEP_X, cy + row * STEP_Y
            x0, y0 = x - BTN_W // 2, y - BTN_H // 2
            is_center = (row == 0 and col == 0)
            box(d, x0, y0, BTN_W, BTN_H, FACE if is_center else PANEL, GOLD if is_center else GOLD_D)
            t = "当前" if is_center else "占位"
            f12 = ImageFont.truetype(FONT, 12)
            d.text((x0 + (BTN_W - d.textlength(t, font=f12)) / 2, y0 + 10), t, font=f12,
                   fill=GOLD if is_center else TEXT)


def edge(cx, cy, w, h, tx, ty):
    dx, dy = tx - cx, ty - cy
    if dx == 0 and dy == 0:
        return cx, cy
    t = min((w / 2) / abs(dx) if dx else 1e9, (h / 2) / abs(dy) if dy else 1e9)
    return cx + dx * t, cy + dy * t


def render_layout():
    out = Image.open(BG).convert("RGBA")
    d = ImageDraw.Draw(out)
    f12 = ImageFont.truetype(FONT, 12)
    f24 = ImageFont.truetype(FONT, 24)

    # 顶栏：地图名（整张图）+ 小牌匾按钮
    d.rectangle([0, 0, W - 1, 39], fill=PANEL)
    d.rectangle([0, 38, W - 1, 39], fill=GOLD_D)
    bar_d(d, 12, 6, "状态")
    bar_d(d, 76, 6, "遗物")
    bar_d(d, W - 132, 6, "设置")
    bar_d(d, W - 68, 6, "地图")
    tw = d.textlength(MAP_NAME, font=f24)
    d.text(((W - tw) / 2, 6), MAP_NAME, font=f24, fill=GOLD)

    # 信息区：地点名（当前格）+ 只讲这个地点的散文
    d.text((MARGIN, 52), PLACE_NAME, font=f24, fill=GOLD_L)
    y = 88
    for line in wrap(d, DESCRIPTION, f12, CONTENT_W):
        d.text((MARGIN, y), line, font=f12, fill=TEXT)
        y += 20
    y += 4
    sep_y = y + 6
    d.rectangle([MARGIN, sep_y, W - MARGIN - 1, sep_y + 1], fill=GOLD_D)

    # 这里有：+ 单位按钮（选 a 扁平像素牌）
    row_y = sep_y + 14
    d.text((MARGIN, row_y + 8), "这里有：", font=f12, fill=MUTED)
    bx = MARGIN + 64
    for nm in ("铁门", "门卫", "灯"):
        unit_a(d, bx, row_y, nm)
        bx += 96 + 12

    draw_grid(d)

    # 日志
    box(d, 12, 496, 420, 60, INK, GOLD_D)
    d.text((24, 502), "探索日志", font=f12, fill=MUTED)
    d.text((24, 522), "你进入了塔门。", font=f12, fill=TEXT)
    d.text((24, 538), "门轴响了一声。", font=f12, fill=TEXT)

    d.text((W - 60, H - 36), "V8", font=f24, fill=(255, 140, 120))
    p = os.path.join(DRAFT, "map_layout_v8.png")
    out.convert("RGB").save(p)
    print("saved", p)


def render_options():
    # 用暗底面板承载，2x 放大看清细节
    cw, ch = 900, 460
    out = Image.new("RGB", (cw, ch), (14, 13, 18))
    d = ImageDraw.Draw(out)
    f12 = ImageFont.truetype(FONT, 12)
    f24 = ImageFont.truetype(FONT, 24)

    # 先画一遍到 1x 再整体 2 倍放大（保证像素锐利）
    tmp = Image.new("RGBA", (cw // 2, ch // 2), (0, 0, 0, 0))
    t = ImageDraw.Draw(tmp)
    t.text((10, 4), "单位按钮（3 选 1）", font=f12, fill=(160, 200, 255))
    unit_a(t, 10, 24, "铁门")
    t.text((115, 30), "a 扁平像素牌：2dw 边 + 深底 + 图标 + 12 号", font=f12, fill=MUTED)
    unit_b(t, 10, 64, "铁门")
    t.text((130, 70), "b 石板宽牌：1dw 内亮边 + 顶部 1dw 高光", font=f12, fill=MUTED)
    unit_c(t, 10, 104, "铁门")
    t.text((115, 110), "c 带角标：右上小菱形 = 有事件", font=f12, fill=MUTED)

    t.text((10, 150), "顶栏按钮（2 选 1）", font=f12, fill=(160, 200, 255))
    bar_d(t, 10, 170, "状态")
    bar_e(t, 80, 170)
    t.text((160, 176), "d 小牌匾（56×28）  vs  e 去方框（图标 + 文字）", font=f12, fill=MUTED)

    t.text((10, 206), "V8 采用：单位按钮 a（扁平像素牌） + 顶栏按钮 d（小牌匾）", font=f12, fill=(160, 255, 180))

    big = tmp.resize((tmp.width * 2, tmp.height * 2), Image.NEAREST)
    out.paste(big, (0, 0))
    p = os.path.join(DRAFT, "map_buttons_options.png")
    out.save(p)
    print("saved", p, out.size)


if __name__ == "__main__":
    render_layout()
    render_options()
