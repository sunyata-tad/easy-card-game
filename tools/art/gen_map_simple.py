# -*- coding: utf-8 -*-
"""地图"朴素版"形式样张：所有节点同尺寸同外观，信息全部在上方信息区。

硬规则（来自用户澄清）：
  1. 所有节点一模一样：24x24 dw、同外观、同图标规格；不做卡片/放大/角标/节点挂描述
  2. 信息全在上方：层数 / 当前地点的交互对象 / 一行描述
  3. 当前节点**完全无差别**，靠"在画面正中"定位（先做这版；读不出再加 1dw 亮边）
  4. 连线 2dw，边缘到边缘；8 方位不变
  5. 走到邻居 → 整图平移

输出：map_form_simple_single.png（单出口）/ map_form_simple_fork.png（三岔口）
"""
import os
import sys

from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
PROJECT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)

from gen_map_mock import ICONS, GOLD_D, MUTED_D, state_colors  # noqa: E402
from gen_map_forms import DIRS, dim_nebula, dashed, edge_point, rect  # noqa: E402

FONT = os.path.join(PROJECT, "assets", "fonts", "zpix.ttf")
DRAFT = os.path.join(PROJECT, "assets", "draft")

DW_W, DW_H = 576, 324
CX, CY = 288, 168          # 节点图中心（dw）：略低于屏幕中线，给上方信息区让位
NODE = 24

# 所有节点同一套颜色——这就是"一模一样"
NODE_FILL = (24, 22, 30)
NODE_BORDER = (120, 106, 78)
NODE_ICON = (232, 226, 212)


def label(d, text, xy, size=12, color=(210, 210, 220)):
    d.text(xy, text, font=ImageFont.truetype(FONT, size), fill=color)


def node(layer, kind, cx, cy):
    d = ImageDraw.Draw(layer)
    x, y = int(cx) - NODE // 2, int(cy) - NODE // 2
    x -= x % 2
    y -= y % 2
    rect(d, x, y, NODE, NODE, NODE_FILL)
    d.rectangle([x, y, x + NODE - 1, y + NODE - 1], outline=NODE_BORDER, width=1)
    ICONS[kind](d, x, y, NODE_ICON)


def link(layer, a_xy, b_xy):
    d = ImageDraw.Draw(layer)
    a = edge_point(a_xy[0], a_xy[1], NODE, NODE, b_xy[0], b_xy[1])
    b = edge_point(b_xy[0], b_xy[1], NODE, NODE, a_xy[0], a_xy[1])
    d.line([a, b], fill=(150, 142, 120), width=2)


def info_area(out, layer_no, interact, desc):
    """上方信息区：层数 + 交互对象 + 一行描述（屏幕坐标）。"""
    d = ImageDraw.Draw(out)
    bright = (int(0.98 * 255), int(0.95 * 255), int(0.88 * 255))
    mid = (int(0.72 * 255), int(0.70 * 255), int(0.66 * 255))
    label(d, "第 %d 层" % layer_no, (24, 12), 24, bright)
    label(d, "交互对象：%s" % interact, (600, 20), 12, (220, 214, 198))
    label(d, "描述：%s" % desc, (24, 48), 12, mid)
    # 细分隔线（信息区下边界）
    d.line([(24, 70), (1128, 70)], fill=(52, 48, 40), width=1)


def log_box(out, lines):
    d = ImageDraw.Draw(out)
    bx, by, bw, bh = 16, DW_H * 2 - 124, 300, 108
    d.rectangle([bx, by, bx + bw, by + bh], fill=(10, 10, 14))
    d.rectangle([bx, by, bx + bw, by + bh], outline=(44, 44, 56), width=1)
    label(d, "探索日志", (bx + 8, by + 6), 12, (int(0.72 * 255), int(0.70 * 255), int(0.66 * 255)))
    for i, line in enumerate(lines):
        label(d, line, (bx + 8, by + 26 + i * 18), 12, (int(0.6 * 255), int(0.6 * 255), int(0.62 * 255)))


def render(nodes, links, layer_no, interact, desc, log, out_name, title):
    """nodes: {key: {"kind", "name", "pos": (x, y)}}，pos 为 dw 坐标。"""
    out = dim_nebula().convert("RGBA")
    layer = Image.new("RGBA", (DW_W, DW_H), (0, 0, 0, 0))
    for a, b in links:
        link(layer, nodes[a]["pos"], nodes[b]["pos"])
    for key, nd in nodes.items():
        node(layer, nd["kind"], nd["pos"][0], nd["pos"][1])
    out.alpha_composite(layer.resize((DW_W * 2, DW_H * 2), Image.NEAREST))

    info_area(out, layer_no, interact, desc)
    d = ImageDraw.Draw(out)
    for key, nd in nodes.items():
        x, y = nd["pos"]
        label(d, nd["name"], (x * 2 - 12, y * 2 + 26), 12, (206, 206, 216))
    log_box(out, log)
    label(d, title, (880, 12), 12, (120, 150, 190))

    p = os.path.join(DRAFT, out_name)
    out.convert("RGB").save(p)
    print("saved", p, out.size)


def main():
    def at(key):
        dx, dy = (0, 0) if key == "c" else DIRS[key]
        return (CX + dx, CY + dy)

    single = {
        "c": {"kind": "battle", "name": "第1层", "pos": at("c")},
        "e": {"kind": "battle", "name": "第2层", "pos": at("e")},
    }
    render(single, [("c", "e")], 1, "哥布林挡在前面",
           "无尽的试炼之塔，第 1 层。", ["你进入了第1层", "与第1层敌人交战"],
           "map_form_simple_single.png", "地图形式样张 · 单出口（非实机）")

    fork = {
        "c": {"kind": "camp", "name": "营地", "pos": at("c")},
        "n": {"kind": "elite", "name": "精英", "pos": at("n")},
        "e": {"kind": "battle", "name": "战斗", "pos": at("e")},
        "s": {"kind": "event", "name": "事件", "pos": at("s")},
    }
    render(fork, [("c", "n"), ("c", "e"), ("c", "s")], 2, "篝火亮着，可以休息",
           "一处相对安全的角落，火还没灭。", ["你在营地休息", "选择下一个方向"],
           "map_form_simple_fork.png", "地图形式样张 · 三岔口（非实机）")


if __name__ == "__main__":
    main()
