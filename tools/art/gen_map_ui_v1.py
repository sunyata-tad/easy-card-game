# -*- coding: utf-8 -*-
"""地图界面"换皮"样张（map_ui_v1）：布局完全照旧，只换像素样式 + 12/24 字号 + 16x16 类型图标。

坐标全部来自 assets/draft/map_before.png 的实测：
  顶栏四个按钮 88x34  y1..34，x = 0 / 97 / 965 / 1063
  地点名居中 x=576，24px
  描述行 12px，y≈40
  地图区 y 135..414（原 ColorRect 0.04,0.05,0.1,0.72）
  三个节点按钮 100x34，x=526，y=193 / 257 / 321
  "这里有：" y≈524、"这里没有可交互的东西" y≈552
  日志框 x 0..340，y 496..648
背景沿用 battle_bg.png（地图屏实际用的就是它）+ 原样 20% 暗色叠加，不换图。
"""
import os
import sys

from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
PROJECT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)

from gen_map_mock import ICONS, INK, PANEL, FACE, GOLD_D, GOLD, GOLD_L, MUTED_D  # noqa: E402

FONT = os.path.join(PROJECT, "assets", "fonts", "zpix.ttf")
BG = os.path.join(PROJECT, "assets", "backgrounds", "battle_bg.png")
DRAFT = os.path.join(PROJECT, "assets", "draft")
SIZE = (1152, 648)

# 顶栏按钮实测矩形
HEADER_BTNS = [(0, 1, 88, 34, "状态"), (97, 1, 89, 34, "遗物"),
               (965, 1, 89, 34, "设置"), (1063, 1, 88, 34, "地图")]
# 节点按钮实测矩形（100x34）
NODE_BTNS = [(526, 193, "第2层", "floor", False),
             (526, 257, "第1层", "floor", True),
             (526, 321, "营地", "camp", False)]


def pixel_panel(d, x, y, w, h, border=GOLD_D, fill=PANEL, thick=2, alpha_fill=235):
    """2dw 像素面板：外框 border，内部 fill。坐标均为屏幕 px（偶数）。"""
    d.rectangle([x, y, x + w - 1, y + h - 1], fill=fill + (alpha_fill,) if False else fill)
    for i in range(thick):
        d.rectangle([x + i, y + i, x + w - 1 - i, y + h - 1 - i], outline=border)


def icon_floor(d, x, y, c):
    """楼层图标：向上的双箭头（表示"上一层"）"""
    for row in range(5):
        rect_w = 2 + row * 2
        d.rectangle([x + 8 - rect_w // 2, y + 3 + row, x + 8 + rect_w // 2, y + 3 + row], fill=c)
    for row in range(5):
        rect_w = 2 + row * 2
        d.rectangle([x + 8 - rect_w // 2, y + 11 + row, x + 8 + rect_w // 2, y + 11 + row], fill=c)


ICON_FN = {"floor": icon_floor, "camp": ICONS["camp"], "battle": ICONS["battle"],
           "elite": ICONS["elite"], "boss": ICONS["boss"], "event": ICONS["event"]}


def draw_icon(img, kind, cx, cy, size, color):
    """16x16 图标：把 24dw 的图形缩到 16x16（最近邻 + 居中裁剪）。"""
    tmp = Image.new("RGBA", (24, 24), (0, 0, 0, 0))
    ICON_FN[kind](ImageDraw.Draw(tmp), 0, 0, color)
    tmp = tmp.crop((4, 4, 20, 20))
    img.alpha_composite(tmp, (cx - 8, cy - 8))


def main():
    bgimg = Image.open(BG).convert("RGB")
    # STRETCH_KEEP_ASPECT_COVERED
    scale = max(SIZE[0] / bgimg.width, SIZE[1] / bgimg.height)
    bgimg = bgimg.resize((int(bgimg.width * scale), int(bgimg.height * scale)), Image.LANCZOS)
    ox = (bgimg.width - SIZE[0]) // 2
    oy = (bgimg.height - SIZE[1]) // 2
    bgimg = bgimg.crop((ox, oy, ox + SIZE[0], oy + SIZE[1]))

    out = bgimg.convert("RGBA")
    # 原样 20% 暗色叠加
    overlay = Image.new("RGBA", SIZE, (int(0.02 * 255), int(0.025 * 255), int(0.05 * 255), int(0.2 * 255)))
    out.alpha_composite(overlay)

    # 地图区（原 ColorRect 0.04,0.05,0.1,0.72）
    area = Image.new("RGBA", (1152, 280), (int(0.04 * 255), int(0.05 * 255), int(0.1 * 255), int(0.72 * 255)))
    out.alpha_composite(area, (0, 135))

    d = ImageDraw.Draw(out)
    f12 = ImageFont.truetype(FONT, 12)
    f24 = ImageFont.truetype(FONT, 24)
    bright = (int(0.98 * 255), int(0.95 * 255), int(0.88 * 255))
    mid = (int(0.72 * 255), int(0.70 * 255), int(0.66 * 255))
    dim = (int(0.55 * 255), int(0.55 * 255), int(0.6 * 255))

    # ---- 地图区上下细线（像素分隔）
    d.rectangle([0, 134, 1151, 135], fill=(52, 46, 34))
    d.rectangle([0, 414, 1151, 415], fill=(52, 46, 34))

    # ---- 顶栏四个按钮
    for (x, y, w, h, text) in HEADER_BTNS:
        pixel_panel(d, x, y, w, h, GOLD_D, (20, 18, 26), 2)
        tw = d.textlength(text, font=f12)
        d.text((x + (w - tw) / 2, y + (h - 15) / 2), text, font=f12, fill=bright)

    # ---- 地点名（24，居中）
    title = "第1层"
    tw = d.textlength(title, font=f24)
    d.text((576 - tw / 2, 6), title, font=f24, fill=bright)

    # ---- 描述行
    d.text((8, 40), "无尽的试炼之塔，第 1 层。哥布林挡在了前方！", font=f12, fill=mid)

    # ---- 三个节点按钮（位置/尺寸照旧，只换皮 + 右侧 16x16 类型图标）
    for (x, y, text, kind, is_current) in NODE_BTNS:
        fill = (26, 23, 34) if not is_current else (34, 30, 44)
        pixel_panel(d, x, y, 100, 34, GOLD if is_current else GOLD_D, fill, 2)
        color = GOLD_L if is_current else bright
        # 文字垂直居中、图标靠右
        d.text((x + 12, y + (34 - 15) / 2), text, font=f12, fill=color)
        draw_icon(out, kind, x + 82, y + 17, 16, color)

    # ---- 交互物区
    d.text((8, 522), "这里有：", font=f12, fill=bright)
    d.text((8, 550), "这里没有可交互的东西", font=f12, fill=mid)

    # ---- 日志框（x 0..340, y 496..648）
    panel = Image.new("RGBA", (342, 152), (10, 10, 16, int(0.86 * 255)))
    out.alpha_composite(panel, (0, 496))
    d = ImageDraw.Draw(out)
    d.rectangle([0, 496, 341, 647], outline=GOLD_D)
    d.rectangle([2, 498, 339, 645], outline=(46, 40, 30))
    d.text((8, 502), "探索日志", font=f12, fill=mid)
    d.text((8, 524), "你进入了第1层", font=f12, fill=(150, 150, 156))
    d.text((8, 542), "你与第1层的敌人展开战斗！", font=f12, fill=(150, 150, 156))
    d.text((8, 560), "敌人阻拦了你，无法前进！", font=f12, fill=(150, 150, 156))

    out.convert("RGB").save(os.path.join(DRAFT, "map_ui_v1.png"))
    print("saved map_ui_v1.png")

    # ---- 上旧下新对比图
    before = Image.open(os.path.join(DRAFT, "map_before.png")).convert("RGB")
    after = out.convert("RGB")
    z = 0.5
    hw, hh = int(SIZE[0]), int(SIZE[1] // 2)
    bs = before.resize((hw // 2, SIZE[1] // 2), Image.NEAREST)
    as_ = after.resize((hw // 2, SIZE[1] // 2), Image.NEAREST)
    canvas = Image.new("RGB", (hw, SIZE[1] // 2 + 24 + hh // 2 + 24), (12, 12, 14))
    dd = ImageDraw.Draw(canvas)
    dd.text((8, 4), "BEFORE（原界面）", font=f12, fill=(255, 160, 160))
    canvas.paste(bs, (0, 22))
    dd.text((8, 22 + hh // 2 + 4), "AFTER（只换皮：像素框 + 12/24 字 + 16x16 类型图标）", font=f12, fill=(160, 255, 180))
    canvas.paste(as_, (0, 22 + hh // 2 + 22))
    canvas.save(os.path.join(DRAFT, "map_ui_v1_before_after.png"))
    print("saved map_ui_v1_before_after.png", canvas.size)


if __name__ == "__main__":
    main()
