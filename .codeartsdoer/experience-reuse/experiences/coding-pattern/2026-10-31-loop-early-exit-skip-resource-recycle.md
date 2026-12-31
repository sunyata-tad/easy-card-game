---
id: 2026-10-31-loop-early-exit-skip-resource-recycle
title: 循环 early-exit 跳过项仍需资源回收——should_resolve 标记分离效果与回收
category: coding-pattern
nature: pitfall
created_at: 2026-10-31T05:07:26
updated_at: 2026-10-31T05:07:26
tags: [loop-early-exit, resource-recycle, continue-break, invariant, should-process-flag]
keywords: [loop early exit, continue, break, resource leak, recycle, _resolve_all_plays, should_resolve, is_dead, battle_ended, invariant, 循环跳过, 资源回收, 数量守恒]
problem_patterns: [循环 continue/break 跳过的项未回收资源, 效果执行与资源回收绑死导致跳过回收, 循环不变量破坏]
source_sessions: [ses_e71c86d3effeNm6C7Tc5Ld45mm]
project: card-godot
severity: high
quality_score: 82
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-31-godot-card-play-new-flow-dice-load-silent-loss
  - 2026-10-31-intermediate-state-remove-vs-reclaim-guard-contract
  - 2026-10-30-async-effect-in-sync-resolve-loop
---

# 循环 early-exit 跳过项仍需资源回收——should_resolve 标记分离效果与回收

## Scenario

遍历一批待处理项的循环中，某些项因条件不满足（目标已死、战斗已结束、源已失效）用 `continue` / `break` 跳过处理。若每项在处理时除了"执行效果"还要"回收资源"（如把卡牌回牌库、把对象还对象池、释放句柄），`continue`/`break` 会同时跳过效果执行和资源回收，导致跳过的项持有的资源泄漏——数据从所有容器中消失。

该模式常见于：游戏结算循环（按速度结算，中途角色死亡后续项跳过效果但仍需回收）、批处理循环（中途失败跳过处理但仍需释放资源）、事件分发循环（中途取消后续事件但仍需清理已取出的事件）。

## Key Signals

- 症状：循环结束后，被 `continue`/`break` 跳过的项从所有数据结构中消失，且无异常抛出。
- **关键区分信号**：跳过的项与正常处理的项相比，唯一区别是"未执行回收步骤"——效果未执行是预期的（条件不满足），但资源未回收是 bug。
- **触发场景**：多张牌打同一敌人，第一张击杀后后续牌 `target.is_dead` → continue → 牌不回收；或第一张牌结算后战斗结束 → break → 循环内剩余牌全部丢失。
- **数量守恒检查**：循环前后总数量（所有容器之和）不守恒，差额等于被跳过的项数。

## Essence

核心问题：**效果执行与资源回收被绑死在同一个代码块中，`continue`/`break` 同时跳过两者。但效果执行是"有条件的"（条件不满足应跳过），资源回收是"无条件的"（无论是否执行效果，项持有的资源都必须回收）。**

```
# 错误模式：效果与回收绑死，continue 同时跳过两者
for item in pending_items:
    if target.is_dead:
        continue          # 跳过效果（正确）+ 跳过回收（bug！）
    execute_effect(item)
    recycle(item)         # 被 continue 跳过，item 资源泄漏
cleanup()                 # 清空 pending_items，item 彻底丢失
```

```
# 正确模式：用 should_resolve 标记分离效果与回收
for item in pending_items:
    var should_resolve := not target.is_dead and not battle_ended
    if should_resolve:
        execute_effect(item)   # 仅在条件满足时执行效果
    recycle(item)              # 无论是否执行效果，都回收资源
```

**循环不变量**：每次迭代结束后，`item` 必须从"待处理"容器移到"已回收"容器。`continue` 破坏此不变量——跳过回收意味着 `item` 留在"待处理"容器，后续 `cleanup()` 清空"待处理"时 `item` 彻底丢失。

## Approach

**错误用法（资源泄漏）**：
```gdscript
func resolve_all():
    for play in pending_plays:
        if battle_ended:
            break              # 后续所有 play 都不回收
        if source.is_dead:
            continue           # 当前 play 不回收
        if target.is_dead:
            continue           # 当前 play 不回收
        await show_animation(play)
        execute_effect(play)
        recycle_to_pile(play)  # 被 continue/break 跳过
    pending_plays.clear()      # 未回收的 play 彻底丢失
```

**正确用法（should_resolve 标记分离）**：
```gdscript
func resolve_all():
    var battle_ended := false
    for play in pending_plays:
        var should_resolve := not battle_ended
        if should_resolve:
            if source.is_dead or target.is_dead:
                should_resolve = false
        if should_resolve:
            await show_animation(play)
            execute_effect(play)
            update_ui(play)
        # 无论是否结算效果，都回收资源（防止泄漏）
        recycle_to_pile(play)
        if not battle_ended:
            battle_ended = check_battle_end()
    pending_plays.clear()
```

关键点：
1. `should_resolve` 标记"是否执行效果"，与"是否回收资源"解耦。
2. 资源回收 `recycle_to_pile(play)` 在 `if should_resolve` 之外，无条件执行。
3. `battle_ended` 标记在回收之后更新，确保当前项已回收再决定后续项是否结算效果。

## Faster Next Time

- **代码审查检查点**：看到任何 `for item in pending:` 循环内有 `continue`/`break` 且循环体含 `recycle(item)` / `release(item)` / `free(item)` 调用，立即标记为高危资源泄漏。
- **数量守恒断言**：在循环前后加断言 `assert(total_before == total_after, "resource leaked: %d" % (total_before - total_after))`，运行时捕获泄漏。
- **静态信号**：`continue` 或 `break` 后循环外有 `.clear()` / `.free()` 调用——这是"清空待处理容器"的信号，若循环内有资源回收被跳过，clear 会导致彻底丢失。
- **设计原则**：区分"有条件处理"（效果执行）和"无条件清理"（资源回收）。效果执行用 `if should_process:` 守卫，资源回收放在守卫之外。
- **调试捷径**：在 `recycle` 函数入口加计数器，循环结束后比较 `recycled_count` 与 `pending_count`，若 `recycled_count < pending_count`，差额即为被跳过未回收的项数。

## Applicability Boundaries

- **适用**：循环内 `continue`/`break` 跳过某些项的处理，且每项除"执行效果"外还需"回收资源"的场景；循环后有 `clear()`/`free()` 清空待处理容器的场景；游戏结算/批处理/事件分发等"部分项可能跳过效果但仍需清理"的循环。
- **不适用**：循环内每项只有"执行效果"无"回收资源"（跳过效果即跳过所有处理，无泄漏）；资源回收在循环外统一执行（如 `for item: process(item); for item: recycle(item)`）；跳过的项本身不持有资源（如纯计算循环）。
- **语言无关**：该模式与具体语言无关，GDScript / Python / Java / C++ 等均适用。

## Evidence or Examples

项目本地证据（card-godot，2026-10-31 探索）：

- **错误代码**：`scripts/battle/battle_controller.gd` `_resolve_all_plays` 原实现：
  ```gdscript
  for play in _pending_plays:
      if _check_battle_end_state():
          break              # 后续牌不回收
      if source.is_dead:
          continue           # 当前牌不回收
      if target.is_dead:
          continue           # 当前牌不回收
      await show_resolve_animation(...)
      effect_resolver.resolve_effects(...)
      card_system.recycle_played_card(card, target)  # 被 continue/break 跳过
  _pending_plays.clear()     # 未回收的牌彻底丢失
  ```
- **触发场景**：多张牌打同一敌人，第一张击杀 → 后续牌 `target.is_dead` → continue → 牌不回收 → `_pending_plays.clear()` 后牌从 `hand`、`draw_pile`、`_dice_cards` 全部消失。
- **修复**：引入 `should_resolve` 标记和 `battle_ended` 标记，把 `recycle_played_card` 移到 `if should_resolve:` 之外无条件执行。
- **验证**：数据层测试 `test_swallow_card.gd` 确认数量守恒（`最终总数: 6 (应为 6)` / `数量守恒: true`）。