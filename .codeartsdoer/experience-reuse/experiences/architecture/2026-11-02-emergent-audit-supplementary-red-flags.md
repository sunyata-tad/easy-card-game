---
id: 2026-11-02-emergent-audit-supplementary-red-flags
title: 涌现式实现审计的补充红旗类型——治疗钩子缺失/跨层同名双实现/非战斗路径绕过
category: architecture
nature: methodology
created_at: 2026-11-02T20:21:47
updated_at: 2026-11-02T20:21:47
tags: [emergent-implementation, hook-chain-audit, supplementary-red-flags, cross-layer-consistency, heal-hook, non-battle-path, re-audit]
keywords: [涌现式审计, 补充红旗, 治疗钩子缺失, 跨层同名双实现, 非战斗路径绕过, GameData层, 属性点分配, 胜利结算, 合理内部实现, 误报规避, 重构后复查, effect-resolver, player-manager, game-data, hook-chain]
problem_patterns: [效果有部分修正但无完整反应钩子导致治疗反应失效, 跨层同名方法双实现战斗层有钩子元数据层无钩子, 非战斗路径数值修改绕过战斗层涌现点信号未触发]
source_sessions: [ses_e63e2c9b3ffeAOzPz1Sq5a3DIj]
project: card-godot
severity: medium
quality_score: 80
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-11-02-hook-chain-emergent-implementation-audit-methodology
  - 2026-11-02-emergent-hook-refactor-five-patterns-hardcode-to-hook
  - 2026-10-30-state-restore-default-value-mismatch-init
  - 2026-10-16-effect-system-three-layer-hook-chain-architecture
---

# 涌现式实现审计的补充红旗类型——治疗钩子缺失/跨层同名双实现/非战斗路径绕过

## Scenario

用 `2026-11-02-hook-chain-emergent-implementation-audit-methodology` 的四类 grep + 三维度交叉引用流程审计后，或完成涌现式重构后复查时，仍可能遗漏三类红旗。它们不命中"直接改数值""硬编码 if 分支""钩子从未触发""偷懒注释"任一模式，但同样会导致未来效果组合涌现失败。本经验补全这三类，使审计覆盖"效果有部分修正但无反应点""跨层同名方法双实现""非战斗路径绕过涌现点"。

典型触发场景：项目已做过一轮涌现式重构（直接改数值→调 Manager 方法、硬编码 if→钩子注册、补触发点），复查时需确认重构是否彻底、是否引入新的遗漏路径。

## Key Signals

- **治疗/恢复类效果只读倍率修正不触发钩子**：`_resolve_heal` 内有 `buff_manager.get_mult("heal")` 但无 `hook_chain.trigger(HOOK_ON_HEAL, ...)`，对应 Manager 的 `heal()` 内部也无钩子。信号：效果 handler 读取了 buff 静态修饰但无任何 `trigger` 调用。
- **跨层同名方法双实现**：`GameData.heal()`/`GameData.take_damage()` 与 `PlayerManager.heal()`/`PlayerManager.take_damage()` 同名，但前者直接改数值无钩子，后者有完整钩子链。信号：两个类有同名 hp 修改方法，一个有 hook_chain 成员一个没有。
- **非战斗路径直接改涌现字段**：属性点分配 `player_max_hp += 5`、胜利结算 `current_hp = int(round(max_hp * ratio))` 直接赋值，未调用带信号的 `increase_max_hp()`/未触发 `max_hp_changed` 信号。信号：涌现字段（max_hp/base_strength/current_hp）在非 effect_resolver 路径被直接修改，且未 emit 对应涌现信号。
- **重构后复查的误报信号**：已修复的红旗（如 `damage_boost` 已改为 `increase_strength()`）在复查时不应再报；若复查仍报，说明修复未生效或审计判断标准过粗。

## Essence

已有方法学的四类 grep 检测"是否走管线/是否硬编码 if/钩子是否触发"，但有三类遗漏：

| 补充红旗 | 本质 | 已有方法学为何漏检 | 未来涌现失败场景 |
|----------|------|---------------------|-------------------|
| 治疗钩子缺失 | 效果有部分修正（倍率）但无反应点（无 HOOK_ON_HEAL） | 四类 grep 检测"无 trigger"但只查攻击/受击/格挡钩子，未覆盖治疗；效果 handler 有 `get_mult` 调用看似"走了修正" | 新增"受到治疗时获得格挡""治疗溢出转临时生命"遗物对此无效 |
| 跨层同名双实现 | 元数据层（GameData）与战斗层（PlayerManager）同名方法，前者无钩子 | 四类 grep 命中 `take_damage` 调用但都判为"合理（管线内部）"，未发现 GameData 版本是无钩子管线 | 战斗外流程（地图事件扣血）调 GameData.take_damage 时，所有"受伤反应"遗物不触发 |
| 非战斗路径绕过 | 属性点分配/胜利结算直接改涌现字段，未 emit 涌现信号 | 四类 grep 命中 `max_hp +=` 但在 GameData 层，审计常聚焦 effect_resolver/battle_controller 而漏看 game_data | 新增"max_hp 提升时获得力量"遗物对属性点分配无效；新增"生命值变化时触发"对胜利结算无效 |

**核心判别**：已有方法学判断"偷懒 vs 合理"的快捷规则是"在 take_damage/heal/gain_block 方法内部=合理"。补充规则：**同名方法在不同层有不同实现时，每层都需独立检查钩子完整性；非 effect_resolver 路径修改涌现字段时，必须 emit 对应涌现信号或调带信号方法**。

## Approach

### 第一步：补充 grep——治疗效果反应点检测

在已有方法学第一步的四类 grep 基础上，增加：

1. **治疗/恢复效果检测**：
   ```
   grep -rn "func.*heal\|_resolve_heal\|HOOK_ON_HEAL\|heal_mult\|get_mult.*heal"
   ```
   对每个治疗效果 handler，检查：有 `get_mult`/倍率修正但无 `hook_chain.trigger` → 红旗。对应 Manager 的 `heal()` 内部无 `trigger` → 红旗。

2. **同名方法跨层检测**：
   ```
   grep -rn "func take_damage\|func heal\|func gain_block" --include="*.gd"
   ```
   对每个同名方法，比较：有 hook_chain 成员的类内部是否 trigger 钩子；无 hook_chain 成员的类是否被战斗逻辑调用。无 hook_chain 的类被战斗逻辑调用 → 红旗。

3. **非战斗路径涌现字段检测**：
   ```
   grep -rn "max_hp +=\|max_hp -=\|max_hp =\|base_strength +=\|current_hp =" --include="*.gd"
   ```
   逐条判断：在 effect_resolver/battle_controller 之外（如 game_data/属性点分配/胜利结算）修改涌现字段，且未 emit 对应 `xxx_changed` 信号或未调 `increase_xxx()` 方法 → 红旗。

### 第二步：重构后复查的误报规避

复查时对每个红旗先确认是否已修复：

1. 已有方法学 Evidence 记录的红旗（如 `damage_boost` 直接改 `base_strength`）→ 检查当前代码是否已改为 `increase_strength()` 调用。已改→不再报；未改→仍报。
2. 判断"合理内部实现"的补充类别（减少误报）：
   - **管线方法内部**（take_damage/heal/gain_block/increase_max_hp/increase_strength 内）：合理。
   - **初始化注入**（setup_battle 从 GameData 同步到 PlayerManager）：合理，非效果。
   - **钩子产出后结算**（trigger 返回值后的赋值，如 `final_dmg = trigger(...)` 后 `take_damage(final_dmg)`）：合理，钩子已触发。
   - **信号 emit 后的元数据同步**（`increase_max_hp` 后 `GameData.player_max_hp = source.max_hp`）：合理，仅同步。
   - **钩子回调内部的状态判断**（relic_manager 内 `if is_awakened`）：合理，是遗物自身状态机，非绕过钩子分发。

### 第三步：补充红旗的风险预警推演

对每个补充红旗，套用已有方法学的风险预警模板，但聚焦"未来新增什么效果会与此组合失败"：

- 治疗钩子缺失 → 新增"受到治疗时触发 X"遗物/buff 对此治疗效果无效。
- 跨层同名双实现 → 新增"受伤时触发 X"遗物对经 GameData.take_damage 的非战斗伤害无效。
- 非战斗路径绕过 → 新增"max_hp 提升时触发 X"遗物对属性点分配无效；新增"生命值变化时触发 X"对胜利结算无效。

## Faster Next Time

- **审计治疗效果时，先 grep `HOOK_ON_HEAL` 是否存在**：若 HookRegistry 无此常量，所有治疗效果都缺反应点（一次性确认而非逐个检查）。
- **跨层同名方法检测快捷**：`grep -rn "func take_damage\|func heal" --include="*.gd"` 命中多个文件 → 必有双实现，逐个比较钩子完整性。
- **非战斗路径检测快捷**：grep 涌现字段修改时排除 effect_resolver/battle_controller/player_manager/enemy_unit 四个核心文件，剩余命中几乎都是红旗。
- **复查误报规避**：对每个红旗先 grep 当前代码是否已调 `increase_xxx()`/`hook_chain.trigger()`，已调则跳过。
- **"合理内部实现"五类别**：管线方法内部 / 初始化注入 / 钩子产出后结算 / 信号 emit 后同步 / 钩子回调内状态判断——命中任一即合理，避免误报。

## Applicability Boundaries

- **适用**：已用 `2026-11-02-hook-chain-emergent-implementation-audit-methodology` 完成首轮审计或已完成涌现式重构的项目，需复查遗漏路径。
- **适用**：有"元数据层 + 战斗层"双实现的项目（如 GameData 持久化 + PlayerManager 战斗实例），需检查跨层一致性。
- **适用**：有非战斗路径修改涌现字段的项目（属性点分配、地图事件、商店购买、胜利/失败结算）。
- **不适用**：无钩子链架构的简单系统；单层实现（无 GameData/PlayerManager 双层）；无非战斗路径修改涌现字段。
- **局限**：三类红旗的普遍性基于单一项目（card-godot）的复查验证，其他项目架构不同时红旗类型可能不同。治疗钩子缺失的检测假设效果系统有"治疗"语义的效果类型；跨层双实现假设有明确的元数据层/战斗层分离。
- **与相关经验的关系**：本是 `2026-11-02-hook-chain-emergent-implementation-audit-methodology`（审计方法学）的**补充**——方法学覆盖四类 grep 检测，本经验补全三类遗漏红旗 + 复查误报规避。与 `2026-10-30-state-restore-default-value-mismatch-init`（默认值散布）同源——跨层双实现是非战斗路径绕过的另一种表现。修复路径参考 `2026-11-02-emergent-hook-refactor-five-patterns-hardcode-to-hook` 的模式 C（调带信号方法）和模式 D（流程级钩子）。

## Evidence or Examples

项目 `card-godot`（Godot 4 / GDScript 卡牌游戏）重构后复查实例（session `ses_e63e2c9b3ffeAOzPz1Sq5a3DIj`），审计 effect_resolver.gd/player_manager.gd/enemy_unit.gd/battle_controller.gd 四个核心文件 + game_data.gd/relic_manager.gd：

- **补充红旗 1（治疗钩子缺失）**：`effect_resolver.gd:188-194` `_resolve_heal` 有 `heal_mult = target.buff_manager.get_mult("heal")` 倍率修正，但无 `hook_chain.trigger` 调用；`PlayerManager.heal()` 内部也无钩子。判断：中度偷懒，治疗是常见可被反应的效果，最值得修复。

- **补充红旗 2（跨层同名双实现）**：`game_data.gd:95-101` `GameData.heal()`/`GameData.take_damage()` 直接改 `player_current_hp`，无钩子无 buff 修正；`player_manager.gd:64` `PlayerManager.take_damage()` 有完整 `HOOK_ON_DAMAGE_TAKEN`/`HOOK_ON_BEFORE_DEATH` 钩子。同名方法双实现，战斗外流程调 GameData 版本时所有受伤反应遗物不触发。

- **补充红旗 3（非战斗路径绕过）**：
  - `game_data.gd:162-163` `use_attribute_point_hp()` 直接 `player_max_hp += 5; player_current_hp += 5`，未 emit `max_hp_changed` 信号（只 emit `hp_changed`），未调 `increase_max_hp()`。属性点分配绕过涌现点。
  - `battle_controller.gd:393` 胜利结算 `player_manager.current_hp = int(round(player_manager.max_hp * ratio))` 直接赋值，`HOOK_ON_BATTLE_VICTORY` 钩子已触发产出 `hp_set_ratio`，但拿到 ratio 后直接赋值而非走 `heal()`/`take_damage()` 管线，未触发 `HOOK_ON_DAMAGE_TAKEN` 或治疗钩子。

- **复查未误报的已修复项**（确认重构生效）：
  - `damage_boost` 已改为调 `increase_strength()`（之前直接 `base_strength += value`）。
  - `damage_if_kill_max_hp`/`contract` 已改为调 `increase_max_hp()`（之前直接 `max_hp +=`）。
  - `after_image` 已改为通过 `HOOK_ON_DAMAGE_RECEIVED` 钩子 + ctx 标记（之前硬编码 if）。
  - `immortal_cycle` 流程级效果已改为 `hook_chain.trigger(HOOK_ON_BATTLE_VICTORY)` 等（之前硬编码 `is_awakened`）。
  - `HOOK_CALC_BLOCK` 已在 `gain_block` 内 trigger（之前从未触发）。

- **合理内部实现判断实例**（13 处，五类别各举一例）：
  - 管线方法内部：`player_manager.gd:76` `current_hp -= actual_damage`（take_damage 内，前置 HOOK_ON_DAMAGE_TAKEN）。
  - 初始化注入：`battle_controller.gd:76` `player_manager.max_hp = GameData.player_max_hp`（setup_battle 初始化）。
  - 钩子产出后结算：`enemy_unit.gd:59` `max_hp = maxi(max_hp - reduction, 1)`（reduction 来自 HOOK_ON_DAMAGE_RECEIVED ctx）。
  - 信号 emit 后同步：`effect_resolver.gd:344` `GameData.player_max_hp = source.max_hp`（increase_max_hp 后同步）。
  - 钩子回调内状态判断：`relic_manager.gd:58` `if is_awakened("immortal_cycle")`（遗物自身觉醒态判断）。