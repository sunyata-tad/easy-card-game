---
id: 2026-10-31-intermediate-state-remove-vs-reclaim-guard-contract
title: 中间态暂存与回收方法守卫的契约一致性
category: coding-pattern
nature: pitfall
created_at: 2026-10-31T01:33:00
updated_at: 2026-10-31T04:34:00
tags: [data-transfer, guard-contract, silent-failure, intermediate-state, reclaim]
keywords: [intermediate-state, hand.erase, hand.has, reclaim-guard, return-false, silent-loss, contract-mismatch, two-phase-transfer, recycle-method, 守卫契约]
problem_patterns: [中间态移除后回收守卫失败, 回收方法返回值未消费, 两阶段数据转移契约不一致]
source_sessions: [ses_e722f41f6ffeX4Fouds0d1A1H4]
project: card-godot
severity: high
quality_score: 81
utility_score: 95
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences: [2026-10-31-godot-card-play-new-flow-dice-load-silent-loss, 2026-10-07-godot-play-card-animation-timeline-hand-relayout]
---

# 中间态暂存与回收方法守卫的契约一致性

## Scenario

当业务流程采用"两阶段数据转移"——先把数据从源容器 A 移到中间态 B（暂存），稍后结算时再用一个"从 A 移除并加到目标容器 C"的回收方法把数据回收到 C——回收方法的前置守卫（"数据必须在 A 中"）会与中间态移除（已 `A.erase`）产生契约不一致，导致回收静默失败、数据彻底丢失。

该模式常见于：游戏卡牌/物品的"装载到槽位 → 回合结算 → 回收进牌库/背包"、购物车的"加入购物车 → 结算 → 入库"、编辑器的"剪切到剪贴板 → 粘贴 → 回收"等两阶段流程。

## Key Signals

- 数据在两阶段流程后从所有容器（A / B / C）中全部消失，且无异常抛出。
- 回收方法返回 `false` 或 `null` 但调用方未检查返回值（静默失败）。
- 单阶段同步流程（不经中间态）下一切正常；只有引入"装载暂存"阶段后才出现丢失——这是区分新旧流程的关键信号。

## Essence

契约不一致的本质：回收方法的守卫语义是"从 A 中打出"（要求 `A.has(data)`），但两阶段流程在阶段 1 已把数据从 A 移除，阶段 2 调用回收方法时数据已不在 A 中，守卫必然失败。回收方法与中间态移除对"数据所在容器"的假设没有对齐。

```
阶段1 (装载):  A.erase(data); B.append(data)   # 数据从 A 移到中间态 B
阶段2 (结算):  reclaim(data)                    # 期望回收进 C
  └─ reclaim 守卫: if not A.has(data): return false   # 失败！数据在 B 不在 A
  └─ 返回值未被检查 → 静默失败
阶段3 (清理):  B.clear()                        # 数据彻底丢失
```

## Approach

**错误用法（静默丢失）**：
```gdscript
# 阶段1：装载，从源容器移除并暂存到中间态
func load_to_slot(data):
    source_container.erase(data)      # 数据离开 A
    intermediate_state.append(data)   # 暂存到 B

# 阶段2：结算，调用"从 A 打出"的回收方法
func settle():
    for data in intermediate_state:
        reclaim_from_source(data)     # 守卫 A.has(data) 失败，静默 return false
    intermediate_state.clear()        # 数据彻底丢失

# 回收方法带"必须在 A 中"守卫
func reclaim_from_source(data) -> bool:
    if not source_container.has(data):
        return false                  # 静默失败，调用方未检查
    source_container.erase(data)
    target_container.append(data)
    return true
```

**正确用法（契约一致）**：为两阶段流程提供独立的回收方法，不假设数据在源容器 A 中。

```gdscript
# 方案A：新增专用回收方法，绕过源容器守卫
func recycle_to_target(data):
    # 不检查 A.has(data)，因为两阶段流程下数据已在中间态
    target_container.append(data)
    emit_count_changed()

func settle():
    for data in intermediate_state:
        recycle_to_target(data)       # 直接回收，无守卫失败
    intermediate_state.clear()
```

```gdscript
# 方案B：阶段1 不移除，让数据留在 A 中，中间态只存引用
func load_to_slot(data):
    # 不 erase，数据仍在 A
    intermediate_state.append(data)   # B 只存引用/标记

# 结算时 reclaim_from_source 的守卫 A.has(data) 成立
# 需额外保证：A 的遍历/显示要跳过已装载到 B 的数据
```

## Faster Next Time

- **代码审查检查点**：看到任何"先 `A.erase` 暂存到 B，后调用带 `A.has` 守卫的回收方法"的两阶段流程，立即标记为高危契约不一致。
- **静态信号**：回收方法返回 `bool` 但调用方未消费返回值——这是静默失败的高危信号，应在调用点加 `assert` 或日志。
- **设计原则**：回收方法的守卫语义必须与上游对"数据所在容器"的假设显式对齐。若存在两阶段流程，应为"从中间态回收"提供独立方法，不要复用"从源容器打出"的方法。
- **防御性日志**：在回收方法的守卫失败分支加 `push_warning`，把静默失败变成可观测信号。

## Applicability Boundaries

- **适用**：两阶段数据转移（装载暂存 → 结算回收）；回收方法带"数据必须在源容器"前置守卫；中间态是 UI/控制器私有列表而非数据层公开容器。
- **不适用**：单阶段同步转移（数据始终在源容器直到回收方法内部 erase）；回收方法不检查源容器归属；中间态本身就是数据层公开容器（此时回收方法守卫应检查中间态而非源容器）。
- **语言无关**：该模式与具体语言无关，GDScript / Python / Java 等均适用。

## Evidence or Examples

项目本地案例（card-godot，2026-10-31，详见 related 经验 `2026-10-31-godot-card-play-new-flow-dice-load-silent-loss`）：

- 源容器 A = `card_system.hand`，中间态 B = `ui_controller._dice_cards`，目标容器 C = `card_system.draw_pile`。
- 阶段1 `load_card_to_dice`：`hand.erase(card)` + `_dice_cards[i] = card`。
- 阶段2 `_resolve_all_plays`：调 `card_system.play_card(card, target)`，其守卫 `if not hand.has(card): return false` 失败。
- 阶段3 `clear_dice_card_nodes`：`_dice_cards.clear()`，牌彻底丢失。
- 修复采用方案 A：新增 `recycle_to_draw_pile(card)` 直接 `draw_pile.append`，绕过 `hand.has` 守卫。