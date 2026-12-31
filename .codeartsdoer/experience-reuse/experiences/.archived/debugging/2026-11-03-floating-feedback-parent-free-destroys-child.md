---
id: 2026-11-03-floating-feedback-parent-free-destroys-child
title: 飘字/临时反馈节点挂到被 free() 立即释放的容器子节点上会随父节点一同销毁——动画一帧都没播出来
category: debugging
nature: pitfall
created_at: 2026-11-03T13:40:07
updated_at: 2026-11-03T16:59:53
tags: [godot, node-lifetime, free, floating-feedback, stable-parent, signal-timing, ui-feedback]
keywords: [godot, free, queue_free, floating-text, damage-number, stable-parent, root_node, add_child, free-destroys-children, signal-emit-order, enemy-died, enemy-damaged, update_enemy_display, global_position, tween, 一帧都没播, 飘字消失, 击杀无数字]
problem_patterns: [floating-feedback-attached-to-immediately-freed-parent, signal-emit-before-death-but-ui-callback-frees-node-same-frame, free-destroys-child-subnodes-collaterally]
source_sessions: [ses_e602ca596ffe2yZTyVLSBNrlEg]
project: card
severity: high
quality_score: 86
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences:
  - 2026-10-23-godot-container-rebuild-free-vs-queue-free
  - 2026-10-06-godot-floating-damage-number-tween-pattern
  - 2026-10-30-queue-free-deferred-is-instance-valid
  - 2026-10-30-ui-panel-multi-instance-slide-out-async
---

# 飘字/临时反馈节点挂到被 free() 立即释放的容器子节点上会随父节点一同销毁——动画一帧都没播出来

> **已归档（合并）**：本经验已合并入 `coding-pattern/2026-11-03-floating-feedback-parent-free-destroys-child.md`（主文件，内容更全面：含冲击波/粒子/状态文字统一挂稳定层、完整修复代码、关键实现细节、适用所有浮动反馈类型）。本文件保留历史视角（free() 立即释放 vs queue_free() 帧末延迟的帧数对比诊断、诊断顺序）。合并时间 2026-11-03T16:59:53。

## Scenario

战斗 UI 中，伤害飘字/特效节点通常 `add_child` 到受击目标节点（敌人槽位、玩家槽位）上，用局部坐标定位，Tween 上浮淡出后 `queue_free`。当目标节点会被**立即释放**（`free()` 而非 `queue_free()`）时——典型场景是"容器同帧清空并重建"模式（见 `2026-10-23-godot-container-rebuild-free-vs-queue-free`）中死亡单位的槽位被 `free()`——挂在该目标节点上的飘字会随父节点一同销毁，**连一帧都没机会播放**。

典型现象：非击杀的伤害飘字正常显示，**唯独击杀敌人那一下伤害数字不显示**（或显示一闪即逝）。容易误判为"信号没 emit"或"击杀流程提前结算跳过了飘字"。

## Key Signals

1. **现象不对称**：同一飘字函数，目标存活时正常显示，目标死亡时不显示（或一闪即逝）。
2. **信号时序看似正确**：数据层 `damaged` 信号在 `died` 信号之前 emit（如 `enemy_damaged.emit()` 在 `enemy_died.emit()` 之前），直觉上飘字应先于死亡处理。
3. **UI 侧死亡回调用 `free()` 立即释放目标节点**：`_on_xxx_died` → `update_xxx_display` → `for child in container.get_children(): child.free()`。
4. **飘字挂载点是目标节点本身**：`target_node.add_child(damage_label)`，而非稳定层。
5. **无报错**：节点被 free 时其子节点一同销毁是 Godot 正常行为，不产生任何错误日志。

**误导线索**：信号 emit 顺序正确会让人怀疑"是不是击杀流程提前 return 跳过了飘字 emit"，去查数据层 `take_damage` 的死亡判定分支，而真正问题在 UI 侧节点生命周期。

## Essence

**根因链**：

1. 数据层信号 emit 顺序正确（`damaged` 在 `died` 之前），但 UI 侧 `_on_xxx_damaged` 和 `_on_xxx_died` 是**两个独立信号回调**，按连接顺序依次执行。
2. `_on_xxx_damaged` 执行：`show_damage_number` → `target_node.add_child(damage_label)`，飘字挂到目标节点上。
3. 紧接着 `_on_xxx_died` 执行：`update_xxx_display` → `child.free()` 立即释放目标节点。
4. **`free()` 立即销毁节点及其全部子节点**——刚 `add_child` 上去的飘字 Label 连同 Tween 一起被销毁，一帧都没渲染。

关键约束：**`free()` 是立即销毁且连带销毁所有子节点**。这与 `queue_free()`（帧末延迟销毁，子节点在帧内仍可播放一帧）不同。当父节点用 `free()` 释放时，挂在其上的任何临时子节点（飘字、特效、动画）都无法存活。

**与 `queue_free()` 的区别**：若父节点用 `queue_free()`，子节点在当前帧内仍挂在树上，Tween 能推进一帧，飘字至少能短暂可见。`free()` 连这一帧的机会都没有。

## Approach

### 1. 诊断顺序（看到"击杀时飘字不显示"）

```
1. 确认数据层信号是否 emit：grep emit 调用，确认 damaged 在 died 之前 emit（通常如此）
   → 若 emit 正常，问题在 UI 侧
2. 查 UI 侧 _on_xxx_died 回调：是否调用 update_xxx_display 释放目标节点
3. 查 update_xxx_display 的释放方式：用 free() 还是 queue_free()
   → free() 立即释放，连带销毁子节点
4. 查飘字挂载点：show_damage_number 里 add_child 到哪个节点
   → 若 add_child 到目标节点本身，且目标节点会被 free() → 确认根因
```

### 2. 修复：飘字挂到稳定层，用全局位置定位

```gdscript
# ❌ 飘字挂到可能被立即 free 的目标节点
target_node.add_child(damage_label)
damage_label.position = Vector2(50, 0)  # 局部坐标

# ✅ 飘字挂到稳定层（如战斗场景根节点），用目标全局位置定位
var stable_parent: Control = root_node  # 不会被战斗刷新释放的节点
stable_parent.add_child(damage_label)
damage_label.global_position = target_node.global_position + Vector2(50, 0)
# Tween 也用 stable_parent.create_tween()，避免 tween owner 被销毁
var tween = stable_parent.create_tween()
```

关键点：
- **挂载点选择**：`root_node`（战斗场景根）或专门的 `feedback_layer`（特效层），这类节点在战斗刷新中不会被释放。
- **Tween owner 也必须是稳定节点**：`create_tween()` 的 owner 若被销毁，Tween 也会停止。
- **坐标转换**：从局部坐标改为全局坐标，`global_position = target.global_position + offset`。

### 3. 验证

```
1. 击杀敌人时确认伤害数字完整播放（上浮 + 淡出）后才消失
2. 非击杀伤害飘字位置与修复前一致（全局位置定位正确）
3. 多次击杀不同敌人，飘字不互相干扰（各自独立 Label 实例）
```

## Faster Next Time

- **看到"击杀时飘字不显示、非击杀正常"直接查飘字挂载点 + 目标节点释放方式**：不要先怀疑信号 emit 顺序，信号时序几乎总是正确的（数据层 emit 在死亡判定之前）。
- **飘字/特效挂载点红旗**：`add_child(damage_label)` 的接收者若是"可能被 free() 的容器子节点"（敌人槽位、手牌节点等）→ 必然有此风险。统一挂到稳定层。
- **设计原则：临时反馈节点永远挂稳定层**：不要挂到"会随数据刷新被释放的目标节点"上，无论目标是 `free()` 还是 `queue_free()` 释放。`queue_free()` 只是"少丢一帧"，本质问题相同。
- **grep 快速定位**：`grep "add_child(damage_label\|add_child(feedback\|add_child(effect" scripts/` 看挂载点，若挂载点是动态创建的槽位节点 → 标记为风险。
- **与 `2026-10-23-godot-container-rebuild-free-vs-queue-free` 的关系**：那条经验讲"容器同帧重建要用 `free()` 避免残留"；本条讲 `free()` 的连带副作用——销毁挂载的临时子节点。两者是同一 `free()` 的两面，修复时不能只顾一面。

## Applicability Boundaries

**适用**：
- Godot 4.x（3.x 同理）；飘字/特效/临时动画节点 `add_child` 到目标节点上的模式。
- 目标节点会被 `free()` 立即释放（同帧重建容器、死亡单位立即清除等）。
- 现象为"目标死亡时反馈不显示、存活时正常"。

**不适用**：
- 飘字挂载点已经是稳定层（root_node / 专用特效层）——本问题不存在。
- 目标节点不会被释放（如玩家槽位在整场战斗中始终存在）——挂到玩家节点上无此风险。
- 反馈节点需要随目标一起销毁（如挂在敌人身上的持续光环，敌人死了光环也该消失）——此时挂目标节点是正确设计。

**与 `queue_free()` 场景的区分**：若目标节点用 `queue_free()` 释放（帧末延迟），飘字能播放当前帧（短暂可见），问题较轻；`free()` 连一帧都没有，问题最重。但两者本质相同（父销毁子销毁），修复方案统一为"挂稳定层"。

**边界**：全局坐标定位时，若稳定层与目标节点不在同一 CanvasLayer / 坐标空间（如目标在 SubViewport 里），`global_position` 直接赋值可能错位，需用 `get_global_transform_with_canvas()` 做坐标空间转换。

## Evidence or Examples

项目 `card`（Godot 4.x 卡牌战斗游戏）击杀敌人飘字消失 bug（2026-11-03）：

- **数据层信号时序正确**：`scripts/systems/enemy_unit.gd:81` `enemy_damaged.emit(actual_damage)` 在 `:92` `enemy_died.emit()` 之前（死亡判定在 emit 之后）。
- **UI 侧死亡回调用 free()**：`scripts/battle/ui_controller.gd:466-467` `update_enemy_display()` 内 `for child in enemy_container.get_children(): child.free()`（用 `free()` 而非 `queue_free()`，目的是同帧重建避免残留，见 `2026-10-23-godot-container-rebuild-free-vs-queue-free`）。
- **飘字挂载点是敌人节点**：`scripts/battle/ui_controller.gd:1226` `target_node.add_child(damage_label)`，`target_node` 是敌人 ActorSlot。
- **根因**：`_on_enemy_damaged` 把飘字 `add_child` 到敌人节点 → 紧接着 `_on_enemy_died` → `update_enemy_display` → `child.free()` 连同飘字一起销毁 → 飘字一帧都没播。
- **修复**：`show_damage_number` 重构为飘字挂到 `root_node`（战斗场景根），用 `target_node.global_position` 定位，Tween 也用 `root_node.create_tween()`。
- **用户原话**："击杀敌人的攻击没有数字"——最初怀疑是"提前结算了战斗"，实际是 UI 侧节点生命周期问题。