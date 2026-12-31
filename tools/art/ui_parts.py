"""UI 部件绘制库（按钮候选 / 样张共用）。

所有部件都在 SS 倍超采样下画圆角和 1px 线，再降采样，保证 1px 就是 1px。
`k` = 设备倍率：k=1 出真实尺寸，k=2 出 2x 渲染（参数同上，像素 ×2），
给"放大对照"用，而不是把 1x 图拉大。
"""
from __future__ import annotations

import math
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
PROJECT = os.path.abspath(os.path.join(HERE, "..", ".."))

PNG_DIR = os.path.join(PROJECT, "assets", "ui", "ui_kit")
FONT_PATH = os.path.join(PROJECT, "assets", "fonts", "zpix.ttf")

SS = 3  # 形状超采样

# ---- 色板（与 doc/ui_kit_spec.md 一致）----
PANEL_FILL = (0x12, 0x14, 0x1C)
CARD_FILL = (0x1A, 0x1C, 0x24)
TEXT_COLOR = (0xE6, 0xE2, 0xDA)
MUTED = (0x8C, 0x88, 0x80)
GOLD = (0xD9, 0xA9, 0x4A)
GOLD_DARK = (0x8A, 0x6B, 0x2E)
BLUE = (0x4D, 0x8C, 0xFF)
RED = (0xFF, 0x5A, 0x5A)
TRACK = (0x0B, 0x0C, 0x10)

R_PANEL, R_BUTTON, R_BADGE, R_BAR = 12, 10, 6, 3

_font_cache: dict[int, ImageFont.FreeTypeFont] = {}


def font(size: int) -> ImageFont.FreeTypeFont:
    if size not in _font_cache:
        _font_cache[size] = ImageFont.truetype(FONT_PATH, size)
    return _font_cache[size]


# ----------------------------------------------------------------------------
# 形状 / 颜色
# ----------------------------------------------------------------------------

def rr_alpha(size, radius, inset=0.0, thickness=None):
    """圆角矩形 alpha 场 (0..1)，thickness 给定时是 1 圈边框。"""
    w, h = size
    w, h = int(round(w)), int(round(h))
    big = Image.new("L", (max(1, w * SS), max(1, h * SS)), 0)
    d = ImageDraw.Draw(big)

    def box(ins):
        return [ins * SS, ins * SS, (w - ins) * SS - 1, (h - ins) * SS - 1]

    d.rounded_rectangle(box(inset), radius=max(0.0, radius - inset) * SS, fill=255)
    if thickness:
        inner = Image.new("L", big.size, 0)
        ImageDraw.Draw(inner).rounded_rectangle(
            box(inset + thickness), radius=max(0.0, radius - inset - thickness) * SS, fill=255)
        big = Image.composite(Image.new("L", big.size, 0), big, inner)
    return np.asarray(big.resize((w, h), Image.LANCZOS), dtype=np.float32) / 255.0


def diag_ramp(size, a_tl, a_br):
    w, h = int(size[0]), int(size[1])
    xs = np.linspace(0.0, 1.0, w)[None, :]
    ys = np.linspace(0.0, 1.0, h)[:, None]
    return a_tl + (a_br - a_tl) * (xs + ys) / 2.0


def vramp(size, a_top, a_bottom, stop_from=0.0, stop_to=1.0):
    """纵向 alpha 斜坡：top 为 1 位置、bottom 为 0 位置（按比例）。"""
    h = int(size[1])
    ys = np.linspace(0.0, 1.0, h)[:, None]
    t = np.clip((ys - stop_from) / max(1e-6, stop_to - stop_from), 0, 1)
    return np.broadcast_to(a_top + (a_bottom - a_top) * t, (h, int(size[0]))).astype(np.float32)


def tint(color, alpha):
    a = np.clip(np.asarray(alpha, dtype=np.float32) * 255.0, 0, 255).astype(np.uint8)
    rgb = np.empty(a.shape + (3,), np.uint8)
    rgb[..., 0], rgb[..., 1], rgb[..., 2] = color
    return Image.fromarray(np.dstack([rgb, a]), "RGBA")


def shade(color, f):
    return tuple(min(255, max(0, int(round(c * f)))) for c in color)


def mul_alpha(im, k):
    r, g, b, a = im.split()
    a = a.point(lambda v: int(min(255, v * k)))
    return Image.merge("RGBA", (r, g, b, a))


def blit(dst, src, pos):
    x, y = int(round(pos[0])), int(round(pos[1]))
    dx0, dy0 = max(0, x), max(0, y)
    dx1 = min(dst.size[0], x + src.size[0])
    dy1 = min(dst.size[1], y + src.size[1])
    if dx0 >= dx1 or dy0 >= dy1:
        return
    dst.alpha_composite(src.crop((dx0 - x, dy0 - y, dx1 - x, dy1 - y)), (dx0, dy0))


def blit_center(dst, src, center):
    blit(dst, src, (center[0] - src.size[0] / 2.0, center[1] - src.size[1] / 2.0))


def drop_shadow(dst, rect, radius, dy, blur, alpha, color=(0, 0, 0), k=1.0):
    x, y, w, h = rect
    pad = int(blur * 3) + 6
    m = Image.new("L", (int(round(w)) + pad * 2, int(round(h)) + pad * 2), 0)
    ImageDraw.Draw(m).rounded_rectangle(
        [pad, pad + dy, pad + w - 1, pad + h - 1 + dy], radius=radius, fill=255)
    m = m.filter(ImageFilter.GaussianBlur(blur))
    sh = tint(color, np.asarray(m).astype(np.float32) / 255.0 * alpha)
    blit(dst, sh, (x - pad, y - pad))


# ----------------------------------------------------------------------------
# 文字 / 贴图
# ----------------------------------------------------------------------------

def text_size(txt, size):
    b = font(size).getbbox(txt)
    return b[2] - b[0], b[3] - b[1], b


def draw_text(dst, pos, txt, size, color, anchor="lt", outline=0, outline_alpha=0.75,
              alpha=1.0):
    f = font(size)
    bbox = f.getbbox(txt)
    tw, th = bbox[2] - bbox[0], bbox[3] - bbox[1]
    x, y = pos
    if anchor[0] == "c":
        x -= tw / 2.0
    elif anchor[0] == "r":
        x -= tw
    if anchor[1] == "m":
        y -= th / 2.0
    elif anchor[1] == "b":
        y -= th
    x -= bbox[0]
    y -= bbox[1]
    layer = Image.new("RGBA", dst.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    a = int(255 * alpha)
    if outline:
        d.text((x, y), txt, font=f, fill=tuple(color) + (a,),
               stroke_width=outline, stroke_fill=(0, 0, 0, int(a * outline_alpha)))
    else:
        d.text((x, y), txt, font=f, fill=tuple(color) + (a,))
    dst.alpha_composite(layer)
    return tw, th


def load_png(name, size=None):
    im = Image.open(os.path.join(PNG_DIR, name + ".png")).convert("RGBA")
    if size:
        im = im.resize((int(size[0]), int(size[1])), Image.LANCZOS)
    return im


def modulate(im, color, alpha=1.0):
    a = im.split()[3]
    if alpha != 1.0:
        a = a.point(lambda v: int(min(255, v * alpha)))
    out = Image.new("RGBA", im.size, tuple(color) + (0,))
    out.putalpha(a)
    return out


# ----------------------------------------------------------------------------
# 面板 / 血条 / 徽章
# ----------------------------------------------------------------------------

def build_panel(size, radius=R_PANEL, fill=PANEL_FILL, fill_a=0.94, border=2, k=1.0):
    w, h = int(size[0] * k), int(size[1] * k)
    r, b = radius * k, border * k
    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    mask = rr_alpha((w, h), r)
    out.alpha_composite(tint(fill, mask * fill_a))
    out.alpha_composite(tint((255, 255, 255), mask * diag_ramp((w, h), 0.075, 0.0)))
    ring = rr_alpha((w, h), r, thickness=b)
    out.alpha_composite(tint(GOLD, ring * diag_ramp((w, h), 0.95, 0.40)))
    return out


def build_hp_bar(size, pct, k=1.0):
    w, h = int(size[0] * k), int(size[1] * k)
    r = R_BAR * k
    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    mask = rr_alpha((w, h), r)
    out.alpha_composite(tint(TRACK, mask * 0.88))
    fw = max(2, int(round(w * pct)))
    fmask = rr_alpha((fw, h), r)
    fill = tint(RED, fmask * 0.97)
    fill.alpha_composite(tint((255, 255, 255), fmask * diag_ramp((fw, h), 0.16, 0.0)))
    out.alpha_composite(fill)
    notch = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    nd = ImageDraw.Draw(notch)
    for i in range(1, 10):
        x = int(round(w * i / 10.0))
        nd.line([(x, 0), (x, h - 1)], fill=(0, 0, 0, 105), width=max(1, int(round(k))))
    na = np.asarray(notch.split()[3], dtype=np.float32) * mask
    notch.putalpha(Image.fromarray(na.astype(np.uint8)))
    out.alpha_composite(notch)
    ring = rr_alpha((w, h), r, thickness=max(1, int(round(k))))
    out.alpha_composite(tint((0, 0, 0), ring * 0.8))
    return out


def build_badge(size, txt, size_px=11, k=1.0):
    w, h = int(size[0] * k), int(size[1] * k)
    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    ring = rr_alpha((w, h), R_BADGE * k, thickness=max(1, int(round(k))))
    out.alpha_composite(tint(GOLD, ring * 0.75))
    draw_text(out, (w / 2.0, h / 2.0), txt, int(size_px * k), GOLD, anchor="cm")
    return out


# ----------------------------------------------------------------------------
# 按钮：A 凸起铭牌 / B 凹槽 / C 发光描线
# ----------------------------------------------------------------------------

# 三态参数（写进规格页那张表就是这里）
BUTTON_STATES = {
    "normal": dict(fill=1.00, border=(0.85, 0.45), top_hl=0.22, bottom_dark=0.55,
                   bottom_dark_px=2, dy=0, shadow=(4, 10, 0.55), glow=0.18,
                   inner_shadow=0.62, bottom_light=0.14),
    "hover":  dict(fill=1.07, border=(1.00, 0.65), top_hl=0.36, bottom_dark=0.60,
                   bottom_dark_px=2, dy=0, shadow=(5, 12, 0.60), glow=0.45,
                   inner_shadow=0.38, bottom_light=0.22),
    "pressed": dict(fill=0.88, border=(0.62, 0.34), top_hl=0.12, bottom_dark=0.0,
                    bottom_dark_px=0, dy=1, shadow=(1, 4, 0.32), glow=0.28,
                    inner_shadow=0.78, bottom_light=0.08),
}

BASE = {
    "A": dict(fill=CARD_FILL, radius=R_BUTTON, border=2, text=TEXT_COLOR),
    "B": dict(fill=(0x0B, 0x0D, 0x13), radius=R_BUTTON, border=1, text=TEXT_COLOR),
    "C": dict(fill=(0x07, 0x08, 0x0C), radius=R_BUTTON, border=1, text=TEXT_COLOR),
}


def _edge_band(size, radius, inset, thick, where, k):
    """只保留圆角环的上/下段（1px 高光、2px 暗边用）。"""
    ring = rr_alpha(size, radius, inset=inset, thickness=thick)
    h = size[1]
    ys = np.arange(h, dtype=np.float32)[None, :].T
    if where == "top":
        f = np.clip(1.0 - (ys - (inset + thick)) / max(1.0, 3.0 * k), 0, 1)
    else:
        f = np.clip(1.0 - ((h - inset - thick) - ys) / max(1.0, 3.0 * k), 0, 1)
    return ring * np.broadcast_to(f, ring.shape)


def build_button(style, state, size, k=1.0, fill_override=None):
    """style: A/B/C；state: normal/hover/pressed；size: 设计尺寸（不含 k）。

    只画按钮本体（不含投影/外发光——那些要画到外面，见 draw_button）。
    """
    sp = BUTTON_STATES[state]
    base = BASE[style]
    w, h = int(round(size[0] * k)), int(round(size[1] * k))
    r = base["radius"] * k
    bw = base["border"] * k
    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    fill = shade(fill_override or base["fill"], sp["fill"])
    mask = rr_alpha((w, h), r)

    if style == "A":
        out.alpha_composite(tint(fill, mask * 0.97))
        out.alpha_composite(tint((255, 255, 255), mask * diag_ramp((w, h), 0.06, 0.0)))
        # 顶部 1px 高光
        out.alpha_composite(tint((255, 255, 255),
                                 _edge_band((w, h), r, bw + k, k, "top", k) * sp["top_hl"]))
        # 底部 2px 暗边（pressed 时消失 = 压平）
        if sp["bottom_dark_px"]:
            out.alpha_composite(tint((0, 0, 0),
                                     _edge_band((w, h), r, bw + k,
                                                sp["bottom_dark_px"] * k, "bottom", k)
                                     * sp["bottom_dark"]))
        # 外金内暗双线：金边 + 里面 1px 暗线
        ring = rr_alpha((w, h), r, thickness=bw)
        out.alpha_composite(tint(GOLD, ring * diag_ramp((w, h), *sp["border"])))
        inner = rr_alpha((w, h), r, inset=bw + k, thickness=max(1.0, k))
        out.alpha_composite(tint((0, 0, 0), inner * 0.38))

    elif style == "B":
        # 凹槽：内阴影从顶部/左侧压暗 + 底部 1px 反光
        out.alpha_composite(tint(fill, mask * 0.99))
        inner = rr_alpha((w, h), r, inset=bw)
        top = np.clip(1.0 - np.linspace(0, 1, h)[:, None] / 0.55, 0, 1) ** 1.4
        left = np.clip(1.0 - np.linspace(0, 1, w)[None, :] / 0.40, 0, 1) ** 1.4
        shadow = np.maximum(np.broadcast_to(top, (h, w)), np.broadcast_to(left, (h, w))) * 0.75
        out.alpha_composite(tint((0, 0, 0), inner * shadow * sp["inner_shadow"]))
        out.alpha_composite(tint((255, 255, 255),
                                 _edge_band((w, h), r, bw + k, k, "bottom", k)
                                 * sp["bottom_light"]))
        ring = rr_alpha((w, h), r, thickness=max(1.0, k))
        out.alpha_composite(tint((0, 0, 0), ring * (0.55 if state != "hover" else 0.70)))
        if state == "hover":
            rim = rr_alpha((w, h), r, inset=bw + k, thickness=max(1.0, k))
            out.alpha_composite(tint(GOLD, rim * 0.22))

    else:  # C 发光描线（外发光画在外面，见 draw_button）
        out.alpha_composite(tint(fill, mask * 0.99))
        out.alpha_composite(tint((255, 255, 255), mask * diag_ramp((w, h), 0.05, 0.0)))
        ring = rr_alpha((w, h), r, thickness=bw)
        b_tl, b_br = sp["border"]
        col = GOLD if state != "normal" else GOLD_DARK
        out.alpha_composite(tint(col, ring * diag_ramp((w, h), b_tl, b_br)))
        out.alpha_composite(tint((255, 255, 255),
                                 _edge_band((w, h), r, bw + k, k, "top", k) * sp["top_hl"]))

    return out


def draw_button(dst, style, state, rect, text, size_px, icon=None, icon_size=16, k=1.0,
                pre_label=None):
    """在 dst 上画完整按钮（投影/发光 + 本体 + 单层文字）。rect 用 dst 的像素坐标。

    pre_label：画完本体、画文字之前调用的回调（按下光环 / 扫光叠层用），
    这样文字永远是最后一层，不会被特效叠出"重影"。
    """
    sp = BUTTON_STATES[state]
    base = BASE[style]
    x, y, w, h = [v * k for v in rect]
    dy = sp["dy"] * k
    r = base["radius"] * k

    if style in ("A", "C"):
        if style == "A":
            drop_shadow(dst, (x, y + dy, w, h), r, sp["shadow"][0] * k,
                        sp["shadow"][1] * k, sp["shadow"][2])
        else:
            pad = int(14 * k)
            gw, gh = int(w) + pad * 2, int(h) + pad * 2
            gring = rr_alpha((gw, gh), r + pad * 0.7, inset=pad - base["border"] * k * 1.4,
                             thickness=max(1.5, base["border"] * k * 1.4))
            gimg = tint(GOLD_DARK, gring * sp["glow"]).filter(
                ImageFilter.GaussianBlur(3.0 * k))
            blit(dst, gimg, (x - pad, y + dy - pad))

    body = build_button(style, state, (w / k, h / k), k)
    blit(dst, body, (x, y + dy))
    if pre_label:
        pre_label(dst, (x, y + dy, w, h))
    txt_col = {"normal": TEXT_COLOR, "hover": (0xFF, 0xF3, 0xDC),
               "pressed": (0xC9, 0xC4, 0xBC)}[state]
    label = Image.new("RGBA", body.size, (0, 0, 0, 0))
    button_label(label, text, size_px, txt_col, k, icon, icon_size)
    blit(dst, label, (x, y + dy))


def draw_icon(dst, center, icon_png, size_px, color, alpha=0.95):
    im = modulate(load_png(icon_png, (size_px, size_px)), color, alpha)
    blit_center(dst, im, center)


def button_label(btn, text, size_px, color, k=1.0, icon=None, icon_size=16, gap=6):
    """在按钮图上居中画「图标 + 文字」或纯文字。只画一层。"""
    fs = int(round(size_px * k))
    tw, th, bbox = text_size(text, fs)
    ico = icon_size * k if icon else 0
    total = ico + (gap * k if icon else 0) + tw
    x0 = (btn.size[0] - total) / 2.0
    cy = btn.size[1] / 2.0
    if icon:
        draw_icon(btn, (x0 + ico / 2.0, cy), icon, ico, color)
    draw_text(btn, (x0 + ico + (gap * k if icon else 0), cy), text, fs, color, anchor="lm")
