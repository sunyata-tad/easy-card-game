# -*- coding: utf-8 -*-
"""地图背景 v3（原生 576x324 → 2x = 1152x648）。

构图（按用户口径重排）：
  塔身在 dw y **15~215**（屏幕 30~430），从画面中上部一直延伸接近底部
  地平线在 dw y **225**（屏幕 450），下面 100 dw 是"近景暗部"：大块暗色 + 稀疏星尘
  塔身细节：几个 2×2 亮窗、两三个缺口，不是一块平面矩形
  塔左右留天空/雾；调色板只用 ui_kit 8 色，暗部为主；抖动走有序抖动（Bayer 4x4）
"""
import json
import os

import numpy as np
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PAL = os.path.join(ROOT, "assets", "pixel", "ui_kit", "palette.json")
OUT = os.path.join(ROOT, "assets", "draft", "map_bg_v3.png")
DW_W, DW_H = 576, 324
BAYER4 = np.array([[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]) / 16.0


def palette():
    with open(PAL, encoding="utf-8") as f:
        d = json.load(f)
    colors = d.get("colors", d)
    return {k: tuple(int(c) for c in v[:3]) for k, v in colors.items() if isinstance(v, (list, tuple))}


def main():
    P = palette()
    INK = P.get("INK", (12, 11, 16))
    PANEL = P.get("PANEL", (20, 18, 26))
    FACE = P.get("FACE", (44, 38, 58))
    FACEL = P.get("FACE_L", (64, 54, 80))
    GOLDD = P.get("GOLD_D", (110, 92, 54))
    GOLD = P.get("GOLD", (200, 165, 90))

    a = np.zeros((DW_H, DW_W, 3), dtype=np.int16)
    # 底色：自上而下 PANEL → INK
    for y in range(DW_H):
        t = y / (DW_H - 1)
        a[y, :, :] = (PANEL[0] * (1 - t) + INK[0] * t,
                      PANEL[1] * (1 - t) + INK[1] * t,
                      PANEL[2] * (1 - t) + INK[2] * t)

    TOWER_DIM = 0.60          # 塔整体压暗到 60%（别抢前景节点）
    body = tuple(int((FACE[i] * 0.42 + INK[i] * 0.58) * TOWER_DIM + INK[i] * (1 - TOWER_DIM)) for i in range(3))
    edge = tuple(int((FACE[i] * 0.85 + INK[i] * 0.15) * TOWER_DIM + INK[i] * (1 - TOWER_DIM)) for i in range(3))
    cx = 288
    HORIZON = 225

    # ---- 塔：从 dw 15 到 215（屏幕 30~430），5 段向上收窄 ----
    layers = [  # (顶 y, 高, 半宽)
        (15, 10, 5),      # 尖顶
        (25, 34, 14),
        (59, 40, 24),
        (99, 46, 34),
        (145, 40, 44),
        (185, 30, 52),    # 塔基，压到地平线附近
    ]
    for (ty, h, hw) in layers:
        a[ty:ty + h, cx - hw:cx + hw, :] = body
    for (ty, h, hw) in layers:
        a[ty:ty + 1, cx - hw:cx + hw, :] = edge          # 顶沿一档亮
        a[ty:ty + h, cx - hw:cx - hw + 1, :] = edge      # 左轮廓
        a[ty:ty + h, cx + hw - 1:cx + hw, :] = edge      # 右轮廓
    # 缺口（三处，露出背后的天空色 = 更暗）
    for (ny, nh, nw) in [(70, 6, 10), (120, 8, 14), (170, 6, 20)]:
        a[ny:ny + nh, cx + 6:cx + 6 + nw, :] = tuple(int(INK[i] * 0.9 + PANEL[i] * 0.1) for i in range(3))
    # 亮窗 2×2
    for (wy, wx) in [(34, -4), (34, 2), (66, -8), (66, 0), (66, 8),
                     (108, -12), (108, -4), (108, 4), (108, 12),
                     (152, -16), (152, -6), (152, 6), (152, 16),
                     (196, -20), (196, -8), (196, 8), (196, 20)]:
        a[wy:wy + 2, cx + wx:cx + wx + 2, :] = tuple(int(GOLDD[i] * 0.72 + INK[i] * 0.28) for i in range(3))
    # 顶层两扇更亮的窗
    for (wy, wx) in [(30, -2), (30, 2)]:
        a[wy:wy + 2, cx + wx:cx + wx + 2, :] = tuple(int(GOLD[i] * 0.72 + INK[i] * 0.28) for i in range(3))

    # ---- 地平线 ----
    a[HORIZON:HORIZON + 1, :, :] = body

    # ---- 近景暗部（地平线以下）：大块暗色 + 稀疏星尘，不画地砖/碎石 ----
    a[HORIZON + 1:, :, :] = tuple(int(INK[i] * 0.92 + PANEL[i] * 0.08) for i in range(3))
    rng = np.random.default_rng(20261128)
    for i in range(DW_H - HORIZON - 1):
        pass
    # 有序抖动过渡带（地平线下方 12 dw 内，用 Bayer 让暗部渐隐）
    for y in range(HORIZON + 1, HORIZON + 13):
        thr = 1.0 - (y - HORIZON) / 13.0
        for x in range(DW_W):
            if BAYER4[y % 4, x % 4] < thr * 0.55:
                a[y, x, :] = tuple(int(FACE[i] * 0.5 + INK[i] * 0.5) for i in range(3))
    # 星尘
    n = 90
    ys = rng.integers(HORIZON + 4, DW_H - 2, n)
    xs = rng.integers(0, DW_W, n)
    for y, x in zip(ys, xs):
        a[y, x, :] = GOLDD if rng.random() < 0.8 else FACE
    # 上方星空
    n2 = 40
    ys2 = rng.integers(0, HORIZON - 10, n2)
    xs2 = rng.integers(0, DW_W, n2)
    for y, x in zip(ys2, xs2):
        a[y, x, :] = GOLDD

    # ---- 四角压暗 ----
    yy, xx = np.mgrid[0:DW_H, 0:DW_W]
    dx = (xx - DW_W / 2) / (DW_W / 2)
    dy = (yy - DW_H / 2) / (DW_H / 2)
    dist = np.sqrt(dx * dx * 0.55 + dy * dy)
    vig = np.clip((dist - 0.55) / 0.75, 0, 1)
    for c in range(3):
        a[:, :, c] = (a[:, :, c] * (1 - vig * 0.8) + INK[c] * vig * 0.8)

    img = Image.fromarray(np.clip(a, 0, 255).astype(np.uint8), "RGB")
    img = img.resize((DW_W * 2, DW_H * 2), Image.NEAREST)
    img.save(OUT)
    print("saved", OUT, img.size)


if __name__ == "__main__":
    main()
