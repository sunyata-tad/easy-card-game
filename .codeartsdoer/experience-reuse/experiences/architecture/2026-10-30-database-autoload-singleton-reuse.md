---
id: 2026-10-30-database-autoload-singleton-reuse
title: 数据库类不应反复 new()——autoload 单例已持有实例，全项目应复用而非重新加载
category: architecture
nature: decision
created_at: 2026-10-30T16:38:12
updated_at: 2026-10-30T17:07:23
tags: [autoload-singleton, database-reuse, instance-proliferation, godot, performance]
keywords: [autoload, singleton, CardDatabase, EnemyDatabase, RelicDatabase, GameData, new-proliferation, json-reload, instance-reuse, database-access-pattern, repeated-new, state-consistency]
problem_patterns: [database-instantiated-per-call, autoload-singleton-bypassed, repeated-json-load, repeated-instantiation-of-stateless-database, redundant-json-reload]
source_sessions: [ses_e741efbbcffeaKADHGRBnTMXOo, ses_e74db77ecffeNxQ4H3bGBzbWFf]
project: card
severity: medium
quality_score: 83
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-30-database-singleton-reuse-over-repeated-new
  - 2026-10-30-database-getter-return-shared-reference
  - 2026-10-30-enemy-deck-cardsystem-hosted-per-turn-rebuild
  - 2026-10-22-battle-system-redesign-small-deck-energy-speed
  - 2026-10-26-godot-cache-reference-vs-scene-traversal
---

# 数据库类不应反复 new()——autoload 单例已持有实例，全项目应复用而非重新加载

## Scenario

项目中存在只读数据库类（卡牌数据库、敌人数据库、遗物数据库等），数据在启动时从 JSON 加载一次即可。同时项目已有 autoload 单例（如 `GameData`）持有这些数据库实例。但在实际代码中，全项目散布着 `CardDatabase.new()`、`EnemyDatabase.new()`、`RelicDatabase.new()` 的调用——每次调用都重新实例化并重新加载全部 JSON 数据。

典型触发条件：
- 代码审查或性能分析发现同一数据库类被 `new()` 实例化十余处。
- autoload 单例已持有该数据库实例，但调用方未通过单例访问。
- 运行时观察到重复的 JSON 文件加载日志或内存增长。

## Key Signals

1. **`grep` 实例化散布**：`grep -rn "CardDatabase.new()\|EnemyDatabase.new()\|RelicDatabase.new()" scripts/` 命中 10+ 处，分布在战斗、商店、存档、UI 等多个模块。
2. **autoload 单例已持有**：`project.godot` 中注册了 `GameData` autoload，其 `_ready()` 中已创建并持有 `CardDatabase`/`EnemyDatabase`/`RelicDatabase` 实例。
3. **重复加载证据**：每次 `new()` 都执行 `_load_json()` 读取磁盘文件，而非复用已加载的数据。
4. **不对称访问**：部分代码通过 `GameData.card_db` 访问（正确），部分代码直接 `CardDatabase.new()`（错误）——两种路径并存说明缺乏统一约定。

## Essence

**核心张力**：数据库类是"加载一次、只读查询"的天然单例候选。当项目已有 autoload 单例持有其实例时，绕过单例直接 `new()` 会产生三个问题：

1. **性能浪费**：每次 `new()` 重新读取并解析 JSON 文件，O(N) 磁盘 I/O + 解析开销。
2. **一致性风险**：若数据库有运行时状态（如缓存、标记），多个实例间状态不一致。
3. **维护负担**：数据库构造逻辑变更时，需同步修改所有 `new()` 调用点。

**决策规则**：当满足以下条件时，数据库访问必须通过 autoload 单例复用，禁止直接 `new()`：
- 数据加载后只读（或状态变更应全局可见）。
- 项目已有 autoload 单例持有该实例。
- 实例化发生在热路径（战斗、渲染、频繁调用的方法）。

## Approach

1. **审计实例化点**：`grep -rn "<DatabaseClass>.new()" scripts/` 列出所有直接实例化位置。
2. **确认单例持有**：检查 autoload 单例（如 `GameData`）是否已持有该数据库实例；若无，在单例 `_ready()` 中创建并暴露为只读属性。
3. **逐处替换**：将 `<DatabaseClass>.new()` 替换为 `GameData.<database_property>`（或对应 autoload 路径）。
4. **删除冗余加载**：替换后，原调用点中伴随的 `initialize()`/`load()` 调用一并删除（单例已加载）。
5. **验证**：语法检查 + 运行时验证数据库查询结果不变 + 确认 JSON 文件不再被重复加载。
6. **建立约定**：在代码审查清单中加入"数据库访问必须通过 autoload 单例"规则，防止回退。

## Faster Next Time

- **快速审计**：`grep -rn "\.new()" scripts/ | grep -i "database\|db"` 一行命令定位所有数据库实例化点。
- **确认 autoload**：检查 `project.godot` 的 `[autoload]` 段，确认单例已注册且持有目标数据库。
- **不对称即 Bug 信号**：同一数据库既有单例访问又有 `new()` 访问，几乎必然是遗留问题——统一为单例访问。
- **热路径优先**：战斗、渲染等频繁调用路径中的 `new()` 优先修复（性能影响最大）。

## Applicability Boundaries

- **适用**：只读数据库 + 已有 autoload 单例持有实例 + 实例化散布在多个模块。
- **不适用**：数据库需要按上下文加载不同数据集（如分关卡加载不同卡池，每次 `new()` 是设计意图）；项目无 autoload 机制（如非 Godot 项目，需用其他单例模式）；数据库实例用于隔离测试（测试中故意 `new()` 创建独立实例避免污染）。
- **重新评估触发条件**：若引入"按场景加载不同数据库子集"的需求，统一单例可能不再适用，需改为"单例工厂 + 按键缓存"模式。

## Evidence or Examples

本项目（Godot 4 卡牌游戏 `card`）的修复实例：

- **审计结果**：`grep -rn "CardDatabase.new()\|EnemyDatabase.new()\|RelicDatabase.new()" scripts/` 命中 16 处，分布在 `battle_controller.gd`、`shop_manager.gd`、`save_manager.gd`、`deck_builder.gd` 等模块。
- **autoload 单例**：`GameData`（`scripts/autoload/game_data.gd`）在 `_ready()` 中已创建 `card_database = CardDatabase.new()`、`enemy_database = EnemyDatabase.new()`、`relic_database = RelicDatabase.new()` 并加载 JSON。
- **修复提交**：`ae743cc0` 将全项目 16 处 `new()` 替换为 `GameData.card_database` / `GameData.enemy_database` / `GameData.relic_database`。
- **性能影响**：修复前每场战斗多次重新加载 `cards.json`（数百张卡牌）、`enemies.json`、`relics.json`；修复后仅启动时加载一次。