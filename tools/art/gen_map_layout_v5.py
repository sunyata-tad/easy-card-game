# -*- coding: utf-8 -*-
"""布局 v5：散文满宽描述 + 分隔线 + "这里有："行 + 3×3 格子 + 日志。

要点（对照 v4 的两条问题）：
  1. 描述**占满内容区宽度**再换行（左右各 40px 边距 → 文字宽 1072），不再挤在左边 40%
  2. **不要字段标签**（"地点介绍：""可交互单位："这种开发者看板写法全部去掉），直接放散文
规格：顶栏 40 / 内容区 40..1112 / 3×3 沿用 100×34 + 步进 140·64 / 日志 420×60 / 背景 60% 暗
"""
import os

from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
BG = os.path.join(ROOT, "assets", "backgrounds", "battle_bg.png")
FONT = os.path.join(ROOT, "assets", "fonts", "zpix.ttf")
OUT = os.path.join(ROOT, "assets", "draft", "map_layout_v5.png")
W, H = 1152, 648

INK = (12, 11, 16)
PANEL = (20, 18, 26)
FACE = (44, 38, 58)
GOLD_D = (110, 92, 54)
GOLD = (200, 165, 90)
TEXT = (222, 218, 208)
MUTED = (150, 146, 138)

MARGIN = 40
CONTENT_W = W - MARGIN * 2          # 1072

BTN_W, BTN_H = 100, 34
STEP_X, STEP_Y = 140, 64
GRID_CX, GRID_CY = 576, 345

# 样文：开头是用户给的原话，后面接同风格的续写，拼成一段连续散文
# （单用用户那段只有 673px 宽 ≈ 6 成，看起来仍偏左；要证明"满宽换行"必须写够长度）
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
    """按像素宽度折行（中文按字，英文/数字按词粗放处理）。"""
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


def label(d, text, x, y, size=12, color=TEXT, center_w=None):
    f = ImageFont.truetype(FONT, size)
    if center_w is not None:
        x = x + (center_w - d.textlength(text, font=f)) / 2
    d.text((x, y), text, font=f, fill=color)


def main():
    out = bg().convert("RGBA")
    d = ImageDraw.Draw(out)
    f12 = ImageFont.truetype(FONT, 12)
    f24 = ImageFont.truetype(FONT, 24)

    # ---------- 顶栏 40 ----------
    d.rectangle([0, 0, W - 1, 39], fill=PANEL)
    d.rectangle([0, 38, W - 1, 39], fill=GOLD_D)
    box(d, 12, 4, 64, 32, FACE, GOLD_D)
    box(d, 84, 4, 64, 32, FACE, GOLD_D)
    box(d, W - 148, 4, 64, 32, FACE, GOLD_D)
    box(d, W - 76, 4, 64, 32, FACE, GOLD_D)
    label(d, "第 1 层", 0, 6, 24, GOLD, center_w=W)

    # ---------- 内容区：散文，满宽 1072 ----------
    y = 56
    for line in wrap(d, DESCRIPTION, f12, CONTENT_W):
        d.text((MARGIN, y), line, font=f12, fill=TEXT)
        y += 20
    y += 4

    # ---------- 分隔线（1~2dw，横贯内容区）----------
    sep_y = y + 6
    d.rectangle([MARGIN, sep_y, W - MARGIN - 1, sep_y + 1], fill=GOLD_D)

    # ---------- "这里有：" + 单位按钮同一行 ----------
    row_y = sep_y + 14
    d.text((MARGIN, row_y + 8), "这里有：", font=f12, fill=MUTED)
    bx = MARGIN + 64
    for i in range(3):
        box(d, bx, row_y, 96, 32, FACE, GOLD_D)
        d.rectangle([bx + 8, row_y + 8, bx + 23, row_y + 23], outline=GOLD, width=1)
        d.text((bx + 30, row_y + 8), "单位 %d" % (i + 1), font=f12, fill=TEXT)
        bx += 96 + 12

    # ---------- 3×3 格子（位置照 v4）----------
    for row in (-1, 0, 1):
        for col in (-1, 0, 1):
            cx = GRID_CX + col * STEP_X
            cy = GRID_CY + row * STEP_Y
            x0, y0 = cx - BTN_W // 2, cy - BTN_H // 2
            is_center = (row == 0 and col == 0)
            box(d, x0, y0, BTN_W, BTN_H, FACE if is_center else PANEL,
                GOLD if is_center else GOLD_D)
            label(d, "当前" if is_center else "占位", x0, y0 + 10, 12,
                  GOLD if is_center else TEXT, center_w=BTN_W)

    # ---------- 日志 420×60 左下 ----------
    box(d, 12, 496, 420, 60, INK, GOLD_D)
    label(d, "探索日志", 24, 502, 12, MUTED)
    label(d, "你进入了第 1 层。", 24, 522, 12, TEXT)
    label(d, "你与第 1 层的敌人展开战斗！", 24, 538, 12, TEXT)

    label(d, "V5", W - 60, H - 36, 24, (255, 140, 120))

    out.convert("RGB").save(OUT)
    print("saved", OUT)

    # 校验：描述的实际行数 / 每行像素宽度
    probe = ImageDraw.Draw(Image.new("RGB", (10, 10)))
    ls = wrap(probe, DESCRIPTION, f12, CONTENT_W)
    widths = [round(probe.textlength(l, font=f12)) for l in ls]
    print("描述行数 =", len(ls), "行宽(px) =", widths, "上限 =", CONTENT_W)


if __name__ == "__main__":
    main()
