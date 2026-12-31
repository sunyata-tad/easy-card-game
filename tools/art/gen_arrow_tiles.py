# -*- coding: utf-8 -*-
"""把箭头用的符文瓦片/尖端改成**白色系**，让 PixelArrow 的 tint 直接等于最终颜色。

原因：原贴图是金色 (200,165,90)，modulate 相乘后蓝色会被"乘成"青绿
（实测蓝 0.4,0.7,1.0 × 金 = (80,115,90)，和截图里的 (74,105,83) 对得上）。

映射（只做明度分档，形状/alpha 一个像素都不动）：
    亮部 → 白 255（tint 后就是目标色）
    中间 → 176
    暗部（描边）→ 24
输出到 assets/ui/pixel_kit/*_w.png，不改原文件。
"""
import os
import numpy as np
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
KIT = os.path.join(ROOT, "assets", "ui", "pixel_kit")


def whitify(src, dst):
    im = Image.open(src).convert("RGBA")
    a = np.array(im).astype(np.float32)
    rgb, alpha = a[:, :, :3], a[:, :, 3]
    luma = rgb[:, :, 0] * 0.299 + rgb[:, :, 1] * 0.587 + rgb[:, :, 2] * 0.114
    out = np.zeros_like(rgb)
    out[luma > 150] = 255
    out[(luma > 60) & (luma <= 150)] = 176
    out[luma <= 60] = 24
    res = np.dstack([out, alpha]).astype(np.uint8)
    Image.fromarray(res, "RGBA").save(dst, "PNG", optimize=True)
    print("wrote", dst, im.size)


whitify(os.path.join(KIT, "rune_tile.png"), os.path.join(KIT, "rune_tile_w.png"))
whitify(os.path.join(KIT, "arrow_tip.png"), os.path.join(KIT, "arrow_tip_w.png"))
