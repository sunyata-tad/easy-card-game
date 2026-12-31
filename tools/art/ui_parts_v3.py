"""按钮 v3：三件套（每边不同色 + 竖向渐变 + 底部 2px 厚度）+ 层级（主/次/禁用）。

v2 的 ui_parts.py 保持不变（v2 产物可复现）；这里只追加 v3 的构造器。

三件套：
  1. 边分四向：上 1px 亮金（受光）/ 下 1px 暗金（背光）/ 左右中性金
  2. 填充竖向渐变：上比下亮 ~10%
  3. 底部 2px 厚度台阶：pressed 时厚度归 0、面板整体下移 2px（不缩放）

层级：
  主 = C 发光描线 + 三件套
  次 = B 凹槽（内阴影加强，边缘压暗）
  禁用 = A 底 + 降饱和 + 描边 25%
"""
from __future__ import annotations

import math
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

from ui_parts import (SS, GOLD, GOLD_DARK, TEXT_COLOR, MUTED, R_BUTTON,
                      rr_alpha, tint, shade, blit, blit_center, drop_shadow,
                      draw_text, load_png, modulate)

# ---- v3 结构色 ----
EDGE_TOP = (0xF0, 0xC9, 0x7A)      # 上：受光亮金
EDGE_SIDE = (0xB0, 0x8A, 0x3E)     # 左右：中性金
EDGE_BOTTOM = (0x66, 0x4C, 0x1A)   # 下：背光暗金
EDGE_OFF = (0x8A, 0x81, 0x77)      # 禁用：去饱和灰
THICK = (0x05, 0x06, 0x0A)         # 底部厚度台阶

# 方向底子（不含三件套）
V3_BASE = {
    "A": dict(fill=(0x1A, 0x1C, 0x24), radius=10, glow=0.0, shadow=(4, 10, 0.55),
              inner_line=0.34),
    "B": dict(fill=(0x0D, 0x0F, 0x15), radius=10, glow=0.0, shadow=None,
              inset=0.92),
    "C": dict(fill=(0x14, 0x16, 0x1E), radius=10, glow=0.22, shadow=(4, 9, 0.45),
              inner_line=0.0),
}

# 三态：fill 上下倍率 / 厚度 / 位移 / 边 alpha 倍率（上、侧、下）/ 投影 / 发光
V3_STATES = {
    "normal":  dict(ft=1.08, fb=0.98, thick=2, dy=0, e=(1.00, 0.62, 0.90),
                    shadow=(4, 10, 0.55), glow=0.18),
    "hover":   dict(ft=1.16, fb=1.06, thick=2, dy=0, e=(1.00, 0.80, 1.00),
                    shadow=(5, 12, 0.62), glow=0.45),
    "pressed": dict(ft=0.94, fb=0.85, thick=0, dy=2, e=(0.78, 0.44, 0.62),
                    shadow=(1, 3, 0.28), glow=0.26),
}

TEXT_BY_STATE = {"normal": TEXT_COLOR, "hover": (0xFF, 0xF3, 0xDC),
                 "pressed": (0xC9, 0xC4, 0xBC), "disabled": (0x6E, 0x6A, 0x62)}


def luma(c):
    return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]


def desaturate(c, amount=0.72):
    """往灰里拉：amount=1 全灰。"""
    g = luma(c)
    return tuple(int(round(c[i] * (1 - amount) + g * amount)) for i in range(3))


def vgrad(size, c_top, c_bot, alpha, mask):
    """竖向渐变填充：上 c_top、下 c_bot，乘 mask。"""
    w, h = size
    t = np.linspace(0.0, 1.0, h)[:, None, None]
    row = np.array(c_top, dtype=np.float32) * (1 - t) + np.array(c_bot, dtype=np.float32) * t
    rgb = np.broadcast_to(row, (h, w, 3))
    a = np.asarray(mask, dtype=np.float32)[..., None] * alpha
    arr = np.concatenate([rgb, a * 255.0], axis=2)
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA")


def edge_masks(size, radius, thick, k, feather=3.0):
    """把圆角环拆成 上 / 下 / 左右 三段 alpha 场。"""
    w, h = size
    ring = rr_alpha(size, radius, thickness=thick)
    ys = np.arange(h, dtype=np.float32)[:, None]
    tw = max(1.0, thick)
    f = max(1.0, feather * k)
    top = np.clip(1.0 - (ys - tw) / f, 0, 1)
    bot = np.clip(1.0 - ((h - tw) - ys) / f, 0, 1)
    top = np.broadcast_to(top, (h, w))
    bot = np.broadcast_to(bot, (h, w))
    sides = np.clip(1.0 - top - bot, 0, 1)
    return ring * top, ring * bot, ring * sides


def build_button_v3(style, state, size, k=1.0, disabled=False):
    """返回按钮本体（不含投影/外发光，画在外面，见 draw_button_v3）。"""
    d = V3_STATES[state]
    cfg = V3_BASE[style]
    w, h = int(round(size[0] * k)), int(round(size[1] * k))
    r = cfg["radius"] * k
    bw = max(1.0, 1.0 * k)          # 边 1px（三件套要求 1px 分向）
    face_h = h - int(round(2 * k))   # 面板永远比足迹少 2px（厚度）
    face_y = int(round(d["dy"] * k)) if d["thick"] == 0 else 0

    fill = desaturate(cfg["fill"]) if disabled else cfg["fill"]
    c_top = shade(fill, d["ft"] * (0.82 if disabled else 1.0))
    c_bot = shade(fill, d["fb"] * (0.82 if disabled else 1.0))

    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))

    # --- 底部厚度台阶（pressed 时没有）---
    if d["thick"] > 0:
        th = rr_alpha((w, h), r)
        out.alpha_composite(tint(desaturate(THICK, 0.5) if disabled else THICK, th * 0.96))
        # 台阶自身一点受光，避免纯黑块
        out.alpha_composite(tint((255, 255, 255), th * 0.02 * (0 if disabled else 1)))

    face = Image.new("RGBA", (w, face_h), (0, 0, 0, 0))
    fmask = rr_alpha((w, face_h), r)

    # --- 填充：竖向渐变 ---
    face.alpha_composite(vgrad((w, face_h), c_top, c_bot, 0.99 if not disabled else 0.92, fmask))

    if style == "B" and not disabled:
        # 凹槽：内阴影从顶/左压暗（比 v2 明显），再加底部 1px 反光
        top = np.clip(1.0 - np.linspace(0, 1, face_h)[:, None] / 0.62, 0, 1) ** 1.2
        left = np.clip(1.0 - np.linspace(0, 1, w)[None, :] / 0.34, 0, 1) ** 1.2
        sh = np.maximum(np.broadcast_to(top, (face_h, w)),
                        np.broadcast_to(left, (face_h, w)))
        face.alpha_composite(tint((0, 0, 0), fmask * sh * cfg["inset"]))
        ring = rr_alpha((w, face_h), r, thickness=bw)
        face.alpha_composite(tint((0, 0, 0), ring * 0.62))

    # --- 边：上亮 / 下暗 / 左右中性 ---
    top_m, bot_m, side_m = edge_masks((w, face_h), r, bw, k)
    et, es, eb = d["e"]
    if disabled:
        face.alpha_composite(tint(EDGE_OFF, top_m * 0.25))
        face.alpha_composite(tint(EDGE_OFF, side_m * 0.25))
        face.alpha_composite(tint(EDGE_OFF, bot_m * 0.25))
    elif style == "B":
        # 凹槽的边缘压暗，只有上沿留一点点金（不抢主按钮）
        face.alpha_composite(tint(EDGE_SIDE, top_m * 0.34))
        face.alpha_composite(tint(EDGE_SIDE, side_m * 0.16))
        face.alpha_composite(tint(EDGE_BOTTOM, bot_m * 0.42))
    else:
        face.alpha_composite(tint(EDGE_TOP, top_m * et))
        face.alpha_composite(tint(EDGE_SIDE, side_m * es))
        face.alpha_composite(tint(EDGE_BOTTOM, bot_m * eb))

    if style == "A" and cfg["inner_line"] and not disabled:
        inner = rr_alpha((w, face_h), r, inset=bw + k, thickness=max(1.0, k))
        face.alpha_composite(tint((0, 0, 0), inner * cfg["inner_line"]))

    blit(out, face, (0, face_y))
    return out


def draw_button_v3(dst, style, state, rect, text, size_px, k=1.0, disabled=False,
                   pre_label=None, icon=None, icon_size=16, bar=False, bar_color=None):
    d = V3_STATES[state]
    cfg = V3_BASE[style]
    x, y, w, h = [v * k for v in rect]
    dy = d["dy"] * k
    r = cfg["radius"] * k

    if disabled:
        drop_shadow(dst, (x, y, w, h), r, 2 * k, 6 * k, 0.20)
    elif cfg["shadow"] is not None:
        drop_shadow(dst, (x, y + dy, w, h), r, cfg["shadow"][0] * k,
                    cfg["shadow"][1] * k, cfg["shadow"][2])
    if cfg["glow"] and not disabled:
        pad = int(14 * k)
        gw, gh = int(w) + pad * 2, int(h) + pad * 2
        gring = rr_alpha((gw, gh), r + pad * 0.7, inset=pad - 1.6 * k,
                         thickness=max(1.5, 1.8 * k))
        gimg = tint(GOLD_DARK, gring * d["glow"]).filter(ImageFilter.GaussianBlur(2.6 * k))
        blit(dst, gimg, (x - pad, y + dy - pad))

    body = build_button_v3(style, state, (w / k, h / k), k, disabled)
    blit(dst, body, (x, y))

    if pre_label:
        pre_label(dst, (x, y, w, h))

    col = TEXT_BY_STATE["disabled"] if disabled else TEXT_BY_STATE[state]
    label = Image.new("RGBA", (int(w), int(h)), (0, 0, 0, 0))
    draw_label(label, text, size_px, col, k, icon=icon, icon_size=icon_size, bar=bar,
               bar_color=bar_color or (EDGE_TOP if style != "B" else EDGE_SIDE))
    blit(dst, label, (x, y + dy))


def draw_label(btn, text, size_px, color, k=1.0, icon=None, icon_size=16, gap=8,
               bar=False, bar_color=EDGE_TOP):
    """单层标签：纯文字 / 图标+文字 / 2px 竖线+文字。"""
    fs = int(round(size_px * k))
    b = load_png  # noqa
    from ui_parts import font as _font
    f = _font(fs)
    bbox = f.getbbox(text)
    tw = bbox[2] - bbox[0]
    ico = icon_size * k if icon else 0
    ico_gap = gap * k if icon else 0
    barw = 2 * k if bar else 0
    bar_gap = 8 * k if bar else 0
    total = ico + ico_gap + barw + bar_gap + tw
    x0 = (btn.size[0] - total) / 2.0
    cy = btn.size[1] / 2.0

    if icon:
        ic = modulate(load_png(icon, (ico, ico)), color, 0.95)
        blit_center(btn, ic, (x0 + ico / 2.0, cy))
    if bar:
        hgt = int(round(16 * k))
        bx = int(round(x0 + ico + ico_gap))
        bar_img = Image.new("RGBA", (max(1, int(round(barw))), hgt), (0, 0, 0, 0))
        bar_img.alpha_composite(tint(bar_color, np.ones((hgt, max(1, int(round(barw))))) * 0.9))
        blit(btn, bar_img, (bx, cy - hgt / 2.0))
    draw_text(btn, (x0 + ico + ico_gap + barw + bar_gap, cy), text, fs, color, anchor="lm")
