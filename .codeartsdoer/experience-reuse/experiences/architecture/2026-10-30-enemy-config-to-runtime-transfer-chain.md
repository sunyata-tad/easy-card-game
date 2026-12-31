---
id: 2026-10-30-enemy-config-to-runtime-transfer-chain
title: 配置驱动实体属性的四层传递链路与多入口组装

category: architecture
nature: methodology
created_at: 2026-10-30T19:52:24
updated_at: 2026-10-30T19:52:24
tags: [config-driven-entity, data-transfer-chain, multi-entry-assembly, default-value-layering, enemy-data]
keywords: [EnemyData, EnemyUnit, EnemySystem, EnemyDatabase, slots, speed, energy, setup_battle, _start_group_battle, get_random_enemy_for_battle, _determine_layer_type, is_boss_layer, enemies_data, config-to-runtime, default-value, multi-entry]
problem_patterns: [runtime-attribute-source-tracing, dual-layer-default-value, multi-entry-entity-assembly]
source_sessions: [ses_e73612665ffe9eeSZdT3vhpSfX]
project: card
severity: medium
quality_score: 78
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-30-enemy-deck-cardsystem-hosted-per-turn-rebuild, 2026-10-06-godot-battle-init-deck-source-constraint, 2026-10-30-database-autoload-singleton-reuse]
---

# 配置驱动实体属性的四层传递链路与多入口组装

## Scenario

需要确认某个游戏实体运行时属性（如敌人 `slots`/`speed`/`energy`/`max_hp`）的来源、修改属性默认值、添加新实体条目、调整楼层实体数量、或排查调用点 `enemy.slots` 等字段的取值依据时。直觉往往是直接看调用点，但属性经过 `JSON → Data类 → Unit类 → System → Controller` 多层传递，且实体集合存在三个独立组装入口（显式组装 / 兜底随机 / 兜底默认），不先梳理链路容易改错层或误判默认值来源。

## Key Signals

- 调用点 `enemy.slots` 看似直接字段读取，但 `EnemyUnit.slots` 和 `EnemyData.slots` **各自都有默认值 1**，存在"双层默认值"现象——JSON 缺省时 Data 类回退到 1，Data 类未构造时 Unit 类也回退到 1。
- `enemies_data` 数组为空时触发兜底随机（`get_random_enemy_for_battle`），`setup_battle` 内部还有第二层兜底默认（固定用"腐化法师"）——正常地图战斗其实走显式组装路径，两个兜底都不触发。
- 楼层类型用 `_seeded_roll(layer)`（基于楼层种子的**确定性**随机），同一存档同一楼层类型固定；`is_boss_layer` 有 `test_mode`（layer==3）与无尽模式（layer%10==0）双路径。

## Essence

配置驱动的游戏实体采用**四层传递 + 多入口组装**架构：

1. **四层传递链**：`JSON 文件 → Data类(_init 从 dict 读取，带默认值) → Unit类(_init 从 Data 拷贝，带默认值) → System(add_enemy 加入集合) → Controller(setup_battle 注入) → 调用点读取 unit.field`。静态属性在 Data 类和 Unit 类**双层各有默认值**，JSON 缺省时逐层回退。
2. **多入口组装**：实体集合通过三条路径注入，优先级递减：
   - 显式组装（主路径）：上层按楼层类型选出实体 id 列表，逐个 `database.get_enemy(id)` 构造 Data 数组传入。
   - 兜底随机（第一兜底）：传入数组为空时，从全部实体 id 随机抽 1 个。
   - 兜底默认（第二兜底）：注入后集合仍为空时，用固定实体 id 兜底。
3. **楼层类型与数量解耦**：`_determine_layer_type` 用确定性 seeded_roll 判定类型（Boss/普通/宝箱/精英/事件），`_select_*_enemies` 按类型决定数量——类型判定与数量选择分离，可独立调整。

核心张力：四层传递 + 双层默认值提供了"JSON 可缺省、Data 可独立测试、Unit 可脱离 JSON 构造"的灵活性，但代价是默认值散落两处、追踪属性来源需跨多层；多入口兜底提升了健壮性（任何入口都不会空战斗），但代价是正常路径与兜底路径并存，容易让人误判数据来源。

## Approach

### 追踪配置驱动属性来源（通用步骤）

1. 找到调用点读取的变量（如 `enemy.slots`），确定变量所属运行时类（如 `EnemyUnit`）。
2. 在该类定义中找字段声明及默认值（如 `var slots: int = 1`）。
3. 找到 `_init` 构造函数，确认赋值来源（如 `slots = enemy_data.slots`），回溯到 Data 类。
4. 在 Data 类找字段定义 + `_init` 中 `data.get("field", default)` 的默认值。
5. 确认数据源目录（如 `res://data/enemies/`）及 JSON 文件字段。
6. 追踪实体如何被注入集合：`System.add_enemy` ← `Controller.setup_battle` ← 上层组装入口（显式/兜底随机/兜底默认）。

### 修改属性默认值

- **优先改 JSON 文件**：仅影响该实体条目。
- **改全局兜底默认**：改 Data 类 `_init` 中 `data.get("field", default)` 的 default 参数——影响所有 JSON 缺省该字段的条目。
- **改运行时兜底默认**：改 Unit 类字段声明默认值——仅在 Data 类未正确传递时生效，通常不需要。

### 添加新实体条目

- 在数据目录加 JSON 文件，字段全集参照 Data 类 `_init` 的 `data.get(...)` 调用清单。
- 必填 `id`（作为数据库键），其余字段均可缺省走默认值。

### 调整楼层实体数量/类型

- 类型判定：改 `_determine_layer_type` 的 seeded_roll 阈值或 Boss 层取模周期。
- 数量选择：改 `_select_normal_enemy`/`_select_elite_enemies`/`_select_boss_enemies` 的 count 公式。

## Faster Next Time

- 查 `enemy.slots` 来源：直接看 `enemy_unit.gd:16`（默认值）+ `:38`（赋值）→ `enemy_data.gd:15`（默认值）+ `:30`（JSON 读取），无需全链路重探。
- 判断"某属性默认值在哪层生效"：JSON 有值→Data 类读取；JSON 缺省→Data 类 `data.get` 第二参数；Data 类未传→Unit 类字段声明默认值。
- 查 `enemies_data` 如何构造：正常地图战斗走 `map_screen.gd:833` `_start_group_battle`（显式组装）；兜底随机在 `battle.gd:96`；兜底默认在 `battle_controller.gd:83`。三选一确认当前路径。
- 查楼层类型：`map_controller.gd:223` `_determine_layer_type`（每 10 层 Boss，roll<50 普通，<70 宝箱，<80 精英，else 事件）；`is_boss_layer` 在 `:589`（test_mode layer==3 / 无尽 layer%10==0）。
- 楼层敌人数量：普通 1 个、精英 2~3 个、Boss 2 个，分别在 `_select_normal_enemy`/`_select_elite_enemies`/`_select_boss_enemies`。

## Applicability Boundaries

- **适用**：配置驱动的游戏实体（敌人/卡牌/遗物/地图等采用 Data类+Unit类+Database 模式）；需要追踪运行时静态属性来源；修改属性默认值；添加新实体条目；调整楼层类型与实体数量。
- **不适用**：运行时动态计算的属性（如 `current_hp`、`block`、`buff_manager`、`current_intent`，这些不来自 JSON 配置）；玩家侧属性（来自 `GameData` 单例/存档而非 JSON 文件）；敌人牌库/手牌托管（见相关经验 `enemy-deck-cardsystem-hosted-per-turn-rebuild`）。
- **重新评估触发条件**：若将 Data 类与 Unit 类合并为单层（消除双层默认值），或改为运行时直接持 JSON dict（消除拷贝层），本经验描述的四层链路需重写；若取消兜底随机/兜底默认入口，多入口组装部分不再成立。

## Evidence or Examples

- **Data 类** `scripts/enemy_data.gd`：`var slots: int = 1`（L15），`slots = data.get("slots", 1)`（L30）；字段全集：id/name/max_hp/ai_type/description/art/deck/energy/energy_regen/slots/speed。
- **Database** `scripts/enemy_database.gd`：`ENEMIES_PATH := "res://data/enemies/"`（L5），遍历目录加载 JSON 以 `id` 为键存原始 dict（L28），`get_enemy` 按需 `EnemyData.new(dict)`（L35）。
- **Unit 类** `scripts/systems/enemy_unit.gd`：`var slots: int = 1`（L16），`slots = enemy_data.slots`（L38）——从 EnemyData 拷贝到运行时。
- **System** `scripts/systems/enemy_system.gd`：`add_enemy(enemy_data)` → `EnemyUnit.new(enemy_data)` → `enemies.append`（L24-26）。
- **Controller 注入** `scripts/battle/battle_controller.gd`：`setup_battle` L65，`for enemy_data in enemies: enemy_system.add_enemy(enemy_data)`（L80-81），空时兜底 `get_enemy("腐化法师")`（L83）。
- **调用点** `battle_controller.gd:264`：`ui_controller.create_enemy_dice_bar(enemy_idx, enemy.slots, enemy_speeds)`——`enemy.slots` 即 `EnemyUnit.slots`。
- **显式组装入口** `map_screen.gd:833` `_start_group_battle`：`enemy_db.get_enemy(eid)` 逐个构造 EnemyData 数组（L840），经 `go_to_pre_battle_select` → `start_battle` → `receive_data` → `_initialize_battle`（`battle.gd:91` 取 `data.get("enemies", [])`）传入 `setup_battle`。
- **兜底随机** `battle.gd:96`：`enemies_data.is_empty()` 时 `GameData.get_random_enemy_for_battle()`（`game_data.gd:179`，从全部 id `pick_random`）。
- **楼层类型判定** `map_controller.gd:223` `_determine_layer_type`：`layer % 10 == 0` → BOSS（L224）；`_seeded_roll(layer)` <50 NORMAL / <70 CHEST / <80 ELITE / else EVENT。
- **is_boss_layer** `map_controller.gd:589`：test_mode 下 `layer == 3`，无尽 `layer > 0 and layer % 10 == 0`。
- **敌人数量选择**：`_select_normal_enemy`（L242，1 个）、`_select_elite_enemies`（L248，`2 + ((layer*7)%2)` 即 2~3 个）、`_select_boss_enemies`（L258，2 个）。
- **Boss 奖励** `battle.gd:172`：`endless_layer % 10 == 0` 时经验 +50；`battle.gd:191` Boss 战后走遗物三选一（`go_to_relic_reward`）。
- **is_boss 存档** `save_manager.gd:203` `save_before_battle(..., is_boss=false)`，由 `map_screen.gd:851` 传入 `map_controller.is_boss_layer(layer)`。
- **现有敌人 slots 分布**（`data/enemies/*.json`，共 10 个）：slots=1 有骷髅战士/强盗/腐化法师/守卫/石甲卫兵；slots=2 有哥布林/暗影刺客/精英守卫。所有敌人 `deck="basic"`、`energy_regen=1`。