# -*- coding: utf-8 -*-
"""布局 v6 = v5 + 两条修正：
  1. 顶栏中间改成**地图名**（24 号），层数降为 12 号小字跟在右边、颜色压暗一档
  2. 3×3 格子整体**上移 48px**（y 220~470 → 172~422），别让格子孤零零悬在中间
其余照 v5：散文满宽 1072 / 分隔线 2dw / "这里有："+ 96×32 单位按钮 / 100×34 + 140·64 步进 / 日志 420×60 / 背景 60% 暗
"""
import os

from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
BG = os.path.join(ROOT, "assets", "backgrounds", "battle_bg.png")
FONT = os.path.join(ROOT, "assets", "fonts", "zpix.ttf")
OUT = os.path.join(ROOT, "assets", "draft", "map_layout_v6.png")
W, H = 1152, 648

INK = (12, 11, 16)
PANEL = (20, 18, 26)
FACE = (44, 38, 58)
GOLD_D = (110, 92, 54)
GOLD = (200, 165, 90)
TEXT = (222, 218, 208)
MUTED = (150, 146, 138)
DIM = (116, 110, 98)

MARGIN = 40
CONTENT_W = W - MARGIN * 2

BTN_W, BTN_H = 100, 34
STEP_X, STEP_Y = 140, 64
GRID_CX = 576
GRID_CY = 297          # v5 是 345；整体上移 48

MAP_NAME = "试炼之塔"
LAYER_TEXT = "第 1 层"

DESCRIPTION = (
    "这里是一座试炼之塔，据说向上是无穷无尽的楼层，从来没有人走到顶端，即便如此其中的财宝也吸引着许多探险者。"
    "越往上的楼层越安静，只有风从破损的窗子里穿过去的声音；墙上留着前人刻下的记号，有些是新添的，"
    "有些已经看不出是什么字了。脚下这条石阶被磨得发亮，说明在很久以前，走上来的人比现在多得多。"
)


def bg():
    im = Image.open(BG).convert("RGB")
    s = max(W / im.width, H / im.height)
    im = im.resize((int(im.width * s), int(im.height * s)), Image.LANCZOS)
    ox, oy = (im.width - W) // 2, (im.height - H) // 2
    im = im.crop((ox, oy, ox + W, oy + H))
    return Image.blend(im, Image.new("RGB", im.size, (0, 0, 0)), 0.40)


def box(d, x, y, w, h, fill=PANEL, border=GOLD_D, t=2):
    d.rectangle([x, y, x + w - 1, y + h - 1], fill=fill)
    for i in range(t):
        d.rectangle([x + i, y + i, x + w - 1 - i, y + h - 1 - i], outline=border)


def wrap(d, text, font, max_w):
    lines, cur = [], ""
    for ch in text:
        trial = cur + ch
        if d.textlength(trial, font=font) > max_w and cur:
            lines.append(cur)
            cur = ch
        else:
            cur = trial
    if cur:
        lines.append(cur)
    return lines


def main():
    out = bg().convert("RGBA")
    d = ImageDraw.Draw(out)
    f12 = ImageFont.truetype(FONT, 12)
    f24 = ImageFont.truetype(FONT, 24)

    # ---------- 顶栏 40：中间放地图名，层数降为小字跟在右边 ----------
    d.rectangle([0, 0, W - 1, 39], fill=PANEL)
    d.rectangle([0, 38, W - 1, 39], fill=GOLD_D)
    box(d, 12, 4, 64, 32, FACE, GOLD_D)
    box(d, 84, 4, 64, 32, FACE, GOLD_D)
    box(d, W - 148, 4, 64, 32, FACE, GOLD_D)
    box(d, W - 76, 4, 64, 32, FACE, GOLD_D)
    name_w = d.textlength(MAP_NAME, font=f24)
    layer_w = d.textlength(LAYER_TEXT, font=f12)
    gap = 12
    total = name_w + gap + layer_w
    x0 = (W - total) / 2
    d.text((x0, 6), MAP_NAME, font=f24, fill=GOLD)
    d.text((x0 + name_w + gap, 18), LAYER_TEXT, font=f12, fill=DIM)

    # ---------- 散文（满宽 1072）----------
    y = 56
    for line in wrap(d, DESCRIPTION, f12, CONTENT_W):
        d.text((MARGIN, y), line, font=f12, fill=TEXT)
        y += 20
    y += 4

    # ---------- 分隔线 ----------
    sep_y = y + 6
    d.rectangle([MARGIN, sep_y, W - MARGIN - 1, sep_y + 1], fill=GOLD_D)

    # ---------- "这里有：" + 单位按钮 ----------
    row_y = sep_y + 14
    d.text((MARGIN, row_y + 8), "这里有：", font=f12, fill=MUTED)
    bx = MARGIN + 64
    for i in range(3):
        box(d, bx, row_y, 96, 32, FACE, GOLD_D)
        d.rectangle([bx + 8, row_y + 8, bx + 23, row_y + 23], outline=GOLD, width=1)
        d.text((bx + 30, row_y + 8), "单位 %d" % (i + 1), font=f12, fill=TEXT)
        bx += 96 + 12

    # ---------- 3×3 格子（整体上移 48）----------
    for row in (-1, 0, 1):
        for col in (-1, 0, 1):
            cx = GRID_CX + col * STEP_X
            cy = GRID_CY + row * STEP_Y
            x0b, y0b = cx - BTN_W // 2, cy - BTN_H // 2
            is_center = (row == 0 and col == 0)
            box(d, x0b, y0b, BTN_W, BTN_H, FACE if is_center else PANEL,
                GOLD if is_center else GOLD_D)
            tw = d.textlength("当前" if is_center else "占位", font=f12)
            d.text((x0b + (BTN_W - tw) / 2, y0b + 10), "当前" if is_center else "占位",
                   font=f12, fill=GOLD if is_center else TEXT)

    # ---------- 日志 ----------
    box(d, 12, 496, 420, 60, INK, GOLD_D)
    d.text((24, 502), "探索日志", font=f12, fill=MUTED)
    d.text((24, 522), "你进入了第 1 层。", font=f12, fill=TEXT)
    d.text((24, 538), "你与第 1 层的敌人展开战斗！", font=f12, fill=TEXT)

    d.text((W - 60, H - 36), "V6", font=f24, fill=(255, 140, 120))

    out.convert("RGB").save(OUT)
    print("saved", OUT)

    # 自检：格子实际占据的 y 范围
    top = GRID_CY - STEP_Y - BTN_H // 2
    bot = GRID_CY + STEP_Y + BTN_H // 2
    print("3x3 实际 y 范围 = %d ~ %d（目标 172~422），中心 y = %d" % (top, bot, GRID_CY))
    print("「这里有」行 y = %d ~ %d，与格子上沿间距 = %d px" % (row_y, row_y + 32, top - (row_y + 32)))


if __name__ == "__main__":
    main()
