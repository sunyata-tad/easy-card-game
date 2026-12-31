# -*- coding: utf-8 -*-
"""地图节点类型图标：8x8 dw 点阵（显示 16x16 屏幕 px，2px 一个 dw 点）。

为什么是 8x8 dw：按钮高 34px，16x16 屏幕图标 = 8x8 dw；正好落在 2px 网格上，
放大后是硬边。用 24dw 的旧图标缩到 16px 会糊。
输出：assets/map/icon_<kind>.png（16x16 屏幕 px，透明底）
"""
import os

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUTDIR = os.path.join(ROOT, "assets", "map")
INK = (12, 11, 16)
FG = (232, 226, 212)

# 8x8 masks（. 透明 / # 主色）
MASKS = {
    "battle": [   # 剑
        "....##..",
        "....##..",
        "...###..",
        ".####...",
        "..###...",
        "..##....",
        ".##.....",
        ".#......",
    ],
    "elite": [    # 星
        "...##...",
        "...##...",
        "..####..",
        "########",
        "########",
        "..####..",
        "...##...",
        "...##...",
    ],
    "boss": [     # 骷髅
        "..####..",
        ".######.",
        "##.##.##",
        "##.##.##",
        ".######.",
        "..####..",
        ".#.##.#.",
        "........",
    ],
    "chest": [    # 宝箱
        "........",
        ".######.",
        "#######.",
        "###..###",
        "#######.",
        "###..###",
        "########",
        ".######.",
    ],
    "camp": [     # 篝火
        "...##...",
        "..####..",
        "..####..",
        ".######.",
        "########",
        ".######.",
        "##.##.##",
        ".##..##.",
    ],
    "event": [    # 问号
        ".#####..",
        "##...##.",
        ".....##.",
        "...###..",
        "..###...",
        "..##....",
        "........",
        "..##....",
    ],
}


def main():
    os.makedirs(OUTDIR, exist_ok=True)
    for kind, mask in MASKS.items():
        im = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
        px = im.load()
        for y in range(8):
            for x in range(8):
                if mask[y][x] == "#":
                    for dy in range(2):
                        for dx in range(2):
                            px[x * 2 + dx, y * 2 + dy] = FG + (255,)
        p = os.path.join(OUTDIR, "icon_%s.png" % kind)
        im.save(p)
        print("wrote", p)


if __name__ == "__main__":
    main()
