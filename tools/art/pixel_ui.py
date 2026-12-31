#!/usr/bin/env python3
"""像素风 UI 部件生成器（PIL 整数网格，零抗锯齿）。

设计单位：1 设计像素(dw) = 2 屏幕像素。所有坐标是整数，所有线宽是 1 dw 或 2 dw
（= 2 或 4 屏幕像素），不允许 1 屏幕像素的奇数线。

源码：assets/pixel/ui_kit/*.json（参数即源码，可 diff、可重跑）
成品：assets/ui/pixel_kit/*.png（原生 1x，不放大存）

用法：
    python tools/art/pixel_ui.py                 # 生成部件 + 两张按钮图 + 样张
    python tools/art/pixel_ui.py --check         # 只做自检（无抗锯齿/调色板/接缝）
"""
from __future__ import annotations

import argparse
import glob
import json
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
PROJECT = os.path.abspath(os.path.join(HERE, "..", ".."))
SRC = os.path.join(PROJECT, "assets", "pixel", "ui_kit")
OUT = os.path.join(PROJECT, "assets", "ui", "pixel_kit")
DRAFT = os.path.join(PROJECT, "assets", "draft")
FONT_PATH = os.path.join(PROJECT, "assets", "fonts", "zpix.ttf")

W_DW, H_DW = 576, 324      # 设计画布（= 1152x648 屏幕）
SCALE = 2                  # 1 dw -> 2 屏幕像素

_fonts: dict[int, ImageFont.FreeTypeFont] = {}


def font(size):
    if size not in _fonts:
        _fonts[size] = ImageFont.truetype(FONT_PATH, size)
    return _fonts[size]


# ----------------------------------------------------------------------------
# 参数加载
# ----------------------------------------------------------------------------

def load_json(path):
    with open(path, encoding="utf-8-sig") as f:
        return json.load(f)


def load_all():
    pal = load_json(os.path.join(SRC, "palette.json"))
    colors = {k: tuple(v) + (255,) for k, v in pal["colors"].items()}
    parts = {}
    for p in sorted(glob.glob(os.path.join(SRC, "*.json"))):
        d = load_json(p)
        parts[d["name"]] = d
    return colors, parts


PALETTE, PARTS = load_all()


def C(name):
    return PALETTE[name]


# ----------------------------------------------------------------------------
# 像素原语（全部整数，无 AA）
# ----------------------------------------------------------------------------

def canvas(w, h):
    return Image.new("RGBA", (int(w), int(h)), (0, 0, 0, 0))


def rect(img, x, y, w, h, color):
    x, y, w, h = int(x), int(y), int(w), int(h)
    if w <= 0 or h <= 0:
        return
    ImageDraw.Draw(img).rectangle([x, y, x + w - 1, y + h - 1], fill=color)


def ring(img, x, y, w, h, color, t=1):
    rect(img, x, y, w, t, color)
    rect(img, x, y + h - t, w, t, color)
    rect(img, x, y, t, h, color)
    rect(img, x + w - t, y, t, h, color)


def put(img, x, y, color):
    if 0 <= x < img.width and 0 <= y < img.height:
        img.putpixel((int(x), int(y)), color)


def text(img, x, y, s, color, size=12):
    """zpix 在 12/24/36/48 是 0 抗锯齿；这里只用 12。"""
    ImageDraw.Draw(img).text((int(x), int(y)), s, font=font(size), fill=color)


def text_w(s, size=12):
    b = font(size).getbbox(s)
    return b[2] - b[0]


# ----------------------------------------------------------------------------
# 部件
# ----------------------------------------------------------------------------

def merged(spec, state):
    m = dict(spec)
    m.update({k: v for k, v in spec.items() if not isinstance(v, dict)})
    m.update(spec.get("states", {}).get(state, {}))
    return m


def render_button(name, state):
    spec = PARTS[name]
    s = merged(spec, state)
    w, h = spec["size"]
    dy = int(s.get("dy", 0))
    img = canvas(w, h)
    hh = h - dy
    inset = int(s.get("inset", 1))
    t = int(s.get("thickness", 0))

    # 足迹底：INK（外描边 + 底部厚度共用）
    rect(img, 0, dy, w, hh, C("INK"))
    if dy:
        # 顶部缝隙填暗，不做"内缩"：位移才是按下，缩边不是
        rect(img, 0, 0, w, dy, C("INK"))

    # 顶部阶梯（从 inset 行开始往下堆）
    y = dy + inset
    for rows, col in s.get("top", []):
        rect(img, inset, y, w - 2 * inset, int(rows), C(col))
        y += int(rows)

    # 底部阶梯（从下往上堆）
    yb = dy + hh - inset - t
    for rows, col in reversed(s.get("bottom", [])):
        yb -= int(rows)
        rect(img, inset, yb, w - 2 * inset, int(rows), C(col))

    face_h = yb - y
    if face_h <= 0:
        return img
    # 面：3 阶（亮阶 / 主体 / 暗阶）
    rect(img, inset, y, w - 2 * inset, face_h, C(s["face"]))
    fl = min(int(s.get("face_light_rows", 0)), face_h)
    if fl:
        rect(img, inset, y, w - 2 * inset, fl, C(s["face_light"]))
    fd = min(int(s.get("face_dark_rows", 0)), face_h - fl)
    if fd:
        rect(img, inset, y + face_h - fd, w - 2 * inset, fd, C(s["face_dark"]))
    # 左右 1px 边（中性/暗金）
    if s.get("sides"):
        rect(img, inset, y, 1, face_h, C(s["sides"]))
        rect(img, inset + (w - 2 * inset) - 1, y, 1, face_h, C(s["sides"]))
    return img


def render_panel():
    spec = PARTS["panel"]
    w, h = spec["size"]
    img = canvas(w, h)
    for layer in spec["layers"]:
        ins = layer["inset"]
        if layer["color"] == "PANEL":
            rect(img, ins, ins, w - 2 * ins, h - 2 * ins, C("PANEL"))
        else:
            ring(img, ins, ins, w - 2 * ins, h - 2 * ins, C(layer["color"]))
    hd = spec.get("header")
    if hd:
        rect(img, 3, hd["y"], w - 6, hd["h"], C(hd["fill"]))
    dv = spec.get("header_divider")
    if dv:
        rect(img, 3, dv["y"], w - 6, dv.get("h", 1), C(dv["color"]))
    dc = spec.get("decor")
    if dc:
        rect(img, dc["x"], dc["y"], dc["w"], dc["h"], C(dc["color"]))
    return img


def render_rune_tile(name="rune_tile"):
    spec = PARTS[name]
    w, h = spec["size"]
    per = spec["period"]
    img = canvas(w, h)
    kind = spec.get("motif", "slash")
    for k in range(w // per):
        ox = k * per
        if kind == "arrow":
            pad_y = spec["pad_y"]
            for y, x0, x1 in spec["arrow_rows"]:
                rect(img, ox + spec["pad_x"] + x0, pad_y + y, x1 - x0 + 1, 1, C("GOLD"))
        else:
            for bx, by, bw, bh in spec["slash"]["blocks"]:
                rect(img, ox + bx, by, bw, bh, C(spec["slash"]["color"]))
            d = spec["dot"]
            rect(img, ox + d["x"], d["y"], d["w"], d["h"], C(d["color"]))
    if spec.get("outline"):
        img = _outline(img)
    return img


def _arrow_motif(period, gap):
    """4x4 dw 的 ＞（2 dw 粗）+ 1 dw 暗描边；period = 4 + gap。"""
    strip = canvas(period, 8)
    rows = [(0, 0, 1), (1, 1, 2), (2, 2, 3), (3, 1, 2)]
    for y, x0, x1 in rows:
        rect(strip, 0 + x0, 2 + y, x1 - x0 + 1, 1, C("GOLD"))
    return _outline(strip)


def build_link_arrow_scaled():
    """A：8x8 小箭头 / 间距 8px；B：间距 12px。上排 1x，下排 8x，尖用定稿 ③。"""
    tip = render_tip_variant("depth")
    pad = 16
    rows = []
    for gap_dw, label in ((4, "A · 小箭头 8×8 / 间距 8px / 2px 粗 / 1px 暗描边"),
                          (6, "B · 小箭头 8×8 / 间距 12px（更透气）")):
        per = 4 + gap_dw
        n1, n8 = 14, 4
        m1 = _arrow_motif(per, gap_dw)
        strip1 = canvas(n1 * per + tip.width + 4, 12)
        for k in range(n1):
            strip1.alpha_composite(m1, (k * per, 2))
        strip1.alpha_composite(tip, (n1 * per + 2, 0))
        rows.append((label, scale(strip1, 2), scale(strip1.crop((0, 0, n8 * per + tip.width + 4, 12)), 8)))
    label_w = max(text_w(l, 12) for l, _, _ in rows) + 12
    W = max(pad * 2 + label_w + max(a.width for _, a, _ in rows),
            text_w("链路放大版 A/B · 上排 1x / 下排 8x · 尖统一③厚度版 · 无锥度", 24) + pad * 2)
    H = pad + 30 + sum(a.height + 26 for _, a, _ in rows) + 24 + sum(b.height + 26 for _, _, b in rows) + pad
    img = Image.new("RGBA", (W, H), C("PANEL"))
    d = ImageDraw.Draw(img)
    d.text((pad, pad), "链路放大版 A/B · 上排 1x / 下排 8x · 尖统一③厚度版 · 无锥度",
           font=font(24), fill=C("GOLD_L"))
    y = pad + 34
    for l, a, b in rows:
        d.text((pad, y + 4), l, font=font(12), fill=C("GOLD"))
        img.alpha_composite(a, (pad + label_w, y))
        y += a.height + 26
    y += 8
    for l, a, b in rows:
        tag = l.split(" ")[0]
        d.text((pad, y + b.height // 2 - 10), tag, font=font(24), fill=C("GOLD_L"))
        img.alpha_composite(b, (pad + label_w, y))
        y += b.height + 26
    return img


def _limb(img, x0, y0, x1, y1, t, col):
    n = max(1, max(abs(x1 - x0), abs(y1 - y0)))
    for i in range(n + 1):
        x = int(round(x0 + (x1 - x0) * i / n))
        y = int(round(y0 + (y1 - y0) * i / n))
        rect(img, x, y, t, t, col)


def render_arrow_tip():
    """定稿尖 = ③ 厚度版（实心三角 + 暗描边 + 亮顶）。"""
    spec = PARTS["arrow_tip"]
    return render_tip_variant(spec.get("variant", "solid"))


def _tip_span(y, mid, w, notch=0):
    """返回该行的 [x0, x1]；notch>0 时在背边切出燕尾凹口。"""
    width = w - abs(y - mid) * 2
    if width <= 0:
        return None
    x0 = 0
    if notch:
        x0 = max(0, notch - abs(y - mid))
    x1 = width - 1
    if x1 <= x0:
        return None
    return x0, x1


def render_tip_variant(kind):
    """kind: solid / notch / depth / notch_depth。11x11 dw，朝右。"""
    w = h = 11
    mid = h // 2
    notch = 3 if "notch" in kind else 0
    img = canvas(w, h)
    for y in range(h):
        sp = _tip_span(y, mid, w, notch)
        if not sp:
            continue
        x0, x1 = sp
        col = C("GOLD_L") if y < mid else (C("GOLD") if y == mid else C("GOLD_D"))
        rect(img, x0, y, x1 - x0 + 1, 1, col)
    if "depth" in kind:
        a = np.asarray(img).copy()
        mask = a[..., 3] > 0
        out = a.copy()
        for y in range(h):
            for x in range(w):
                if mask[y, x]:
                    continue
                near = any(0 <= y + dy < h and 0 <= x + dx < w and mask[y + dy, x + dx]
                           for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)))
                if near:
                    out[y, x] = C("INK")
        img = Image.fromarray(out, "RGBA")
    return img


def render_tip_chevron():
    """候选尖：开口 ＞ 形像素描线（只在对比图里出现）。"""
    spec = PARTS["tip_chevron"]
    w, h = spec["size"]
    t = spec["thickness"]
    ax, ay = spec["apex"]
    ux, uy = spec["upper"]
    lx, ly = spec["lower"]
    img = canvas(w, h)
    _limb(img, ux, uy, ax, ay, t, C(spec["lit"]))
    _limb(img, lx, ly, ax, ay, t, C(spec["body"]))
    return img


def render_hp_bar(pct=0.72):
    spec = PARTS["hp_bar"]
    w, h = spec["size"]
    img = canvas(w, h)
    rect(img, 0, 0, w, h, C("INK"))
    inner_w, inner_h = w - 2, h - 2
    rect(img, 1, 1, inner_w, inner_h, C(spec["fill"]) if False else C("PANEL"))
    fw = int(round(inner_w * pct))
    rect(img, 1, 1, fw, inner_h, C(spec["fill"]))
    # 每 10% 一道刻痕
    for i in range(1, 10):
        x = 1 + int(round(inner_w * i / 10.0))
        rect(img, x, 1, 1, inner_h, C(spec["notch"]))
    # 底部 1px 阴影
    rect(img, 1, h - 2, inner_w, spec["bottom_shadow"], C("INK"))
    return img


def build_assets():
    os.makedirs(OUT, exist_ok=True)
    made = []
    for name in ("button_primary", "button_secondary", "button_disabled"):
        for st in ("normal", "hover", "pressed"):
            im = render_button(name, st)
            p = os.path.join(OUT, f"{name}_{st}.png")
            im.save(p)
            made.append(p)
    for name, fn in (("panel", render_panel), ("rune_tile", render_rune_tile),
                     ("arrow_tip", render_arrow_tip), ("hp_bar", render_hp_bar)):
        im = fn()
        p = os.path.join(OUT, f"{name}.png")
        im.save(p)
        made.append(p)
    return made


# ----------------------------------------------------------------------------
# 场景：按钮图 / 样张
# ----------------------------------------------------------------------------

def scale(img, k):
    return img.resize((img.width * k, img.height * k), Image.NEAREST)


def blit(dst, src, x, y):
    dst.alpha_composite(src, (int(x), int(y)))


LABEL_COL = {"button_primary": "GOLD_L", "button_secondary": "GOLD",
             "button_disabled": "GOLD_D"}


def draw_button_scene(dst, name, state, x, y, label, fsz=12, label_col=None, slot=True):
    if slot:
        # 按钮背后垫一个比按钮暗两阶的"槽"（大 1 dw），pressed 下沉就落进槽里
        im0 = render_button(name, state)
        rect(dst, x - 1, y - 1, im0.width + 2, im0.height + 2, C("INK"))
    im = render_button(name, state)
    blit(dst, im, x, y)
    if label:
        w = im.width
        tw = text_w(label, fsz)
        text(dst, x + (w - tw) // 2, y + (im.height - fsz) // 2 + 1, label, label_col or C(LABEL_COL[name]), fsz)


FOUR_STATES = [("button_primary", "normal", "normal"),
               ("button_primary", "hover", "hover"),
               ("button_primary", "pressed", "pressed"),
               ("button_primary", "disabled", "disabled")]

TIERS = [("button_primary", "normal", "主 80×20", "结束回合"),
         ("button_secondary", "normal", "次 60×16", "牌堆"),
         ("button_disabled", "normal", "禁用 60×16", "无能量")]


def _btn_with_label(name, state, label, fsz=12):
    im = render_button(name, state)
    lab_col = "GOLD_L" if state == "hover" else LABEL_COL[name]
    if state == "disabled":
        lab_col = "GOLD_D"
    tw = text_w(label, fsz)
    layer = canvas(im.width, im.height)
    text(layer, (im.width - tw) // 2, (im.height - fsz) // 2 + 1, label, C(lab_col), fsz)
    im.alpha_composite(layer)
    return im


def make_state_sheet(k=2):
    """1x 真实尺寸：第一行四态并排（同一个按钮），第二行主/次/禁用层级。"""
    pad = 8
    gap = 10
    bw, bh = 80, 20
    w = pad * 2 + 4 * bw + 3 * gap
    h = 128
    img = canvas(w, h)
    rect(img, 0, 0, w, h, C("PANEL"))
    text(img, pad, 4, "像素按钮 · 1 设计像素 = 2 屏幕像素", C("GOLD_L"), 12)

    # 第一行：四态并排
    for i, (name, st, cap) in enumerate(FOUR_STATES):
        x = pad + i * (bw + gap)
        text(img, x + (bw - text_w(cap, 12)) // 2, 22, cap, C("GOLD"), 12)
        blit(img, _btn_with_label(name, st, "结束回合"), x, 38)

    # 第二行：层级
    y = 76
    x = pad
    for name, st, cap, lab in TIERS:
        im = _btn_with_label(name, st, lab)
        text(img, x, y, cap, C("GOLD"), 12)
        blit(img, im, x, y + 16)
        x += im.width + gap + 6
    return scale(img, k)


def make_zoom_sheet(k=8):
    """8x：四态竖排，看得到每块像素。"""
    pad = 8
    bw = 80
    w = bw + pad * 2
    h = pad + 4 * (14 + 20 + 10)
    img = canvas(w, h)
    rect(img, 0, 0, w, h, C("PANEL"))
    y = pad
    for name, st, cap in FOUR_STATES:
        text(img, pad, y, cap, C("GOLD"), 12)
        y += 14
        blit(img, _btn_with_label(name, st, "结束回合"), pad, y)
        y += 20 + 10
    return scale(img, k)


CHAIN_SQUARE = "rune_tile"        # 方点串（v4，现用）
CHAIN_SLASH = "rune_tile_slash"   # 斜杠串（候选）
TIP_SOLID = "solid"
TIP_CHEVRON = "chevron"

VARIANTS = [
    ("A", CHAIN_SLASH, TIP_CHEVRON, "斜杠串 + 开口＞"),
    ("B", CHAIN_SLASH, TIP_SOLID, "斜杠串 + 实心三角"),
    ("C", CHAIN_SQUARE, TIP_CHEVRON, "方点串 + 开口＞"),
    ("D", CHAIN_SQUARE, TIP_SOLID, "方点串 + 实心三角（现用）"),
]


def _tip(kind):
    return render_arrow_tip() if kind == TIP_SOLID else render_tip_chevron()


def _arrow_strip(chain, tip_kind, n_tiles, k):
    """返回 (image, 尖端在整条里的 x)，同一水平线、同一长度。"""
    tile = render_rune_tile(chain)
    tip = _tip(tip_kind)
    step = tile.width
    w = n_tiles * step + tip.width + 4
    h = max(tile.height, tip.height) + 4
    img = canvas(w, h)
    y = (h - tile.height) // 2
    for i in range(n_tiles):
        img.alpha_composite(tile, (i * step, y))
    img.alpha_composite(tip, (n_tiles * step + 2, (h - tip.height) // 2))
    return scale(img, k)


def build_arrow_flow_gif():
    """箭头流动 + 1px 抖动预览（GIF，12 帧 @120ms，1x 真实尺寸）。

    流动：瓦片相位每帧前进 2 dw，12 帧正好走完一个周期（24 dw）-> 首尾无缝循环。
    抖动：每片瓦片逐帧 -1/0/+1 dw 的整数偏移（固定种子，可复现）；1 dw = 2 屏幕像素。
    组合 A：斜杠串 + 开口＞尖。不加锥度。
    """
    chain = render_rune_tile(CHAIN_SLASH)
    tip = render_tip_chevron()
    step = chain.width
    W = 13 * step + tip.width + 6
    H = 22
    base_y = 7
    frames = []
    for f in range(12):
        img = canvas(W, H)
        rect(img, 0, 0, W, H, C("INK"))
        shift = (f * 2) % step
        rng = np.random.default_rng(1000 + f * 131)
        x = -shift
        while x < W - tip.width - 2:
            jy = 0
            if rng.random() < 0.45:
                jy = int(rng.integers(-1, 2))     # 只允许 ±1 dw
            img.alpha_composite(chain, (x, base_y + jy))
            x += step
        img.alpha_composite(tip, (W - tip.width - 2, (H - tip.height) // 2))
        frames.append(scale(img, 2).convert("RGB"))
    # 固定调色板（8 色），避免 GIF 逐帧抖色
    pal = Image.new("P", (1, 1))
    flat = []
    for c in PALETTE.values():
        flat += list(c[:3])
    flat += [0] * (768 - len(flat))
    pal.putpalette(flat)
    pframes = [fr.quantize(palette=pal, dither=Image.NONE) for fr in frames]
    return pframes


def _outline(img, col="INK"):
    """给 alpha>0 的形状外面加 1 dw 暗描边（像素下提升清晰度最有效的一招）。"""
    a = np.asarray(img).copy()
    mask = a[..., 3] > 0
    out = a.copy()
    h, w = mask.shape
    for y in range(h):
        for x in range(w):
            if mask[y, x]:
                continue
            if any(0 <= y + dy < h and 0 <= x + dx < w and mask[y + dy, x + dx]
                   for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1))):
                out[y, x] = C(col)
    return Image.fromarray(out, "RGBA")


def _motif(kind, idx=0):
    """返回单个母题的 RGBA（未描边）。"""
    if kind in ("slash_big", "slash_big_no_outline"):
        img = canvas(6, 6)
        rect(img, 1, 4, 1, 1, C("GOLD"))
        rect(img, 2, 3, 1, 1, C("GOLD"))
        rect(img, 3, 2, 1, 1, C("GOLD_L"))
        rect(img, 4, 1, 1, 1, C("GOLD_L"))
        return img
    if kind == "diamond":
        big = idx % 2 == 0
        n = 5 if big else 3
        img = canvas(n, n)
        widths = {5: [1, 3, 5, 3, 1], 3: [1, 3, 1]}[n]
        for y, wd in enumerate(widths):
            rect(img, (n - wd) // 2, y, wd, 1, C("GOLD_L") if big else C("GOLD"))
        return img
    if kind == "square":
        col = "GOLD_L" if idx % 2 == 0 else "GOLD"
        img = canvas(2, 2)
        rect(img, 0, 0, 2, 2, C(col))
        return img
    if kind == "arrow":
        img = canvas(3, 3)
        rect(img, 0, 0, 1, 1, C("GOLD"))
        rect(img, 1, 1, 1, 1, C("GOLD_L"))
        rect(img, 0, 2, 1, 1, C("GOLD"))
        return img
    return canvas(1, 1)


MOTIFS = [
    ("slash_big", 12, "1 大斜杠串（8px 斜杠 / 2px 粗 / 拉间距）"),
    ("diamond", 11, "2 菱形链（大-小交替）"),
    ("square", 8, "3 方块链（4×4 / 亮度交替）"),
    ("arrow", 10, "4 小箭头串（每 10px 一个 >）"),
    ("slash_big_no_outline", 12, "对照：大斜杠串 · 无暗描边"),
]


def _motif_strip(kind, period, n, outlined=True):
    h = 16
    w = period * n + 6
    strip = canvas(w, h)
    for k in range(n):
        m = _motif(kind, k)
        if outlined and kind != "slash_big_no_outline":
            m = _outline(m)
        strip.alpha_composite(m, (3 + k * period, (h - m.height) // 2))
    return strip


def build_link_motifs():
    """五条链路：上排 1x 真实尺寸，下排 8x；尖统一用实心三角（③ 厚度版）。"""
    tip = render_tip_variant("depth")
    pad = 16
    rows1 = []
    rows8 = []
    for kind, period, name in MOTIFS:
        s1 = _motif_strip(kind, period, 14)
        s1c = canvas(s1.width + tip.width + 2, s1.height)
        s1c.alpha_composite(s1, (0, 0))
        s1c.alpha_composite(tip, (s1.width + 1, (s1.height - tip.height) // 2))
        rows1.append(scale(s1c, 2))

        s8 = _motif_strip(kind, period, 4)
        s8c = canvas(s8.width + tip.width + 2, s8.height)
        s8c.alpha_composite(s8, (0, 0))
        s8c.alpha_composite(tip, (s8.width + 1, (s8.height - tip.height) // 2))
        rows8.append(scale(s8c, 8))

    label_w = max(text_w(n, 12) for _, _, n in MOTIFS) + 26
    title = "链路母题对比 · 上排 1x 真实尺寸 / 下排 8x · 尖统一实心三角（③厚度版）· 无锥度"
    W = max(pad * 2 + label_w + max(r.width for r in rows1 + rows8),
            text_w(title, 24) + pad * 2)
    H = pad + 26 + sum(r.height + 12 for r in rows1) + 24 + 24 + sum(r.height + 12 for r in rows8) + pad
    img = Image.new("RGBA", (W, H), C("PANEL"))
    d = ImageDraw.Draw(img)
    d.text((pad, pad), title,
           font=font(24), fill=C("GOLD_L"))
    y = pad + 34
    for (kind, period, name), r in zip(MOTIFS, rows1):
        d.text((pad, y + 4), name, font=font(12), fill=C("GOLD"))
        img.alpha_composite(r, (pad + label_w, y))
        y += r.height + 12
    y += 10
    d.text((pad, y), "8x 放大（同一条的后段：4 节 + 尖）", font=font(12), fill=C("GOLD"))
    y += 24
    for (kind, period, name), r in zip(MOTIFS, rows8):
        tag = name.split(" ")[0]
        d.text((pad, y + r.height // 2 - 10), tag, font=font(24), fill=C("GOLD_L"))
        img.alpha_composite(r, (pad + label_w, y))
        y += r.height + 12
    return img


def build_arrow_tip_three():
    """链路统一斜杠串；尖四个变体。上排 1x（链 + 尖看整体），下排 8x（只看尖）。"""
    chain = render_rune_tile(CHAIN_SLASH)
    variants = [("solid", "① B 原样·实心三角"),
                ("notch", "② 凹口·燕尾背边"),
                ("depth", "③ 厚度·暗描边+亮顶"),
                ("notch_depth", "④ 凹口 + 厚度")]
    n_tiles = 4
    colw = (n_tiles * chain.width + 12) * 2 + 30     # 1x 列宽（屏幕像素）
    pad = 16
    W = pad * 2 + colw * 4
    H = pad + 22 + 34 + 12 + 22 + 200 + pad
    img = Image.new("RGBA", (W, H), C("PANEL"))
    d = ImageDraw.Draw(img)
    d.text((pad, pad - 2), "箭头尖四变体 · 链路统一斜杠串 · 上排 1x / 下排 8x",
           font=font(24), fill=C("GOLD_L"))

    y1 = pad + 24
    for i, (kind, name) in enumerate(variants):
        x = pad + i * colw
        d.text((x + 2, y1), name, font=font(12), fill=C("GOLD"))
        # 1x：链 + 尖
        strip = canvas(n_tiles * chain.width + 14, 16)
        for t in range(n_tiles):
            strip.alpha_composite(chain, (t * chain.width, 2))
        tip = render_tip_variant(kind)
        strip.alpha_composite(tip, (n_tiles * chain.width + 1, 2 + (chain.height - tip.height) // 2))
        big = strip.resize((strip.width * 2, strip.height * 2), Image.NEAREST)
        img.alpha_composite(big, (x, y1 + 18))
        # 8x：只放尖
        tip8 = tip.resize((tip.width * 8, tip.height * 8), Image.NEAREST)
        img.alpha_composite(tip8, (x + 2, y1 + 18 + big.height + 16))
    return img


def build_arrow_variants():
    """2x2：链路(斜杠/方点) × 尖(开口＞/实心三角)，上排 1x、下排 8x。"""
    n1, n8 = 12, 4
    k1, k8 = 2, 8                    # 1x = 屏幕真实尺寸（2px/dw）
    strips1 = [_arrow_strip(c, t, n1, k1) for _, c, t, _ in VARIANTS]
    strips8 = [_arrow_strip(c, t, n8, k8) for _, c, t, _ in VARIANTS]
    label_w = max(120, max(text_w(d, 12) for *_, d in VARIANTS) + 44)
    pad = 16
    w = max(s.width for s in strips1 + strips8) + label_w + pad * 2
    row1 = max(s.height for s in strips1) + 26
    row8 = max(s.height for s in strips8) + 26
    h = pad + 26 + row1 * 4 + 22 + 26 + row8 * 4 + pad
    img = Image.new("RGBA", (w, h), C("PANEL"))
    d = ImageDraw.Draw(img)
    d.text((pad, pad), "箭头 2×2 组合 · 上排 1x 真实尺寸 / 下排 8x 看像素 · 不加锥度",
           font=font(24), fill=C("GOLD_L"))

    y = pad + 32
    for (tag, ch, tk, desc), s in zip(VARIANTS, strips1):
        d.text((pad, y + s.height // 2 - 8), tag, font=font(24), fill=C("GOLD_L"))
        d.text((pad + 30, y + s.height // 2 - 6), desc, font=font(12), fill=C("GOLD"))
        img.alpha_composite(s, (pad + label_w, y))
        y += row1

    y += 22
    d.text((pad, y), "8x（同一条箭头的后段：4 片 + 尖）", font=font(12), fill=C("GOLD"))
    y += 26
    for (tag, ch, tk, desc), s in zip(VARIANTS, strips8):
        d.text((pad, y + s.height // 2 - 10), tag, font=font(24), fill=C("GOLD_L"))
        img.alpha_composite(s, (pad + label_w, y))
        y += row8
    return img


def build_press_ring_frames(k=8):
    """按下扩散环 4 帧横排（动效样板）。每格 36x36 dw，环居中。"""
    spec = PARTS["press_ring"]
    cell = 36
    pad = 6
    title = "press_ring · 4 帧 · 50ms/帧 · 环宽 1dw"
    w = max(pad * 2 + len(spec["frames"]) * (cell + 2), text_w(title, 12) + pad * 2)
    h = pad + 14 + cell + 16
    img = canvas(w, h)
    rect(img, 0, 0, w, h, C("INK"))
    text(img, pad, 4, title, C("GOLD_L"), 12)
    for i, (size, col) in enumerate(zip(spec["frames"], spec["colors"])):
        x0 = pad + i * (cell + 2)
        inner = size - spec["thickness"] * 2
        cx = x0 + (cell - size) // 2
        cy = pad + 14 + (cell - size) // 2
        if inner > 0:
            rect(img, cx, cy, size, spec["thickness"], C(col))
            rect(img, cx, cy + size - spec["thickness"], size, spec["thickness"], C(col))
            rect(img, cx, cy, spec["thickness"], size, C(col))
            rect(img, cx + size - spec["thickness"], cy, spec["thickness"], size, C(col))
        else:
            rect(img, cx, cy, size, size, C(col))
        cap = f"{size * 2}px"
        text(img, x0 + (cell - text_w(cap, 12)) // 2, pad + 14 + cell + 2, cap, C("GOLD"), 12)
    return scale(img, k)


def build_pixel_bg():
    """程序化像素底：INK 打底 + 有序抖动 + 地平线（PANEL 地板）+ 星点。"""
    img = canvas(W_DW, H_DW)
    rect(img, 0, 0, W_DW, H_DW, C("INK"))
    bayer = np.array([[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]])
    xx, yy = np.meshgrid(np.arange(W_DW), np.arange(H_DW))
    grad = np.clip(1.0 - (np.hypot(xx - W_DW * 0.44, yy - H_DW * 0.26) / (W_DW * 0.58)), 0, 1)
    threshold = bayer[yy % 4, xx % 4] / 16.0
    on = (grad * 0.55 > threshold * 0.55) & (yy < 300)
    arr = np.asarray(img).copy()
    arr[..., :3] = np.where(on[..., None], np.array(C("PANEL")[:3]), arr[..., :3])
    img = Image.fromarray(arr, "RGBA")

    # 地板：地平线以下 PANEL + 2x2 抖动
    floor_y = 300
    rect(img, 0, floor_y, W_DW, H_DW - floor_y, C("INK"))
    for y in range(floor_y, H_DW):
        for x in range(W_DW):
            if (x // 2 + y // 2) % 2 == 0:
                put(img, x, y, C("PANEL"))
    rect(img, 0, floor_y, W_DW, 1, C("PANEL"))

    # 星点
    rng = np.random.default_rng(11)
    for _ in range(150):
        x = int(rng.integers(2, W_DW - 2))
        y = int(rng.integers(2, 288))
        put(img, x, y, C("GOLD_D") if rng.random() < 0.72 else C("GOLD"))
    return img


def build_mockup():
    img = build_pixel_bg()

    # 面板（标题带 + 2px 分隔线 + 4x4 装饰方块）
    panel = render_panel()
    blit(img, panel, 18, 12)
    text(img, 32, 16, "战斗状态", C("GOLD_L"), 12)
    stats = [("能量", "3/3"), ("牌堆", "5"), ("弃牌", "0"), ("遗物", "2"), ("回合", "1")]
    y = 44
    for k, (lab, val) in enumerate(stats):
        text(img, 24, y, lab, C("GOLD"), 12)
        vw = text_w(val, 12)
        text(img, 18 + 170 - 6 - vw, y, val, C("GOLD_L"), 12)
        if k == 0:
            for i in range(3):
                rect(img, 64 + i * 6, y + 3, 2, 2, C("GOLD_L"))
        y += 16

    # 底部 HUD 条
    rect(img, 0, 279, W_DW, 1, C("INK"))
    rect(img, 0, 280, W_DW, 1, C("GOLD_D"))
    rect(img, 0, 281, W_DW, H_DW - 281, C("PANEL"))

    # 血条
    text(img, 18, 290, "生命", C("GOLD"), 12)
    nb = "72/100"
    text(img, 18 + 120 - text_w(nb, 12), 290, nb, C("GOLD_L"), 12)
    blit(img, render_hp_bar(0.72), 18, 306)

    # 按钮：次 normal / 主 hover / 主 pressed / 禁用（四态各出现一次）
    draw_button_scene(img, "button_secondary", "normal", 250, 300, "牌堆")
    draw_button_scene(img, "button_primary", "hover", 320, 296, "结束回合")
    draw_button_scene(img, "button_primary", "pressed", 410, 296, "确认")
    draw_button_scene(img, "button_disabled", "normal", 500, 300, "无能量")

    # 箭头：v4 原样（方点串，不加锥度）
    tile = render_rune_tile()
    ty = 246
    x = 40
    for i in range(16):
        blit(img, tile, x, ty)
        x += 24
    tip = render_arrow_tip()
    blit(img, tip, x, ty + 4 - tip.height // 2)
    return img


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--check", action="store_true")
    args = ap.parse_args()

    os.makedirs(DRAFT, exist_ok=True)
    os.makedirs(OUT, exist_ok=True)

    if not args.check:
        made = build_assets()
        print(f"部件 {len(made)} 个 -> {OUT}")

        sheet1 = make_state_sheet(2)
        sheet1.convert("RGB").save(os.path.join(DRAFT, "pixel_button_1x.png"))
        sheetz = make_zoom_sheet(8)
        sheetz.convert("RGB").save(os.path.join(DRAFT, "pixel_button_zoom.png"))
        print("按钮图:", sheet1.size, "zoom:", sheetz.size)

        for tag, builder, fname in (("箭头组合", build_arrow_variants, "arrow_variants.png"),
                                    ("尖端三变体", build_arrow_tip_three, "arrow_tip_three.png"),
                                    ("链路母题", build_link_motifs, "link_motifs.png")):
            im = builder()
            im.convert("RGB").save(os.path.join(DRAFT, fname))
            print(f"{tag}:", im.size)

        gif = build_arrow_flow_gif()
        gif[0].save(os.path.join(DRAFT, "arrow_flow_preview.gif"), save_all=True,
                    append_images=gif[1:], duration=120, loop=0, disposal=2)
        print("流动+抖动 GIF:", gif[0].size, len(gif), "帧")

        ring = build_press_ring_frames(8)
        ring.convert("RGB").save(os.path.join(DRAFT, "pixel_press_ring_4frames.png"))
        print("扩散环帧图:", ring.size)

        mock = build_mockup()
        big = scale(mock, SCALE).convert("RGB")
        big.save(os.path.join(DRAFT, "pixel_mockup_v7_1152x648.png"))
        print("样张 v7:", big.size)

    check()


# ----------------------------------------------------------------------------
# 自检：无抗锯齿 / 调色板 / 接缝 / 网格
# ----------------------------------------------------------------------------

def check():
    pal = {tuple(v[:3]) for v in PALETTE.values()}
    bad = 0
    print("=== 无抗锯齿 / 调色板 ===")
    for p in sorted(glob.glob(os.path.join(OUT, "*.png"))):
        im = Image.open(p).convert("RGBA")
        a = np.asarray(im)
        alphas = np.unique(a[..., 3])
        cols = {tuple(c) for c in a[..., :3][a[..., 3] > 0]}
        extra = cols - pal
        ok = set(alphas.tolist()) <= {0, 255} and not extra
        print(f"{os.path.basename(p):26s} {im.size} alpha={sorted(alphas.tolist())} "
              f"色数={len(cols)} {'OK' if ok else '!! ' + str(list(extra)[:3])}")
        if not ok:
            bad += 1

    print("\n=== 瓦片横向平铺 4 次（接缝）===")
    t = np.asarray(Image.open(os.path.join(OUT, "rune_tile.png")).convert("RGBA"))
    tiled = np.tile(t, (1, 4, 1))
    diffs = [float(np.abs(tiled[:, w * k - 1].astype(int) - tiled[:, w * k].astype(int)).max())
             for w in (t.shape[1],) for k in (1, 2, 3)]
    print(f"接缝相邻列差={diffs} 首列alpha={t[:, 0, 3].max()} 末列alpha={t[:, -1, 3].max()}")

    print("\n=== 2px 网格（1 dw = 2 屏幕像素）===")
    mock_path = os.path.join(DRAFT, "pixel_mockup_v7_1152x648.png")
    if os.path.isfile(mock_path):
        a = np.asarray(Image.open(mock_path).convert("RGB")).astype(int)
        # 每个 2x2 块内颜色必须一致（否则说明有半像素/插值）
        h2, w2 = a.shape[0] // 2, a.shape[1] // 2
        blocks = a[: h2 * 2, : w2 * 2].reshape(h2, 2, w2, 2, 3)
        uniform = (blocks == blocks[:, :1, :, :1, :]).all()
        print(f"样张 1152x648，2x2 块内同色: {uniform}（True = 没有插值/半像素）")
        if not uniform:
            bad += 1
    return bad


if __name__ == "__main__":
    sys.exit(main() or 0)
