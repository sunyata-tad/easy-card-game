---
id: 2026-10-30-database-singleton-reuse-over-repeated-new
title: 数据库类重复 new() 加载应改为 autoload 单例复用
category: coding-pattern
nature: technique
created_at: 2026-10-30T16:47:20
updated_at: 2026-10-30T16:55:19
tags: [Godot, autoload, singleton, database, performance, archived-merged]
keywords: [autoload singleton, database reuse, repeated new, JSON reload, CardDatabase, EnemyDatabase, GameData, performance, state consistency]
problem_patterns: [repeated-instantiation-of-stateless-database, redundant-json-reload]
source_sessions: [ses_e74db77ecffeNxQ4H3bGBzbWFf]
project: card
severity: medium
quality_score: 80
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-30-database-autoload-singleton-reuse
---

# 数据库类重复 new() 加载应改为 autoload 单例复用

> **已归档（合并）**：本经验已合并入 `architecture/2026-10-30-database-autoload-singleton-reuse.md`（主文件）。主文件内容更完整（含决策规则、不对称即 Bug 信号、建立约定步骤），已覆盖本文件全部要点。归档原因：与主文件为同一问题模式（数据库类不应反复 new()，应通过 autoload 单例复用），problem_patterns 与 keywords 高度重叠，引用同一项目实例（16 处 new() / GameData autoload / 修复提交 ae743cc0）。保留本文件作为合并来源记录。

## Scenario
项目中多个脚本各自 `XxxDatabase.new()` 实例化数据库类，每次实例化都重新从 JSON 文件加载数据。当调用点遍布全项目（十余处以上）时，造成重复 IO、内存浪费，且多个实例间状态可能不一致。

## Key Signals
- 全项目 `grep` 出多处 `XxxDatabase.new()` 或 `XxxDatabase.new().get_xxx()` 调用。
- 同一数据库类在同一帧内被实例化多次。
- 数据库类构造函数中包含 `load()`/`FileAccess` 读取 JSON。

## Essence
无状态的只读数据库类（如卡牌定义、敌人定义、遗物定义）不需要多实例。每次 `new()` 都重新加载 JSON 是纯浪费。Godot 的 autoload 单例机制天然适合这类全局只读数据的复用：注册一次，全项目通过类名直接访问，加载一次。

关键判断：数据库是否**无状态/只读**？若是，单例复用安全；若需多实例独立状态，则不适用。

## Approach
1. **审计调用点**：`grep -rn "XxxDatabase.new()"` 统计所有实例化位置。
2. **确认无状态**：检查数据库类是否有可变实例字段（若只有 `_load()` 初始化的只读字典，则安全）。
3. **注册 autoload 单例**：在 `project.godot` 的 `[autoload]` 中注册，或在已有全局单例（如 `GameData`）中持有数据库引用。
4. **替换调用点**：将 `XxxDatabase.new().get_xxx(id)` 改为 `XxxDatabase.get_xxx(id)`（autoload）或 `GameData.xxx_db.get_xxx(id)`。
5. **验证**：确认数据一致，回归测试通过。

## Faster Next Time
- 新建数据库类时，默认设计为 autoload 单例，而非可实例化类。
- 代码审查检查清单：出现 `XxxDatabase.new()` 且该类只读，立即标记为应改单例。
- 性能审查：`grep` 统计 `new()` 频次，高频实例化的只读类优先改单例。

## Applicability Boundaries
- **适用**：无状态/只读数据库类（定义表、配置表），全项目多处访问。
- **不适用**：需要多实例独立状态的类；需要动态切换数据的类（单例需额外重置逻辑）。
- **注意**：若数据库有缓存或可变状态，改单例前需确认并发/重置安全性。

## Evidence or Examples
- 项目 `card` 中 `CardDatabase`、`EnemyDatabase`、`RelicDatabase` 等 16 处 `.new()` 调用，改为复用 `GameData` autoload 单例持有的数据库引用，消除重复 JSON 加载。
- `RelicDatabase.get_relic()` 返回共享引用还引发另一问题（调用方修改会污染数据库），单例化后更易暴露此类共享引用陷阱。