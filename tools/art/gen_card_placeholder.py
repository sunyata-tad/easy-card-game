# -*- coding: utf-8 -*-
"""卡面占位素材生成器 —— 卡框 / 立绘占位 / 卡背。

设计像素（dw）：1 dw = 2 屏幕 px。所有素材按 dw 尺寸存，游戏里 2 倍最近邻放大。
尺寸表在 assets/cards/presets/layout.json，稀有度参数在 frames.json，
立绘参数在 card_art.json（参数是唯一口径，改参数重跑即出图，不要手改 PNG）。

用法：
    python tools/art/gen_card_placeholder.py            # 全部重出 + 自检
    python tools/art/gen_card_placeholder.py --preview  # 另外出预览图
    python tools/art/gen_card_placeholder.py --list     # 看会生成什么

自检（每张出完都跑，失败即 exit 1）：
    1. 尺寸 == dw 尺寸
    2. alpha 只有 0 / 255（无抗锯齿；半透明像素 = 有 AA）
    3. 实际颜色数 <= 32（索引色预算）
说明：图按 dw 存，任意整数 dw 坐标在屏幕上必然落在偶数像素，
所以「2px 网格」由「所有坐标是整数 dw」保证，这里不再逐像素反推。

不做抗锯齿：只用 PIL 的 rectangle（无 AA），不画椭圆/斜线。
"""

import io
import json
import os
import random
import sys
import zlib

from PIL import Image, ImageDraw

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
PROJECT = os.path.dirname(os.path.dirname(HERE))          # tools/art -> 项目根
PRESETS = os.path.join(PROJECT, "assets", "cards", "presets")
OUT = os.path.join(PROJECT, "assets", "cards")
CARDS_DIR = os.path.join(PROJECT, "data", "cards")
PALETTE = os.path.join(PROJECT, "assets", "pixel", "ui_kit", "palette.json")
PREVIEW = os.path.join(PROJECT, "assets", "draft", "cards_v3_sheet.png")

MAX_COLORS = 32

# 3x5 点阵数字（卡序用），1 = 亮
DIGITS = {
    "0": ("111", "101", "101", "101", "111"),
    "1": ("010", "110", "010", "010", "111"),
    "2": ("111", "001", "111", "100", "111"),
    "3": ("111", "001", "111", "001", "111"),
    "4": ("101", "101", "111", "001", "001"),
    "5": ("111", "100", "111", "001", "111"),
    "6": ("111", "100", "111", "101", "111"),
    "7": ("111", "001", "001", "001", "001"),
    "8": ("111", "101", "111", "101", "111"),
    "9": ("111", "101", "111", "001", "111"),
}


class PresetError(Exception):
    pass


def load_json(path):
    if not os.path.isfile(path):
        raise PresetError("找不到 preset：%s" % path)
    with io.open(path, "r", encoding="utf-8-sig") as f:
        return json.load(f)


def clamp(v):
    return 0 if v < 0 else (255 if v > 255 else int(v))


def mix(c1, c2, t):
    """c1 往 c2 靠 t（0..1），返回整数 RGB。"""
    return tuple(clamp(a + (b - a) * t) for a, b in zip(c1, c2))


def ensure_dir(path):
    if not os.path.isdir(path):
        os.makedirs(path)


def new_image(size):
    return Image.new("RGBA", (int(size[0]), int(size[1])), (0, 0, 0, 0))


def rect(d, x0, y0, x1, y1, color):
    """闭区间整数矩形。所有入参强制 int —— 半像素不可能出现。"""
    d.rectangle([int(x0), int(y0), int(x1), int(y1)], fill=color)


def ring(d, x0, y0, x1, y1, color, t=1):
    """厚 t 的边框（由 t 条矩形拼，不画斜线）。"""
    for i in range(int(t)):
        d.rectangle([int(x0) + i, int(y0) + i, int(x1) - i, int(y1) - i], outline=color)


# ---------------------------------------------------------------- 卡框
def gen_frame(rarity, cfg, size):
    """v2：1dw 暖金外框 + 顶部受光/底部背光各 1dw + 一条稀有度窄色带 + 1dw 暗分隔线。

    不画卡身：卡身由 scenes/Card.tscn 的 StyleBoxFlat 提供 —— FrameArt 在立绘/文字之上，
    PNG 里画不透明卡身会把立绘盖掉。preset 的 body 字段是「卡身应当是什么色」的口径，
    与 Card.tscn 的 card_base.bg_color 必须一致。
    """
    w, h = int(size[0]), int(size[1])
    img = new_image(size)
    d = ImageDraw.Draw(img)
    gold = tuple(PALETTE_COLORS[cfg["border_color"]])
    light = tuple(PALETTE_COLORS[cfg["top_light_color"]])
    dark = tuple(PALETTE_COLORS[cfg["bottom_dark_color"]])
    sep = tuple(PALETTE_COLORS[cfg["separator_color"]])
    base = tuple(cfg["rarity_colors"][rarity])

    # 外框：只在最外一圈，1dw 暖金细线
    ring(d, 0, 0, w - 1, h - 1, gold + (255,), cfg["border_dw"])
    # 顶部受光 1dw / 底部背光 1dw（不做整圈亮边）
    rect(d, 1, 1, w - 2, 1, light + (255,))
    rect(d, 1, h - 2, w - 2, h - 2, dark + (255,))
    # 稀有度：一条 1dw 窄色带（压在受光线下面）
    rect(d, 1, 2, w - 2, 2, base + (255,))
    # 立绘区 / 文字区之间的 1dw 暗分隔线
    y = int(cfg["separator_row"])
    rect(d, 1, y, w - 2, y, sep + (255,))
    # 角饰：只有 rare / epic，四角各 2x2
    if rarity in cfg["corner_dot_rarities"]:
        n = int(cfg["corner_dot_dw"])
        for (cx, cy) in ((1, 1), (w - 1 - n, 1), (1, h - 1 - n), (w - 1 - n, h - 1 - n)):
            rect(d, cx, cy, cx + n - 1, cy + n - 1, base + (255,))
    return img


# ---------------------------------------------------------------- 立绘占位
def draw_number(d, text, x_right, y_top, scale, color, gap):
    """右对齐画卡序数字。x_right 是最后一列的 x。"""
    glyphs = [DIGITS[ch] for ch in text]
    total = len(glyphs) * 3 * scale + (len(glyphs) - 1) * gap
    x = x_right - total + 1
    for g in glyphs:
        for ry, row in enumerate(g):
            for rx, ch in enumerate(row):
                if ch == "1":
                    rect(d, x + rx * scale, y_top + ry * scale,
                         x + rx * scale + scale - 1, y_top + ry * scale + scale - 1, color)
        x += 3 * scale + gap


def gen_card_art(card, index, colors, size, digit_scale, digit_margin, shapes_min, shapes_max):
    w, h = int(size[0]), int(size[1])
    img = new_image(size)
    d = ImageDraw.Draw(img)
    base = tuple(colors.get(card["rarity"], colors["basic"]))
    ink = tuple(PALETTE_COLORS["INK"])

    bg = mix(base, ink, 0.86)
    mid = mix(base, ink, 0.45)
    light = mix(base, (255, 255, 255), 0.55)

    rect(d, 0, 0, w - 1, h - 1, bg + (255,))

    rng = random.Random(zlib.crc32(card["id"].encode("utf-8")))
    n = rng.randint(shapes_min, shapes_max)
    bands = [(3, 10), (12, 19), (21, 30)]
    rng.shuffle(bands)
    for i in range(n):
        y0, y1 = bands[i]
        bh = rng.choice([2, 3, 4])
        bh = min(bh, y1 - y0 + 1)
        y1 = y0 + bh - 1
        x0 = rng.randrange(3, 18)
        x1 = min(w - 4, x0 + rng.randrange(18, 52))
        color = light if i == 0 else mid
        rect(d, x0, y0, x1, y1, color + (255,))
        # 硬边高光：只加 1dw 短线，不加渐变
        if rng.random() < 0.6:
            rect(d, x0, y0, min(x1, x0 + rng.randrange(6, 16)), y0, mix(color, (255, 255, 255), 0.5) + (255,))

    draw_number(d, str(index), w - 1 - digit_margin, h - 1 - digit_margin - 5 * digit_scale + 1,
                digit_scale, light + (255,), 1)
    return img


# ---------------------------------------------------------------- 卡背
def gen_back(size, cfg):
    """卡背：整张不透明（它是独立图，不叠在内容上），沿用 v2 的细金边风格。"""
    w, h = int(size[0]), int(size[1])
    img = new_image(size)
    d = ImageDraw.Draw(img)
    ink = tuple(PALETTE_COLORS["INK"])
    gold_d = tuple(PALETTE_COLORS[cfg["border_color"]])
    gold = tuple(PALETTE_COLORS["GOLD"])
    face = tuple(PALETTE_COLORS["FACE"])

    rect(d, 0, 0, w - 1, h - 1, ink + (255,))
    ring(d, 0, 0, w - 1, h - 1, gold_d + (255,), cfg["border_dw"])
    rect(d, 1, 1, w - 2, 1, face + (255,))
    # 中央方钻：3 层方块，硬边
    cx, cy = w // 2, h // 2
    for r, col in ((13, face), (9, gold_d), (5, gold)):
        rect(d, cx - r, cy - r, cx + r, cy + r, col + (255,))
        rect(d, cx - r + 1, cy - r + 1, cx + r - 1, cy + r - 1, ink + (255,))
    rect(d, cx - 5, cy - 5, cx + 5, cy + 5, gold + (255,))
    # 四角 2x2 金点
    for (px, py) in ((2, 2), (w - 4, 2), (2, h - 4), (w - 4, h - 4)):
        rect(d, px, py, px + 1, py + 1, gold_d + (255,))
    return img


# ---------------------------------------------------------------- 自检
def check(img, name, expect_size):
    errs = []
    if img.size != (int(expect_size[0]), int(expect_size[1])):
        errs.append("尺寸 %s != %s" % (img.size, tuple(expect_size)))
    arr = np.array(img)
    alphas = np.unique(arr[:, :, 3])
    opaque = arr[arr[:, :, 3] > 0][:, :3]
    colors = np.unique(opaque, axis=0) if len(opaque) else np.zeros((0, 3), dtype=opaque.dtype)
    bad_alpha = [int(v) for v in alphas if int(v) not in (0, 255)]
    if bad_alpha:
        errs.append("alpha 有半透明值 %s（= 抗锯齿）" % bad_alpha[:5])
    if len(colors) > MAX_COLORS:
        errs.append("颜色数 %d > %d" % (len(colors), MAX_COLORS))
    if errs:
        print("[FAIL] %s: %s" % (name, "；".join(errs)))
    return errs, len(colors)


def save(img, path):
    ensure_dir(os.path.dirname(path))
    img.save(path, "PNG", optimize=True)


def load_cards(cfg):
    skip = set(cfg.get("exclude_files", []))
    cards = []
    for fn in sorted(os.listdir(CARDS_DIR)):
        if not fn.endswith(".json") or fn in skip:
            continue
        d = load_json(os.path.join(CARDS_DIR, fn))
        if not d.get("id"):
            continue
        cards.append({"id": d["id"], "rarity": d.get("rarity", "common"), "file": fn})
    return cards


def build_preview(frames, arts, layout, fcfg):
    """预览：上排 5 个卡框（垫卡身色 + 叠一张立绘，1:1 屏幕尺寸），下排 17 张立绘 2 倍。
    底色用战斗前壁实测色 (17,16,23)，这样能直接判断「卡身比背景亮 1 阶」够不够读。"""
    fw, fh = layout["frame"]
    aw, ah = layout["art"]
    wall = (17, 16, 23, 255)
    body = tuple(PALETTE_COLORS[fcfg["body"]]) + (255,)
    scale = 2
    mocks = []
    for rarity, fimg in frames:
        m = Image.new("RGBA", (fw * 2, fh * 2), body)
        art = next((a for a in arts if a[1] == rarity), None)
        if art is not None:
            m.alpha_composite(art[0].resize((aw * 2, ah * 2), Image.NEAREST), (2 * 2, 2 * 2))
        m.alpha_composite(fimg.resize((fw * 2, fh * 2), Image.NEAREST), (0, 0))
        mocks.append((rarity, m))

    pad = 8
    row1_h = mocks[0][1].height
    cols = len(mocks)                       # 一排放满 5 个稀有度，别让第二排压到立绘网格
    rows_w = cols * (mocks[0][1].width + pad) + pad

    tile_w, tile_h = aw * scale, ah * scale
    per_row = 4
    grid_w = per_row * (tile_w + pad) + pad
    grid_rows = (len(arts) + per_row - 1) // per_row
    total_w = max(rows_w, grid_w)
    total_h = pad + row1_h + pad + grid_rows * (tile_h + pad) + pad

    sheet = Image.new("RGBA", (total_w, total_h), wall)
    for i, (rarity, m) in enumerate(mocks):
        x = pad + (i % cols) * (m.width + pad)
        y = pad + (i // cols) * (m.height + pad)
        sheet.alpha_composite(m, (x, y))
    y0 = pad + row1_h + pad
    for i, (_img, _rarity, name) in enumerate(arts):
        x = pad + (i % per_row) * (tile_w + pad)
        y = y0 + (i // per_row) * (tile_h + pad)
        sheet.alpha_composite(_img.resize((tile_w, tile_h), Image.NEAREST), (x, y))
    save(sheet, PREVIEW)
    print("[preview] %s  %dx%d" % (PREVIEW, sheet.width, sheet.height))


def main(argv):
    global PALETTE_COLORS
    PALETTE_COLORS = {k: tuple(int(c) for c in v[:3])
                      for k, v in load_json(PALETTE)["colors"].items()}
    for need in ("INK", "GOLD_D", "GOLD", "FACE"):
        if need not in PALETTE_COLORS:
            print("[FAIL] palette.json 缺色 %s" % need)
            return 1
    layout = load_json(os.path.join(PRESETS, "layout.json"))
    fcfg = load_json(os.path.join(PRESETS, "frames.json"))
    acfg = load_json(os.path.join(PRESETS, "card_art.json"))

    if "--list" in argv:
        print("layout.json / frames.json / card_art.json ->", OUT)
        for c in load_cards(acfg):
            print("  card_%s_art.png  (%s)" % (c["id"], c["rarity"]))
        return 0

    cards = load_cards(acfg)
    if not cards:
        print("[FAIL] data/cards 里没读到卡（排除项写错了？）")
        return 1

    failed = 0
    report = []

    frames = []
    for rarity in fcfg["rarity_colors"]:
        img = gen_frame(rarity, fcfg, fcfg["size"])
        errs, ncol = check(img, "frame_%s.png" % rarity, fcfg["size"])
        path = os.path.join(OUT, "frame_%s.png" % rarity)
        if errs:
            failed += 1
        else:
            save(img, path)
            report.append("OK  frame_%s.png  %dx%d  colors=%d" % (rarity, img.width, img.height, ncol))
        frames.append((rarity, img))

    arts = []
    for i, card in enumerate(cards, start=1):
        img = gen_card_art(card, i, acfg["rarity_colors"], acfg["size"],
                           acfg["digit_scale"], acfg["digit_margin"],
                           acfg["shapes"][0], acfg["shapes"][1])
        name = "card_%s_art.png" % card["id"]
        errs, ncol = check(img, name, acfg["size"])
        if errs:
            failed += 1
        else:
            save(img, os.path.join(OUT, name))
            report.append("OK  %-28s %dx%d  colors=%d  rarity=%s  #%d"
                          % (name, img.width, img.height, ncol, card["rarity"], i))
        arts.append((img, card["rarity"], name))

    back = gen_back(layout["back"], fcfg)
    errs, ncol = check(back, "card_back.png", layout["back"])
    if errs:
        failed += 1
    else:
        save(back, os.path.join(OUT, "card_back.png"))
        report.append("OK  card_back.png  %dx%d  colors=%d" % (back.width, back.height, ncol))

    for line in report:
        print(line)
    print("[gen] %d 个文件，%d 失败 -> %s" % (len(report), failed, OUT))
    if "--preview" in argv and not failed:
        build_preview(frames, arts, layout, fcfg)
    return 1 if failed else 0


if __name__ == "__main__":
    PALETTE_COLORS = {}
    sys.exit(main(sys.argv[1:]))
