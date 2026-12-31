# -*- coding: utf-8 -*-
"""zpix 逐字号清晰度实测（8~48）：判定"无灰边"= 有墨像素里没有任何半透明像素。

方法沿用 tools/art/font_check.py，但判据换成更硬的：
  - AA = 0<alpha<255 的像素数；AA == 0 才算"脆"（正文像素只有一种色）
  - 同时记录有墨像素数、横向笔画宽度分布（1px/3px 混杂 = 糊）
产出 assets/draft/font_scale_check_v2.png（每档 1x + 4x 放大，标 清晰/灰边）
"""
import os
from collections import Counter

import numpy as np
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
PROJECT = os.path.abspath(os.path.join(HERE, "..", ".."))
FONT = os.path.join(PROJECT, "assets", "fonts", "zpix.ttf")
DRAFT = os.path.join(PROJECT, "assets", "draft")
OUT = os.path.join(DRAFT, "font_scale_check_v2.png")
TEXT = "造成 5 点伤害 护甲 50/50"
COLOR = (0xE6, 0xE2, 0xDA, 255)
BG = (0x12, 0x14, 0x1C, 255)
SIZES = list(range(8, 49))


def render(size):
    f = ImageFont.truetype(FONT, size)
    pad = 3
    l, t, r, b = f.getbbox(TEXT)
    im = Image.new("RGBA", (r - l + pad * 2, b - t + pad * 2), (0, 0, 0, 0))
    ImageDraw.Draw(im).text((pad - l, pad - t), TEXT, font=f, fill=COLOR)
    return im


def analyse(size):
    im = render(size)
    a = np.asarray(im)
    alpha = a[..., 3]
    ink = int((alpha > 0).sum())
    aa = int(((alpha > 0) & (alpha < 255)).sum())
    # 正文像素颜色是否只有一种（灰边会让颜色数 > 1）
    colors = np.unique(a[alpha > 0][:, :3], axis=0) if ink else np.zeros((0, 3))
    solid = alpha >= 128
    runs = []
    for row in solid:
        cur = 0
        for v in row:
            if v:
                cur += 1
            elif cur:
                runs.append(cur)
                cur = 0
        if cur:
            runs.append(cur)
    return im, aa, ink, len(colors), Counter(runs)


def main():
    os.makedirs(DRAFT, exist_ok=True)
    rows = []
    print(f"{'字号':>4} {'AA像素':>7} {'有墨':>6} {'色数':>4}  判定")
    sharp = []
    for s in SIZES:
        im, aa, ink, ncol, runs = analyse(s)
        ok = (aa == 0 and ncol <= 1)
        if ok:
            sharp.append(s)
        print(f"{s:>4} {aa:>7} {ink:>6} {ncol:>4}  {'清晰' if ok else '灰边'}")
        rows.append((s, aa, im, ok))
    print("\n无灰边字号:", sharp)

    pad = 10
    zoom = 3
    W = 1000
    heights = []
    for s, aa, im, ok in rows:
        heights.append(im.size[1] + 6 + im.size[1] * zoom + 18)
    H = pad + sum(heights) + pad
    sheet = Image.new("RGBA", (W, H), BG)
    d = ImageDraw.Draw(sheet)
    label_font = ImageFont.truetype(FONT, 10)
    y = pad
    for (s, aa, im, ok), h in zip(rows, heights):
        tag = f"{s}px  {'OK 无灰边' if ok else f'X 灰边 {aa}px'}"
        d.text((pad, y), tag, font=label_font, fill=(120, 255, 180) if ok else (255, 140, 140))
        y += 14
        sheet.alpha_composite(im, (pad + 150, y))
        y += im.size[1] + 4
        big = im.resize((im.size[0] * zoom, im.size[1] * zoom), Image.NEAREST)
        if big.size[0] > W - pad * 2 - 150:
            big = big.crop((0, 0, W - pad * 2 - 150, big.size[1]))
        sheet.alpha_composite(big, (pad + 150, y))
        y += big.size[1] + 14
    sheet.convert("RGB").save(OUT)
    print("\n证据图:", OUT, sheet.size)


if __name__ == "__main__":
    main()
