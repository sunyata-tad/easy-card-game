---
id: 2026-10-29-energy-dots-three-state-display
title: 资源/能量圆点三态图形化显示——lit(可用)/used(已消耗)/dark(未解锁)的逐点更新模式
category: coding-pattern
nature: technique
created_at: 2026-10-29T20:18:45
updated_at: 2026-10-29T21:52:35
tags: [godot, energy-dots, ui-indicator, three-state, resource-display, panel]
keywords: 能量圆点, 资源指示器, 三态, lit, used, dark, StyleBoxFlat, Panel, update_energy_display, available, max, used, 圆点颜色, 图形化资源, Godot, UI
problem_patterns: 能量用数字显示不够直观, 资源圆点只有亮灭两态无法区分已消耗与未解锁, 圆点更新逻辑与战斗状态不同步
source_sessions: ses_e7dd8b4d0ffetvlcmF2i0tPtQ0
project: card
severity: low
quality_score: 82
hit_count: 1
last_hit_at: 2026-10-30T16:48:37
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-28-battle-ui-left-right-layout-multi-character-slot, 2026-10-22-battle-system-redesign-small-deck-energy-speed, 2026-10-29-card-cost-label-zero-cost-visibility]
---

# 资源/能量圆点三态图形化显示——lit(可用)/used(已消耗)/dark(未解锁)的逐点更新模式

## Scenario
回合制卡牌游戏中，玩家每回合有能量/费用上限（如 3 点），出牌消耗能量。用数字 "2/3" 显示能量不够直观，改用一排小圆点图形化指示：亮圆点代表可用能量、灰圆点代表本回合已消耗、暗圆点代表超出上限的未解锁槽位。难点在于圆点有三态而非简单亮灭，且每回合开始时需根据 `available`/`max`/`used` 三个参数同步刷新所有圆点颜色。

## Key Signals
- 能量用 Label 数字显示，玩家需心算 "还剩几点" 才知道能否出牌。
- 圆点只有亮/灭两态，已消耗的能量与从未拥有的能量槽视觉上无法区分。
- 出牌后圆点未即时变灰，或回合开始时圆点未重置为全亮。

## Essence
能量圆点是三态指示器，每个圆点的状态由其在序列中的位置 `i` 与三个参数的关系决定：

- `i < available` → **lit**（亮，当前可用，金黄色如 `#F0CC4C`）
- `available <= i < available + used` → **used**（灰，本回合已消耗，如 `#66664B`）
- `i >= available + used` → **dark**（暗，未解锁/超出上限，如 `#262633`）

圆点总数等于 `max`。每个圆点是一个小 Panel（如 7×7px）配 StyleBoxFlat，通过切换 StyleBoxFlat 的 `bg_color` 实现三态。更新函数签名 `update_energy_display(available: int, max: int, used: int)` 遍历所有圆点子节点按上述规则着色。

## Approach
1. 在角色槽位容器中创建一个 HBoxContainer 作为圆点容器，按 `max` 预生成 `max` 个 Panel 子节点（7×7px），每个 Panel 设 `StyleBoxFlat` 作为背景。
2. 定义三色常量：`COLOR_LIT = Color("#F0CC4C")`、`COLOR_USED = Color("#66664B")`、`COLOR_DARK = Color("#262633")`。
3. 实现 `update_energy_display(available, max, used)`：遍历圆点容器子节点，对第 `i` 个圆点按 `i < available` / `available <= i < available+used` / `else` 三段着色，直接修改其 StyleBoxFlat 的 `bg_color`（若共享同一 StyleBoxFlat 实例则需 `duplicate()` 或每圆点独立实例）。
4. 在回合开始时调用 `update_energy_display(max_energy, max_energy, 0)`（全亮）；出牌消耗后调用 `update_energy_display(remaining, max_energy, used)`。

```gdscript
const COLOR_LIT  := Color("#F0CC4C")
const COLOR_USED := Color("#66664B")
const COLOR_DARK := Color("#262633")

func update_energy_display(available: int, max_val: int, used: int) -> void:
    for i in range(energy_dots_container.get_child_count()):
        var dot: Panel = energy_dots_container.get_child(i)
        var style: StyleBoxFlat = dot.get_theme_stylebox("panel")
        if i < available:
            style.bg_color = COLOR_LIT
        elif i < available + used:
            style.bg_color = COLOR_USED
        else:
            style.bg_color = COLOR_DARK
        dot.add_theme_stylebox_override("panel", style)
```

## Faster Next Time
- 检查圆点 Panel 是否共享同一个 StyleBoxFlat 实例：共享实例修改 `bg_color` 会导致所有圆点同色，需 `duplicate()` 或在 `_ready` 中为每个圆点创建独立 StyleBoxFlat。
- 回合开始时先重置 `used = 0` 再调用更新，避免残留上回合的灰圆点。
- 若 `max` 会动态变化（如升级增加能量上限），需同步增删圆点子节点而非仅改色。

## Applicability Boundaries
- 适用于资源上限较小（≤10）且需直观展示消耗过程的场景；上限过大时圆点太多不如数字。
- 三态区分的前提是 "已消耗" 与 "未解锁" 在游戏语义上有区别且玩家需感知；若两者无实际区别可退化为两态（lit/dark）。
- 每圆点独立 StyleBoxFlat 实例是 Godot 主题系统的约束，非语言规范保证。

## Evidence or Examples
- 本项目（card）战斗界面玩家槽位使用 7×7px Panel 圆点，颜色 `#F0CC4C`/`#66664B`/`#262633`，容器为 HBoxContainer。
- 圆点随角色槽位放置（非全局浮动），与血条/角色头像同属一个 VBoxContainer，见 `architecture/2026-10-28-battle-ui-left-right-layout-multi-character-slot`。
- 能量系统设计背景见 `architecture/2026-10-22-battle-system-redesign-small-deck-energy-speed`（小卡组 + 能量 + 速度掷骰）。