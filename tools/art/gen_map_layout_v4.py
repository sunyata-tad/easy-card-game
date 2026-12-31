# -*- coding: utf-8 -*-
"""布局 v4：3×3 格子地图 + 大信息区 + 日志（色块 + 必要文字，不画图标细节）。

规格（来自任务卡）：
  顶栏 40：左[状态][遗物]、中「第 N 层」、右[设置][地图]
  信息区 y 40~210（170 高）：地点名·类型(24) / 地点介绍 4 行(12) / 可交互单位一行(96x32 x3)
  3×3 格子 y 220~470：沿用现有 100x34 按钮、步进 140 x 64，中心 (576,345)
  日志 y 480~600：420x60，左下
背景：写实洞窟压 60%
"""
import os

from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
BG = os.path.join(ROOT, "assets", "backgrounds", "battle_bg.png")
FONT = os.path.join(ROOT, "assets", "fonts", "zpix.ttf")
OUT = os.path.join(ROOT, "assets", "draft", "map_layout_v4.png")
W, H = 1152, 648

INK = (12, 11, 16)
PANEL = (20, 18, 26)
FACE = (44, 38, 58)
GOLD_D = (110, 92, 54)
GOLD = (200, 165, 90)
TEXT = (232, 226, 212)
MUTED = (150, 146, 138)

# 实测的 3×3 参数
BTN_W, BTN_H = 100, 34
STEP_X, STEP_Y = 140, 64
GRID_CX, GRID_CY = 576, 345


def bg():
    im = Image.open(BG).convert("RGB")
    s = max(W / im.width, H / im.height)
    im = im.resize((int(im.width * s), int(im.height * s)), Image.LANCZOS)
    ox, oy = (im.width - W) // 2, (im.height - H) // 2
    im = im.crop((ox, oy, ox + W, oy + H))
    return Image.blend(im, Image.new("RGB", im.size, (0, 0, 0)), 0.40)   # 压到 60% 暗


def box(d, x, y, w, h, fill=PANEL, border=GOLD_D, t=2):
    d.rectangle([x, y, x + w - 1, y + h - 1], fill=fill)
    for i in range(t):
        d.rectangle([x + i, y + i, x + w - 1 - i, y + h - 1 - i], outline=border)


def label(d, text, x, y, size=12, color=TEXT, center_w=None):
    f = ImageFont.truetype(FONT, size)
    if center_w is not None:
        # 只对中文（12/24 号）做居中
        tw = d.textlength(text, font=f)
        x = x + (center_w - tw) / 2
    d.text((x, y), text, font=f, fill=color)


def main():
    out = bg().convert("RGBA")
    d = ImageDraw.Draw(out)

    # ---------- 顶栏 40 ----------
    d.rectangle([0, 0, W - 1, 39], fill=PANEL)
    d.rectangle([0, 38, W - 1, 39], fill=GOLD_D)
    for x in (12, 12 + 64 + 8):
        box(d, x, 4, 64, 32, FACE, GOLD_D)
    box(d, 12, 4, 64, 32, FACE, GOLD_D)
    box(d, 84, 4, 64, 32, FACE, GOLD_D)
    box(d, W - 148, 4, 64, 32, FACE, GOLD_D)
    box(d, W - 76, 4, 64, 32, FACE, GOLD_D)
    label(d, "第 1 层", 0, 6, 24, GOLD, center_w=W)

    # ---------- 信息区 y 40~210 ----------
    d.rectangle([0, 40, W - 1, 209], fill=(20, 18, 26, 255))
    d.rectangle([0, 40, W - 1, 41], fill=GOLD_D)
    d.rectangle([0, 208, W - 1, 209], fill=GOLD_D)
    label(d, "第 1 层 · 战斗", 20, 48, 24, GOLD)
    intro = [
        "地点介绍：无尽的试炼之塔，第 1 层。潮湿的石阶一路向下，墙上",
        "的符文还亮着微光，空气里有铁锈和旧血的味道。前方的走廊被阴影",
        "吞掉了一半，能听见某种东西在缓慢呼吸——它已经知道你来了，正",
        "在等你再往前走一步。",
    ]
    y = 84
    for line in intro:
        label(d, line, 20, y, 12, MUTED)
        y += 20
    # 可交互单位：一行 96x32，左侧 16x16 图标位
    label(d, "可交互单位", 20, 172, 12, MUTED)
    x = 116
    for i in range(3):
        box(d, x, 168, 96, 32, FACE, GOLD_D)
        d.rectangle([x + 8, 176, x + 23, 191], outline=GOLD, width=1)   # 16x16 图标位
        label(d, "单位 %d" % (i + 1), x + 30, 176, 12, TEXT)
        x += 96 + 12

    # ---------- 3×3 格子 y 220~470 ----------
    for row in (-1, 0, 1):
        for col in (-1, 0, 1):
            cx = GRID_CX + col * STEP_X
            cy = GRID_CY + row * STEP_Y
            x0, y0 = cx - BTN_W // 2, cy - BTN_H // 2
            is_center = (row == 0 and col == 0)
            box(d, x0, y0, BTN_W, BTN_H, FACE if is_center else PANEL,
                GOLD if is_center else GOLD_D)
            label(d, "占位" if not is_center else "当前", x0, y0 + 10, 12,
                  TEXT if not is_center else GOLD, center_w=BTN_W)
    label(d, "3×3 格子：100×34 按钮 / 步进 140·64 / 中心 (576,345) / 区域 y 220~470",
          20, 448, 12, (120, 150, 190))

    # ---------- 日志 y 480~600 ----------
    box(d, 12, 496, 420, 60, INK, GOLD_D)
    label(d, "探索日志", 24, 502, 12, MUTED)
    label(d, "你进入了第 1 层。", 24, 522, 12, TEXT)
    label(d, "你与第 1 层的敌人展开战斗！", 24, 538, 12, TEXT)

    # 版号（右下角，不压版面）
    label(d, "V4", W - 60, H - 36, 24, (255, 140, 120))

    out.convert("RGB").save(OUT)
    print("saved", OUT)


if __name__ == "__main__":
    main()
