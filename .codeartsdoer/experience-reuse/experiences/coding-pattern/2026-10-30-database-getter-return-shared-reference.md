---
id: 2026-10-30-database-getter-return-shared-reference
title: 数据库 getter 不应返回内部对象引用——返回深复制防止调用方污染数据库状态
category: coding-pattern
nature: pitfall
created_at: 2026-10-30T16:38:12
updated_at: 2026-10-30T16:38:12
tags: [defensive-copy, shared-reference, database-getter, gdscript, state-pollution]
keywords: [get_relic, shared-reference, deep-copy, duplicate, state-pollution, database-internal-object, mutable-reference, gdscript-dictionary-copy, reference-semantics]
problem_patterns: [getter-returns-internal-reference, caller-mutates-database-state, shared-reference-state-pollution]
source_sessions: [ses_e741efbbcffeaKADHGRBnTMXOo]
project: card
severity: medium
quality_score: 80
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-30-database-autoload-singleton-reuse
  - 2026-10-30-gdscript-closure-captures-object-reference-not-value
---

# 数据库 getter 不应返回内部对象引用——返回深复制防止调用方污染数据库状态

## Scenario

数据库类内部用 Dictionary 存储数据（如遗物定义 `relics[id] = {name, description, rarity, ...}`），并提供 `get_relic(id)` 方法供外部查询。若 `get_relic()` 直接返回内部 Dictionary 的引用（`return relics[id]`），调用方对该对象的任何修改都会直接污染数据库内部状态——因为 GDScript 中 Dictionary 是引用类型，返回的是指向同一对象的引用而非副本。

此类 Bug 隐蔽在于：调用方可能无意中修改返回对象（如添加临时字段、修改数值），这些修改会持久化到数据库，影响后续所有查询同一对象的代码。

## Key Signals

1. **数据库状态被意外修改**：查询同一对象两次，第二次返回的结果包含第一次调用方添加的字段。
2. **getter 直接返回内部对象**：`func get_relic(id): return relics[id]`——无 `.duplicate()` 调用。
3. **调用方修改返回对象**：`var relic = relic_db.get_relic("some_id"); relic.custom_field = true`——修改了 relic 对象。
4. **GDScript 引用语义**：Dictionary/Array 在 GDScript 中是引用类型，赋值和传参不复制，返回值也不复制。

## Essence

**GDScript 引用语义**：Dictionary 和 Array 是引用类型（reference type）。`return relics[id]` 返回的是指向内部 Dictionary 的引用，调用方和数据库持有同一对象。修改任何一方，另一方可见。

**正确模式**：数据库 getter 应返回深复制（`return relics[id].duplicate(true)`），使调用方获得独立副本：
- `duplicate(false)`：浅复制，顶层键值复制但嵌套 Dictionary/Array 仍是引用。
- `duplicate(true)`：深复制，递归复制所有嵌套结构——数据库 getter 应使用深复制。

**反例 vs 正例**：
```gdscript
# 反例：返回内部引用，调用方可污染数据库
func get_relic(id: String) -> Dictionary:
    return relics[id]

# 正例：返回深复制，调用方修改不影响数据库
func get_relic(id: String) -> Dictionary:
    return relics[id].duplicate(true)
```

## Approach

1. **审计数据库 getter**：`grep "func get_" scripts/` 在数据库类中找出所有 getter 方法。
2. **检查返回模式**：确认每个 getter 返回内部对象时是否调用 `.duplicate(true)`。
3. **识别可变返回类型**：返回 Dictionary/Array 的 getter 需要复制；返回原始类型（int/float/String/bool）的 getter 不需要（值类型，赋值即复制）。
4. **添加深复制**：将 `return internal_dict[key]` 改为 `return internal_dict[key].duplicate(true)`。
5. **性能权衡**：若 getter 在热路径频繁调用且返回大对象，深复制有性能开销——可改为"返回只读引用 + 文档约定不可修改"，但这是弱保证，优先用深复制。
6. **验证**：修改 getter 返回对象后，确认数据库内部状态不变。

## Faster Next Time

- **grep getter 返回内部对象**：`grep "return self\.\|return _\|return relics\|return cards" scripts/` 在数据库类中定位直接返回内部对象的 getter。
- **引用 vs 值类型**：GDScript 中 int/float/String/bool 是值类型（赋值即复制），Dictionary/Array/Object 是引用类型（赋值共享引用）——只需对引用类型返回值做深复制。
- **`duplicate(true)` vs `duplicate(false)`**：嵌套结构必须 `true`（深复制）；纯平层字典可用 `false`（浅复制）但 `true` 更安全。
- **代码审查清单**：数据库 getter 返回 Dictionary/Array 时，必须有 `.duplicate(true)`——无复制即 Bug。

## Applicability Boundaries

- **适用**：GDScript/Python/JavaScript 等引用语义语言中，数据库/缓存/配置类提供 getter 返回内部可变对象；调用方可能修改返回对象。
- **不适用**：返回值类型（int/float/String/bool）的 getter（值类型赋值即复制）；数据库设计为"可变共享状态"且调用方修改是设计意图（罕见）；返回不可变对象（如冻结的 Dictionary/只读视图）。
- **性能边界**：深复制在极热路径（每帧调用、大对象）可能有性能开销——此时考虑返回只读引用 + 严格约定，或对象池 + 重置模式。

## Evidence or Examples

本项目（Godot 卡牌游戏 `card`）的修复实例：

- **Bug getter**：`RelicDatabase.get_relic(id)` 直接 `return relics[id]`，返回内部 Dictionary 引用。
- **污染路径**：战斗系统获取遗物后添加运行时字段（如 `relic.acquired = true`、`relic.counter = 0`），这些字段持久化到 `RelicDatabase.relics[id]`，影响后续所有查询。
- **修复提交**：`7f631605` 将 `get_relic()` 改为 `return relics[id].duplicate(true)`，同时检查其他数据库 getter（`CardDatabase.get_card()`、`EnemyDatabase.get_enemy()`）确保一致。
- **GDScript 语义验证**：`var a = {x: 1}; var b = a; b.x = 2; print(a.x)` 输出 `2`——确认 Dictionary 是引用类型。