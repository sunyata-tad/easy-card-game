#!/usr/bin/env python3
"""音效生成器：preset(json) -> numpy 合成 -> wav

链路：assets/sfx/presets/*.json  ->  assets/audio/sfx/*.wav

用法：
    python assets/sfx/gen_sfx.py                 # 全部 preset，每个 3 个 seed 变体
    python assets/sfx/gen_sfx.py --only draw     # 只生成一个
    python assets/sfx/gen_sfx.py --seeds 5       # 每个音效出 5 个变体
    python assets/sfx/gen_sfx.py --reel demo.wav # 额外拼一条试听带
    python assets/sfx/gen_sfx.py --list          # 列出 preset，不生成

只依赖 numpy + 标准库（本机 pip 连不上 pypi，不要引入第三方包）。
"""
from __future__ import annotations

import argparse
import json
import os
import sys
import wave

import numpy as np

SR = 44100
PEAK_DBFS = -1.0
FADE_S = 0.005

HERE = os.path.dirname(os.path.abspath(__file__))
PROJECT = os.path.abspath(os.path.join(HERE, "..", ".."))
PRESET_DIR = os.path.join(PROJECT, "assets", "sfx", "presets")
DEFAULT_OUT = os.path.join(PROJECT, "assets", "audio", "sfx")


# ---------------------------------------------------------------- 基础 DSP

def env(n: int, attack: float, tau: float) -> np.ndarray:
    """线性起音 + 指数衰减包络。"""
    t = np.arange(n) / SR
    a = np.clip(t / max(attack, 1e-4), 0.0, 1.0)
    return a * np.exp(-t / tau)


def lowpass(x: np.ndarray, cutoff: float) -> np.ndarray:
    """一极点低通。"""
    y = np.empty_like(x)
    acc = 0.0
    k = 1.0 - np.exp(-2.0 * np.pi * cutoff / SR)
    for i in range(len(x)):
        acc += k * (x[i] - acc)
        y[i] = acc
    return y


def lowpass_sweep(x: np.ndarray, cutoffs: np.ndarray) -> np.ndarray:
    """截止频率随时间变化的低通（噪声扫频用）。"""
    y = np.empty_like(x)
    acc = 0.0
    for i in range(len(x)):
        k = 1.0 - np.exp(-2.0 * np.pi * cutoffs[i] / SR)
        acc += k * (x[i] - acc)
        y[i] = acc
    return y


def modal(rng, dur: float, partials, noise: float = 0.35) -> np.ndarray:
    """非谐泛音叠加（敲击感）。partials = [(freq, amp, tau), ...]"""
    n = int(dur * SR)
    t = np.arange(n) / SR
    s = np.zeros(n)
    for f, amp, tau in partials:
        s += amp * np.sin(2 * np.pi * f * t + rng.uniform(0, 6.28)) * np.exp(-t / tau)
    s /= max(len(partials), 1)
    s += lowpass(rng.standard_normal(n), 3000) * np.exp(-t / 0.004) * noise
    return s


# ---------------------------------------------------------------- 合成器
# 每个函数签名为 (rng, params) -> float32/64 ndarray，参数含义见 ALLOWED

def synth_draw(rng, p) -> np.ndarray:
    """抽牌：噪声扫频的『唰』。"""
    n = int(p["dur"] * SR)
    t = np.arange(n) / SR
    cut = p["f0"] + (p["f1"] - p["f0"]) * np.sin(np.pi * t / t[-1]) ** 1.6
    s = lowpass_sweep(rng.standard_normal(n), cut)
    return s * env(n, 0.008, p["tau"])


def synth_play(rng, p) -> np.ndarray:
    """出牌：带泛音的敲击。"""
    b = p["base"]
    taper = p["tau"]
    partials = [
        (b, 1.0, taper),
        (b * p["ratio2"], 0.55, taper * 0.6),
        (b * p["ratio3"], 0.30, taper * 0.35),
        (b * p["ratio4"], 0.15, taper * 0.2),
    ]
    return modal(rng, p["dur"], partials, p.get("noise", 0.35))


def synth_click(rng, p) -> np.ndarray:
    """按钮：极短双正弦。"""
    n = int(p["dur"] * SR)
    t = np.arange(n) / SR
    s = np.sin(2 * np.pi * p["f"] * t) * np.exp(-t / p["tau"])
    s += 0.25 * np.sin(2 * np.pi * p["f"] * p.get("ratio", 1.8) * t) * np.exp(-t / (p["tau"] * 0.5))
    return s


def synth_turn(rng, p) -> np.ndarray:
    """回合切换：两声五度。"""
    n = int(p["dur"] * SR)
    out = np.zeros(n)
    for i, f in enumerate(p["notes"]):
        start = int(i * p["gap"] * SR)
        m = n - start
        if m <= 0:
            break
        t = np.arange(m) / SR
        tone = (np.sin(2 * np.pi * f * t) + 0.25 * np.sin(2 * np.pi * f * 2 * t)) * np.exp(-t / p["tau"])
        out[start:] += tone * (1.0 - 0.12 * i)
    return out


def synth_hurt(rng, p) -> np.ndarray:
    """受伤：下滑音 + 轻微失真。"""
    n = int(p["dur"] * SR)
    t = np.arange(n) / SR
    f = p["f0"] * np.exp(-t / p["drop"]) + p["floor"]
    ph = 2 * np.pi * np.cumsum(f) / SR
    body = np.sin(ph) * env(n, 0.004, p["tau"])
    grit = lowpass(rng.standard_normal(n), p.get("cutoff", 2600)) * env(n, 0.002, p["tau"] * 0.45)
    return np.tanh((body + grit * p.get("grit", 0.8)) * p.get("drive", 1.7))


SYNTHS = {
    "draw": synth_draw,
    "play": synth_play,
    "click": synth_click,
    "turn": synth_turn,
    "hurt": synth_hurt,
}

# 参数白名单：preset 里出现别的字段直接报错，防止 AI 编参数
ALLOWED = {
    "draw": {"dur", "f0", "f1", "tau"},
    "play": {"dur", "base", "tau", "ratio2", "ratio3", "ratio4", "noise"},
    "click": {"dur", "f", "tau", "ratio"},
    "turn": {"dur", "notes", "gap", "tau"},
    "hurt": {"dur", "f0", "drop", "floor", "tau", "cutoff", "grit", "drive"},
}

# 时长上限：单条音效不该长于这个（BGM 走另一条路，见 SKILL.md）
MAX_DUR = 2.0


# ---------------------------------------------------------------- 输出

def finalize(x: np.ndarray) -> np.ndarray:
    """去直流 -> 归一化到 PEAK_DBFS -> 淡入淡出。"""
    x = np.asarray(x, dtype=np.float64)
    if not np.all(np.isfinite(x)):
        raise ValueError("合成结果含 NaN/Inf")
    x = x - x.mean()
    peak = float(np.max(np.abs(x)))
    if peak < 1e-6:
        raise ValueError("合成结果是静音")
    x = x / peak * (10.0 ** (PEAK_DBFS / 20.0))
    f = max(int(FADE_S * SR), 1)
    if len(x) > 2 * f:
        x[:f] *= np.linspace(0.0, 1.0, f)
        x[-f:] *= np.linspace(1.0, 0.0, f)
    return x


def write_wav(path: str, x: np.ndarray) -> None:
    pcm = (np.clip(x, -1.0, 1.0) * 32767.0).astype("<i2")
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())


# ---------------------------------------------------------------- preset

def load_presets(only: str | None = None, preset_dir: str | None = None) -> list[dict]:
    preset_dir = preset_dir or PRESET_DIR
    if not os.path.isdir(preset_dir):
        sys.exit(f"找不到 preset 目录：{preset_dir}")
    presets = []
    for fn in sorted(os.listdir(preset_dir)):
        if not fn.endswith(".json"):
            continue
        # utf-8-sig：PowerShell / Windows 记事本存的 JSON 常带 BOM
        with open(os.path.join(preset_dir, fn), "r", encoding="utf-8-sig") as f:
            try:
                p = json.load(f)
            except json.JSONDecodeError as e:
                sys.exit(f"{fn} 不是合法 JSON：{e}")
        p["_file"] = fn
        if only and p.get("name") != only:
            continue
        presets.append(p)
    if only and not presets:
        sys.exit(f"没有名为 {only} 的 preset")
    return presets


def validate(p: dict) -> None:
    fn = p["_file"]
    for key in ("name", "synth", "params"):
        if key not in p:
            sys.exit(f"{fn} 缺字段 {key}")
    if p.get("kind", "sfx") != "sfx":
        sys.exit(f"{fn}: kind={p.get('kind')} 暂不支持（目前只做 sfx）")
    synth = p["synth"]
    if synth not in SYNTHS:
        sys.exit(f"{fn}: 未知 synth={synth}，可选：{', '.join(SYNTHS)}")
    unknown = set(p["params"]) - ALLOWED[synth]
    if unknown:
        sys.exit(f"{fn}: synth={synth} 不认识参数 {sorted(unknown)}；可用：{sorted(ALLOWED[synth])}")
    dur = p["params"].get("dur", 0)
    if dur > MAX_DUR:
        sys.exit(f"{fn}: dur={dur}s 超过单条音效上限 {MAX_DUR}s")


def render(p: dict, seeds: int) -> list[str]:
    name = p["name"]
    if name != os.path.basename(p["_file"])[:-5]:
        sys.exit(f"{p['_file']}: name={name} 必须和文件名一致")
    out = []
    for seed in range(1, seeds + 1):
        rng = np.random.default_rng(seed)
        x = finalize(SYNTHS[p["synth"]](rng, p["params"]))
        out.append((name, seed, x))
    return out


# ---------------------------------------------------------------- 主流程

def main() -> None:
    ap = argparse.ArgumentParser(description="preset -> wav 音效生成器")
    ap.add_argument("--seeds", type=int, default=3, help="每个音效生成几个随机变体（默认 3）")
    ap.add_argument("--only", help="只生成指定名字的 preset")
    ap.add_argument("--out", default=DEFAULT_OUT, help=f"输出目录（默认 {DEFAULT_OUT}）")
    ap.add_argument("--reel", help="额外拼一条试听带 wav 到这个路径")
    ap.add_argument("--list", action="store_true", help="只列 preset，不生成")
    ap.add_argument("--presets", help=f"preset 目录（默认 {PRESET_DIR}）")
    args = ap.parse_args()

    presets = load_presets(args.only, args.presets)
    for p in presets:
        validate(p)

    if args.list:
        for p in presets:
            print(f"{p['name']:<8} synth={p['synth']:<6} {p['_file']}")
        return

    os.makedirs(args.out, exist_ok=True)
    reel: list[np.ndarray] = []
    rows = []

    for p in presets:
        for name, seed, x in render(p, max(args.seeds, 1)):
            path = os.path.join(args.out, f"sfx_{name}_{seed:02d}.wav")
            write_wav(path, x)
            rows.append((name, seed, len(x) / SR, PEAK_DBFS))
            if seed == 1:
                reel.append(x)
                reel.append(np.zeros(int(0.22 * SR)))
        reel.append(np.zeros(int(0.5 * SR)))

    for name, seed, dur, peak in rows:
        print(f"  {name:<8} seed={seed:02d}  {dur:5.3f}s  {peak:+.1f} dBFS")
    print(f"\n{len(rows)} 个 wav -> {args.out}")

    if args.reel:
        os.makedirs(os.path.dirname(os.path.abspath(args.reel)), exist_ok=True)
        write_wav(args.reel, np.concatenate(reel))
        print(f"试听带 -> {args.reel}")


if __name__ == "__main__":
    main()
