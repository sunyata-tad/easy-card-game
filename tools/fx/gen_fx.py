#!/usr/bin/env python3
"""动效贴图生成器：preset(json) -> 逐帧 PNG 序列 + 精灵条

链路：assets/fx/presets/*.json -> assets/fx/<name>/frame_NN.png
                                      assets/fx/<name>_sheet.png（横排精灵条）

只依赖 numpy + Pillow（本机 pip 连不上 pypi，不要引入别的包）。

用法：
    python assets/fx/gen_fx.py                    # 全部 preset
    python assets/fx/gen_fx.py --only ring_burst  # 只生成一个
    python assets/fx/gen_fx.py --preview 4        # 额外出 x4 帧拼的预览图
    python assets/fx/gen_fx.py --list
"""
from __future__ import annotations

import argparse
import json
import os
import sys

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
PROJECT = os.path.abspath(os.path.join(HERE, "..", ".."))
PRESET_DIR = os.path.join(PROJECT, "assets", "fx", "presets")
DEFAULT_OUT = os.path.join(PROJECT, "assets", "fx")

# 参数白名单（preset 里出现别的字段直接报错）
ALLOWED = {
    "ring": {"frames", "size", "r0", "r1", "width", "soft", "gain"},
    "glow": {"frames", "size", "radius", "soft", "pulse", "gain"},
    "shine": {"frames", "size", "angle", "band", "soft", "feather", "gain"},
}

FX_DOC = {
    "ring": "扩散冲击波：半径 r0->r1 线性生长，环宽 width 收缩，透明度按帧衰减",
    "glow": "光晕呼吸：径向高斯，半径随帧按 pulse 正弦呼吸，适合循环",
    "shine": "斜向扫光：band 宽度的亮带沿 angle 方向扫过画布，卡面高光用",
}


def _coords(size: int) -> tuple[np.ndarray, np.ndarray]:
    """返回归一化到 [-1,1] 的坐标网格。"""
    y, x = np.mgrid[0:size, 0:size].astype(np.float64)
    x = (x - (size - 1) / 2) / ((size - 1) / 2)
    y = (y - (size - 1) / 2) / ((size - 1) / 2)
    return x, y


def _to_rgba(alpha: np.ndarray, gain: float, color=(255, 255, 255)) -> Image.Image:
    a = np.clip(alpha * gain, 0.0, 1.0)
    h, w = a.shape
    buf = np.zeros((h, w, 4), dtype=np.uint8)
    buf[..., 0] = color[0]
    buf[..., 1] = color[1]
    buf[..., 2] = color[2]
    buf[..., 3] = (a * 255.0).round().astype(np.uint8)
    return Image.fromarray(buf, mode="RGBA")


def _smoothstep(edge0: float, edge1: float, x: np.ndarray) -> np.ndarray:
    """平滑阶跃；允许 edge1 < edge0（反向渐变），不要对分母取 max 否则符号会错。"""
    den = edge1 - edge0
    if abs(den) < 1e-9:
        den = 1e-9
    t = np.clip((x - edge0) / den, 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


# ------------------------------------------------------------------ 帧生成
# 每个函数签名 (frame_index, total_frames, params) -> RGBA Image

def fx_ring(i: int, n: int, p: dict) -> Image.Image:
    x, y = _coords(p["size"])
    r = np.sqrt(x * x + y * y)
    u = i / max(n - 1, 1)
    radius = p["r0"] + (p["r1"] - p["r0"]) * u
    width = p["width"] * (1.0 - 0.65 * u)
    soft = max(p["soft"], 1e-3)
    band = np.exp(-((r - radius) ** 2) / (2.0 * soft ** 2))
    edge = _smoothstep(1.0, 0.92, r)          # 边缘淡出，避免方框
    fade = (1.0 - u) ** 1.6
    return _to_rgba(band * edge * fade, p["gain"])


def fx_glow(i: int, n: int, p: dict) -> Image.Image:
    x, y = _coords(p["size"])
    r = np.sqrt(x * x + y * y)
    u = i / max(n - 1, 1)
    breathe = 1.0 - p["pulse"] + p["pulse"] * (0.5 - 0.5 * np.cos(2.0 * np.pi * u))
    radius = p["radius"] * breathe
    g = np.exp(-(r ** 2) / (2.0 * max(radius, 1e-3) ** 2))
    core = np.exp(-(r ** 2) / (2.0 * (max(radius, 1e-3) * 0.35) ** 2))
    return _to_rgba(g * 0.55 + core * 0.45, p["gain"])


def fx_shine(i: int, n: int, p: dict) -> Image.Image:
    size = p["size"]
    y, x = np.mgrid[0:size, 0:size].astype(np.float64)
    x = (x - (size - 1) / 2) / ((size - 1) / 2)
    y = (y - (size - 1) / 2) / ((size - 1) / 2)
    ang = np.deg2rad(p["angle"])
    proj = x * np.cos(ang) + y * np.sin(ang)
    u = i / max(n - 1, 1)
    span = abs(np.cos(ang)) + abs(np.sin(ang))   # 投影的半幅
    center = -(span + 0.4) + 2.0 * (span + 0.4) * u   # 完全扫出画布再扫入
    band = np.exp(-((proj - center) ** 2) / (2.0 * max(p["soft"], 1e-3) ** 2))
    # 方形贴图用方形淡出，别用径向——卡面/矩形 UI 会在四角被啃掉一块
    border = np.maximum(np.abs(x), np.abs(y))
    mask = 1.0 - _smoothstep(1.0 - p["feather"], 1.0, border)
    return _to_rgba(band * mask * p["band"], p["gain"])


FX = {"ring": fx_ring, "glow": fx_glow, "shine": fx_shine}


# ------------------------------------------------------------------ 输出

def save_frames(name: str, frames: list[Image.Image], out_dir: str) -> tuple[str, str]:
    d = os.path.join(out_dir, name)
    os.makedirs(d, exist_ok=True)
    for old in os.listdir(d):
        if old.startswith("frame_") and old.endswith(".png"):
            os.remove(os.path.join(d, old))
    for i, img in enumerate(frames):
        img.save(os.path.join(d, f"frame_{i:02d}.png"))

    w, h = frames[0].size
    sheet = Image.new("RGBA", (w * len(frames), h), (0, 0, 0, 0))
    for i, img in enumerate(frames):
        sheet.paste(img, (i * w, 0))
    sheet_path = os.path.join(out_dir, f"{name}_sheet.png")
    sheet.save(sheet_path)
    return d, sheet_path


def save_preview(name: str, frames: list[Image.Image], cols: int, out_dir: str) -> str:
    """把帧拼成网格图，方便人一眼看完整条动效。"""
    w, h = frames[0].size
    rows = (len(frames) + cols - 1) // cols
    pad = 4
    canvas = Image.new("RGBA", (cols * (w + pad) + pad, rows * (h + pad) + pad), (28, 20, 48, 255))
    for i, img in enumerate(frames):
        cx = pad + (i % cols) * (w + pad)
        cy = pad + (i // cols) * (h + pad)
        canvas.alpha_composite(img, (cx, cy))
    path = os.path.join(out_dir, f"{name}_preview.png")
    canvas.save(path)
    return path


# ------------------------------------------------------------------ preset

def load_presets(only: str | None, preset_dir: str | None = None) -> list[dict]:
    preset_dir = preset_dir or PRESET_DIR
    if not os.path.isdir(preset_dir):
        sys.exit(f"找不到 preset 目录：{preset_dir}")
    out = []
    for fn in sorted(os.listdir(preset_dir)):
        if not fn.endswith(".json"):
            continue
        with open(os.path.join(preset_dir, fn), "r", encoding="utf-8-sig") as f:
            try:
                p = json.load(f)
            except json.JSONDecodeError as e:
                sys.exit(f"{fn} 不是合法 JSON：{e}")
        p["_file"] = fn
        if only and p.get("name") != only:
            continue
        out.append(p)
    if only and not out:
        sys.exit(f"没有名为 {only} 的 preset")
    return out


def validate(p: dict) -> None:
    fn = p["_file"]
    for k in ("name", "fx", "params"):
        if k not in p:
            sys.exit(f"{fn} 缺字段 {k}")
    if p["name"] != fn[:-5]:
        sys.exit(f"{fn}: name 必须和文件名一致")
    if p["fx"] not in FX:
        sys.exit(f"{fn}: 未知 fx={p['fx']}，可选：{', '.join(FX)}")
    unknown = set(p["params"]) - ALLOWED[p["fx"]]
    if unknown:
        sys.exit(f"{fn}: fx={p['fx']} 不认识参数 {sorted(unknown)}；可用：{sorted(ALLOWED[p['fx']])}")
    size = p["params"].get("size", 0)
    if size <= 0 or size > 512:
        sys.exit(f"{fn}: size 要在 1..512")
    if p["params"].get("frames", 0) <= 0 or p["params"].get("frames", 0) > 120:
        sys.exit(f"{fn}: frames 要在 1..120")


def main() -> None:
    ap = argparse.ArgumentParser(description="preset -> 逐帧 PNG + 精灵条")
    ap.add_argument("--only", help="只生成指定名字的 preset")
    ap.add_argument("--out", default=DEFAULT_OUT, help=f"输出目录（默认 {DEFAULT_OUT}）")
    ap.add_argument("--preview", type=int, default=0, help="额外出 N 列网格预览图（0=不出）")
    ap.add_argument("--list", action="store_true", help="只列 preset")
    ap.add_argument("--presets", help=f"preset 目录（默认 {PRESET_DIR}）")
    args = ap.parse_args()

    presets = load_presets(args.only, args.presets)
    for p in presets:
        validate(p)

    if args.list:
        for p in presets:
            print(f"{p['name']:<12} fx={p['fx']:<6} {p['params']['frames']} 帧 {p['params']['size']}px")
        print()
        for k, v in FX_DOC.items():
            print(f"  {k:<6} {v}")
        return

    os.makedirs(args.out, exist_ok=True)
    for p in presets:
        prm = p["params"]
        n = prm["frames"]
        frames = [FX[p["fx"]](i, n, prm) for i in range(n)]
        d, sheet = save_frames(p["name"], frames, args.out)
        line = f"  {p['name']:<12} {n:>3} 帧  {prm['size']}px  sheet={os.path.basename(sheet)}"
        if args.preview > 0:
            line += f"  preview={os.path.basename(save_preview(p['name'], frames, args.preview, args.out))}"
        print(line)
    print(f"\n{len(presets)} 组 -> {args.out}")


if __name__ == "__main__":
    main()
