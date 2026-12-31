---
id: 2026-11-02-emergent-hook-refactor-five-patterns-hardcode-to-hook
title: 将偷懒硬编码改为涌现式钩子注册的五种标准技术路径
category: coding-pattern
nature: technique
created_at: 2026-11-02T15:34:55
updated_at: 2026-11-02T15:34:55
tags: [emergent-implementation, hook-refactor, hardcode-to-hook, effect-engine, surface-simulation-fix, ctx-passing]
keywords: [涌现式修复, 偷懒硬编码, 钩子注册, 硬编码if分支, 直接数值修改, ctx传递, 流程级钩子, 带信号Manager方法, 补触发点, effect-resolver, buff-manager, relic-manager, hook-chain, 涌现式重构, 表面模拟修复]
problem_patterns: [审计发现偷懒红旗后不知如何改为涌现式钩子注册, buff硬编码if分支需改为钩子注册但不知技术路径, 效果handler直接改数值需改为走管线但无现成方法, 流程级遗物硬编码is_awakened需改为流程级钩子链, 钩子定义但从未trigger需补触发点]
source_sessions: [ses_e64d87437ffeItkvL1sHZ9muMq]
project: card-godot
severity: high
quality_score: 81
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-11-02-hook-chain-emergent-implementation-audit-methodology
  - 2026-10-16-effect-system-three-layer-hook-chain-architecture
  - 2026-10-16-buff-hook-registration-and-on-hit-trigger-gap
  - 2026-10-30-hook-registered-but-never-triggered-dead-code
  - 2026-10-30-source-annotation-callback-separated-from-numeric-hook
---

# 将偷懒硬编码改为涌现式钩子注册的五种标准技术路径

## Scenario

在采用钩子链效果系统的项目中，用 `2026-11-02-hook-chain-emergent-implementation-audit-methodology` 的审计流程发现偷懒红旗后（直接改数值、硬编码 if 分支、钩子定义但从未触发等），需要将它们改为涌现式钩子注册。但偷懒红旗有多种类型，每种对应的修复技术路径不同——用错路径会导致修复后仍不涌现，或引入不必要的架构改动。需要一套分类决策准则，将每条偷懒红旗映射到正确的修复路径。

## Key Signals

- 审计报告已产出偷懒红旗清单（A 类直接改数值 / B 类硬编码 if 分支 / C 类钩子从未触发）。
- 偷懒红旗分布在不同层级：效果 handler 内、buff 检测分支内、遗物 is_awakened 分支内、管线方法内（gain_block 未 trigger）。
- 修复时需要新增钩子常量、新增 Manager 方法、或新增流程级 hook_chain，但不确定哪种改动最小且能保证涌现。

## Essence

偷懒红旗按"硬编码的位置和绕过的机制"分为五类，每类对应一种标准修复路径。核心判别：**硬编码绕过的是哪一层机制，修复就补回那一层**。

| 模式 | 偷懒类型 | 修复路径 | 关键机制 |
|------|----------|----------|----------|
| A | buff 硬编码 if 分支（单单位内） | 注册到钩子，通过 ctx 字典传递标记，流程处统一应用 | HookChain.trigger 的 ctx 参数可读写 |
| B | 跨单位效果硬编码（需影响另一方） | 通过攻击链 ctx 传递标记（如 prevent_target_death），在受击侧钩子读取 | 攻击链 ctx 跨发起方/受击方共享 |
| C | 效果 handler 直接改数值（max_hp/base_strength 等） | 调用带信号的 Manager 方法（increase_max_hp/increase_strength），方法内部 emit 信号 + 可被钩子修正 | Manager 方法 = 管线入口，直接赋值 = 绕过管线 |
| D | 流程级遗物硬编码（is_awakened 出现在回合流程方法里） | 给流程控制器新增 hook_chain，注册流程级钩子（ON_DRAW_COUNT/ON_DECK_EXHAUSTED/ON_BATTLE_VICTORY 等） | 流程级事件与攻击级事件分离注册 |
| E | 钩子定义且有 register 但全项目无 trigger | 在对应管线方法内补 trigger 调用 | 注册存活而执行死亡=隐蔽死代码 |

**决策顺序**：先判断硬编码在哪一层（handler / buff 分支 / 遗物分支 / 管线方法），再选模式。同一偷懒可能需要组合多种模式（如 counter_stance 需模式 A + 模式 E）。

## Approach

### 模式 A：buff 硬编码 if → 注册到钩子通过 ctx 传递

适用：buff 效果靠 `if buff_manager.has_buff("xxx")` 硬编码分支触发，而非通过 `_register_buff_hook` 注册。

1. 在 `HookRegistry` 新增对应钩子常量（如 `HOOK_ON_DAMAGE_RECEIVED`）+ `_HOOK_DOCS` 文档。
2. 在 `_register_buff_hook` 的 `match buff.id:` 新增分支，注册回调到该钩子。回调内**不直接改数值**，而是向 ctx 字典写入标记（如 `ctx["after_image_triggered"] = true`）。
3. 在管线方法（如 `take_damage`）内，trigger 该钩子后，**统一检查 ctx 标记并应用效果**。
4. 删除原硬编码 if 分支。
5. 验证：该 buff 现在通过钩子注册生效，未来新增"对该 buff 反应"的效果可注册同一钩子。

### 模式 B：跨单位效果 → 通过攻击链 ctx 传递标记

适用：效果需要影响攻击的另一方（如"目标不死亡"），硬编码在攻击结算里。

1. 在攻击链的合适阶段（如 `HOOK_ON_ATTACK_HIT`）注册回调，回调向 ctx 写入标记（如 `ctx["prevent_target_death"] = true`）。
2. 在受击侧的死亡判定（`HOOK_ON_BEFORE_DEATH`）回调内读取该标记，若存在则阻止死亡。
3. 删除原硬编码分支。
4. 验证：标记通过 ctx 跨发起方/受击方传递，未来新增"死亡前反应"效果可注册同一钩子读取标记。

### 模式 C：效果 handler 直接改数值 → 调用带信号的 Manager 方法

适用：效果 handler 内直接 `source.max_hp += x` / `source.base_strength += x`，绕过 Manager 管线。

1. 在对应 Manager（PlayerManager/EnemyUnit）新增带信号的方法：
   ```
   func increase_max_hp(amount: int) -> void:
       max_hp += amount
       current_hp += amount
       max_hp_changed.emit(max_hp)
       hp_changed.emit(current_hp, max_hp)
   ```
2. 效果 handler 改为调用该方法（`source.increase_max_hp(gain)`）。
3. 若未来需要"max_hp 变化时触发反应"，可在方法内 trigger 钩子。
4. 删除原直接赋值。
5. 验证：方法内部 emit 信号使 UI 刷新，未来可扩展钩子触发。

### 模式 D：流程级遗物硬编码 → 流程级钩子链

适用：`is_awakened("xxx")` 硬编码出现在流程控制器的回合方法里（如抽牌数/卡组空死亡/胜利生命重置）。

1. 在 `HookRegistry` 新增流程级钩子常量（如 `HOOK_ON_DRAW_COUNT`/`HOOK_ON_DECK_EXHAUSTED`/`HOOK_ON_BATTLE_VICTORY`）。
2. 给流程控制器（BattleController）新增 `hook_chain: HookChain` 成员，在初始化时创建。
3. 遗物管理器的 `_register_hooks` 中，将流程级效果注册到 `battle_controller.hook_chain`（而非 player.hook_chain）。
4. 流程方法内改为先 trigger 流程级钩子获取修正值，再执行（如 `draw_count = hook_chain.trigger(HOOK_ON_DRAW_COUNT, draw_count, ctx)`）。
5. 删除原 `if is_awakened` 硬编码分支。
6. 验证：流程级效果通过钩子分发，未来新增"改变抽牌数"的遗物可注册同一钩子。

### 模式 E：钩子定义但从未 trigger → 补触发点

适用：钩子常量在 HookRegistry 定义、有 register 调用，但全项目无 trigger（钩子形同虚设）。

1. `grep "trigger.*HOOK_XXX"` 确认零命中。
2. 定位该钩子应在哪个管线方法内触发（如 `HOOK_CALC_BLOCK` 应在 `gain_block` 内）。
3. 在管线方法内补 trigger 调用：`var final = hook_chain.trigger(HOOK_CALC_BLOCK, amount, ctx); block += final`。
4. 验证：注册了该钩子的回调现在会执行（与 `2026-10-30-hook-registered-but-never-triggered-dead-code` 互参）。

## Faster Next Time

- **收到偷懒红旗清单后，先按"位置"分类再动手**：handler 内直接改数值→模式 C；buff if 分支→模式 A；遗物 is_awakened 在流程方法里→模式 D；钩子有注册无触发→模式 E；需影响另一方→模式 B。分类 5 分钟，避免选错路径返工。
- **模式 A 和 B 的关键区别**：效果只影响自身单位→模式 A（ctx 标记在本单位管线内消费）；效果需影响攻击的另一方→模式 B（ctx 标记跨发起方/受击方传递）。
- **模式 C 的判别信号**：直接赋值的目标属性是否有对应 Manager 方法？有→调用方法；无→先新增带信号的方法再调用。`increase_max_hp`/`increase_strength` 是常见缺失方法。
- **模式 D 的判别信号**：`is_awakened(` 出现在 battle_controller 的 `_on_draw_phase`/`_on_victory`/`_on_deck_exhausted` 等流程方法里（非 relic_manager 内部）→ 需流程级钩子链。
- **组合模式信号**：同一偷懒既有"硬编码 if"又有"钩子从未触发"→ 先模式 E 补触发点，再模式 A 改硬编码为钩子注册。
- **修复优先级**：高优先级=模式 C（直接改数值，有现成参考实现如 temp_damage_boost）；中优先级=模式 A/D（需新增钩子常量）；低优先级=模式 E（补触发点风险最低）。

## Applicability Boundaries

- **适用**：采用钩子链/事件总线/回调注册表架构的效果系统，已完成涌现式实现审计（用 `2026-11-02-hook-chain-emergent-implementation-audit-methodology` 的流程），需将审计发现的偷懒红旗改为涌现式钩子注册。
- **适用**：项目有 HookRegistry/HookChain/EffectResolver 命名的类，且有明确的"触发→预处理→执行→后处理→结算"链路设计意图。
- **不适用**：无钩子链架构的系统（直接改为引入钩子链属于架构重构，非本路径范围）；审计目标是"找现行 bug"而非"修涌现式隐患"。
- **局限**：本路径来自修复计划，实际修复仅完成第一步（新增钩子常量）后中止，五种模式尚未经过完整修复后的运行时验证。模式 A/B 的 ctx 传递机制基于 HookChain.trigger 的 ctx 参数可读写特性（已由现有 buff 如 strength/weak 验证可用）；模式 C 的带信号方法基于现有 take_damage/gain_block 管线同构扩展（理论可行但未验证）；模式 D 的流程级 hook_chain 是新增架构（未验证）。
- **与相关经验的关系**：本路径是 `2026-11-02-hook-chain-emergent-implementation-audit-methodology`（审计方法论）的**下游补全**——审计方法论回答"如何发现偷懒红旗"，本路径回答"发现后如何修复"。与 `2026-10-30-hook-registered-but-never-triggered-dead-code`（模式 E 的单点版本）和 `2026-10-16-buff-hook-registration-and-on-hit-trigger-gap`（模式 A 的单 buff 版本）互参。

## Evidence or Examples

项目 `card-godot`（Godot 4 / GDScript 卡牌游戏）的 10 步修复计划实例（session `ses_e64d87437ffeItkvL1sHZ9muMq`），计划覆盖 10 处偷懒红旗，按模式分类：

- **模式 A 实例**（Step 3）：`after_image` buff 硬编码 `if has_buff` 直接改 `max_hp`（enemy_unit.gd:54-59）→ 注册到 `HOOK_ON_DAMAGE_RECEIVED`，回调写 ctx 标记，take_damage 内统一应用。
- **模式 B 实例**（Step 4）：`thin_burial` buff 硬编码 `if has_buff` 阻止死亡（effect_resolver.gd:123）→ 注册到 `HOOK_ON_ATTACK_HIT` 在 ctx 标记 `prevent_target_death`，受击侧 `HOOK_ON_BEFORE_DEATH` 读取标记。
- **模式 C 实例**（Step 5/6）：`damage_boost` 直接 `source.base_strength += value`（effect_resolver.gd:190）、`damage_if_kill_max_hp`/`contract` 直接改 `max_hp`（effect_resolver.gd:458-459/341）→ 调用新增的 `increase_strength()`/`increase_max_hp()` 方法。参考实现：`temp_damage_boost` 已通过 `HOOK_CALC_BASE` 钩子正确实现。
- **模式 D 实例**（Step 9）：`immortal_cycle` 遗物三处 `if is_awakened` 硬编码（battle_controller.gd:187/385/565：抽卡数/卡组空死亡/胜利生命50%）→ BattleController 新增 `hook_chain`，注册 `HOOK_ON_DRAW_COUNT`/`HOOK_ON_DECK_EXHAUSTED`/`HOOK_ON_BATTLE_VICTORY` 三个流程级钩子。
- **模式 E 实例**（Step 7/8）：`HOOK_CALC_BLOCK` 定义且 dexterity 注册但 `gain_block` 内直接 `block += amount` 未 trigger（player_manager.gd:99/enemy_unit.gd:101）→ 在 gain_block 内补 `trigger(HOOK_CALC_BLOCK, amount, ctx)`；`counter_stance` 反击硬编码 if（player_manager.gd:78）→ 新增 `HOOK_ON_BLOCKED` 钩子并补触发点。

- **修复中止点**：Step 1（hook_registry.gd 新增钩子常量 + 文档）完成后，Step 2 的 edit 操作被中止。五种模式从 10 步计划中提炼，尚未经过完整修复后的运行时验证。
- **技能同步**：五种模式已同步更新到 `godot-gdscript-code-audit` 技能的"涌现式修复模式"章节（由 background-evolve-skills 子代理完成），本经验文档与技能互补——技能供主动加载，经验供自动检索注入。