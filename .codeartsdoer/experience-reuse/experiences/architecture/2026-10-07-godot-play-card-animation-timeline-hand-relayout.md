---
id: 2026-10-07-godot-play-card-animation-timeline-hand-relayout
title: 卡牌打出动画时序：detach 摘出节点避免重排释放，重排在 hand_changed 信号触发
category: architecture
nature: methodology
created_at: 2026-10-07T03:14:35
updated_at: 2026-10-07T03:18:54
tags: [Godot, 卡牌游戏, 打出动画, 时序编排, 节点摘出, 重排触发]
keywords: [Godot, play-card-with-animation, detach-card-node, fly-to-center, fly-to-discard, hand-changed, update-hand-display, ensure-cards-layout-state, restore-to-layout-state, reattach-card-node, 打出动画时序, 重排触发时机, 节点摘出模式, 手牌重排]
problem_patterns: [打出卡牌后剩余手牌瞬移或错乱, 打出动画中卡牌节点被重排意外释放, 重排与飞向弃牌堆动画时序冲突]
source_sessions: [ses_eedb8f9ffffeDyB4pQ4BO8FMNy]
project: card
severity: medium
quality_score: 85
hit_count: 9
last_hit_at: 2026-11-05T00:59:12
low_quality_hit_count: 0
tier: S
related_experiences: [2026-10-06-godot-battle-script-init-and-play-card-flow, 2026-10-07-hand-relayout-tween-skip-interacting]
---

# 卡牌打出动画时序：detach 摘出节点避免重排释放，重排在 hand_changed 信号触发

## Scenario

卡牌游戏中打出一张牌需要多段动画：从手牌飞向屏幕中央 → 等待效果结算 → 飞向弃牌堆消散。与此同时，剩余手牌因手牌列表变化需要重新排列居中。这里存在两个时序冲突：

1. **节点生命周期冲突**：打出中的卡牌节点仍在 `current_hand_cards` 映射里，当 `hand_changed` 信号触发重排时，重排逻辑可能把它当作"剩余手牌"重新定位甚至释放，导致飞向弃牌堆的动画被中断。
2. **重排时机冲突**：重排应在何时触发？若在飞向弃牌堆之前，剩余手牌会在打出卡牌还在中央悬停时就跳位；若在之后，玩家会看到一段"手牌缺一格"的空窗。

需要在"打出动画完整性"与"剩余手牌及时重排"之间做时序编排，并保证被打出的卡牌节点不被重排逻辑误伤。

## Key Signals

- 打出一张牌后，剩余手牌瞬间跳到新位置（无滑动动画），打出卡牌还在中央悬停时手牌就已重排
- 打出中的卡牌节点偶尔提前消失（被 `queue_free` 释放），飞向弃牌堆动画未播完
- 调试时发现 `current_hand_cards` 映射里找不到打出中的卡牌，但它仍在屏幕上飞
- `hand_changed` 信号在 `card_system.play_card()` 内部 emit，重排回调在 `battle_controller._on_hand_changed` 中触发，时序早于 `fly_to_discard`

## Essence

**完整时序**（`play_card_with_animation`）：

```
1. detach_card_node(card)        # 从 current_hand_cards 映射摘出节点（不释放），交给打出动画接管
2. await fly_to_center()         # 卡牌飞向屏幕中央（0.2s tween，用 global_position）
3. await play_card(card, target) # 结算效果
   └─ card_system.play_card()
      └─ hand.erase(card)
      └─ hand_changed.emit(hand)          # ★ 重排触发点
         └─ _on_hand_changed
            └─ update_hand_display(hand)  # 重排剩余手牌（被打出的卡牌已 detach，不参与）
   └─ await 0.3s 悬停展示
4. await fly_to_discard()        # 飞向弃牌堆并 queue_free（0.2s tween，用 global_position）
```

**核心架构决策**：用 `detach_card_node` 在动画开始前把卡牌节点从 `current_hand_cards` 映射中摘出（`erase` 但不 `queue_free`），节点所有权移交给打出动画。这样 `hand_changed` 触发 `update_hand_display` 重排时，遍历 `current_hand_cards` 不会遇到打出中的卡牌，避免重排逻辑释放或重新定位它。动画结束后由 `fly_to_discard` 内部的 `queue_free()` 统一回收。

**重排时机选择**：重排在 `hand_changed` 信号时触发（即 `play_card` 结算阶段），此时打出卡牌已飞到中央悬停，剩余手牌立即重排填补空位。这比"等飞向弃牌堆后再重排"更自然——玩家看到打出卡牌在中央结算的同时，手牌区已经整理好。代价是重排与 `fly_to_discard` 在时间上重叠，但因打出卡牌已 detach，两者操作不同的节点集，无冲突。

**坐标系分离**：打出动画（`fly_to_center`/`fly_to_discard`）用 `global_position`，因为卡牌已 detach 飞出容器；重排（`update_hand_display`）用 `position`（local），因为卡牌仍在 `hand_container` 内。两者职责分离，只要 detach 后不再参与重排就不会冲突。

## Approach

1. **打出动画编排**（`play_card_with_animation`）：
   ```gdscript
   func play_card_with_animation(card, target, card_node):
       ui_controller.detach_card_node(card)        # 先摘出，避免重排释放
       await card_node.fly_to_center()             # 飞向中央
       await play_card(card, target)               # 结算（内部触发 hand_changed → 重排）
       # 此时剩余手牌已重排，打出卡牌仍在中央悬停
       var discard_pos = ui_controller.get_discard_pile_global_pos()
       await card_node.fly_to_discard(discard_pos) # 飞向弃牌堆并 queue_free
   ```

2. **detach 模式**（节点摘出，不释放）：
   ```gdscript
   func detach_card_node(card) -> Control:
       var node = current_hand_cards.get(card)
       if node:
           current_hand_cards.erase(card)  # 从映射摘出，但不 queue_free
       return node  # 节点所有权交给调用方（打出动画）
   ```
   配合 `reattach_card_node` 用于打出失败时把节点放回映射。

3. **重排回调链**：
   ```
   card_system.hand_changed.emit(hand)
     → battle_controller._on_hand_changed(hand)
       → ui_controller.update_hand_display(hand)
         → 遍历 current_hand_cards（已不含打出卡牌）计算新位置
   ```

4. **重排入口 `ensure_cards_layout_state`**（拖拽取消等场景调用）：
   ```gdscript
   func ensure_cards_layout_state():
       for card in current_hand_cards:
           var node = current_hand_cards[card]
           if node and node.has_method("restore_to_layout_state"):
               node.restore_to_layout_state()  # 先恢复状态标志/scale/z_index
       if last_hand.size() > 0:
           update_hand_display(last_hand)       # 再重排位置
   ```

## Faster Next Time

- **第一反应**：调试"打出牌后手牌乱"问题时，先画出 `play_card_with_animation` 的完整时序图，标注每一步操作哪些节点集（打出卡牌 vs 剩余手牌），冲突点自然浮现
- **检查 detach 是否在动画开始前调用**：如果打出卡牌节点在 `hand_changed` 触发重排时仍在 `current_hand_cards` 映射里，重排会误操作它——detach 必须早于任何可能触发 `hand_changed` 的调用
- **`hand_changed` 信号是重排的唯一触发源**：所有改变手牌列表的操作（出牌、抽牌、弃牌、加入手牌）都在 `card_system` 内部 emit `hand_changed`，`battle_controller._on_hand_changed` 统一回调重排，无需在各操作点手动调重排
- **detach 后的节点用 global_position，未 detach 的用 local position**：这是坐标系分离的简单规则，混用会导致位置跳变
- **`restore_to_layout_state` 不重置 position/rotation**：它只恢复状态标志、scale、modulate、z_index，位置由后续 `update_hand_display` 设置。若单独调用 `restore_to_layout_state` 期望卡牌"归位"会落空——必须配合 `update_hand_display`
- **`update_hand_display` 中 `original_scale` 未更新是隐患**：重排时更新了 `original_position` 和 `original_rotation`，但漏更新 `original_scale`，若卡牌曾被悬停放大，后续 `restore_to_layout_state` 的 `scale = original_scale` 会用错误缩放（详见 `2026-10-07-hand-relayout-tween-skip-interacting`）

## Applicability Boundaries

- **适用**：Godot 4.x 卡牌游戏，打出卡牌需要多段飞行动画 + 剩余手牌重排的架构
- **适用**：用映射（Dictionary）维护"数据→UI 节点"关系，需要在动画期间临时转移节点所有权的场景
- **不适用**：无打出动画的即时出牌（直接 `play_card` 无动画，`hand_changed` 触发重排即可，无需 detach）
- **不适用**：用 HBoxContainer/VBoxContainer 自动布局的手牌区（容器自动重排，无需手动管理位置）
- **边界**：detach 后若打出失败（如效果被反制），必须 `reattach_card_node` 把节点放回映射，否则该卡牌永久脱离手牌管理
- **边界**：`hand_changed` 在 `card_system.play_card` 内部 emit，时序早于 `await 0.3s 悬停展示` 和 `fly_to_discard`。若在重排回调中做了耗时操作，会延迟打出卡牌飞向弃牌堆
- **边界**：重排用 local `position`，打出动画用 `global_position`。若 `hand_container` 有父级变换偏移（缩放/旋转），两种坐标系混用会产生偏差——当前项目 `hand_container` 无父级变换，故安全
- **触发重评估的条件**：若需要在打出卡牌飞向弃牌堆期间冻结剩余手牌（不重排），则重排时机需从 `hand_changed` 移到 `fly_to_discard` 完成后，但这会引入"手牌空窗期"

## Evidence or Examples

项目 `card`（Godot 4.x 卡牌 Roguelike）本地证据（2026-10-07 explore 分析）：

- `play_card_with_animation`：`scripts/battle/battle_controller.gd:583-606`
  - 589 行 `detach_card_node(card)`
  - 592 行 `await card_node.fly_to_center()`
  - 594 行 `await play_card(card, target)`
  - 606 行 `await card_node.fly_to_discard(...)`
- `detach_card_node`：`scripts/battle/ui_controller.gd:967-971`（erase 不 queue_free）
- `reattach_card_node`：`scripts/battle/ui_controller.gd:974-975`（打出失败回退）
- `_on_hand_changed`：`scripts/battle/battle_controller.gd:477-478`（重排回调入口）
- `update_hand_display`：`scripts/battle/ui_controller.gd:362-424`（重排逻辑，416 行直接赋值 position 无 tween——此问题由 `2026-10-07-hand-relayout-tween-skip-interacting` 记录修复）
- `ensure_cards_layout_state`：`scripts/battle/ui_controller.gd:1102-1109`（先 restore 再 update_hand_display）
- `restore_to_layout_state`：`scripts/ui/card_ui.gd:572-585`（只恢复 scale/modulate/z_index/状态标志，**不重置 position 和 rotation_degrees**）
- `fly_to_center`：`scripts/ui/card_ui.gd:534-543`（用 `global_position`，0.2s tween）
- `fly_to_discard`：`scripts/ui/card_ui.gd:546-553`（用 `global_position`，0.2s tween，结尾 `queue_free()`）
- `card_system.play_card` 内 `hand_changed.emit(hand)`：`scripts/systems/card_system.gd:85`（重排触发源）
- `HandArea` 节点是 `Control`（非 HBoxContainer），卡牌手动定位：`scenes/BattleScene.tscn:145`
- `hand_layout_presets.gd` 扇形布局算法：`scripts/ui/hand_layout_presets.gd:17-38`（`get_card_position` 返回 `{position, rotation}`）

**本次分析发现的时序相关陷阱**（部分由 `2026-10-07-hand-relayout-tween-skip-interacting` 已覆盖修复）：

1. `update_hand_display` 416 行直接赋值 `position` 无 tween → 剩余手牌瞬移（已修复）
2. `update_hand_display` 419-422 行更新 `original_position`/`original_rotation` 但漏更新 `original_scale` → 缩放残留
3. `restore_to_layout_state` 不重置 `position`/`rotation_degrees` → 方法名暗示"恢复布局状态"但实际只恢复部分状态，单独调用会落空
4. 重排时只跳过 `is_dragging`/`is_in_target_mode`，不跳过 `is_hovered`/`is_selected` → 悬停/选中卡牌被打断（已修复）
5. `pivot_offset = Vector2(size.x/2, size.y)`（底边中点为旋转轴）与 `position`（左上角）坐标系不一致 → 旋转后视觉位置可能与预期偏移（潜在问题，未验证）