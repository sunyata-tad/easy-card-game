#!/usr/bin/env python3
"""合成 UI 部件样张 v2：assets/draft/ui_mockup_v2_1152x648.png

v2 相对 v1 只动了按钮和 5 个已确认的毛病，其余（面板/箭头/色板/字号/血条几何）冻住：
  1. hover 扫光：v1 像刀片 -> 拉宽到 1.9 倍按钮宽、两端落到圆角外被裁掉 + 新渐变（钟形）
  2. pressed 文字重影：v1 是按下光环盖在字上 -> 光环改到 pre_label 层，文字永远最后一层
  3. 箭头尖的蓝圆环：删掉（像杂点）
  4. 血条数字：从条上挪到条上方右侧，独立可读
  5. 光点方框：spark_dot 重做（r=3.7，边界 alpha 正好归零）

用法：
    python tools/art/mock_ui.py                       # 出 v2
    python tools/art/mock_ui.py --out some_name.png   # 换输出名
"""
from __future__ import annotations

import argparse
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import ui_parts as U  # noqa: E402

PROJECT = os.path.abspath(os.path.join(HERE, "..", ".."))
BG_PATH = os.path.join(PROJECT, "assets", "backgrounds", "battle_bg.png")
DRAFT_DIR = os.path.join(PROJECT, "assets", "draft")
PNG_DIR = os.path.join(PROJECT, "assets", "ui", "ui_kit")

W, H = 1152, 648

# ---- 版面（按钮换 A 方向、160x40；其余与 v1 一致）----
PANEL_RECT = (36, 28, 340, 270)
BUTTON_SIZE = (160, 40)
BUTTON_Y = 564
BUTTON_X = [312, 496, 680]
BAR_RECT = (36, 596, 240, 12)
BAR_PCT = 0.72

# 箭头：与 v1 完全一致（冻住）
ARROW = ((86.0, 508.0), (350.0, 578.0), (800.0, 404.0), (1020.0, 350.0))
TILE_SPACING = 48.0
TIP_BACKOFF = 16.0


# ----------------------------------------------------------------------------
# 背景 / 噪点
# ----------------------------------------------------------------------------

def ensure_noise_tile(path=None, size=64, seed=7, alpha_max=15):
    path = path or os.path.join(PNG_DIR, "noise_tile.png")
    rng = np.random.default_rng(seed)
    a = rng.integers(0, alpha_max + 1, (size, size)).astype(np.uint8)
    rgb = np.full((size, size, 3), 255, np.uint8)
    im = Image.fromarray(np.dstack([rgb, a]), "RGBA")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    im.save(path)
    return im, float(a.mean() / 255.0)


def build_bg(noise_tile):
    src = Image.open(BG_PATH).convert("RGB")
    sw, sh = src.size
    k = max(W / sw, H / sh)
    nw, nh = int(round(sw * k)), int(round(sh * k))
    bg = src.resize((nw, nh), Image.LANCZOS)
    left, top = (nw - W) // 2, (nh - H) // 2
    bg = bg.crop((left, top, left + W, top + H))
    arr = np.asarray(bg).astype(np.float32)
    arr *= 0.88
    ys, xs = np.mgrid[0:H, 0:W]
    nx, ny = (xs - W / 2) / (W / 2), (ys - H / 2) / (H / 2)
    r = np.sqrt(nx ** 2 + ny ** 2) / math.sqrt(2)
    arr *= (1.0 - 0.28 * r ** 2.2)[..., None]
    out = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGB").convert("RGBA")
    nt = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    tw, th = noise_tile.size
    for y in range(0, H, th):
        for x in range(0, W, tw):
            nt.alpha_composite(noise_tile, (x, y))
    out.alpha_composite(nt)
    return out


def build_scrim():
    g = np.zeros((H, W, 4), np.float32)
    ys = np.arange(H)[:, None]
    g[..., 3] = np.broadcast_to(np.clip((ys - (H - 190)) / 190.0, 0, 1) ** 1.5 * 0.30,
                                (H, W))
    return Image.fromarray(g.astype(np.uint8), "RGBA")


# ----------------------------------------------------------------------------
# 符文链：沿弧长步进 + 贴图旋转（与 v1 相同，冻住）
# ----------------------------------------------------------------------------

class Arc:
    def __init__(self, P0, P1, P2, P3, n=3000):
        t = np.linspace(0.0, 1.0, n)[:, None]
        self.p = ((1 - t) ** 3) * np.array(P0) + 3 * ((1 - t) ** 2) * t * np.array(P1) \
            + 3 * (1 - t) * t ** 2 * np.array(P2) + (t ** 3) * np.array(P3)
        self.d = 3 * ((1 - t) ** 2) * (np.array(P1) - np.array(P0)) \
            + 6 * (1 - t) * t * (np.array(P2) - np.array(P1)) \
            + 3 * t ** 2 * (np.array(P3) - np.array(P2))
        seg = np.linalg.norm(np.diff(self.p, axis=0), axis=1)
        self.cum = np.concatenate([[0.0], np.cumsum(seg)])
        self.length = float(self.cum[-1])

    def at(self, dist):
        i = int(np.clip(np.searchsorted(self.cum, dist), 0, len(self.p) - 1))
        pt, dv = self.p[i], self.d[i]
        return (float(pt[0]), float(pt[1])), math.atan2(dv[1], dv[0])


def rotated(im, angle_rad, alpha=1.0):
    rot = im.rotate(-math.degrees(angle_rad), expand=True, resample=Image.BICUBIC)
    return U.mul_alpha(rot, alpha) if alpha != 1.0 else rot


def draw_rune_arrow(dst, arc, color=U.GOLD, a0=0.32, a1=1.0):
    tile = U.modulate(U.load_png("rune_link_tile", (48, 12)), color)
    end = arc.length - TIP_BACKOFF
    s = end - TILE_SPACING * math.floor(end / TILE_SPACING)
    n = 0
    while s <= end:
        pt, ang = arc.at(s)
        k = (s / arc.length) ** 0.8
        U.blit_center(dst, rotated(tile, ang, a0 + (a1 - a0) * k), pt)
        s += TILE_SPACING
        n += 1
    tip = U.modulate(U.load_png("arrow_tip", (40, 40)), color)
    pt, ang = arc.at(arc.length)
    U.blit_center(dst, rotated(tip, ang, 1.0), pt)
    return n


def draw_sparks(dst, arc):
    rng = np.random.default_rng(3)
    dots = U.load_png("spark_dot", (8, 8))
    for k in range(9):
        s = arc.length * (0.12 + 0.85 * k / 8.0) - 24
        pt, ang = arc.at(max(0.0, s))
        off = rng.uniform(-13, 13)
        p = (pt[0] - math.sin(ang) * off, pt[1] + math.cos(ang) * off)
        size = int(rng.integers(5, 10))
        dot = dots.resize((size, size), Image.LANCZOS)
        U.blit_center(dst, U.modulate(dot, U.GOLD, float(rng.uniform(0.35, 0.8))), p)


# ----------------------------------------------------------------------------
# 面板 / 按钮 / 血条
# ----------------------------------------------------------------------------

def draw_panel(dst, noise_tile):
    x, y, w, h = PANEL_RECT
    U.drop_shadow(dst, PANEL_RECT, U.R_PANEL, 6, 12, 0.50)
    panel = U.build_panel((w, h))
    tex = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    ptex = U.mul_alpha(noise_tile, 0.9)
    for ty in range(0, h, ptex.size[1]):
        for tx in range(0, w, ptex.size[0]):
            tex.alpha_composite(ptex, (tx, ty))
    mask = U.rr_alpha((w, h), U.R_PANEL)
    tex.putalpha(Image.fromarray((np.asarray(tex.split()[3], np.float32) * mask)
                                .astype(np.uint8)))
    panel.alpha_composite(tex)
    U.blit(dst, panel, (x, y))

    pad = 18
    U.draw_text(dst, (x + pad, y + 16), "部件规格", 20, U.GOLD)
    U.blit(dst, U.build_badge((42, 18), "001", 11), (x + w - pad - 42, y + 19))
    sep_y = y + 52
    ImageDraw.Draw(dst).line([(x + pad, sep_y), (x + w - pad, sep_y)],
                             fill=tuple(U.GOLD) + (56,), width=1)

    rows = [(40, "符文"), (28, "符文链"), (20, "符文链瓦片"),
            (16, "48×12 无缝"), (13, "斜划 + 圆点交替"), (11, "横向周期 16px")]
    cy = sep_y + 12
    for size, sample in rows:
        U.draw_text(dst, (x + pad, cy), sample, size, U.TEXT_COLOR)
        U.draw_text(dst, (x + w - pad, cy + size * 0.55), str(size), 11, U.MUTED,
                    anchor="rm")
        cy += int(size * 0.92) + 12


def sheen_overlay(dst, rect):
    """hover 叠加：把扫光拉宽到 1.9 倍按钮宽，两端落在圆角外面被裁掉。"""
    x, y, w, h = [int(round(v)) for v in rect]
    mask = U.rr_alpha((w, h), U.R_BUTTON)
    sh = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    sheen = U.load_png("hover_sheen", (int(w * 1.9), int(h * 2.4)))
    U.blit_center(sh, sheen, (w * 0.52, h * 0.5))
    a = np.asarray(sh.split()[3], np.float32) / 255.0 * mask * 0.50
    U.blit(dst, U.tint((255, 255, 255), a), (x, y))


def press_flash(dst, rect):
    x, y, w, h = rect
    cx, cy = x + w / 2.0, y + h / 2.0
    ring = U.load_png("press_burst_ring", (88, 88))
    U.blit_center(dst, U.modulate(ring, U.GOLD, 0.42), (cx, cy))


def draw_buttons(dst):
    U.draw_text(dst, (BUTTON_X[0], 536), "按钮三态（A 凸起铭牌）· 常态 / 悬停 / 按下",
                13, U.MUTED)
    bw, bh = BUTTON_SIZE
    for i, st in enumerate(("normal", "hover", "pressed")):
        rect = (BUTTON_X[i], BUTTON_Y, bw, bh)
        cb = None
        if st == "hover":
            cb = sheen_overlay
        elif st == "pressed":
            cb = press_flash
        U.draw_button(dst, "A", st, rect, "结束回合", 16, pre_label=cb)


def draw_hp(dst):
    x, y, w, h = BAR_RECT
    # 数字从条上挪走：条上方一行，右侧独立
    U.draw_text(dst, (x, y - 24), "生命", 13, U.TEXT_COLOR)
    U.draw_text(dst, (x + 34, y - 24), "护甲 0", 13, U.GOLD)
    U.draw_text(dst, (x + w, y - 24), f"{int(BAR_PCT * 100)}/100", 13, U.TEXT_COLOR,
                anchor="rt")
    U.drop_shadow(dst, BAR_RECT, U.R_BAR, 2, 5, 0.45)
    U.blit(dst, U.build_hp_bar((w, h), BAR_PCT), (x, y))


def draw_arrow_scene(dst):
    arc = Arc(*ARROW)
    n = draw_rune_arrow(dst, arc)
    draw_sparks(dst, arc)
    return n, arc


# ----------------------------------------------------------------------------
def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default="ui_mockup_v2_1152x648.png")
    args = ap.parse_args()

    os.makedirs(DRAFT_DIR, exist_ok=True)
    noise_path = os.path.join(PNG_DIR, "noise_tile.png")
    noise_tile, mean_a = ensure_noise_tile(noise_path)
    print(f"noise_tile: alpha mean={mean_a * 100:.2f}%")

    canvas = build_bg(noise_tile)
    canvas.alpha_composite(build_scrim())
    draw_panel(canvas, noise_tile)
    n, arc = draw_arrow_scene(canvas)
    draw_buttons(canvas)
    draw_hp(canvas)
    print(f"arrow: 弧长 {arc.length:.1f}px, {n} 片瓦片")

    out = os.path.join(DRAFT_DIR, args.out)
    canvas.convert("RGB").save(out)
    print("样张:", out, Image.open(out).size)


if __name__ == "__main__":
    main()
