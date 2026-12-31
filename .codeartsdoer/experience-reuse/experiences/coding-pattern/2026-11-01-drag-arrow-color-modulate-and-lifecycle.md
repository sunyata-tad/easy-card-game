---
id: 2026-11-01-drag-arrow-color-modulate-and-lifecycle
title: DragArrow 连线颜色用 modulate 整体染色而非 set_color，连线跨阶段复用结算时不重绘
category: coding-pattern
nature: technique
created_at: 2026-11-01T05:27:29
updated_at: 2026-11-01T05:32:29
tags: [DragArrow, 连线颜色, modulate, set_color 未调用, 连线生命周期, Godot]
keywords: [DragArrow, modulate, set_color, arrow color, _update_dice_target_arrow, show_enemy_intent, _dice_target_arrows, _enemy_intent_arrows, queue_redraw, draw_line, 金黄色, 红色意图, 连线复用, clear_dice_card_nodes, hide_arrow 无淡出]
problem_patterns: [set-color-method-exists-but-never-called, color-via-modulate-not-set-color, arrow-not-redrawn-during-resolve, arrow-reused-across-phases, hide-arrow-no-fade-out]
source_sessions: [ses_e6c4b4e58fferbo2W66UjZS7dE]
project: card
severity: low
quality_score: 80
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-08-godot-arrow-rendering-glow-effect
  - 2026-10-07-card-drag-two-phase-aim-ux-anti-pattern
  - 2026-09-09-drag-arrow-residual-after-play
---

# DragArrow 连线颜色用 modulate 整体染色而非 set_color，连线跨阶段复用结算时不重绘

## Scenario

卡牌游戏中有多类连线：玩家骰子→敌方骰子（对拼指向）、敌方骰子→玩家骰子（意图）、卡牌拖拽瞄准。这些连线复用同一个 `DragArrow`（extends Control，`_draw()` 自定义绘制）类。需要为不同连线设置不同颜色以区分阵营/用途，并管理连线的创建、更新、清理生命周期。

分析代码时容易产生三个错误假设：

1. **假设"调用了 set_color 改颜色"**——实际上 `set_color()` 方法存在但**从未被调用**，颜色控制通过 `arrow.modulate` 整体染色实现。
2. **假设"对拼结算时会重绘双方连线"**——实际上结算时不创建新连线，复用装载/意图阶段已存在的连线，结算后统一 `queue_free` 清理。
3. **假设"hide_arrow 有淡出动画"**——实际上 `hide_arrow()` 直接 `is_visible = false` 并重绘，瞬间隐藏无过渡。

这些假设会导致修改颜色时改错地方（改 set_color 而非 modulate）、在结算阶段错误地创建连线、或误以为隐藏有动画而依赖时序。

## Key Signals

- `DragArrow` 类有 `set_color(color: Color)` 方法（同步更新 line_color/head_color/glow_color），但全项目 grep 无调用方——**死代码/未接入 API**。
- 敌人意图连线颜色设置代码：`arrow.modulate = Color(1.0, 0.4, 0.4, 0.7)`——通过 Control 基类的 `modulate` 属性整体色调乘法染色。
- 玩家对拼连线创建代码：**未设置任何颜色**，使用 DragArrow 默认金黄色 `Color(1.0, 0.9, 0.4, 0.9)`。
- `_resolve_clash_pair`（对拼结算）中**无 DragArrow 创建/更新代码**，只调 `ui_controller.show_resolve_animation(...)` 显示卡牌飞到中央的动画。
- 连线清理集中在 `clear_dice_card_nodes`，统一 `queue_free`，不区分连线类型。
- `hide_arrow()` 函数体：`is_visible = false; queue_redraw()`——无 Tween，无淡出。

## Essence

**颜色控制机制：modulate 整体染色 vs set_color 逐属性赋值**

- `modulate`（Control 基类属性）：对 `_draw()` 绘制的所有内容做颜色乘法叠加，一行代码改整体色调，**不需要改 DragArrow 内部属性**。适合"同一形状不同色调"的场景。
- `set_color()`（DragArrow 自定义方法）：分别赋值 line_color/head_color/glow_color 三个实例属性。适合"需要不同元素不同颜色"的精细控制。
- **本项目选择 modulate**：因为只需区分阵营色调（玩家金黄、敌人红），不需要精细到每个元素不同颜色。`set_color` 虽然存在但未被接入调用链。

**连线生命周期：跨阶段复用，结算时不重绘**

1. **装载阶段**：玩家装载 single_enemy 卡 → `_set_dice_target` → `_update_dice_target_arrow` 创建金黄连线，存入 `_dice_target_arrows[player_slot]`。
2. **意图阶段**：`show_enemy_intent` 遍历 plays 创建红色连线，存入 `_enemy_intent_arrows[enemy_idx]`。会 `await` 两帧等骰子栏布局完成，避免 `global_position` 为 (0,0)。
3. **结算阶段**：`_resolve_clash_pair` 只播卡牌飞中央动画，**不碰连线**。原有两条连线（玩家金黄 + 敌人红色）一直保留显示。
4. **清理阶段**：`clear_dice_card_nodes` 统一 `queue_free` 所有连线节点。

**关键决策**：连线是"状态指示器"而非"结算动画"——它在装载/意图阶段表达"谁指向谁"，结算时这个关系已确定不需要再画，结算后清理。这避免了结算阶段重复创建连线的开销和时序复杂度。

## Approach

1. **改连线颜色时改 modulate**：`arrow.modulate = Color(r, g, b, a)`，不要去找/调用 `set_color`。modulate 是整体色调乘法，会与 DragArrow 默认金黄色相乘得到最终色。
2. **新增连线类型时**：创建 DragArrow 实例 → 设 start_pos/end_pos（用 `node.global_position + node.size * 0.5` 取中心）→ 设 `is_visible = true` → 按需设 `modulate` → `queue_redraw()` → 存入对应数组/字典管理。
3. **等布局完成再取 global_position**：骰子栏刚 add_child 后 global_position 可能为 (0,0)，需 `await get_tree().process_frame` 两次再取位置（参考 `show_enemy_intent` 的 await 两帧）。
4. **结算阶段不要创建连线**：结算时连线关系已确定，复用已有连线即可；若需结算专属视觉，用卡牌动画（飞中央等）而非新连线。
5. **清理时统一 queue_free**：在一个清理函数里遍历所有连线数组/字典 queue_free，不要分散清理以免遗漏。
6. **需要淡出动画时**：`hide_arrow()` 默认无淡出，需自己加 `create_tween().tween_property(self, "modulate:a", 0, 0.15)` 后再 `is_visible = false`。

## Faster Next Time

- **grep set_color 调用方**：`grep -rn "set_color" scripts/` 若无调用方，说明是未接入 API，改颜色要找 modulate 赋值点而非 set_color 定义点。
- **grep modulate 找颜色控制点**：`grep -rn "\.modulate\s*=" scripts/battle/ui_controller.gd` 找所有连线染色位置。
- **连线创建点定位**：`grep -rn "DragArrow.new()\|_dice_target_arrows\|_enemy_intent_arrows" scripts/battle/ui_controller.gd` 找所有连线实例化和管理数组。
- **结算阶段是否碰连线**：`grep -rn "DragArrow\|_dice_target_arrows\|_enemy_intent_arrows" scripts/battle/battle_controller.gd` 若无匹配，说明结算不重绘连线——不要在结算代码里找连线逻辑。
- **global_position 为 (0,0) 陷阱**：刚 add_child 的节点布局未完成，取位置得 0；需 await 帧或用 call_deferred。

## Applicability Boundaries

- **适用**：Godot 4 中用自定义 Control + `_draw()` 绘制连线/箭头，且需要按类型/阵营区分颜色的场景；复用同一绘制类画多种连线的情况。
- **适用**：连线作为"状态指示"跨多个游戏阶段（装载/意图/结算）存在，且在某阶段不需要重新创建的场景。
- **不适用**：需要每个绘制元素不同颜色（如箭头红、主线蓝、发光绿）——此时 modulate 整体染色不够，应用 set_color 或直接改实例属性。
- **不适用**：连线本身就是结算动画的一部分（如飞行轨迹连线）——此时结算阶段需要创建/更新连线。
- **modulate 颜色相乘**：modulate 与 _draw 内颜色相乘得最终色，如默认金黄 `Color(1.0, 0.9, 0.4)` × modulate `Color(1.0, 0.4, 0.4)` ≈ 偏红橙——若需精确目标色，要反推 modulate 或直接改实例属性。

## Evidence or Examples

本项目（Godot 4 卡牌游戏 `card`）的实现证据：

- **`scripts/ui/drag_arrow.gd`**
  - 默认颜色（行 15-17）：`glow_color = Color(1.0, 0.85, 0.3, 0.25)`、`line_color = Color(1.0, 0.9, 0.4, 0.9)`、`head_color = Color(1.0, 0.95, 0.5, 1.0)`——金黄色系。
  - `set_color`（行 99-105）：存在但标记 `[未调用]`。
  - `hide_arrow`（行 81-97）：`is_visible = false; queue_redraw()`，无 Tween。
  - `_draw`（行 28-72）：只用 `draw_line`（直线），无 draw_arc/曲线。
- **`scripts/battle/ui_controller.gd`**
  - `_update_dice_target_arrow`（行 813-841）：玩家连线，**未设颜色**（用默认金黄），存 `_dice_target_arrows[player_slot]`。
  - `_create_enemy_intent_arrow`（行 1969-1987）：敌人意图，`arrow.modulate = Color(1.0, 0.4, 0.4, 0.7)` 红色，存 `_enemy_intent_arrows[enemy_idx]`。
  - `show_enemy_intent`（行 1935-1951）：`await` 两帧等布局再取 global_position。
  - `clear_dice_card_nodes`（行 1077-1096）：统一 queue_free 清理。
- **`scripts/battle/battle_controller.gd`**
  - `_resolve_clash_pair`（行 889-930）：**无 DragArrow 相关代码**，只调 `show_resolve_animation`。
- **颜色汇总**：玩家金黄（默认）、敌人红（modulate）、拖拽瞄准金黄（默认）；**无蓝色连线**。