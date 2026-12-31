# -*- coding: utf-8 -*-
"""统计战斗屏范围内的字号字面量（改前基线）。"""
import collections
import io
import re

FILES = [
    "scripts/battle/ui_controller.gd",
    "scripts/ui/card_ui.gd",
    "scripts/ui/actor_slot.gd",
    "scripts/ui/dice_hex.gd",
    "scripts/ui/pixel_button.gd",
    "scripts/ui/pixel_bar.gd",
    "scripts/ui/pixel_arrow.gd",
    "scripts/ui/pixel_style.gd",
    "scenes/Card.tscn",
    "scenes/ActorSlot.tscn",
    "scenes/BattleScene.tscn",
]
P1 = re.compile(r'font_size"?\]?\s*[=:]\s*(\d+)')
P2 = re.compile(r'add_theme_font_size_override\([^,]+,\s*(\d+)')
P3 = re.compile(r'const\s+\w*FONT\w*\s*[:=][^=]*?(\d+)\s*$', re.M)

inv = collections.Counter()
per = {}
for f in FILES:
    try:
        s = io.open(f, encoding="utf-8").read()
    except OSError:
        continue
    hits = [int(m) for m in P1.findall(s)]
    hits += [int(m) for m in P2.findall(s)]
    if hits:
        per[f] = sorted(hits)
        inv.update(hits)

print("战斗屏范围内当前字号：")
for f, v in per.items():
    print("  %-40s %s" % (f, v))
print("distinct sizes:", sorted(inv))
print("total literals:", sum(inv.values()))
print("count per size:", dict(sorted(inv.items())))
