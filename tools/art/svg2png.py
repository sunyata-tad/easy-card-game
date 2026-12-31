#!/usr/bin/env python3
"""SVG -> PNG 栅格化（用 Godot 自带的 SVG 解析，不依赖任何第三方包）

为什么用 Godot：本机 pip 连不上 pypi，装不了 cairosvg / resvg；而 Godot 4 的
`Image.load_svg_from_string()` 本来就在，且和游戏内导入是同一套 svg 解析器，
栅格化结果与游戏里看到的一致。

用法：
    python assets/art/svg2png.py --in assets/svg --out assets/ui
    python assets/art/svg2png.py --in assets/svg/potion.svg --out assets/ui --scale 2
    python assets/art/svg2png.py --in assets/svg --out out --scale 4 --dry-run

注意：Godot 启动时会往 user:// 写日志，受限环境下会直接失败；本脚本把 APPDATA /
LOCALAPPDATA 指到项目内的 .cache，既避开权限问题，也不污染用户的 AppData。
"""
from __future__ import annotations

import argparse
import glob
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
PROJECT = os.path.abspath(os.path.join(HERE, "..", ".."))
CACHE = os.path.join(PROJECT, "assets", ".cache")
RASTER_PROJECT = os.path.join(CACHE, "godot_raster")
APPDATA = os.path.join(CACHE, "appdata")

PROJECT_GODOT = """config_version=5

[application]

config/name="dsh-svg-raster"
"""

RASTER_GD = """extends SceneTree

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 3:
		print("ARGS_FAIL")
		quit(1)
		return
	var src: String = args[0]
	var dst: String = args[1]
	var scale := float(args[2])
	var txt := FileAccess.get_file_as_string(src)
	if txt.is_empty():
		print("READ_FAIL ", src)
		quit(1)
		return
	var img := Image.new()
	var err := img.load_svg_from_string(txt, scale)
	if err != OK:
		print("SVG_FAIL ", err)
		quit(1)
		return
	err = img.save_png(dst)
	print("OK " if err == OK else "SAVE_FAIL ")
	quit(0 if err == OK else 1)
"""


def find_godot() -> str:
    env = os.environ.get("GODOT_BIN")
    if env and os.path.isfile(env):
        return env
    d = PROJECT
    for _ in range(4):
        hits = glob.glob(os.path.join(d, "Godot*", "*_console.exe"))
        if not hits:
            hits = glob.glob(os.path.join(d, "Godot*", "Godot*.exe"))
            hits = [h for h in hits if "console" in h] or hits
        if hits:
            return sorted(hits)[-1]
        d = os.path.dirname(d)
    sys.exit(
        "找不到 Godot 可执行文件。设置环境变量 GODOT_BIN 指向 Godot*_console.exe，"
        "或把 Godot 放在项目上几级目录里。"
    )


def ensure_raster_project() -> None:
    os.makedirs(RASTER_PROJECT, exist_ok=True)
    pg = os.path.join(RASTER_PROJECT, "project.godot")
    if not os.path.isfile(pg):
        with open(pg, "w", encoding="utf-8") as f:
            f.write(PROJECT_GODOT)
    gd = os.path.join(RASTER_PROJECT, "raster.gd")
    if not os.path.isfile(gd):
        with open(gd, "w", encoding="utf-8") as f:
            f.write(RASTER_GD)
    os.makedirs(APPDATA, exist_ok=True)


def collect(src: str) -> list[str]:
    if os.path.isfile(src):
        return [os.path.abspath(src)]
    if not os.path.isdir(src):
        sys.exit(f"输入不存在：{src}")
    files = sorted(glob.glob(os.path.join(src, "**", "*.svg"), recursive=True))
    if not files:
        sys.exit(f"{src} 下没有 .svg")
    return [os.path.abspath(f) for f in files]


def rasterize(godot: str, svg: str, out_png: str, scale: float) -> tuple[bool, str]:
    env = dict(os.environ)
    env["APPDATA"] = APPDATA
    env["LOCALAPPDATA"] = APPDATA
    cmd = [
        godot,
        "--headless",
        "--path", RASTER_PROJECT,
        "--script", "res://raster.gd",
        "--",
        svg, out_png, str(scale),
    ]
    proc = subprocess.run(cmd, env=env, capture_output=True, text=True, encoding="utf-8", errors="replace")
    ok = os.path.isfile(out_png) and os.path.getsize(out_png) > 0
    detail = ""
    for line in (proc.stdout or "").splitlines():
        if line.startswith(("OK", "SVG_FAIL", "READ_FAIL", "SAVE_FAIL", "ARGS_FAIL")):
            detail = line.strip()
    if not ok and not detail:
        tail = ((proc.stderr or "") + (proc.stdout or "")).strip().splitlines()[-3:]
        detail = " | ".join(tail)
    return ok, detail


def main() -> None:
    ap = argparse.ArgumentParser(description="SVG -> PNG（走 Godot）")
    ap.add_argument("--in", dest="src", required=True, help="svg 文件或目录（递归）")
    ap.add_argument("--out", dest="out", required=True, help="输出目录")
    ap.add_argument("--scale", type=float, default=1.0, help="栅格化倍数（默认 1.0 = viewBox 尺寸）")
    ap.add_argument("--dry-run", action="store_true", help="只列要做的事，不执行")
    args = ap.parse_args()

    files = collect(args.src)
    godot = find_godot()
    print(f"godot: {godot}")
    print(f"{len(files)} 个 svg, scale={args.scale}, out={args.out}")

    if args.dry_run:
        for f in files:
            print("  ", f)
        return

    ensure_raster_project()
    os.makedirs(args.out, exist_ok=True)

    fails = 0
    for f in files:
        name = os.path.splitext(os.path.basename(f))[0]
        out_png = os.path.abspath(os.path.join(args.out, name + ".png"))
        ok, detail = rasterize(godot, f, out_png, args.scale)
        if ok:
            print(f"  OK   {name}.png  {os.path.getsize(out_png)} B")
        else:
            fails += 1
            print(f"  FAIL {name}  {detail}")

    print(f"\n{len(files) - fails} 成功 / {fails} 失败")
    sys.exit(1 if fails else 0)


if __name__ == "__main__":
    main()
