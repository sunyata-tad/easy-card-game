# -*- coding: utf-8 -*-
"""地图像素背景 v1（原生 576x324 → 2 倍最近邻 = 1152x648）。

设计（和战斗的条带地面同族，但更适合"塔"）：
  远景：一座塔的剪影（4 层向上收窄 + 尖顶），极暗，占画面上部
  中景：横向雾带（抖动）、零星星点
  近景：四角压暗
调色板只用 assets/pixel/ui_kit/palette.json 的 8 色，暗部为主。
"""
import json
import os

import numpy as np
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PAL = os.path.join(ROOT, "assets", "pixel", "ui_kit", "palette.json")
OUT = os.path.join(ROOT, "assets", "draft", "map_bg_v1.png")
DW_W, DW_H = 576, 324


def palette():
    with open(PAL, encoding="utf-8") as f:
        d = json.load(f)
    # 文件结构：{"name":..., "colors": {"INK":[12,11,16], ...}}
    colors = d.get("colors", d)
    out = {}
    for k, v in colors.items():
        if isinstance(v, str):
            v = v.lstrip("#")
            out[k] = (int(v[0:2], 16), int(v[2:4], 16), int(v[4:6], 16))
        elif isinstance(v, (list, tuple)) and len(v) >= 3:
            out[k] = tuple(int(c) for c in v[:3])
    return out


def main():
    P = palette()
    INK = P.get("INK", (12, 11, 16))
    PANEL = P.get("PANEL", (20, 18, 26))
    FACE = P.get("FACE", (44, 38, 58))
    FACEL = P.get("FACE_L", (64, 54, 80))
    GOLDD = P.get("GOLD_D", (110, 92, 54))
    GOLD = P.get("GOLD", (200, 165, 90))

    a = np.zeros((DW_H, DW_W, 3), dtype=np.int16)
    # 1) 底色：上暗下更暗的竖直渐变（PANEEL → INK）
    for y in range(DW_H):
        t = y / (DW_H - 1)
        a[y, :, :] = (PANEL[0] * (1 - t) + INK[0] * t,
                      PANEL[1] * (1 - t) + INK[1] * t,
                      PANEL[2] * (1 - t) + INK[2] * t)

    # 2) 远景：塔剪影，**只待在画面上部**（屏幕 y ≤ 210 → dw y ≤ 105），不许穿过九宫格
    cx = 288
    body = tuple(int(FACE[i] * 0.45 + INK[i] * 0.55) for i in range(3))   # ≈ (26,23,34)
    edge = tuple(int(FACE[i] * 0.85 + INK[i] * 0.15) for i in range(3))   # 轮廓一档亮
    layers = [  # (顶部 y, 高度, 半宽) —— 总高到 dw 100 结束
        (10, 6, 3),        # 尖顶
        (16, 14, 8),
        (30, 18, 13),
        (48, 20, 18),
        (68, 20, 23),
        (88, 12, 27),      # 塔基，dw 100 结束（= 屏幕 200）
    ]
    for (ty, h, hw) in layers:
        a[ty:ty + h, cx - hw:cx + hw, :] = body
    for (ty, h, hw) in layers:
        a[ty:ty + 1, cx - hw:cx + hw, :] = edge          # 每层顶边一档亮
        a[ty:ty + h, cx - hw:cx - hw + 1, :] = edge      # 左侧轮廓
        a[ty:ty + h, cx + hw - 1:cx + hw, :] = edge      # 右侧轮廓
    # 塔上的小窗（稀疏亮点，只有 GOLD_D）
    for wy, wx in [(20, -2), (20, 2), (36, -5), (36, 0), (36, 5),
                   (54, -8), (54, 0), (54, 8), (74, -12), (74, 0), (74, 12), (92, -16), (92, 4)]:
        a[wy:wy + 2, cx + wx:cx + wx + 2, :] = GOLDD

    # 地平线：塔基下方（dw 100）一条极暗分界，仍然在信息区内
    a[100:102, :, :] = body

    # 3) 中景：地平线附近的横向雾带（低密度抖动，越往下越稀）
    rng = np.random.default_rng(20261128)
    for band_y, band_h, dense in [(100, 4, 0.18), (106, 6, 0.12), (116, 8, 0.07)]:
        m = rng.random((band_h, DW_W)) < dense
        ys, xs = np.where(m)
        a[band_y + ys, xs, :] = body

    # 4) 星点（稀疏，两种亮度）
    for color, n in ((GOLDD, 40), (GOLD, 8)):
        ys = rng.integers(0, 170, n)
        xs = rng.integers(0, DW_W, n)
        for y, x in zip(ys, xs):
            a[y, x, :] = color

    # 5) 四角压暗（径向渐晕，按到中心的归一化距离）
    yy, xx = np.mgrid[0:DW_H, 0:DW_W]
    dx = (xx - DW_W / 2) / (DW_W / 2)
    dy = (yy - DW_H / 2) / (DW_H / 2)
    dist = np.sqrt(dx * dx * 0.55 + dy * dy)      # 横向弱一点
    vig = np.clip((dist - 0.55) / 0.75, 0, 1)     # 中心 0，四角 1
    for c in range(3):
        a[:, :, c] = (a[:, :, c] * (1 - vig * 0.85) + INK[c] * vig * 0.85)

    img = Image.fromarray(np.clip(a, 0, 255).astype(np.uint8), "RGB")
    img = img.resize((DW_W * 2, DW_H * 2), Image.NEAREST)
    img.save(OUT)
    print("saved", OUT, img.size)

    # 自检：颜色数不超过调色板规模太多（不该出现调色板外的鲜艳色）
    u = np.unique(np.array(img).reshape(-1, 3), axis=0)
    print("unique colors:", len(u))
    print("最亮像素:", tuple(u.max(axis=0)), "最暗:", tuple(u.min(axis=0)))


if __name__ == "__main__":
    main()
