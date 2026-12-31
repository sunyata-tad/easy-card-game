# -*- coding: utf-8 -*-
"""第二批像素背景（5 张，纯背景单图，不接场景）。

统一管线：原生 576x324 dw → 2x 最近邻；8 色 palette；Bayer 4x4 有序抖动；无抗锯齿。
塔/建筑剪影用同一个 helper（同一套比例 + 同一套缺口画法），保证"同一家族"。
"""
import json
import os

import numpy as np
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PAL = os.path.join(ROOT, "assets", "pixel", "ui_kit", "palette.json")
DRAFT = os.path.join(ROOT, "assets", "draft")
DW, DH = 576, 324
BAYER = np.array([[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]) / 16.0


def colors():
    with open(PAL, encoding="utf-8") as f:
        d = json.load(f)
    c = d.get("colors", d)
    return {k: np.array([int(x) for x in v[:3]], dtype=np.int16) for k, v in c.items() if isinstance(v, (list, tuple))}


def canvas(base, top):
    a = np.zeros((DH, DW, 3), dtype=np.int16)
    for y in range(DH):
        t = y / (DH - 1)
        a[y, :, :] = (base * (1 - t) + top * t)
    return a


def tower(a, P, cx, top, bottom, half_max, layers=6, dim=1.0, broken=False):
    """同一家族的塔：逐层收窄 + 顶沿亮线 + 亮窗 + 缺口。dim<1 压暗。"""
    body = (P["FACE"] * 0.42 + P["INK"] * 0.58) * dim + P["INK"] * (1 - dim)
    edge = (P["FACE"] * 0.85 + P["INK"] * 0.15) * dim + P["INK"] * (1 - dim)
    h_total = bottom - top
    for i in range(layers):
        ty = int(top + h_total * i / layers)
        h = max(2, int(h_total / layers))
        hw = max(2, int(half_max * (1.0 - 0.16 * i)))
        a[ty:ty + h, cx - hw:cx + hw, :] = body
        a[ty:ty + 1, cx - hw:cx + hw, :] = edge
        a[ty:ty + h, cx - hw:cx - hw + 1, :] = edge
        a[ty:ty + h, cx + hw - 1:cx + hw, :] = edge
        # 亮窗
        for wx in (-hw // 2, 0, hw // 2):
            wy = ty + h // 2
            if 0 <= wy < DH - 2 and 0 <= cx + wx < DW - 2:
                a[wy:wy + 2, cx + wx:cx + wx + 2, :] = P["GOLD_D"] * dim + P["INK"] * (1 - dim)
        # 缺口（同一套画法：右侧切一块）
        if i >= 2 and hw > 8:
            ny = ty + h // 3
            a[ny:ny + 3, cx + 4:cx + min(hw, 4 + hw // 2), :] = P["INK"]
        if broken and i >= layers - 2:
            cut = int(hw * 1.2)
            a[ty:ty + h, cx + hw - cut:cx + hw, :] = P["INK"]


def dither(a, y0, y1, color, density, rng):
    for y in range(max(0, y0), min(DH, y1)):
        for x in range(DW):
            if BAYER[y % 4, x % 4] < density:
                a[y, x, :] = color


def vignette(a, P, strength=0.8):
    yy, xx = np.mgrid[0:DH, 0:DW]
    dx = (xx - DW / 2) / (DW / 2)
    dy = (yy - DH / 2) / (DH / 2)
    dist = np.sqrt(dx * dx * 0.55 + dy * dy)
    vig = np.clip((dist - 0.55) / 0.75, 0, 1)
    for c in range(3):
        a[:, :, c] = a[:, :, c] * (1 - vig * strength) + P["INK"][c] * vig * strength
    return a


def stars(a, P, y0, y1, n, rng, bright=0.15):
    ys = rng.integers(y0, max(y0 + 1, y1), n)
    xs = rng.integers(0, DW, n)
    for y, x in zip(ys, xs):
        a[y, x, :] = P["GOLD_D"] if rng.random() > bright else P["GOLD"]


def save(a, name, P):
    a = np.clip(a * 1.45 + P["PANEL"] * 0.55, 0, 255)   # 再提一档
    img = Image.fromarray(a.astype(np.uint8), "RGB")
    img = img.resize((DW * 2, DH * 2), Image.NEAREST)
    p = os.path.join(DRAFT, name)
    img.save(p)
    print("saved", p)
    return img


def main():
    P = colors()
    rng = np.random.default_rng(20261128)

    # ---- 1) 主菜单：远景小塔 + 星云 + 地平线剪影（中间留可读区）----
    a = canvas(P["INK"] * 1.2 + P["PANEL"] * 0.1, P["PANEL"] * 0.9)
    dither(a, 20, 120, P["FACE"] * 0.35 + P["INK"] * 0.65, 0.18, rng)      # 星云带
    tower(a, P, 288, 26, 240, 62, layers=6, dim=0.9)                        # 60% 高、居中偏上
    a[240:242, :, :] = P["FACE"] * 0.4 + P["INK"] * 0.6                     # 地平线 y=240
    a[242:262, :, :] = P["INK"] * 1.05                                       # 地面暗带
    stars(a, P, 10, 240, 80, rng)
    vignette(a, P, 0.7)
    menu = save(a, "menu_bg_px_v2.png", P)

    # ---- 2) 卡组整理：石墙 + 桌面剪影 + 左侧暖光 ----
    a = canvas(P["INK"], P["INK"] * 1.2)
    # 石墙：横向砖缝 + 交错竖缝
    for y in range(0, 220, 12):
        a[y, :, :] = P["PANEL"]
        off = 0 if (y // 12) % 2 == 0 else 24
        for x in range(off, DW, 48):
            a[y:y + 12, x, :] = P["PANEL"]
    a[0:220, :, :] = np.where(a[0:220, :, :] == 0, a[0:220, :, :], a[0:220, :, :])
    # 桌面剪影
    a[210:250, 40:536, :] = P["FACE"] * 0.55 + P["INK"] * 0.45
    a[210:212, 40:536, :] = P["FACE"] * 0.9 + P["INK"] * 0.1
    a[250:, :, :] = P["INK"]
    # 左侧火把暖光（抖动衰减）
    for x in range(0, 200):
        d = (1 - x / 200.0) * 0.5
        for y in range(120, 240):
            if BAYER[y % 4, x % 4] < d:
                a[y, x, :] = P["GOLD_D"] * 0.55 + P["INK"] * 0.45
    stars(a, P, 0, 200, 12, rng)
    vignette(a, P, 0.85)
    save(a, "deck_bg_px.png", P)

    # ---- 3) 奖励：暗场 + 中央柔光（抖动）+ 四周压暗 ----
    a = canvas(P["INK"], P["INK"])
    cy, cx = 180, 288
    for y in range(DH):
        for x in range(DW):
            d = ((x - cx) ** 2 / (150 ** 2) + (y - cy) ** 2 / (110 ** 2))
            glow = max(0.0, 1.0 - d)
            if BAYER[y % 4, x % 4] < glow * 0.75:
                a[y, x, :] = P["GOLD_D"] * (0.35 + 0.5 * glow) + P["INK"] * (0.65 - 0.5 * glow)
    stars(a, P, 0, 120, 20, rng)
    vignette(a, P, 0.9)
    save(a, "reward_bg_px.png", P)

    # ---- 4) 战败：暗红紫调、断裂塔身、碎石、地平线低 ----
    a = canvas(P["INK"] * 1.4 + np.array([16, 0, 6]), P["INK"] * 1.1 + np.array([10, 0, 8]))
    tower(a, P, 300, 40, 240, 30, layers=6, dim=0.6, broken=True)
    a[240:244, :, :] = P["FACE"] * 0.35 + P["INK"] * 0.65
    # 碎石剪影
    for _ in range(70):
        x = int(rng.integers(0, DW - 8))
        y = int(rng.integers(246, DH - 4))
        w = int(rng.integers(3, 12))
        a[y:y + int(rng.integers(2, 5)), x:x + w, :] = P["FACE"] * 0.3 + P["INK"] * 0.7
    for y in range(244, DH):
        d = (y - 244) / float(DH - 244)
        if BAYER[y % 4, 0] < 0.25 * (1 - d):
            a[y, :, :] = P["FACE"] * 0.25 + P["INK"] * 0.75
    vignette(a, P, 0.9)
    save(a, "gameover_bg_px.png", P)

    # ---- 5) 设置：纯暗 + 极淡雾带 + 暗角 ----
    a = canvas(P["INK"] * 1.15, P["INK"])
    dither(a, 120, 170, P["PANEL"] * 1.15, 0.10, rng)
    dither(a, 170, 200, P["PANEL"] * 1.05, 0.06, rng)
    vignette(a, P, 0.95)
    save(a, "settings_bg_px.png", P)

    # ---- 拼图：五张 576x324 原尺寸并排 ----
    names = ["menu_bg_px_v2.png", "deck_bg_px.png", "reward_bg_px.png",
             "gameover_bg_px.png", "settings_bg_px.png"]
    sheet = Image.new("RGB", (DW * 5, DH), (10, 10, 12))
    for i, n in enumerate(names):
        im = Image.open(os.path.join(DRAFT, n)).convert("RGB").resize((DW, DH), Image.NEAREST)
        sheet.paste(im, (i * DW, 0))
    p = os.path.join(DRAFT, "backgrounds_batch2.png")
    sheet.save(p)
    print("saved", p, sheet.size)


if __name__ == "__main__":
    main()
