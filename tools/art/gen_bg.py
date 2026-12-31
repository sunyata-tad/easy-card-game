#!/usr/bin/env python3
"""像素战斗场景生成器 = 固定骨架(SKELETON) + 可换皮(preset)。

设计约束（改之前先读一遍）：
  * 骨架是代码常量，不是参数。preset 里出现 ground / side / segment / corner 之类
    的字段会直接报错 —— 这是"骨架一行都不许动"的机械保证。
  * 皮只允许三处不同：背景色带(bands) + 剪影形状(shapes) + 光斑位置(light)。
    preset 里就只有这三个列表，别的一概不接受。
  * 一个场景最多 4 色；光向固定左上（light 里的光源必须在左上象限，校验会查）。
  * 画布 576x324 = 1152x648 / 2，游戏里最近邻放大 2x，所以背景 1px = UI 2px 网格。
    本文里所有像素值都是 canvas px；1 canvas px = 2 屏幕 px。
  * 硬边、不画纹理；光晕/雾/雪一律用有序抖动（Bayer），不做渐变。

骨架（永远不变）：
  1. 地面受光边：2px 亮边横贯画面下部，分段（每段约 120px，段间 2px 暗缝）
  2. 两侧收边：左右各 48px 暗色竖带
  3. 四角压暗：四角抖动压暗，左下/右下更重（保 UI 可读）
  4. 光向固定左上：右收边内沿 1px 受光，其余暗面朝右下
  5. 多友方：受光边分段 = 站位槽，1~4 个友方各有落点，不需要排布算法

链路：assets/bg/presets/<name>.json -> assets/bg/battle_<name>_px.png

用法：
    python tools/art/gen_bg.py                  # 三张皮：生成 + 自检 + 骨架图
    python tools/art/gen_bg.py --check          # 只自检
    python tools/art/gen_bg.py --only stone --preview
    python tools/art/gen_bg.py --skeleton       # 只打印骨架常量
    python tools/art/gen_bg.py --list
"""
from __future__ import annotations

import argparse
import glob
import hashlib
import json
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
PROJECT = os.path.abspath(os.path.join(HERE, "..", ".."))
PRESET_DIR = os.path.join(PROJECT, "assets", "bg", "presets")
PALETTE_PATH = os.path.join(PROJECT, "assets", "pixel", "ui_kit", "palette.json")
OUT_DIR = os.path.join(PROJECT, "assets", "bg")
DRAFT_DIR = os.path.join(PROJECT, "assets", "draft")
FONT_PATH = os.path.join(PROJECT, "assets", "fonts", "zpix.ttf")

CANVAS = (576, 324)
SCREEN = (1152, 648)
MAX_COLORS = 4

# 地面 = DNF 式条带地面（belt-scroll），三张皮共用同一套：
#   * 一条横长的带子：上边界是分界线（线以上是远景），下边界是受光台沿（2px）
#   * 带内 4 条横向色带（极低对比、抖动过渡）+ 几条横向石缝（1px）
#   * 角色只有 (x, 带内 y) 两个自由度；不做透视、不做深度缩放
#   * 前后感来自「脚底 y 的高低」+「脚下影子」，不来自大小
GROUND = "belt"

# ---------------------------------------------------------------- 骨架（不可调）
# 这里的数字是"通用性"的实体：皮的 preset 碰不到它们。
#
# LAYOUT 是"受光边落在角色脚底"的那份坐标，来源是实测：
#   tools/art/slot_probe.tscn 跑真战斗 -> ActorSlot global_rect = (136,189) 60x80
#   -> 脚底 bottom = 189+80 = 269 屏幕 px（敌人槽同高度 269）
# 改 UI 布局后重跑一次探针，把新数字填回这里，再重跑生成器；
# battle_bg.gd 会在运行时拿角色槽实测值跟这里对账，差 >2px 就 push_warning。
LAYOUT = {
    "screen": (1152, 648),
    "slot_feet_screen": 269,   # 角色槽脚底（屏幕 px）
}

# 带子高度按角色槽坐标算：脚底（LAYOUT）上下各留 belt_half，角色可以在带内上下走
_FEET = LAYOUT["slot_feet_screen"] // 2          # 134（canvas）= 屏幕 268..271
SKELETON = {
    "feet_y": _FEET,                 # 默认站位脚底（canvas）；脚必须落在 [belt_top, belt_bottom]
    "belt_half": 36,                 # 带子上下各 36 canvas px -> 带高 72（144 屏幕 px）
    "belt_top": _FEET - 36,          # 98：分界线（线以上是远景/剪影）
    "belt_bottom": _FEET + 36,       # 170：台沿（受光边第一行）
    "line_px": 2,                    # 台沿受光亮边厚度（ramp[3]）
    "band_split": [16, 40, 58],      # 带内 4 条色带的交界（相对 belt_top 的 canvas px）
    "band_dither": [0.60, 0.40, 0.20, 0.0],   # 每条带里 ramp[2] 的抖动覆盖率（越靠前越暗）
    "strata_step": 28,               # 横向石缝间距（1px，暗 1 阶）
    "strata_from": 14,               # 第一条石缝相对 belt_top 的偏移
    "side_w": 48,                    # 左右收边宽度（48 canvas px = 96 屏幕 px）
    # 收边由外向内 3 阶渐暗（不是纯黑一刀切）：(到该 x 的宽度, ramp[0] 压盖覆盖率)
    "side_steps": [[10, 1.0], [30, 0.5], [48, 0.25]],
    "side_feather": 8,               # 内沿再往场景里羽化 8px（抖动压暗，不是模糊）
    "corner_bottom": (190, 0.95),    # (半径, 强度) 左下 / 右下
    "corner_top": (110, 0.55),       # (半径, 强度) 左上 / 右上
    # 角色影子（属于角色图，不属于背景；写在这里当"唯一口径"）
    "front_bands": [44, 92],        # 台沿以下前壁的三条横带分界（相对台沿下沿的 canvas px）
    "front_seam_step": 28,          # 前壁竖向石缝间距（1px，只画到画面底）
    "front_bottom_vig": 60,         # 前壁底部暗角高度（越靠底越暗）
    "shadow_h_dw": 1,               # 影子高 = 1 dw = 屏幕 2px（与 UI 的 ActorSlot/Shadow 同口径，见 C-18）
    "shadow_w_ratio": 0.70,          # 影子宽 = 角色宽 x 0.7
}

# 骨架自检用的灰度调色（只给 bg_skeleton.png 的示意图）
# 第 5 档是"还没上皮"的底色：骨架自己不会写这个下标，所以底色和收边分得开。
GRAY = [(16, 16, 20), (84, 84, 94), (150, 150, 160), (248, 248, 242), (38, 38, 46)]
BASE_INDEX = 4

# ---------------------------------------------------------------- preset 白名单
TOP_KEYS = {"name", "_comment", "size", "seed", "ramp", "bands", "shapes", "light"}
SECTION_KINDS = {
    "bands": {"strata", "rects"},          # 背景色带
    "shapes": {"trunk", "slope", "fog", "rects"},   # 剪影形状
    "light": {"pool", "beam"},             # 光斑位置
}
LAYER_KEYS = {
    "strata": {"kind", "seams", "colors"},
    "rects": {"kind", "color", "rects", "density"},
    "trunk": {"kind", "color", "x", "w_top", "y_top", "w_base", "flare", "lean", "rim"},
    "slope": {"kind", "color", "y0", "y1", "amp", "step", "quant", "fill", "density"},
    "fog": {"kind", "color", "y0", "y1", "density", "wobble", "power"},
    "pool": {"kind", "color", "cx", "cy", "rx", "ry", "power", "density", "wobble", "wobble_cells"},
    "beam": {"kind", "color", "ax", "ay", "bx", "by", "w0", "w1", "density", "power"},
}
SEAM_KEYS = {"y", "amp", "step", "quant"}

KIND_DOC = {
    "strata": "背景色带：seams 是接缝线(y 比例 + 抖动 amp/step/quant 像素)，colors 比 seams 多一个",
    "rects": "平涂/抖动矩形 [[x,y,w,h],...]（canvas 像素），density<1 = 抖动填充",
    "trunk": "树干/柱子剪影：x 轴心(比例)，y_top 顶边(比例)，w_top/w_base 宽度，flare 近地外扩，rim 左侧受光边",
    "slope": "坡/雪坡剪影：从 (x=0,y0) 到 (x=w,y1) 的锯齿线，fill=below/above 填哪边，density<1 = 抖动",
    "fog": "雾带：y0~y1 比例之间按三角分布抖动，density 峰值覆盖率",
    "pool": "光斑：椭圆抖动，cx/cy/rx/ry 比例，density 中心覆盖率",
    "beam": "光柱：从 (ax,ay) 到 (bx,by) 的斜向平行四边形，w0/w1 两端半宽(比例)",
}


class PresetError(Exception):
    pass


def load_json(path):
    with open(path, encoding="utf-8-sig") as f:
        return json.load(f)


PALETTE = {k: tuple(int(c) for c in v[:3])
           for k, v in load_json(PALETTE_PATH)["colors"].items()}


# ---------------------------------------------------------------- 校验
def _keys(d, allowed, where):
    if not isinstance(d, dict):
        raise PresetError(f"{where} 必须是对象")
    extra = {k for k in set(d) - allowed if not k.startswith("_")}
    if extra:
        raise PresetError(f"{where} 里有白名单外的字段: {sorted(extra)}")


def validate(spec):
    _keys(spec, TOP_KEYS, "顶层")
    for k in ("name", "size", "seed", "ramp", "bands", "shapes", "light"):
        if k not in spec:
            raise PresetError(f"缺字段 {k}  ——皮只允许 bands / shapes / light 三处不同")
    if tuple(spec["size"]) != CANVAS:
        raise PresetError(f"size 必须是 {CANVAS}（1152x648 的 2 倍关系，别改），实际 {tuple(spec['size'])}")

    ramp = spec["ramp"]
    if len(ramp) != MAX_COLORS:
        raise PresetError(f"ramp 必须正好 {MAX_COLORS} 色（骨架要用满 4 档），实际 {len(ramp)}")
    for n in ramp:
        if n not in PALETTE:
            raise PresetError(f"ramp 里的 {n} 不在 palette.json")

    for section, kinds in SECTION_KINDS.items():
        if not isinstance(spec[section], list):
            raise PresetError(f"{section} 必须是列表")
        for layer in spec[section]:
            kind = layer.get("kind")
            if kind not in kinds:
                raise PresetError(f"{section} 里不允许 {kind}（可选 {sorted(kinds)}）")
            _keys(layer, LAYER_KEYS[kind], f"{section}[{kind}]")
            if kind == "strata":
                if len(layer["colors"]) != len(layer["seams"]) + 1:
                    raise PresetError("strata.colors 必须比 seams 多一个")
                for s in layer["seams"]:
                    _keys(s, SEAM_KEYS, "strata.seam")
                if [s["y"] for s in layer["seams"]] != sorted(s["y"] for s in layer["seams"]):
                    raise PresetError("strata.seams 必须从上到下（y 递增）")
                for n in layer["colors"]:
                    if n not in ramp:
                        raise PresetError(f"strata 用了 ramp 外的颜色 {n}")
                continue
            if kind == "slope" and layer.get("fill", "below") not in ("below", "above"):
                raise PresetError("slope.fill 只允许 below / above")
            if layer["color"] not in ramp:
                raise PresetError(f"{section}[{kind}] 用了 ramp 外的颜色 {layer['color']}")
            if kind == "trunk" and layer.get("rim") and layer["rim"] not in ramp:
                raise PresetError("trunk.rim 用了 ramp 外的颜色")

    # 规则 4：光向固定左上。光斑中心 / 光柱起点必须在左上象限，光柱只能往右下走。
    for L in spec["light"]:
        if L["kind"] == "pool":
            if L["cx"] > 0.45 or L["cy"] > 0.45:
                raise PresetError(f"pool 中心 ({L['cx']},{L['cy']}) 不在左上象限：光向固定左上")
        elif L["kind"] == "beam":
            if L["ax"] > 0.45 or L["ay"] > 0.45:
                raise PresetError("beam 起点不在左上象限：光向固定左上")
            if L["bx"] <= L["ax"] or L["by"] <= L["ay"]:
                raise PresetError("beam 必须朝右下打（bx>ax 且 by>ay）")

    # 骨架字段混进 preset = 报错（这就是"骨架不许动"的保证）
    for bad in ("ground", "side", "side_w", "segment", "slot", "corner", "skeleton"):
        if bad in spec:
            raise PresetError(f"{bad} 是骨架常量，皮不许改（见 tools/art/gen_bg.py 的 SKELETON）")


# ---------------------------------------------------------------- 抖动
def bayer(order=8):
    m = np.array([[0]], dtype=np.int64)
    while m.shape[0] < order:
        m = np.block([[4 * m, 4 * m + 2], [4 * m + 3, 4 * m + 1]])
    return (m + 0.5) / (order * order)


def bayer_field(h, w, order=8):
    b = bayer(order)
    return b[np.arange(h)[:, None] % order, np.arange(w)[None, :] % order]


def value_noise(h, w, cells_x, cells_y, rng):
    """整数格点值 + smoothstep 双线性（只调制抖动覆盖率，输出仍是硬边）。"""
    g = rng.random((cells_y + 1, cells_x + 1))
    ys = np.linspace(0.0, cells_y, h, endpoint=False)
    xs = np.linspace(0.0, cells_x, w, endpoint=False)
    y0, x0 = np.floor(ys).astype(int), np.floor(xs).astype(int)
    ty, tx = ys - y0, xs - x0
    ty, tx = ty * ty * (3 - 2 * ty), tx * tx * (3 - 2 * tx)
    gy0, gx0 = np.clip(y0, 0, cells_y), np.clip(x0, 0, cells_x)
    gy1, gx1 = np.clip(y0 + 1, 0, cells_y), np.clip(x0 + 1, 0, cells_x)
    a, b = g[np.ix_(gy0, gx0)], g[np.ix_(gy0, gx1)]
    c, d = g[np.ix_(gy1, gx0)], g[np.ix_(gy1, gx1)]
    top = a + (b - a) * tx[None, :]
    bot = c + (d - c) * tx[None, :]
    return top + (bot - top) * ty[:, None]


# ---------------------------------------------------------------- 骨架几何
def geometry(w, h):
    """骨架的几何：带子（上下边界+色带+石缝）+ 两侧收边。皮的 preset 不参与。"""
    sk = SKELETON
    sw = int(sk["side_w"])
    x0, x1 = sw, w - sw
    cols = 4                       # x 方向留 4 个布局列（条带地面不画槽缝，只给 runtime 用）
    return {
        "w": w, "h": h,
        "side_w": sw, "x0": x0, "x1": x1, "cols": cols,
        "slot_w": (x1 - x0) / cols,
        "belt_top": int(sk["belt_top"]),
        "belt_bottom": int(sk["belt_bottom"]),
        "feet_y": int(sk["feet_y"]),
    }


# ---------------------------------------------------------------- 画布
class Canvas:
    """索引图：每像素存 ramp 下标（0 最暗 .. 3 受光），最后一次性查色。"""

    def __init__(self, spec):
        self.spec = spec
        self.h, self.w = spec["size"][1], spec["size"][0]
        self.ramp = spec["ramp"]
        self.idx = {n: i for i, n in enumerate(self.ramp)}
        self.buf = np.zeros((self.h, self.w), dtype=np.int8)
        self.dither = bayer_field(self.h, self.w, 8)
        # 羽化专用：确定性白噪声（Bayer 每列的阈值分布不均，横向渐变会出竖条纹）
        self.noise = np.random.default_rng(20261128).random((self.h, self.w))
        yy, xx = np.mgrid[0:self.h, 0:self.w]
        self.u = xx / max(self.w - 1, 1)
        self.v = yy / max(self.h - 1, 1)
        self.geo = geometry(self.w, self.h)

    # -- 图元 --------------------------------------------------------------
    def fill(self, mask, color):
        self.buf[mask] = self.idx[color]

    def dither_fill(self, coverage, color, mask=None):
        m = coverage > self.dither
        if mask is not None:
            m &= mask
        self.buf[m] = self.idx[color]

    def layer(self, L, rng):
        kind = L["kind"]
        if kind == "strata":
            self._strata(L, rng)
        elif kind == "rects":
            self._rects(L)
        elif kind == "trunk":
            self._trunk(L)
        elif kind == "slope":
            self._slope(L, rng)
        elif kind == "fog":
            self._fog(L, rng)
        elif kind == "pool":
            self._pool(L, rng)
        elif kind == "beam":
            self._beam(L)
        else:
            raise PresetError(f"未实现 {kind}")

    def _jagged(self, y, amp, step, quant, rng):
        base = int(round(y * (self.h - 1)))
        step, quant = max(int(step), 1), max(int(quant), 1)
        nblocks = (self.w + step - 1) // step
        levels = rng.integers(-(int(amp) // quant), (int(amp) // quant) + 1, size=nblocks) * quant
        return base + levels[np.minimum(np.arange(self.w) // step, nblocks - 1)]

    def _strata(self, L, rng):
        lines = [self._jagged(s["y"], s["amp"], s["step"], s.get("quant", 2), rng) for s in L["seams"]]
        yy = np.arange(self.h)[:, None]
        colors = L["colors"]
        for i, color in enumerate(colors):
            top = np.ones((self.h, 1), dtype=bool) if i == 0 else (yy >= lines[i - 1][None, :])
            bottom = np.ones((self.h, 1), dtype=bool) if i == len(colors) - 1 else (yy < lines[i][None, :])
            self.fill(top & bottom, color)

    def _rects(self, L):
        dens = float(L.get("density", 1.0))
        for x, y, w, h in L["rects"]:
            x0, y0 = max(int(x), 0), max(int(y), 0)
            x1, y1 = min(int(x) + int(w), self.w), min(int(y) + int(h), self.h)
            if x1 <= x0 or y1 <= y0:
                continue
            if dens >= 1.0:
                self.buf[y0:y1, x0:x1] = self.idx[L["color"]]
            else:
                mask = np.zeros((self.h, self.w), dtype=bool)
                mask[y0:y1, x0:x1] = True
                self.dither_fill(np.full((self.h, self.w), dens), L["color"], mask=mask)

    def _trunk(self, L):
        cx = L["x"] * (self.w - 1)
        w_top, w_base = float(L["w_top"]), float(L["w_base"])
        flare = float(L.get("flare", 0))
        lean = float(L.get("lean", 0.0))
        bottom = float(self.geo["belt_top"])          # 树干站在带子的远边（带子以上才是远景）
        top = int(round(L.get("y_top", 0.0) * (self.h - 1)))
        ys = np.arange(top, self.geo["belt_top"])
        if ys.size == 0:
            return
        t = (ys - top) / max(bottom - 1.0 - top, 1.0)
        half = (w_top + (w_base - w_top) * t ** 3) * 0.5
        flare_px = max(int(flare * 3), 1)
        if flare > 0:
            k = np.clip((ys - (self.geo["belt_top"] - flare_px)) / flare_px, 0.0, 1.0)
            half = half + flare * k ** 1.5
        center = cx + lean * t * 40.0
        x_left = np.round(center - half).astype(int)
        x_right = np.round(center + half).astype(int)
        color = self.idx[L["color"]]
        rim = L.get("rim")
        for i, y in enumerate(ys):
            a, b = max(x_left[i], 0), min(x_right[i], self.w)
            if b > a:
                self.buf[y, a:b] = color
                if rim:
                    self.buf[y, a:a + 1] = self.idx[rim]

    def _slope(self, L, rng):
        y0 = L["y0"] * (self.h - 1)
        y1 = L["y1"] * (self.h - 1)
        xs = np.arange(self.w)
        base = y0 + (y1 - y0) * (xs / max(self.w - 1, 1))
        amp, step, quant = int(L["amp"]), max(int(L["step"]), 1), max(int(L.get("quant", 2)), 1)
        nblocks = (self.w + step - 1) // step
        levels = rng.integers(-(amp // quant), (amp // quant) + 1, size=nblocks) * quant
        line = base + levels[np.minimum(xs // step, nblocks - 1)]
        yy = np.arange(self.h)[:, None]
        mask = (yy >= line[None, :]) if L.get("fill", "below") == "below" else (yy < line[None, :])
        dens = float(L.get("density", 1.0))
        if dens >= 1.0:
            self.fill(mask, L["color"])
        else:
            self.dither_fill(np.where(mask, dens, 0.0), L["color"])

    def _fog(self, L, rng):
        y0 = L["y0"] * (self.h - 1)
        y1 = L["y1"] * (self.h - 1)
        mid, half = 0.5 * (y0 + y1), max(0.5 * (y1 - y0), 1e-6)
        prof = np.clip(1.0 - np.abs(np.arange(self.h)[:, None] - mid) / half, 0.0, 1.0)
        prof = prof ** float(L.get("power", 1.4))
        wob = float(L.get("wobble", 0.0))
        if wob > 0:
            n = value_noise(self.h, self.w, 5, 1, rng)
            prof = prof * (1.0 - wob + wob * 2.0 * n)
        self.dither_fill(np.clip(prof * float(L["density"]), 0.0, 1.0) * np.ones((1, self.w)), L["color"])

    def _pool(self, L, rng):
        dx = (self.u - L["cx"]) / max(L["rx"], 1e-6)
        dy = (self.v - L["cy"]) / max(L["ry"], 1e-6)
        cov = np.clip(1.0 - np.sqrt(dx * dx + dy * dy), 0.0, 1.0) ** float(L.get("power", 1.6))
        cov = cov * float(L["density"])
        wob = float(L.get("wobble", 0.0))
        if wob > 0:
            # 打散椭圆边缘：否则抖动会把光斑画成一个硬边圆盘
            n = value_noise(self.h, self.w, int(L.get("wobble_cells", 4)), 3, rng)
            cov = cov * (1.0 - wob + wob * 2.0 * n)
        self.dither_fill(np.clip(cov, 0.0, 1.0), L["color"])

    def _beam(self, L):
        ax, ay = L["ax"] * (self.w - 1), L["ay"] * (self.h - 1)
        bx, by = L["bx"] * (self.w - 1), L["by"] * (self.h - 1)
        vx, vy = bx - ax, by - ay
        length = max(np.hypot(vx, vy), 1e-6)
        ux, uy = vx / length, vy / length
        px = self.u * (self.w - 1) - ax
        py = self.v * (self.h - 1) - ay
        t = (px * ux + py * uy) / length
        perp = np.abs(-px * uy + py * ux)
        w = (L["w0"] + (L["w1"] - L["w0"]) * np.clip(t, 0.0, 1.0)) * (self.w - 1)
        inside = (t >= 0.0) & (t <= 1.0) & (perp < np.maximum(w, 1e-6))
        fade = np.clip(1.0 - perp / np.maximum(w, 1e-6), 0.0, 1.0) ** float(L.get("power", 0.8))
        self.dither_fill(np.where(inside, fade * float(L["density"]), 0.0), L["color"])

    # -- 骨架 = DNF 条带地面（固定，最后画）------------------------------
    def skeleton(self):
        self._belt()
        self._pillars()
        self._corners()

    def _belt(self):
        """横长的地面带子：上边界分界线 -> 带内 4 条色带 + 石缝 -> 台沿亮边 -> 近处暗场。"""
        h, w = self.h, self.w
        g = self.geo
        sk = SKELETON
        top, bot = int(sk["belt_top"]), int(sk["belt_bottom"])
        lp = int(sk["line_px"])
        x0, x1 = g["x0"], g["x1"]

        # 带内底色 ramp[1]，再按 4 条色带抖上 ramp[2]（远亮近暗，光在左上）
        # 2026-12-07：取消台沿金色亮线——带子一直铺到台沿下沿，和台面自然接上
        self.buf[top:bot + lp, :] = 1
        splits = [top] + [top + int(s) for s in sk["band_split"]] + [bot + lp]
        for i, dith in enumerate(sk["band_dither"]):
            y0, y1 = splits[i], splits[i + 1]
            if dith <= 0:
                continue
            for y in range(y0, min(y1, h)):
                row = np.where(dith > self.dither[y], 2, 1)
                self.buf[y, x0:x1] = row[x0:x1]

        # 横向石缝：每 strata_step 一条 1px，只压 1 阶色差（不画纹理）
        y = top + int(sk["strata_from"])
        while y < bot:
            self.buf[y, x0:x1] = np.maximum(self.buf[y, x0:x1] - 1, 0)
            y += int(sk["strata_step"])

        # 上边界：1px 分界线（线以上是远景）；下边界不再画受光亮线，带子直接接前壁
        self.buf[top, x0:x1] = 0
        # 台沿以下 = 石台前壁：3 阶暗色横带（抖动过渡）+ 竖向石缝 + 底部暗角
        # 不做渐变模糊，全部靠有序抖动；读作"台子的正面"，不是"没有东西"
        y0 = min(bot + lp, h)
        b1 = y0 + int(sk["front_bands"][0])
        b2 = y0 + int(sk["front_bands"][1])
        self.buf[y0:min(b1, h), :] = 1                      # A 阶：实心 ramp[1]
        for y in range(b1, min(b2, h)):                     # B 阶：50% 抖动 = 中间一阶
            self.buf[y, :] = np.where(0.5 > self.dither[y], 1, 0)
        vh = int(sk["front_bottom_vig"])
        for y in range(b2, h):                              # C 阶：25% 抖动，底部 60px 再收暗角
            cov = 0.25
            if y >= h - vh:
                cov = 0.25 * max(1.0 - (y - (h - vh)) / max(vh - 1, 1), 0.0)
            self.buf[y, :] = np.where(cov > self.dither[y], 1, 0)
        # 竖向石缝：每 28px 一条 1px，从台沿下沿一直画到画面底，只压 1 阶色差
        step = int(sk["front_seam_step"])
        x = self.geo["x0"] + step // 2
        while x < self.geo["x1"]:
            self.buf[y0:, x] = np.maximum(self.buf[y0:, x] - 1, 0)
            x += step

    def _pillars(self):
        """两侧收边：由外向内 3 阶渐暗 + 内沿羽化（避免纯黑白条像"画面没铺满"）。"""
        h, w = self.h, self.w
        sw = self.geo["side_w"]
        top = int(SKELETON["belt_top"])
        bot = int(SKELETON["belt_bottom"])
        lp = int(SKELETON["line_px"])
        steps = SKELETON["side_steps"]
        for side in ("left", "right"):
            prev = 0
            for x_to, cov in steps:
                for x in range(prev, int(x_to)):
                    col = x if side == "left" else (w - 1 - x)
                    if cov >= 1.0:
                        self.buf[:, col] = 0
                    else:
                        self.buf[:, col] = np.where(cov > self.dither[:, col], 0, 1)
                prev = int(x_to)
        # 内沿羽化：往场景里再压 8px，覆盖率 60% -> 0（台沿那两行不动，它是落点）
        fw = int(SKELETON["side_feather"])
        keep = np.ones(h, dtype=bool)
        keep[bot:bot + lp] = False
        for i in range(fw):
            cov = 0.6 * (1.0 - i / max(fw - 1, 1))
            for col in (sw + i, w - 1 - sw - i):
                self.buf[:, col] = np.where((cov > self.noise[:, col]) & keep, 0, self.buf[:, col])
        # 光向固定左上：右收边内沿 1px 受光（只在远景那一截，带子以下不再受光）
        self.buf[:top, w - sw] = 2

    def _corners(self):
        h, w = self.h, self.w
        # 台沿是"地面和近处暗场的交界"，四角压暗不许啃断它
        keep = np.ones(h, dtype=bool)
        bot = int(SKELETON["belt_bottom"])
        keep[bot:bot + int(SKELETON["line_px"])] = False
        r_b, s_b = SKELETON["corner_bottom"]
        r_t, s_t = SKELETON["corner_top"]
        for (cx, cy), r, s in (((0, h - 1), r_b, s_b),
                               ((w - 1, h - 1), r_b, s_b),
                               ((0, 0), r_t, s_t),
                               ((w - 1, 0), r_t, s_t)):
            d = np.sqrt(((self.u * (w - 1) - cx) / r) ** 2 + ((self.v * (h - 1) - cy) / r) ** 2)
            cov = np.clip(1.0 - d, 0.0, 1.0) ** 1.5 * s
            self.buf[(cov > self.dither) & (self.buf != 0) & keep[:, None]] = 0

    # 影子：角色图用（不是背景），放在这里当唯一口径
    @staticmethod
    def shadow_size(char_w_screen):
        # 影子高按 dw 口径：1 dw = 2 屏幕 px（与 UI 的影子一致，不再是 canvas 2px = 屏幕 4px）
        return (int(round(char_w_screen * SKELETON["shadow_w_ratio"])),
                int(SKELETON["shadow_h_dw"] * 2))

    def belt_rows(self):
        """带子各条关键行，自检和放大图都用这份。"""
        sk = SKELETON
        top, bot = int(sk["belt_top"]), int(sk["belt_bottom"])
        splits = [top] + [top + int(s) for s in sk["band_split"]] + [bot]
        strata = []
        y = top + int(sk["strata_from"])
        while y < bot:
            strata.append(y)
            y += int(sk["strata_step"])
        return {"top": top, "bottom": bot, "bands": splits, "strata": strata,
                "line": bot, "near": bot + int(sk["line_px"])}

    # 骨架签名：几何完全确定，与皮无关（自检里跨皮比对用）。
    # 用 1 当哨兵：四角压暗的判据是"非最暗像素"，零缓冲会让它什么都不做，签名就漏了四角。
    # 骨架签名：几何完全确定，与皮无关（自检里跨皮比对用）。
    # 用 1 当哨兵：四角压暗的判据是"非最暗像素"，零缓冲会让它什么都不做，签名就漏了四角。
    def skeleton_signature(self):
        saved = self.buf
        self.buf = np.ones_like(saved)
        self.skeleton()
        sig = hashlib.sha256(self.buf.tobytes()).hexdigest()
        self.buf = saved
        return sig

    def to_image(self, palette=None):
        pal = palette if palette is not None else [PALETTE[n] for n in self.ramp]
        rgb = np.array(pal, dtype=np.uint8)[self.buf]
        alpha = np.full((rgb.shape[0], rgb.shape[1], 1), 255, dtype=np.uint8)
        return Image.fromarray(np.dstack([rgb, alpha]), "RGBA")


# ---------------------------------------------------------------- 生成
def generate(spec):
    cv = Canvas(spec)
    rng = np.random.default_rng(int(spec["seed"]))
    for section in ("bands", "shapes", "light"):
        for L in spec[section]:
            cv.layer(L, rng)
    cv.skeleton()
    return cv.to_image(), cv


def generate_skeleton_diagram():
    """只画骨架、纯灰阶：给"通用"这件事一张示意图。"""
    probe = {"name": "_skeleton", "size": list(CANVAS), "seed": 0,
             "ramp": ["INK", "PANEL", "FACE", "FACE_L"], "bands": [], "shapes": [], "light": []}
    cv = Canvas(probe)
    cv.buf[:] = BASE_INDEX          # 底色：还没上皮
    cv.skeleton()
    return cv.to_image(palette=GRAY), cv


def out_path(spec):
    return os.path.join(OUT_DIR, f"battle_{spec['name']}_px.png")


# ---------------------------------------------------------------- 自检
def check(spec, img, cv):
    lines, ok = [], True
    a = np.asarray(img.convert("RGBA"))
    h, w = a.shape[:2]
    g = cv.geo
    lp = int(SKELETON["line_px"])

    def expect(cond, label, detail):
        nonlocal ok
        lines.append(f"  [{'OK' if cond else '!!'}] {label}: {detail}")
        if not cond:
            ok = False

    expect((w, h) == CANVAS, "原生分辨率", f"{w}x{h}（= 屏幕 {SCREEN[0]}x{SCREEN[1]} / 2）")
    expect((w * 2, h * 2) == SCREEN, "2x 关系", f"{w}x{h} x2 -> {w * 2}x{h * 2}")
    cols = sorted({tuple(int(v) for v in c) for c in a[..., :3].reshape(-1, 3)})
    expect(len(cols) <= MAX_COLORS and not [c for c in cols if c not in set(PALETTE.values())],
           f"≤{MAX_COLORS} 色且全部来自 palette.json", f"{len(cols)} 色")

    # 地面 = DNF 条带（上边界分界线 / 4 条色带 + 石缝 / 台沿亮边 / 近处前脸）
    ramp = [np.array(PALETTE[n]) for n in spec["ramp"]]
    br = cv.belt_rows()
    inner = np.ones(w, dtype=bool)
    inner[:g["x0"] + 4] = False
    inner[g["x1"] - 4:] = False
    lp = int(SKELETON["line_px"])

    expect(bool((a[br["top"], inner, :3] == ramp[0]).all()),
           "带子上边界分界线 1px", f"y={br['top']} 是 ramp[0]（线以上是远景）")
    band_rows = np.ones(h, dtype=bool)
    band_rows[:br["top"] + 1] = False
    band_rows[br["bottom"]:] = False
    for y in br["strata"]:
        band_rows[y] = False          # 石缝线是"暗 1 阶"，单独查
    core = np.zeros(w, dtype=bool)   # 四角压暗会啃到带子两侧，取中间一段查色带
    core[140:436] = True
    seg = a[band_rows][:, core, :3]
    tones = {tuple(int(v) for v in c) for c in seg.reshape(-1, 3)}
    expect(tones <= {tuple(ramp[1]), tuple(ramp[2])}, "带内低对比（只用 2 阶 + 抖动）",
           f"带内（不含石缝线）出现 {len(tones)} 种颜色")
    shares = [float((a[br["bands"][i]:br["bands"][i + 1]][:, inner, :3] == ramp[2]).mean())
              for i in range(4)]
    expect(all(shares[i] >= shares[i + 1] - 0.02 for i in range(3)), "4 条色带远亮近暗",
           f"ramp[2] 占比 {[round(s, 2) for s in shares]}")
    strata_ok, detail = True, []
    for y in br["strata"]:
        m = float(a[y, inner, :3].astype(int).mean())
        nb = 0.5 * (float(a[y - 1, inner, :3].astype(int).mean())
                    + float(a[y + 1, inner, :3].astype(int).mean()))
        detail.append(f"y={y}:{m - nb:+.1f}")
        strata_ok = strata_ok and (nb - m) >= 0.4
    expect(strata_ok, f"横向石缝每 {SKELETON['strata_step']}px 一条（1px，暗 1 阶）",
           f"{len(br['strata'])} 条 {detail}")
    expect(not bool((a[br["line"]:br["line"] + lp, inner, :3] == ramp[3]).all()),
           "台沿无受光亮线（2026-12-07 取消）", f"y={br['line']}..{br['line'] + lp - 1} 不再整行 ramp[3]")
    mid_cols = np.zeros(w, dtype=bool)
    mid_cols[w // 2 - 60:w // 2 + 60] = True
    # 台沿以下 = 石台前壁：3 阶横带 + 竖向石缝
    y0 = br["near"]
    b1 = y0 + int(SKELETON["front_bands"][0])
    b2 = y0 + int(SKELETON["front_bands"][1])
    steps = list(range(g["x0"] + int(SKELETON["front_seam_step"]) // 2,
                       g["x1"], int(SKELETON["front_seam_step"])))
    no_seam = mid_cols.copy()
    for x in steps:
        no_seam[max(x - 2, 0):x + 3] = False
    expect(bool((a[y0 + 2:b1 - 2][:, no_seam, :3] == ramp[1]).all()),
           "前壁 A 阶是实心 ramp[1]（不是纯黑）", f"y={y0 + 2}..{b1 - 3}（避开竖缝列）")
    shares = []
    for ya, yb in ((y0 + 2, b1), (b1 + 2, b2), (b2 + 2, h - 8)):
        seg = a[ya:yb][:, mid_cols, :3]
        shares.append(float((seg == ramp[1]).mean()))
    expect(shares[0] > shares[1] > shares[2], "前壁 3 阶越往下越暗（ramp[1] 占比递减）",
           f"A/B/C 阶 ramp[1] 占比 {[round(x, 2) for x in shares]}")
    seam_ok, seam_detail = True, []
    for x in steps:
        col = a[y0 + 2:b1 - 2, x, :3]
        nb = a[y0 + 2:b1 - 2, x - 3, :3]
        seam_ok = seam_ok and bool((col == ramp[0]).all()) and bool((nb == ramp[1]).all())
        seam_detail.append(f"x={x}")
    expect(seam_ok, f"前壁竖向石缝每 {SKELETON['front_seam_step']}px 一条（1px，暗 1 阶，只画到画面底）",
           f"{len(steps)} 条：{' '.join(seam_detail[:5])}…")
    bottom = a[h - 4:h - 1][:, mid_cols, :3]
    share_b = float((bottom == ramp[1]).mean())
    expect(share_b < 0.05, "前壁底部暗角把 ramp[1] 压到几乎为零",
           f"最底 3 行 ramp[1] 占比 {share_b * 100:.1f}%")
    expect(br["top"] < g["feet_y"] < br["bottom"], "角色脚底落在带内",
           f"带 {br['top']}..{br['bottom']}，脚底默认 y={g['feet_y']}")

    # 两侧收边 + 光向左上
    side = np.array(PALETTE[spec["ramp"][0]])
    outer = int(SKELETON["side_steps"][0][0])
    expect(bool((a[:, :outer, :3] == side).all()) and bool((a[:, w - outer:, :3] == side).all()),
           f"收边最外 {outer} canvas px（{outer * 2} 屏幕 px）是最深一阶",
           f"左 x<{outer} / 右 x>={w - outer}")
    cols_l = [float(a[:, x, :3].astype(int).mean()) for x in (outer - 2, 20, 40)]
    expect(cols_l[0] < cols_l[1] < cols_l[2], "收边由外向内 3 阶渐亮（不是纯黑一刀切）",
           f"x=0..{outer - 1} / 中段 / 内段 的平均亮度 {[round(c) for c in cols_l]}")
    fw = int(SKELETON["side_feather"])
    means = [float(a[:, g["side_w"] + i, :3].astype(int).mean()) for i in range(fw)]
    half = fw // 2
    lo, hi = sum(means[:half]) / half, sum(means[half:]) / half
    expect(lo < hi and means[-1] > means[0] + 1.0,
           "内沿有羽化：从收边往场景里变亮（不是硬直边）",
           f"x={g['side_w']}..{g['side_w'] + fw - 1} 均值 {[round(m, 1) for m in means]}（内半 {lo:.1f} < 外半 {hi:.1f}）")
    rim_rows = (SKELETON["corner_top"][0] + 10, br["top"])
    expect(bool((a[rim_rows[0]:rim_rows[1], w - g["side_w"], :3] == PALETTE[spec["ramp"][2]]).all()),
           "光向左上：右收边内沿 1px 受光", f"x={w - g['side_w']} 的 y={rim_rows[0]}..{rim_rows[1] - 1}")

    # 四角压暗（左下/右下比中间暗）
    mid = float(a[200:240, w // 2 - 20:w // 2 + 20, :3].mean())
    bl = float(a[200:240, g["side_w"] + 12:g["side_w"] + 52, :3].mean())
    br_ = float(a[200:240, w - g["side_w"] - 52:w - g["side_w"] - 12, :3].mean())
    expect(bl < mid and br_ < mid, "四角压暗（左下/右下更暗）",
           f"中下={mid:.1f} 左下={bl:.1f} 右下={br_:.1f}")

    # 皮的三种材料都要真的出现（空的是允许的：比如 stone 不需要剪影）
    for section in ("bands", "shapes", "light"):
        seen = []
        for L in spec[section]:
            for name in (L["colors"] if L["kind"] == "strata" else [L["color"]]):
                if name not in seen:
                    seen.append(name)
        lines.append(f"  [--] {section}: {len(spec[section])} 层，颜色 {seen}")

    share = {}
    for name in spec["ramp"]:
        share[name] = round(float((a[..., :3] == np.array(PALETTE[name])).all(axis=2).mean()) * 100, 2)
    lines.append(f"  [--] 各色占比(%): {share}")
    lines.append(f"  [--] 骨架签名 sha256={cv.skeleton_signature()[:16]}")
    return ok, lines


def save_preview(spec, img):
    os.makedirs(DRAFT_DIR, exist_ok=True)
    p = os.path.join(DRAFT_DIR, f"bg_skin_{spec['name']}_px_4x.png")
    img.resize((img.width * 4, img.height * 4), Image.NEAREST).convert("RGB").save(p)
    return p


def save_skeleton_diagram():
    """bg_skeleton.png：2x 灰阶骨架 + 站位示意 + 图例（DNF 条带）。"""
    os.makedirs(DRAFT_DIR, exist_ok=True)
    img, cv = generate_skeleton_diagram()
    big = img.convert("RGB").resize((CANVAS[0] * 2, CANVAS[1] * 2), Image.NEAREST)
    g = cv.geo
    br = cv.belt_rows()
    K = 2
    W, H = big.width, big.height
    LEG = 132
    f12 = ImageFont.truetype(FONT_PATH, 12)
    f24 = ImageFont.truetype(FONT_PATH, 24)
    GOLD = (200, 165, 90)
    GOLD_L = (255, 225, 140)
    SLOT = (248, 248, 242)
    SHADOW = (34, 34, 40)

    sheet = Image.new("RGB", (W, H + LEG), (12, 11, 16))
    sheet.paste(big, (0, 0))
    d = ImageDraw.Draw(sheet)

    # 带内自由站位示意：同一个 x 上 3 个不同 y 的占位框 + 脚下的 2px 影子
    for feet_c, tag, cx in ((br["top"] + 14, "远", 330), (g["feet_y"], "中", 400), (br["bottom"] - 6, "近", 470)):
        feet = feet_c * K
        bw, bh = 26 * K, 14 * K
        d.rectangle([cx - bw, feet - bh, cx + bw, feet - 1], outline=SLOT, width=2)
        d.rectangle([cx - int(bw * 0.7), feet, cx + int(bw * 0.7), feet + 3], fill=SHADOW)
        d.text((cx + bw + 8, feet - 8), f"{tag} y={feet_c}", font=f12, fill=(200, 165, 90))

    # 编号标记：贴在左侧收边里，不压画面
    for sym, y in (("①", br["top"]), ("②", br["top"] + 26),
                   ("③", br["bottom"]), ("④", br["near"] + 10)):
        d.text((10, y * K - 6), sym, font=f12, fill=GOLD_L)
    for sym, y in (("⑤", 120), ("⑦", 300)):
        d.text((W - 22, y), sym, font=f12, fill=GOLD_L)
    for sym, y in (("⑥", H - 60),):
        d.text((16, y), sym, font=f12, fill=GOLD_L)

    legend = [
        "① 带子上边界：1px 分界线，线以上是远景/剪影",
        "② 带内 4 条色带（极低对比，抖动过渡）+ 横向石缝 1px",
        "③ 台沿：2px 受光亮边，角色最靠前只能站到这里",
        "④ 台沿以下是石台前壁：3 阶横带（抖动过渡）+ 竖向石缝",
        "⑤ 左右收边 96px：由外向内 3 阶渐暗 + 内沿羽化（不是纯黑条）",
        "⑥ 四角压暗：左下/右下更重，保 UI 可读",
        "⑦ 光向固定左上：右收边内沿 1px 受光",
        "⑧ 带内自由站位：同一个人放不同 y = 不同纵深，脚下 2px 影子",
    ]
    d.text((16, H + 6), "骨架 = DNF 式条带地面（还没有上皮）· 纯灰阶 · 不做透视/不做深度缩放", font=f24, fill=GOLD_L)
    col_w = W // 2
    for i, line in enumerate(legend):
        d.text((16 + (i % 2) * col_w, H + 40 + (i // 2) * 22), line, font=f12, fill=GOLD)
    sheet.save(os.path.join(DRAFT_DIR, "bg_skeleton.png"))
    return sheet.size


def load_specs(only=""):
    specs = []
    for p in sorted(glob.glob(os.path.join(PRESET_DIR, "*.json"))):
        s = load_json(p)
        if only and s.get("name") != only:
            continue
        validate(s)
        specs.append(s)
    return specs


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--only", default="")
    ap.add_argument("--list", action="store_true")
    ap.add_argument("--preview", action="store_true")
    ap.add_argument("--skeleton", action="store_true")
    args = ap.parse_args()

    if args.skeleton:
        for k, v in SKELETON.items():
            print(f"{k:14s} {v}")
        g = geometry(*CANVAS)
        print(f"内宽={g['x1'] - g['x0']}  4 列槽宽={g['slot_w']:.0f}px  "
              f"带子 {g['belt_top']}..{g['belt_bottom']}  脚底 {g['feet_y']}")
        print(f"LAYOUT（带子高度来自角色槽实测）={LAYOUT}")
        return 0

    specs = load_specs(args.only)
    if args.list:
        for s in specs:
            print(f"{s['name']:8s} ramp={s['ramp']} bands={len(s['bands'])} "
                  f"shapes={len(s['shapes'])} light={len(s['light'])}")
        return 0
    if not specs:
        print(f"没有 preset（{PRESET_DIR}）")
        return 2

    if not args.check:
        os.makedirs(OUT_DIR, exist_ok=True)

    all_ok = True
    sigs = {}
    for spec in specs:
        img, cv = generate(spec)      # 永远从参数重建，不信任磁盘旧图
        if not args.check:
            img.save(out_path(spec))
            print(f"{spec['name']}: {out_path(spec)} {img.size}")
        ok, lines = check(spec, img, cv)
        all_ok = all_ok and ok
        sigs[spec["name"]] = cv.skeleton_signature()
        print(f"=== {spec['name']} 自检 ===")
        for line in lines:
            print(line)
        if args.preview or not args.check:
            print(f"  预览(4x): {save_preview(spec, img)}")
        if not ok:
            print(f"  !! {spec['name']} 自检未通过")

    # 跨皮的骨架一致性：这是"骨架一行都不许动"的硬证据
    if len(sigs) > 1:
        unique = set(sigs.values())
        same = len(unique) == 1
        print(f"=== 骨架一致性（{len(sigs)} 张皮）===")
        for name, sig in sigs.items():
            print(f"  {name:8s} {sig}")
        print(f"  [{'OK' if same else '!!'}] 所有皮的骨架签名相同: {same}")
        all_ok = all_ok and same

    if not args.check:
        print(f"骨架图: {save_skeleton_diagram()} -> assets/draft/bg_skeleton.png")
    return 0 if all_ok else 1


if __name__ == "__main__":
    sys.exit(main())
