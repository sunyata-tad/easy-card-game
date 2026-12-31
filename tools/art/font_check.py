"""zxpi(zpix.ttf) 六档字号清晰度验证。

指标：
- AA 占比 = 半透明像素(0<alpha<255) / 有墨像素，越低越"脆"（像素字应有的样子）
- 笔画宽度分布（阈值 128 的连续段），看是否出现 1px/3px 混杂 = 糊

产出：assets/draft/font_scale_check.png（给人看）
"""
from __future__ import annotations

import os
import sys
from collections import Counter

import numpy as np
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
PROJECT = os.path.abspath(os.path.join(HERE, "..", ".."))
FONT = os.path.join(PROJECT, "assets", "fonts", "zpix.ttf")
DRAFT = os.path.join(PROJECT, "assets", "draft")
SIZES = [11, 13, 16, 20, 28, 40]
PROBE_SIZES = [11, 12, 13, 14, 16, 20, 24, 28, 32, 40]
TEXT = "造成 5 点伤害 护甲 50/50"
TEXT_COLOR = (0xE6, 0xE2, 0xDA, 255)
BG = (0x12, 0x14, 0x1C, 255)


def render(size, text=TEXT):
    f = ImageFont.truetype(FONT, size)
    pad = 4
    l, t, r, b = f.getbbox(text)
    im = Image.new("RGBA", (r - l + pad * 2, b - t + pad * 2), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.text((pad - l, pad - t), text, font=f, fill=TEXT_COLOR)
    return im


def analyse(size):
    im = render(size)
    a = np.asarray(im)[..., 3]
    ink = a > 0
    aa = (a > 0) & (a < 255)
    ratio = aa.sum() / max(1, ink.sum())
    # 阈值 128 后的水平连续段宽（只统计竖直笔画密集的中文区）
    solid = a >= 128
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
    c = Counter(runs)
    top = ", ".join(f"{k}px×{v}" for k, v in sorted(c.items())[:5])
    return im, ratio, (int(a.max()) if ink.any() else 0), top


def main():
    os.makedirs(DRAFT, exist_ok=True)
    print(f"{'字号':>4}  {'AA占比':>7}  {'maxA':>5}  笔画宽度分布(前5)")
    rows = []
    for s in PROBE_SIZES:
        im, ratio, maxa, top = analyse(s)
        mark = " <=六档" if s in SIZES else ""
        print(f"{s:>4}  {ratio * 100:>6.1f}%  {maxa:>5}  {top}{mark}")
        rows.append((s, ratio, im))

    # 证据图：深底，1x 一行 + 4x 最近邻放大一行
    pad = 16
    W = 900
    line_h = {s: im.size[1] for s, _, im in rows}
    zoom = 4
    H = pad + sum(line_h[s] + 10 + line_h[s] * zoom + 26 for s, _, _ in rows) + pad
    sheet = Image.new("RGBA", (W, H), BG)
    y = pad
    for s, ratio, im in rows:
        sheet.alpha_composite(im, (pad, y))
        y += im.size[1] + 8
        big = im.resize((im.size[0] * zoom, im.size[1] * zoom), Image.NEAREST)
        if big.size[0] > W - pad * 2:
            big = big.crop((0, 0, W - pad * 2, big.size[1]))
        sheet.alpha_composite(big, (pad, y))
        y += big.size[1] + 24
    out = os.path.join(DRAFT, "font_scale_check.png")
    sheet.save(out)
    print("\n证据图:", out)


if __name__ == "__main__":
    main()
