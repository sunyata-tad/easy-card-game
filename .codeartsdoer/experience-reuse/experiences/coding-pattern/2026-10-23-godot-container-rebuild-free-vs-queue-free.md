---
id: 2026-10-23-godot-container-rebuild-free-vs-queue-free
title: Godot 同帧清空并重建容器子节点：queue_free() 延迟释放会残留旧节点，需改用 free()
category: coding-pattern
nature: pitfall
created_at: 2026-10-23T01:31:41
updated_at: 2026-10-23T01:34:17
tags: [godot, node-lifetime, queue-free, ui-refresh, code-smell]
keywords: [godot, queue_free, free, 延迟释放, 同帧重建, get_children, container-rebuild, node-lifetime, add_child, get_child_count, 重复节点]
problem_patterns: [clear-then-rebuild-same-frame-leaves-stale-nodes, queue-free-does-not-detach-immediately]
source_sessions: [ses_e9b6115fcffek0nwhz5uuRifBg]
project: card
severity: medium
quality_score: 80
hit_count: 2
last_hit_at: 2026-10-29T22:38:51
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-23-godot-code-ui-refactor-audit-signals, 2026-10-22-tscn-scene-refactor-from-code-ui, 2026-09-09-drag-arrow-residual-after-play]
---

# Godot 同帧清空并重建容器子节点：queue_free() 延迟释放会残留旧节点，需改用 free()

## Scenario

在一帧内完成"清空容器的全部子节点 → 立即重建新子节点"的 UI 刷新，例如根据新数据重画敌人列表、手牌、槽位区、Buff 图标栏。此类刷新常写成两个连续循环：先遍历 `get_children()` 释放旧的，再 `add_child()` 生成新的。

本场景来源：审查 `BattleScene` 敌人区域刷新逻辑时，`update_enemy_display()` 用 `free()` 清理 `EnemyArea` 旧节点后立即重建。

## Key Signals

- 刷新后界面上出现**重复节点**（旧的没消失、新的又叠上去），或 `container.get_child_count()` 明显大于本次应显示的数量。
- 异常只出现在"同一帧内清空+重建"的路径上；若清空与重建之间隔了一帧，现象消失（说明是释放时机问题而非数据问题）。
- 两段循环之间的中间态：`for child in container.get_children(): child.queue_free()` 之后，紧接着的 `get_children()` / `get_child(i)` **仍能取到刚刚 queue_free 的节点**。

## Essence

**`queue_free()` 是"帧末延迟释放"，被排队的节点在真正释放前仍是父节点的子节点**，因此同帧内的树遍历与计数仍会把它算进去；而"清空 + 重建"写在同一帧时，清空并未真正生效，于是新旧节点并存。

- `queue_free()`：标记为待释放，等当前帧结束后统一销毁；期间节点保留在场景树中，`get_children()`、`get_child_count()`、`get_node_or_null()` 均可见。语义安全但**非立即生效**。
- `free()`：**立即**销毁并脱离父节点，下一次 `get_children()` 立刻看不到它。代价是调用时机必须安全——不能在正在遍历该节点或其自身信号回调栈内直接销毁。

判定规则：**是否需要"同帧内重建"？需要 → 用 `free()`；不需要 → `queue_free()` 更安全。**

## Approach

1. 确认刷新是否需要同帧完成（同一个函数内清空后立即重建即为需要）。
2. 错误写法（旧节点残留，导致重复）：
   ```gdscript
   for child in container.get_children():
       child.queue_free()          # 只是排队，节点仍挂在 container 上
   for item in items:
       container.add_child(_make_node(item))   # 同帧重建 → 与旧节点并存
   ```
3. 正确写法（同帧重建场景）：
   ```gdscript
   for child in container.get_children():
       child.free()                # 立即销毁并脱离父节点
   for item in items:
       container.add_child(_make_node(item))
   ```
4. 若清空动作必须发生在被销毁节点自身的方法/信号回调栈内（此时直接 `free()` 会报错），改用先脱离再延迟释放：
   ```gdscript
   child.get_parent().remove_child(child)   # 立即从树上移除，遍历/计数立刻正确
   child.queue_free()                       # 实际销毁延迟到帧末
   ```
   或把重建整体推迟一帧：`rebuild.call_deferred()`。
5. 加一道自检断言，把静默错误变成显式错误：重建后立即校验
   ```gdscript
   assert(container.get_child_count() == items.size())
   ```

## Faster Next Time

- **看到"先清空容器、紧接着同帧重建"就检查释放方式**：只要清空用的不是 `free()` / `remove_child()`，就有旧节点残留风险。
- **记住一句口诀**：`queue_free` = 帧末，`free` = 立即；清空后要立刻重建就必须"立即"。
- **代码审查红旗模式**：`for ... in node.get_children():` 内出现 `queue_free()`，且**同函数下方**有 `add_child()` → 直接标记为潜在重复节点缺陷。
- **用 `get_child_count()` 断言做静态可查的防御**：该断言不依赖视觉观察，CI/自测即可发现残留。
- **不要缓存已 `free()` 的节点引用**：立即释放会让 `Dictionary`/`Array` 中缓存的旧指针变悬空；释放后应同步清理映射表（如 `current_x_nodes.clear()`）。

## Applicability Boundaries

- **适用**：Godot 4.x（3.x 同理）；任何"容器 + 动态子节点"的刷新逻辑；需要在同一次调用内完成清除与重建的场合。
- **不适用**：清空与重建天然可以分帧、或节点销毁有延迟需求（如需播放淡出动画后再销毁）的场景——此时应保留 `queue_free()`，改用"移除 + 延迟销毁"或动画回调。
- **前提约束**：直接 `free()` 要求当前不在该节点自身/其祖先的回调栈内，且无其它系统仍持有该节点引用；否则会产生运行时错误或悬空引用。
- **需验证点**：`free()` 会立即触发 `_exit_tree`、`tree_exiting` 等通知，若这些回调又回头访问被释放的节点会出错；跨模块共享节点指针时优先采用"`remove_child` + `queue_free`"折中方案。
- **与"可见性残留"的根因区分**：界面元素"没消失"还有另一类根因——元素方法内部无条件 `is_visible = true` 覆盖了外部 `hide()`（见 `2026-09-09-drag-arrow-residual-after-play`）。判别法：若 `get_child_count()` 正常、指标未翻倍，只是元素仍可见，则为可见性泄漏；只有出现"新旧节点并存、计数偏大"才是本条的生命周期延迟释放问题。

## Evidence or Examples

- 源码证据（本次轨迹读取）：`scripts/battle/ui_controller.gd:514-524` `update_enemy_display()`
  `for child in enemy_container.get_children(): child.free()`，并附注释"用 free 而非 queue_free，避免同帧内 get_child 获取到即将释放的节点"；随后循环 `enemy_container.add_child(_create_enemy_node(enemy))`，并在同帧内 `current_enemy_nodes[enemy] = enemy_node` 建立映射。
- 同一文件另有映射清理要求：`_clear_enemies()`（`ui_controller.gd:534-537`）在 `queue_free()` 后调用 `current_enemy_nodes.clear()`，避免悬空引用——说明两条释放路径对"映射表同步清理"的要求一致。
- 该模式常与"代码创建型 UI 重构"并存，相关结构审计见 `2026-10-23-godot-code-ui-refactor-audit-signals`；抽取为 `.tscn` 的适用条件见 `2026-10-22-tscn-scene-refactor-from-code-ui`。