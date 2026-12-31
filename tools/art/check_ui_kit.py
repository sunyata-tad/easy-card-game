"""ui_kit 自检：尺寸/透明度/白图无色偏/瓦片平铺无缝/描边宽度。

用法：python tools/art/check_ui_kit.py
产出（给人看）：assets/draft/_ui_kit_check_sheet.png
"""
from __future__ import annotations

import os
import sys

import numpy as np
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
PROJECT = os.path.abspath(os.path.join(HERE, "..", ".."))
PNG = os.path.join(PROJECT, "assets", "ui", "ui_kit")
DRAFT = os.path.join(PROJECT, "assets", "draft")
SCALE = 3

# name -> (设计 w, 设计 h, alpha 上限下限, 描边设计 px)
EXPECT = {
    "arrow_tip": (32, 32, 190, 2.0),
    "rune_link_tile": (48, 12, 190, 2.0),
    "press_burst_ring": (96, 96, 190, 1.0),
    "hover_sheen": (64, 64, 90, None),    # 扫光本来就是半透明
    "spark_dot": (8, 8, 200, None),
}
PNEL = (0x12, 0x14, 0x1C)


def load(name):
    return Image.open(os.path.join(PNG, name + ".png")).convert("RGBA")


def stroke_width(a_alpha, row):
    """沿一行统计连续不透明段的设计像素宽度（3x 栅格 -> 除以 3）。"""
    runs, cur = [], 0
    for v in a_alpha[row]:
        if v > 40:
            cur += 1
        elif cur:
            runs.append(cur / SCALE)
            cur = 0
    if cur:
        runs.append(cur / SCALE)
    return runs


def main():
    os.makedirs(DRAFT, exist_ok=True)
    bad = 0
    print("=== 尺寸 / 透明度 / 白图色偏 ===")
    for name, (w, h, amin, _stroke) in EXPECT.items():
        im = load(name)
        a = np.asarray(im).astype(np.int16)
        ink = a[..., 3] > 0
        rgb = a[..., :3][ink]
        spread = max(int(np.abs(rgb[:, 0] - rgb[:, 1]).max()),
                     int(np.abs(rgb[:, 1] - rgb[:, 2]).max()),
                     int(np.abs(rgb[:, 0] - rgb[:, 2]).max()))
        alphas = a[..., 3][ink]
        ok_size = im.size == (w * SCALE, h * SCALE)
        ok_alpha = alphas.max() >= amin
        print(f"{name:18s} {im.size[0]:>4d}x{im.size[1]:<4d} "
              f"(期望 {w*SCALE}x{h*SCALE}) alpha max={alphas.max():>3d} "
              f"mean={alphas.mean():6.1f} 覆盖={100.0*ink.mean():5.1f}% "
              f"色偏={spread} {'OK' if ok_size and ok_alpha and spread == 0 else '!!'}")
        if not (ok_size and ok_alpha and spread == 0):
            bad += 1

    print("\n=== 瓦片横向平铺 4 次（接缝）===")
    tile = load("rune_link_tile")
    a = np.asarray(tile)[..., 3].astype(np.float32)
    w, h = tile.size
    tiled = np.tile(a, (1, 4))
    seams = [w * k for k in range(1, 4)]
    diffs = [float(np.abs(tiled[:, s - 1] - tiled[:, s]).max()) for s in seams]
    inner = np.abs(np.diff(a, axis=1))
    print(f"首列max={a[:, 0].max():.0f} 末列max={a[:, w-1].max():.0f} "
          f"接缝相邻列max差={[round(d,1) for d in diffs]} "
          f"内部相邻列max差={inner.max():.0f} mean={inner.mean():.2f}")

    print("\n=== 边界 alpha（不能有硬边/方框）===")
    aa = np.asarray(load("spark_dot"))[..., 3]
    border = np.concatenate([aa[0], aa[-1], aa[:, 0], aa[:, -1]])
    print(f"spark_dot: 边界像素 alpha max={int(border.max())}（应为 0，否则放大有方框）")
    aa = np.asarray(load("hover_sheen"))[..., 3]
    print(f"hover_sheen: 左右边界列 max={int(aa[:, 0].max())}/{int(aa[:, -1].max())}（应为 0）")

    print("\n=== 描边实测宽度（3x 栅格 -> 设计 px）===")
    for name, row_frac in (("arrow_tip", 0.62), ("rune_link_tile", 0.62),
                           ("press_burst_ring", 0.5)):
        im = load(name)
        aa = np.asarray(im)[..., 3]
        runs = stroke_width(aa, int(aa.shape[0] * row_frac))
        print(f"{name:18s} 行 {row_frac:.2f}: runs={[round(r,2) for r in runs][:8]}")

    # ---------------- 接缝证据图：横向平铺 4 次 ----------------
    big = Image.new("RGBA", (tile.size[0] * 4, tile.size[1]), (0, 0, 0, 0))
    for i in range(4):
        big.alpha_composite(tile, (i * tile.size[0], 0))
    zoom = big.resize((big.size[0] * 2, big.size[1] * 2), Image.NEAREST)
    pad = 14
    seam = Image.new("RGBA", (zoom.size[0] + pad * 2, zoom.size[1] + 56), (0x12, 0x14, 0x1C, 255))
    seam.alpha_composite(zoom, (pad, pad))
    d = ImageDraw.Draw(seam)
    for k in range(1, 4):
        x = pad + k * tile.size[0] * 2
        d.line([(x, 2), (x, pad + zoom.size[1] + 6)], fill=(255, 90, 90, 130), width=1)
    seam_path = os.path.join(DRAFT, "rune_tile_seam_check.png")
    seam.save(seam_path)

    # ---------------- 检查图 ----------------
    S = 2  # 源 3x -> 显示 1.5x 左右
    sheet = Image.new("RGBA", (860, 560), PNEL + (255,))
    x0, y = 16, 14

    def put(im, dx, dy, zoom=1.0, resample=Image.LANCZOS):
        w2 = max(1, int(im.size[0] * zoom / SCALE))
        h2 = max(1, int(im.size[1] * zoom / SCALE))
        sheet.alpha_composite(im.resize((w2, h2), resample), (dx, dy))

    # 瓦片：4 次平铺 1x + 6x 放大看接缝
    strip = Image.new("RGBA", (tile.size[0] * 4, tile.size[1]), (0, 0, 0, 0))
    for i in range(4):
        strip.alpha_composite(tile, (i * tile.size[0], 0))
    put(strip, x0, y, 1.0)
    put(strip, x0, y + 30, 4.0)
    y += 110
    # 环：1x / 2x
    ring = load("press_burst_ring")
    put(ring, x0, y, 1.0)
    put(ring, x0 + 110, y, 1.5)
    x2 = x0 + 290
    # 扫光：1x / 2x
    sh = load("hover_sheen")
    put(sh, x2, y, 1.0)
    put(sh, x2 + 80, y, 1.5)
    # 箭头尖：1x / 3x
    at = load("arrow_tip")
    put(at, x2 + 200, y, 1.0)
    put(at, x2 + 250, y, 2.0)
    # 光点：4x / 8x
    sp = load("spark_dot")
    put(sp, x2 + 340, y, 6.0)
    put(sp, x2 + 400, y, 10.0)
    y += 130
    # 三色 modulate 演示（蓝/红/金），看白图染色是否干净
    sw = 120
    for i, col in enumerate([(0x4D, 0x8C, 0xFF), (0xFF, 0x5A, 0x5A), (0xD9, 0xA9, 0x4A)]):
        tinted = Image.new("RGBA", strip.size, col + (255,))
        tinted.putalpha(strip.getchannel("A"))
        put(tinted, x0 + i * (sw + 40), y + 20, 1.0)
    out = os.path.join(DRAFT, "ui_kit_check_sheet.png")
    sheet.save(out)
    print("\n检查图:", out)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
