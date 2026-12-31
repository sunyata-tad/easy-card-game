#!/usr/bin/env python3
"""按钮三方向候选图 + 2x 放大对照。

产物：
    assets/draft/button_candidates.png   1x 真实尺寸，3 方向 × (主/图标/次) × 3 态
    assets/draft/button_zoom.png         2x 原生渲染（同参数 ×2，不是拉大）

三个方向：
    A 凸起铭牌  顶部 1px 高光 · 底部 2px 暗边 · 外金内暗双线 · 轻微浮起
    B 凹槽      内阴影 · 底部 1px 反光 · 像嵌进面板
    C 发光描线  极暗底 · 克制的暗金外发光 · hover 时描边亮起

用法：python tools/art/buttons.py
"""
from __future__ import annotations

import os
import sys

from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import ui_parts as U  # noqa: E402

PROJECT = os.path.abspath(os.path.join(HERE, "..", ".."))
DRAFT = os.path.join(PROJECT, "assets", "draft")

BG = (0x15, 0x17, 0x1F)
LABEL_COL = 150
COL_X = 24 + LABEL_COL            # 第一列按钮左边
GAP = 24
STATES = ["normal", "hover", "pressed"]
STATE_CN = {"normal": "常态", "hover": "悬停", "pressed": "按下"}

SECTIONS = [
    ("A", "凸起铭牌", "顶部 1px 高光 · 底部 2px 暗边 · 外金内暗双线",
     "实现成本：纯 StyleBoxFlat 参数可做（3–4 层嵌套，无贴图；嫌节点多就压成 1 张 9-patch）"),
    ("B", "凹槽", "内阴影 + 底部 1px 反光 · 像嵌进面板",
     "实现成本：需要 1 张 9-patch（内阴影是渐变，参数做不出）"),
    ("C", "发光描线", "极暗底 + 克制的暗金外发光 · hover 描边亮起",
     "实现成本：需要 1 张 9-patch（外发光），强度用 modulate 调"),
]

ROWS = [
    ("主按钮·文字", 160, 40, 16, None),
    ("主按钮·图标+文字", 160, 40, 16, "arrow_tip"),
    ("次按钮·文字", 120, 32, 13, None),
]

W1 = COL_X + 160 * 3 + GAP * 2 + 24     # 1x 画布宽
H1 = 916


def make(k: float) -> Image.Image:
    img = Image.new("RGBA", (int(W1 * k), int(H1 * k)), BG + (255,))
    K = lambda v: v * k  # noqa: E731

    U.draw_text(img, (K(24), K(18)), "按钮三方向候选 · 1x 真实尺寸" if k == 1 else
                "按钮三方向候选 · 2x 原生渲染（同参数 ×2）", int(16 * k), U.TEXT_COLOR)
    U.draw_text(img, (K(24), K(42)), "三态只有参数差异：不缩放、不挤压；pressed 只下移 1px",
                int(13 * k), U.MUTED)

    # 状态列头
    for i, st in enumerate(STATES):
        cx = COL_X + i * (160 + GAP) + 80
        U.draw_text(img, (K(cx), K(74)), f"{st}  {STATE_CN[st]}", int(13 * k), U.MUTED,
                    anchor="ct")

    y = 100
    for style, name, desc, cost in SECTIONS:
        U.draw_text(img, (K(24), K(y)), f"{style}  {name}", int(16 * k), U.GOLD)
        U.draw_text(img, (K(24 + 118), K(y + 2)), desc, int(13 * k), U.MUTED)
        U.draw_text(img, (K(24), K(y + 24)), cost, int(13 * k), U.TEXT_COLOR)
        y += 52

        for rname, bw, bh, fsz, icon in ROWS:
            U.draw_text(img, (K(24), K(y + bh / 2 - 18)), rname, int(13 * k), U.TEXT_COLOR)
            U.draw_text(img, (K(24), K(y + bh / 2 + 2)), f"{bw}×{bh}", int(11 * k), U.MUTED)
            for i, st in enumerate(STATES):
                x = COL_X + i * (160 + GAP) + (160 - bw) / 2.0
                U.draw_button(img, style, st, (x, y, bw, bh), "结束回合", fsz,
                              icon=icon, icon_size=16, k=k)
            y += bh + 24
        y += 26

    U.draw_text(img, (K(24), K(H1 - 28)),
                "图标取上一轮 arrow_tip 同族：2px 线性、圆角端头，16px 使用；背景 #15171F 只用于对比，不代表游戏内底色",
                int(11 * k), U.MUTED)
    return img


def main():
    os.makedirs(DRAFT, exist_ok=True)
    a = make(1.0).convert("RGB")
    b = make(2.0).convert("RGB")
    p1 = os.path.join(DRAFT, "button_candidates.png")
    p2 = os.path.join(DRAFT, "button_zoom.png")
    a.save(p1)
    b.save(p2)
    print("candidates:", p1, a.size)
    print("zoom:", p2, b.size)


if __name__ == "__main__":
    main()
