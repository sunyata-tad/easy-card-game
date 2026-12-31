# -*- coding: utf-8 -*-
"""三版地图布局样张（L1/L2/L3）：只画色块 + 必要文字标签，验证版面比例。

基准 1152x648、2px 网格、字号只用 12/24。背景 = 现有写实洞窟压到 60% 暗。
纯 UI 用色块代替，不画图标细节。
"""
import os

from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
BG = os.path.join(ROOT, "assets", "backgrounds", "battle_bg.png")
FONT = os.path.join(ROOT, "assets", "fonts", "zpix.ttf")
DRAFT = os.path.join(ROOT, "assets", "draft")
W, H = 1152, 648

INK = (12, 11, 16)
PANEL = (20, 18, 26)
FACE = (44, 38, 58)
FACE_L = (64, 54, 80)
GOLD_D = (110, 92, 54)
GOLD = (200, 165, 90)
TEXT = (232, 226, 212)
MUTED = (150, 146, 138)
DIM = 0.60


def bg():
    im = Image.open(BG).convert("RGB")
    s = max(W / im.width, H / im.height)
    im = im.resize((int(im.width * s), int(im.height * s)), Image.LANCZOS)
    ox, oy = (im.width - W) // 2, (im.height - H) // 2
    im = im.crop((ox, oy, ox + W, oy + H))
    # 压到 60% 暗
    return Image.blend(im, Image.new("RGB", im.size, (0, 0, 0)), 1.0 - DIM)


def box(d, x, y, w, h, fill=PANEL, border=GOLD_D, t=2):
    """2dw 像素块：深底 + 2px 边"""
    d.rectangle([x, y, x + w - 1, y + h - 1], fill=fill)
    for i in range(t):
        d.rectangle([x + i, y + i, x + w - 1 - i, y + h - 1 - i], outline=border)


def fill(d, x, y, w, h, color):
    d.rectangle([x, y, x + w - 1, y + h - 1], fill=color)


def label(d, text, x, y, size=12, color=TEXT, anchor_center=False, width=None):
    f = ImageFont.truetype(FONT, size)
    if anchor_center and width is not None:
        tw = d.textlength(text, font=f)
        x = x + (width - tw) / 2
    d.text((x, y), text, font=f, fill=color)


def topbar(d, h=48, left="状态·遗物", right="设置·地图", title="第 1 层", bw=64, bh=32, small=False):
    fill(d, 0, 0, W, h, (*PANEL, ))
    d.rectangle([0, h - 2, W - 1, h - 1], fill=GOLD_D)
    cy = (h - bh) // 2
    if small:
        # 极简：左右各一个 32x32 小块
        box(d, 12, (h - 32) // 2, 32, 32, FACE, GOLD_D)
        box(d, W - 44, (h - 32) // 2, 32, 32, FACE, GOLD_D)
    else:
        x = 12
        for _ in left.split("·"):
            box(d, x, cy, bw, bh, FACE, GOLD_D)
            x += bw + 8
        x = W - 12 - bw
        for _ in reversed(right.split("·")):
            box(d, x, cy, bw, bh, FACE, GOLD_D)
            x -= bw + 8
    label(d, title, 0, (h - 26) // 2 if not small else (h - 26) // 2, 24, GOLD, True, W)


def logbox(d, x=12, y=H - 72, w=420, h=60):
    box(d, x, y, w, h, INK, GOLD_D)
    label(d, "探索日志", x + 10, y + 6, 12, MUTED)
    label(d, "你进入了第 1 层。", x + 10, y + 26, 12, TEXT)
    label(d, "你与第 1 层的敌人展开战斗！", x + 10, y + 42, 12, TEXT)


def l1(d):
    topbar(d, 48)
    # 信息条：y 56..120，通栏
    box(d, 0, 56, W, 64, PANEL, GOLD_D)
    rows = [("位置", "第 1 层"), ("交互对象", "哥布林挡在前面"), ("描述", "无尽的试炼之塔，第 1 层。")]
    y = 66
    for k, v in rows:
        label(d, k, 16, y, 12, MUTED)
        label(d, v, 132, y, 12, TEXT)
        y += 18
    # 节点区 y 130..520，按钮组垂直居中
    top, bot = 130, 520
    bh, gap, n = 40, 24, 3
    total = n * bh + (n - 1) * gap
    y = top + (bot - top - total) // 2
    for i in range(n):
        box(d, (W - 160) // 2, y, 160, 40, FACE, GOLD_D)
        label(d, "节点按钮 %d" % (i + 1), (W - 160) // 2, y + 12, 12, TEXT, True, 160)
        y += bh + gap
    logbox(d)


def l2(d):
    topbar(d, 48)
    # 信息卡片：560x88 居中
    cw, ch = 560, 88
    cx, cy = (W - cw) // 2, 56
    box(d, cx, cy, cw, ch, PANEL, GOLD_D)
    box(d, cx + 12, cy + 20, 48, 48, FACE_L, GOLD_D)      # 类型块 48x48
    label(d, "位置：第 1 层", cx + 76, cy + 14, 12, TEXT)
    label(d, "交互对象：哥布林挡在前面", cx + 76, cy + 34, 12, TEXT)
    label(d, "描述：无尽的试炼之塔，第 1 层。", cx + 76, cy + 54, 12, MUTED)
    # 节点区 y 150..540
    top, bot = 150, 540
    bh, gap, n = 40, 24, 3
    total = n * bh + (n - 1) * gap
    y = top + (bot - top - total) // 2
    for i in range(n):
        box(d, (W - 160) // 2, y, 160, 40, FACE, GOLD_D)
        label(d, "节点按钮 %d" % (i + 1), (W - 160) // 2, y + 12, 12, TEXT, True, 160)
        y += bh + gap
    logbox(d)


def l3(d):
    topbar(d, 40, small=True)
    # 细信息条 y 40..72（只一行）
    fill(d, 0, 40, W, 32, PANEL)
    d.rectangle([0, 40, W - 1, 41], fill=GOLD_D)
    d.rectangle([0, 70, W - 1, 71], fill=GOLD_D)
    label(d, "交互对象：哥布林挡在前面", 16, 48, 12, TEXT)
    # 节点区 y 90..540，更宽松
    top, bot = 90, 540
    bw, bh, gap, n = 200, 48, 32, 3
    total = n * bh + (n - 1) * gap
    y = top + (bot - top - total) // 2
    for i in range(n):
        box(d, (W - bw) // 2, y, bw, bh, FACE, GOLD_D)
        label(d, "节点按钮 %d" % (i + 1), (W - bw) // 2, y + 16, 12, TEXT, True, bw)
        y += bh + gap
    logbox(d)


TITLES = {
    "L1": "L1 三段式：顶栏 48 / 信息条 56-120 通栏 / 节点区 130-520 居中 / 日志 420x60",
    "L2": "L2 信息卡独立：顶栏 48 / 居中卡片 560x88 / 节点区 150-540 / 日志 420x60",
    "L3": "L3 极简顶栏：40 高 + 32 细条（只留交互对象）/ 节点区 90-540，按钮 200x48",
}


def render(key, fn):
    out = bg().convert("RGBA")
    d = ImageDraw.Draw(out)
    fn(d)
    # 版号放右下角（左上会让左侧按钮块看起来像被压住），说明放最底部
    label(d, key, W - 64, H - 44, 24, (255, 140, 120))
    label(d, TITLES[key], 16, H - 92, 12, (140, 200, 255))
    p = os.path.join(DRAFT, "map_layout_%s.png" % key.lower())
    out.convert("RGB").save(p)
    print("saved", p)
    return out.convert("RGB")


def main():
    tiles = [render(k, f) for k, f in (("L1", l1), ("L2", l2), ("L3", l3))]
    half = (W // 2, H // 2)
    pad = 8
    canvas = Image.new("RGB", (half[0] * 3 + pad * 4, half[1] + pad * 2 + 18), (10, 10, 12))
    d = ImageDraw.Draw(canvas)
    d.text((pad, 4), "三版布局样张（半尺寸并排，看版面比例）", font=ImageFont.truetype(FONT, 12), fill=(170, 200, 240))
    for i, t in enumerate(tiles):
        canvas.paste(t.resize(half, Image.NEAREST), (pad + i * (half[0] + pad), pad + 14))
    out = os.path.join(DRAFT, "map_layout_compare.png")
    canvas.save(out)
    print("saved", out, canvas.size)


if __name__ == "__main__":
    main()
