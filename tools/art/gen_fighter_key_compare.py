# -*- coding: utf-8 -*-
"""C-20 对比图：player_fighter.png 原样 vs 把接近纯黑的背景抠成透明（只出图，不替换素材）。

输出 assets/draft/player_fighter_key_compare.png：
  左 = 原图（512x512，全不透明） 中 = 抠背景后 右 = 抠后叠在深色卡底上的效果
"""
import os
import numpy as np
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SRC = os.path.join(ROOT, "assets", "pixel", "player_fighter.png")
OUT = os.path.join(ROOT, "assets", "draft", "player_fighter_key_compare.png")

im = Image.open(SRC).convert("RGBA")
a = np.array(im)
rgb = a[:, :, :3].astype(np.int16)
# 背景判定：三通道都很暗（亮灰底其实是"接近黑"，人像是亮色剪影）
lum = rgb.max(axis=2)
keyed = a.copy()
mask = lum <= 24
keyed[mask, 3] = 0
keyed_img = Image.fromarray(keyed, "RGBA")

Z = 2
small = im.resize((im.width // Z, im.height // Z), Image.NEAREST)
small_key = keyed_img.resize((im.width // Z, im.height // Z), Image.NEAREST)

# 第三格：抠后叠在卡身色（PANEL 20,18,26）上
card = Image.new("RGBA", small_key.size, (33, 36, 46, 255))
card.alpha_composite(small_key)

pad = 12
w = small.width * 3 + pad * 4
h = small.height + pad * 2 + 28
out = Image.new("RGB", (w, h), (12, 12, 14))
out.paste(small.convert("RGB"), (pad, pad + 24))
out.paste(small_key.convert("RGB"), (pad * 2 + small.width, pad + 24))
out.paste(card.convert("RGB"), (pad * 3 + small.width * 2, pad + 24))
out.save(OUT)
print("saved", OUT, out.size, "keyed px:", int(mask.sum()), "/", mask.size)
