---
id: 2026-11-03-floating-feedback-parent-free-destroys-child
title: 浮动反馈挂目标节点会被一同销毁——飘字/冲击波/粒子必须挂稳定层用全局位置定位
category: coding-pattern
nature: pitfall
created_at: 2026-11-03T16:15:12
updated_at: 2026-11-03T16:59:53
tags: [godot, floating-feedback, node-lifecycle, free-destroys-children, stable-parent, kill-animation-swallowed]
keywords: [godot, floating-feedback, damage-number, floating-text, impact-ring, particle, add-child, free, queue-free, node-destroyed, stable-parent, root-node, global-position, kill-no-feedback, 击杀无飘字, 飘字消失, 反馈被销毁, 挂载点选择]
problem_patterns: [feedback-add-child-to-target-then-target-freed, kill-emits-damage-then-died-destroys-node, floating-text-never-renders-one-frame, queue-free-only-survives-one-frame]
source_sessions: [ses_e602ca596ffe2yZTyVLSBNrlEg]
project: card
severity: high
quality_score: 88
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences:
  - 2026-10-06-godot-floating-damage-number-tween-pattern
  - 2026-10-23-godot-container-rebuild-free-vs-queue-free
  - 2026-10-30-queue-free-deferred-is-instance-valid
  - 2026-10-30-ui-panel-multi-instance-slide-out-async
  - 2026-11-03-node2d-draw-animation-property-setter-queue-redraw
  - 2026-11-03-guard-return-before-emit-silent-signal
---

# 浮动反馈挂目标节点会被一同销毁——飘字/冲击波/粒子必须挂稳定层用全局位置定位

## Scenario

游戏中浮动反馈（伤害飘字、治疗数字、冲击波环、粒子特效、状态文字）通常需要挂在某个节点上做动画。直觉做法是 `target_node.add_child(feedback)`——把飘字挂到受击的敌人/角色槽位上，用相对位置定位。但当目标节点在反馈动画播完前被 `free()` / `queue_free()` 销毁（如击杀敌人后移除节点、场景切换、列表刷新重建），**反馈作为子节点一同销毁，玩家完全看不到反馈**。

典型触发条件：实现击杀/移除/刷新列表时的浮动反馈，反馈挂在被销毁的目标节点上，反馈动画时长（如 Tween 1.8s）远长于目标节点存活时间（同帧内即被 free）。

## Key Signals

1. **击杀/移除时反馈一闪即逝或完全不显示**：非击杀时反馈正常（目标存活），击杀时反馈消失——因为击杀后目标节点被立即销毁。
2. **反馈信号在销毁信号之前 emit**：读源码发现 `damaged.emit()` 在 `died.emit()` 之前，以为信号时序没问题，但反馈仍不显示。
3. **`add_child` 到目标节点**：`target_node.add_child(label)` 或 `target_node.add_child(effect)`——反馈是目标的子节点。
4. **目标节点用 `free()` 立即释放**：`for child in container.get_children(): child.free()`——立即释放，非 `queue_free()` 延迟到帧末。
5. **非击杀场景反馈正常**：目标存活时反馈完整播放，只有目标被销毁的瞬间反馈消失——这是与"反馈函数坏了"的区别。

**误导线索**：会怀疑"信号没连""飘字函数有 bug""信号 emit 顺序错了"——检查发现信号时序正确（反馈信号在销毁信号前 emit）、飘字函数正常，但反馈就是不显示。根因是节点销毁的级联性，而非信号或函数。

## Essence

**Godot 节点销毁是级联的**：`free()` / `queue_free()` 销毁节点时，其所有子节点一同销毁。若浮动反馈是目标节点的子节点，目标销毁时反馈一同销毁——无论反馈的 Tween 动画进行到哪一帧。

关键时序分析（即使反馈信号在销毁信号**之前** emit）：

| 释放方式 | 反馈存活时间 | Tween 1.8s 能播完？ |
|----------|-------------|---------------------|
| `free()`（立即释放） | 0 帧（同帧内销毁） | 否，一帧都没渲染 |
| `queue_free()`（延迟到帧末） | 1 帧 | 否，Tween 1.8s 远未播完 |
| 挂稳定层（不销毁） | 完整动画时长 | 是 |

**核心结论**：即便反馈信号在销毁信号之前 emit，同步执行下销毁仍会追上——同帧内先 `add_child` 后 `free`，反馈节点从未进入渲染管线。`queue_free` 也只多活一帧。**只要反馈是目标节点的子节点，目标销毁必杀反馈**。

**解决方法**：浮动反馈挂**稳定层**（`root_node` 或专用反馈层），用目标的全局位置定位，不挂目标节点。稳定层在目标销毁时不受影响，反馈动画完整播放。

## Approach

### 1. 诊断（看到"击杀/移除时反馈消失"）

```
1. 确认反馈是否挂目标节点 → grep "add_child" 在 show_damage_number/show_effect 函数内
   → 若 target_node.add_child(label) → 嫌疑
2. 确认目标节点销毁方式 → grep "free()\|queue_free()" 在 update_xxx_display/clear_xxx 函数内
   → 若 child.free()（立即释放）→ 确认根因
3. 确认非击杀场景反馈正常 → 若存活目标反馈正常，只有销毁时反馈消失 → 确认是挂载点问题
```

### 2. 修复：反馈挂稳定层 + 全局位置定位

```gdscript
# ❌ 反馈挂目标节点，目标销毁时反馈一同销毁
func show_damage_number(target, amount):
    var target_node = _resolve_target(target)
    var label = Label.new()
    target_node.add_child(label)           # 挂目标节点！
    label.position = Vector2(50, 0)        # 相对目标的位置
    var tween = create_tween()
    tween.tween_property(label, "position:y", -20, 1.8)  # 1.8s 动画
    # 若 target_node 被 free → label 一同销毁，动画中断

# ✅ 反馈挂稳定层（root_node），用全局位置定位
func show_damage_number(target, amount):
    var target_node = _resolve_target(target)
    if target_node == null or not is_instance_valid(target_node):
        return
    var center := target_node.get_global_rect().get_center()  # 目标屏幕坐标
    var label = Label.new()
    root_node.add_child(label)             # 挂稳定层，不挂 target_node
    var sz := label.get_combined_minimum_size()
    label.global_position = center - sz * 0.5  # 全局位置定位
    var start_y: float = label.position.y      # 先快照再动画（避免 global_position setter 后 position 变化）
    var tween = root_node.create_tween()
    tween.tween_property(label, "position:y", start_y - 24, 1.8)
    tween.parallel().tween_property(label, "modulate:a", 0.0, 0.3).set_delay(1.5)
    tween.tween_callback(label.queue_free)     # 动画结束后自行销毁
    # target_node 被销毁不影响 label，动画完整播放
```

### 3. 关键实现细节

- **`add_child` 到 `root_node`**（或专用反馈层如 `effects_layer`），不挂 `target_node`
- **用 `target_node.get_global_rect().get_center()`** 取屏幕坐标定位（在目标销毁前取好坐标）
- **`var start_y: float = label.position.y`** 显式类型——`:=` 推断 `label.position.y` 会失败（GDScript 类型推断链断裂，见 `2026-10-07-gdscript-type-inference-failure-explicit-type`）
- **`start_y` 先快照再动画**：`global_position` setter 会改变 `position`，先快照 `start_y` 再启动 Tween，避免动画起点跳变
- **Tween 的 host 也用 `root_node`**：`root_node.create_tween()` 而非 `target_node.create_tween()`，目标销毁后 Tween 仍运行

### 4. 适用所有浮动反馈

统一挂稳定层的反馈类型：
- 伤害/治疗/格挡飘字（Label + Tween 上浮淡出）
- 冲击波环（Node2D + _draw + Tween 扩散）
- 粒子特效（CPUParticles/GPUParticles）
- 状态文字（"Miss"/"免疫"/"暴击"）
- 受击闪红/震屏（虽不挂目标但同理）

## Faster Next Time

- **看到 `target_node.add_child(feedback)` 直接警觉**：反馈挂目标节点 = 目标销毁时反馈必死。浮动反馈一律挂稳定层。
- **区分"反馈函数坏了"和"反馈被销毁"**：非击杀场景反馈正常 → 函数没坏 → 是挂载点问题。击杀/移除时反馈消失 → 挂载点问题。
- **读信号时序不能排除此 bug**：即便反馈信号在销毁信号前 emit，同步执行下销毁仍追上。信号时序正确 ≠ 反馈能播完。
- **`free()` vs `queue_free()` 的区别在此场景无关**：`free()` 立即释放（0 帧），`queue_free()` 延迟到帧末（1 帧），Tween 1.8s 都远未播完。不要以为换成 `queue_free()` 就能修——必须改挂载点。
- **统一挂 `root_node` 更健壮**：目标存活时间长于特效时长的场景挂目标节点也能工作，但统一挂稳定层无需逐案判断，且避免未来目标销毁时机变化导致回归。
- **静态检查**：grep `add_child` 在所有 show_xxx / spawn_xxx / floating_xxx 函数内，确认反馈挂的是稳定层而非目标节点。

## Applicability Boundaries

**适用**：
- Godot 4.x / 3.x（节点销毁级联是引擎核心行为，版本无关）。
- 浮动反馈（飘字/特效/粒子）挂目标节点，目标可能在反馈动画期间被销毁。
- 击杀/移除/刷新列表/场景切换导致目标节点销毁，反馈需要继续播放。

**不适用**：
- 反馈挂稳定层（root_node/专用反馈层）——无此问题。
- 目标节点存活时间长于反馈动画时长且不会被销毁——挂目标节点也能工作（但不如统一挂稳定层健壮）。
- 反馈是目标节点的固有视觉部分（如血条是角色的子节点，角色销毁血条也该销毁）——此时挂目标节点是正确的。

**边界**：
- `get_global_rect().get_center()` 要求目标节点在销毁前调用——在信号回调中目标尚未销毁时取坐标，存入局部变量后再 add_child 到稳定层。
- 稳定层（root_node）本身不能在反馈动画期间被销毁——战斗场景的 root_node 在战斗期间稳定存在，满足条件。
- 若反馈需要跟随目标移动（如持续伤害飘字跟随敌人），目标销毁后反馈失去跟随对象——可在反馈启动时快照目标位置，或用 `call_deferred` 检查 `is_instance_valid(target)`。
- 若稳定层与目标节点不在同一 CanvasLayer / 坐标空间（如目标在 SubViewport 里），`global_position` 直接赋值可能错位，需用 `get_global_transform_with_canvas()` 做坐标空间转换。

## Evidence or Examples

项目 `card`（Godot 4.x 卡牌战斗游戏）击杀飘字消失 bug（2026-11-03）：

- **现象**：击杀敌人时伤害数字完全不显示，非击杀时正常。用户反馈"击杀敌人的攻击没有数字"。
- **根因链路**：
  - `scripts/systems/enemy_unit.gd:81` `enemy_damaged.emit(actual_damage)` 在 `enemy_died.emit()`（第 92 行）之前——信号时序"正确"。
  - `scripts/battle/ui_controller.gd:1226` `target_node.add_child(damage_label)`——飘字挂敌人 ActorSlot 节点。
  - `scripts/battle/ui_controller.gd:466-467` `for child in enemy_container.get_children(): child.free()`——`update_enemy_display` 用 `free()`（立即释放）销毁死亡敌人节点。
  - 时序：`enemy_damaged` emit → `show_damage_number` 把飘字 `add_child` 到敌人节点 → 紧接 `enemy_died` emit → `update_enemy_display` 把敌人节点 `free()` → 飘字一同销毁，一帧都没渲染。
- **修复**：`ui_controller.gd` 的 `show_damage_number` 重构——飘字 `add_child` 到 `root_node`，用 `target_node.get_global_rect().get_center()` 定位，`var start_y: float = label.position.y` 显式类型快照，Tween 用 `root_node.create_tween()`。敌人节点销毁不影响飘字，动画完整播放。
- **同 session 相关**：`BlockRing` 冲击波环也挂 `root_node` 而非受击目标（见 `2026-11-03-node2d-draw-animation-property-setter-queue-redraw`）——同一稳定层挂载原则的另一个应用。
- **关联但不同根因**：`2026-11-03-guard-return-before-emit-silent-signal` 讲的是全格挡时信号根本不 emit（设计静默），本条讲的是信号 emit 了但反馈节点被销毁（挂载点问题）——两者现象都是"无飘字"但根因不同。