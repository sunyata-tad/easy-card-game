---
id: 2026-10-30-data-driven-field-chain-audit-no-hardcode
title: 检验某字段是否数据驱动：从数据源到消费点逐跳追踪链路，确认无字面量写死且默认值是缺省回退
category: coding-pattern
nature: methodology
created_at: 2026-10-30T19:56:40
updated_at: 2026-10-30T19:56:40
tags: [data-driven, audit, field-trace, hardcode-detection, config, refactor]
keywords: [数据驱动, 硬编码, 字段链路, 追踪, audit, 字面量, 默认值, 缺省回退, data.get, JSON, 配置驱动, 消费点, 数据源]
problem_patterns: [怀疑某数值被代码写死而非数据驱动, 需求要求字段数据驱动不可固定数量, 调整数值时不知改代码还是改配置]
source_sessions: [ses_e735bce0dffecQEyqKQcHBdsEo]
project: card
severity: low
quality_score: 80
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-30-multi-constraint-layout-geometry-enumerate-verify
  - 2026-10-06-godot-battle-init-deck-source-constraint
---

# 检验某字段是否数据驱动：从数据源到消费点逐跳追踪链路，确认无字面量写死且默认值是缺省回退

## Scenario
需求方提出"某数值必须数据驱动，不可使用固定数量/硬编码"（如"敌人骰子数要数据驱动，不可写死"）。此时不能仅凭"运行时表现像配置"就下结论，需要**沿字段从数据源（JSON/配置/资源）逐跳追踪到最终消费点（UI 创建 / 循环次数 / 算术参与）**，确认全程无字面量写死，且代码中出现的常量默认值是"数据缺省时的回退"而非"覆盖数据的硬编码"。反之，若链路中途有某处用字面量替代了字段读取，则该字段并非真正数据驱动，需重构。

## Key Signals
- 需求措辞含"数据驱动""不可固定/写死""由配置决定"等约束，要求验证现有实现是否满足。
- 代码中存在一个字段（如 `slots`）从配置对象读取，但消费点分散在多处（循环上界、UI 创建参数、算术），难以一眼判断是否每处都用了字段而非字面量。
- 运行时观察到的数值（如"敌人都是 1 个骰子"）可能来自配置文件的真实值，也可能来自代码写死的默认值——两者外观相同，需追链路区分。

## Essence
"数据驱动"的充要条件是一条**无字面量截断的读取链**：

```
数据源(JSON/配置) → 数据类字段(data.get(field, default)) → 运行时实体字段 → 消费点(用实体字段做循环上界/参数/算术)
```

关键判别点：

1. **数据类构造用 `data.get(field, default)` 而非 `field = 字面量`**：`default` 是"数据源未提供该键时的回退"，属于数据驱动的合法组成部分（不是硬编码，因为它服从数据源缺省语义）。但若代码写 `field = 3`（无条件赋字面量），则即使数据源提供了该字段也会被覆盖，属于硬编码。
2. **消费点用 `实体.field` 而非字面量**：`for i in enemy.slots`（数据驱动）vs `for i in 3`（写死）；`create_bar(enemy.slots)` vs `create_bar(3)`。
3. **链路中途无"用字面量替代字段"的赋值**：如 `enemy.slots = 1` 出现在某处会截断链路，使下游消费点看似用字段实则已被写死。

若以上三点全满足，字段是数据驱动的；要调整某实例的数值，改对应数据源（JSON）即可，代码无需改动。

## Approach
1. **定位数据源**：找到该字段的配置文件目录与格式（如 `res://data/enemies/*.json` 的 `"slots"` 键）。
2. **定位数据类字段定义与构造**：找到运行时承载数据的数据类（如 `EnemyData`），确认字段声明与 `_init` 中从 dict 读取的方式：
   ```gdscript
   var slots: int = 1                  # 字段声明带默认值
   func _init(data: Dictionary):
       slots = data.get("slots", 1)    # ✅ 从数据源读，1 是缺省回退（数据驱动）
       # slots = 1                     # ❌ 若长这样则是硬编码，覆盖数据源
   ```
3. **追踪字段到运行时实体**：确认实体（如 `EnemyUnit`）的 `slots` 来自数据类（`self.slots = data.slots`），而非中途被字面量覆盖。
4. **grep 所有消费点**：以字段名（`slots`）为关键词搜索所有使用处，逐一分类：
   - **循环上界**：`for i in enemy.slots` → 数据驱动 ✓
   - **函数参数**：`create_dice_bar(enemy.slots, ...)` → 数据驱动 ✓
   - **算术/条件**：`enemy.slots > 1` → 数据驱动 ✓
   - **字面量替代**：`for i in 3` / `create_dice_bar(3, ...)` → 写死 ❌
5. **判定**：若所有消费点都用字段、数据类用 `data.get`、链路无字面量截断，则**已数据驱动**，调整数值改数据源即可。若发现字面量消费点或截断赋值，列出位置重构。
6. **区分"默认值"与"硬编码"**：代码中出现的常量（如 `data.get("slots", 1)` 的 `1`）是缺省回退，属数据驱动；`slots = 1`（无条件）是硬编码。向需求方报告时明确这一区分，避免把"配置文件里多数实例值为 1"误判为"代码写死 1"。

## Faster Next Time
- **收到"数据驱动"约束，第一步 grep 字段名看消费点**：消费点全用字段基本就稳了，再花 1 分钟追数据类构造确认是 `data.get` 而非字面量赋值。
- **区分"配置值都是 1"和"代码写死 1"**：前者改 JSON 即变，后者改代码才变。追链路时看数据类 `_init` 是 `data.get(field, default)` 还是 `field = literal`——这一行决定性质。
- **报告时给出"调数值改哪里"**：数据驱动 → 改对应 JSON 实例的键值；硬编码 → 改代码。把结论落到可操作的位置，而非只说"是/否数据驱动"。
- **预防性建议**：新增消费点时坚持用 `实体.字段` 而非字面量，保持链路完整；数据类构造坚持 `data.get` 模式。

## Applicability Boundaries
- **适用**：字段从外部配置（JSON/CSV/资源文件）加载到数据类、再被运行时实体携带、最终被多处消费的场景；需向需求方证明"数据驱动"或定位"硬编码"位置。
- **适用**：决定"调整某数值该改代码还是改配置"——追链路后直接给出答案。
- **不适用**：字段本就应固定（如游戏规则常量、版本号），无需数据驱动——检验它是否数据驱动无意义。
- **不适用**：数据源是代码内常量字典而非外部文件——此时"数据驱动"与"硬编码"边界模糊，需按项目约定判断（通常仍算硬编码，因改值需改代码）。
- **局限**：本方法只做静态链路追踪，不验证运行时数据源是否真的被正确加载（如 JSON 解析失败回退到默认值的运行时行为需另测）。

## Evidence or Examples
- 项目 `card`（Godot 4 卡牌战斗游戏）敌人骰子数数据驱动检验，session `ses_e735bce0dffecQEyqKQcHBdsEo`：
  - 需求："敌人骰子数要数据驱动，不可使用固定数量。"
  - 链路追踪：
    - 数据源：`data/enemies/*.json` 的 `"slots"` 键（10 个文件，值分布：哥布林/暗影刺客/精英守卫 = 2，其余 = 1）。
    - 数据类：`scripts/enemy_data.gd` —— `var slots: int = 1` + `slots = data.get("slots", 1)`（✅ `data.get` 缺省回退，数据驱动）。
    - 实体：`EnemyUnit.slots` ← `EnemyData.slots`（无字面量截断）。
    - 消费点（grep `slots` in `battle_controller.gd`）：
      - `_roll_all_speeds`：`for i in player_manager.slots` / `for i in enemy.slots`（循环上界，✅）
      - `create_dice_bar(player_manager.slots, ...)` / `create_enemy_dice_bar(enemy_idx, enemy.slots, ...)`（UI 创建参数，✅）
      - 速度数组长度由 slots 驱动，骰子栏数量用 `enemy.slots`（✅）
  - 结论：全程数据驱动，无字面量写死；运行时观察到的"1 个骰子"是 JSON 真实值（多数敌人 `"slots": 1`），非代码写死。调整某敌人骰子数 → 改对应 JSON 的 `"slots"`，代码无需改动。
  - 同会话另有一处数值调整（精英战敌人数量 `_select_elite_enemies` 的 count 由 `2 + ((layer*7)%2)` 改为固定 `2`）——这是**需求方指定的固定值**（精英战固定 2 个敌人），非数据驱动字段，属一次性数值调整，不纳入本经验。