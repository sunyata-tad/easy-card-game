---
id: 2026-10-31-signal-emit-order-stale-cache-reclaim
title: 信号发射顺序与缓存副本过期导致已转移数据被回收
category: debugging
nature: pitfall
created_at: 2026-10-31T05:07:26
updated_at: 2026-10-31T05:07:26
tags: [signal-timing, stale-cache, data-transfer, reclaim, ui-node-pool, cache-invalidation]
keywords: [signal emit order, stale cache, last_hand, update_hand_display, _reclaim_card_node_from_dice, load_card_to_dice, target_mode_ended, drag_ended, cache invalidation, node pool reclaim, 信号发射顺序, 缓存过期, 卡牌被吞掉]
problem_patterns: [多信号同事件顺序发射导致缓存过期, 后发信号用过时缓存触发回收, 节点池回收误回收刚转移的数据]
source_sessions: [ses_e71c86d3effeNm6C7Tc5Ld45mm]
project: card-godot
severity: high
quality_score: 86
hit_count: 1
last_hit_at: 2026-11-01T05:16:43
low_quality_hit_count: 0
tier: S
related_experiences:
  - 2026-10-31-godot-card-play-new-flow-dice-load-silent-loss
  - 2026-10-10-signal-chain-temporary-ui-multi-guard-cleanup
  - 2026-10-30-ui-node-pool-reclaim-reparent-reuse
  - 2026-10-31-intermediate-state-remove-vs-reclaim-guard-contract
---

# 信号发射顺序与缓存副本过期导致已转移数据被回收

## Scenario

UI 交互中，同一个释放事件（如鼠标释放）按顺序发射多个信号：先发的信号触发"数据转移"（把数据从容器 A 移到容器 B 并更新主状态），后发的信号触发"基于缓存副本的重排/同步"逻辑。若缓存副本在先发信号执行后未被同步更新，后发信号会用过时缓存（仍包含已转移数据）触发"回收/复用"逻辑，把刚转移到 B 的数据错误地拉回 A，同时清空 B 中的引用——数据最终从 A 和 B 都消失。

该模式常见于：卡牌/物品的"装载到槽位 → 同帧内触发手牌重排"、列表项的"移到另一容器 → 同帧内触发原列表同步"、UI 节点池的"摘出节点复用 → 同帧内触发节点回收扫描"。

## Key Signals

- 症状：数据转移操作本身成功（已加入目标容器 B），但在同一交互事件的后续信号处理中数据被"拉回"原容器 A，最终从 A 和 B 都消失。
- **关键区分信号**：转移操作（load_card_to_dice 等）的日志显示成功，但紧接着的重排日志显示触发了"回收/复用"路径（_reclaim_*_from_*）。
- **误导线索**：
  - 最初怀疑转移方法本身有 bug（但转移方法日志显示成功）。
  - 怀疑是异步时序问题（但所有信号在同一帧内同步发射，无 await）。
  - 怀疑节点被 queue_free 释放（但节点仍 valid，只是被 reparent 回原容器）。
- **真正的信号**：后发信号的处理函数读取了一个名为 `last_*` / `cached_*` 的副本字段，该副本在先发信号修改主状态后未被同步更新。

## Essence

完整根因链（跨信号时序 + 缓存一致性 + 节点池回收三层）：

```
事件处理（如 _handle_mouse_release）:
  1. signal_A.emit()  → handler_A:
     - 主状态修改: A.erase(data); B.append(data); current_map.erase(data)
     - ⚠️ 未同步: last_A_copy 仍是旧值（仍包含 data）
  2. signal_B.emit()  → handler_B:
     - ensure_layout_state() → update_display(last_A_copy)
     - update_display 遍历 last_A_copy，发现 data 在副本中但不在 current_map
     - 触发 _reclaim_from_B(data): 把 data 从 B 拉回 A，清空 B 中的引用
     - 结果: data 从 A（已被 erase）和 B（被 reclaim 清空）都消失
```

核心问题：**先发信号修改了主状态但未同步缓存副本，后发信号基于过时缓存触发回收逻辑，撤销了先发信号的转移结果。**

```
# 过时缓存触发回收的代码路径
func update_display(cached_list):
    for data in cached_list:           # 遍历过时副本
        if not current_map.has(data):  # data 已被先发信号从 current_map erase
            node = _reclaim_from_B(data)  # 误回收！把 data 从 B 拉回 A
            current_map[data] = node

func _reclaim_from_B(data):
    for i in B.size():
        if B[i] == data:
            B[i] = null                # 清空 B 中的引用
            node.reparent(A_container) # 节点拉回 A
            return node
```

## Approach

排查决策树（按此顺序可最快定位）：

1. **确认转移是否成功**：在转移方法（load_card_to_dice 等）内部加日志，确认数据已加入目标容器 B。若转移成功但最终数据消失，问题在后续信号处理。

2. **追踪同事件内的信号发射顺序**：在事件处理函数（如 _handle_mouse_release）中找所有 `.emit()` 调用，记录发射顺序。典型模式：先发"业务信号"（drag_ended），后发"清理/重排信号"（target_mode_ended）。

3. **检查后发信号是否读取缓存副本**：在后发信号的处理函数中搜索 `last_*` / `cached_*` / `previous_*` 字段的读取。若存在，确认该副本在先发信号执行后是否已过期。

4. **检查回收/复用逻辑**：在 update_display / ensure_layout_state 中搜索 `_reclaim_*` / `_reuse_*` / `_pool_*` 调用。若该逻辑基于"项在副本中但不在主映射中"触发回收，即为误回收点。

5. **验证缓存副本的更新时机**：grep 缓存副本的赋值点（`last_A_copy = ...`），确认是否在每次主状态修改后都同步更新。若只在某些路径更新，遗漏的路径即为 bug 根因。

修复方向（任选其一）：

- **方案 A（推荐）**：在转移方法成功后立即同步更新缓存副本。
  ```gdscript
  func load_to_B(data):
      A.erase(data); B.append(data); current_map.erase(data)
      last_A_copy = A.duplicate()  # 同步缓存，防止后续信号用过时副本
  ```
- **方案 B**：后发信号的处理函数不读取缓存副本，改为读取主状态。
  ```gdscript
  func ensure_layout_state():
      update_display(A.get_current())  # 读主状态而非 last_A_copy
  ```
- **方案 C**：回收逻辑增加"项确实在 B 中"的二次确认，避免误回收。
  ```gdscript
  func _reclaim_from_B(data):
      if not B.has(data): return null  # 二次确认，防止误回收
  ```

## Faster Next Time

- **最早信号**：任何"同事件内先发信号修改主状态、后发信号读取 `last_*`/`cached_*` 副本"的模式，都要第一时间检查副本是否在先发信号后已过期。
- **静态检查清单**：
  1. grep 所有 `last_*` / `cached_*` 字段的赋值点，确认是否覆盖所有主状态修改路径。
  2. grep 所有 `_reclaim_*` / `_reuse_*` 调用，确认其触发条件是否依赖缓存副本。
  3. 在事件处理函数中标注信号发射顺序注释，明确"先发信号修改状态，后发信号基于缓存重排"。
- **调试捷径**：在 `_reclaim_*` 函数入口加 `print("reclaim triggered for:", data, "from B, B.has=", B.has(data))`，若打印出 `B.has=false`，即为误回收（数据已不在 B 中却仍触发回收）。
- **反模式警告**：不要通过在回收函数加更多守卫来"堵"误回收——根因是缓存过期，应同步缓存而非加守卫。加守卫只是治标，下次其他路径的缓存过期仍会出问题。

## Applicability Boundaries

- **适用**：同一事件处理内按顺序发射多个信号，先发信号修改主状态、后发信号读取缓存副本触发重排/回收的场景；UI 节点池复用机制（_reclaim_from_pool）基于缓存副本触发回收的场景；"装载到槽位 → 同帧触发原列表同步"的两阶段 UI 更新。
- **不适用**：信号跨帧发射（先发信号后 await，再发后发信号）——此时缓存副本通常已在 await 期间更新；单信号事件（只有一个 emit）；后发信号不读取缓存副本而是读主状态；回收逻辑有严格的"项在 B 中"二次确认且确认有效。
- **语言无关**：该模式与具体语言无关，GDScript / Python / JavaScript 等基于事件/信号的系统均适用。

## Evidence or Examples

项目本地证据（card-godot，2026-10-31 探索，用户确认修复）：

- **事件处理**：`scripts/ui/card_ui.gd:367-381` `_handle_mouse_release` 按顺序发射：
  1. `drag_ended.emit(card_data, end_pos)` → `ui_controller._on_card_drag_ended` → `load_card_to_dice`（修改 `card_system.hand`、`current_hand_cards`、`_dice_cards`）
  2. `target_mode_ended.emit(card_data)` → `ui_controller._on_target_mode_ended` → `ensure_cards_layout_state` → `update_hand_display(last_hand)`
- **过时缓存**：`ui_controller.gd:306` `last_hand = hand.duplicate()`——`last_hand` 在 `load_card_to_dice` 中未被同步更新，仍包含已装载的卡牌。
- **误回收**：`ui_controller.gd:404-416` `_reclaim_card_node_from_dice(card)`——`update_hand_display` 发现卡牌在 `last_hand` 中但不在 `current_hand_cards`，触发此函数，把卡牌从 `_dice_cards` 拉回 `hand_container`，同时清空 `_dice_cards[i]` 和 `_dice_card_nodes[i]`。
- **最终结果**：卡牌从 `hand`（已被 erase）、`_dice_cards`（被 reclaim 清空）、`current_hand_cards`（已被 erase）全部消失。
- **修复**：`ui_controller.gd:744-747` 在 `load_card_to_dice` 成功后加 `last_hand = bc.card_system.get_hand().duplicate()`，同步缓存防止后续 `ensure_cards_layout_state` 用过时数据触发回收。
- **用户确认**：修复后"攻击卡打出已正常"，但结算动画位置问题仍存在（属于另一独立问题）。
- **触发条件**：仅攻击卡触发（走"选中→瞄准→释放"路径发射 `drag_ended` + `target_mode_ended`），防御卡不触发（走"选中→再次点击"路径只发 `card_play_requested`，无 `target_mode_ended`）——这解释了"只有攻击卡被吞"的症状。