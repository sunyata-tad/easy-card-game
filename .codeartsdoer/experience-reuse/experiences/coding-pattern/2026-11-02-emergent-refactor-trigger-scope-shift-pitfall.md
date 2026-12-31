---
id: 2026-11-02-emergent-refactor-trigger-scope-shift-pitfall
title: 涌现式钩子重构的触发范围偏移陷阱——注册点触发域 ≠ 原硬编码分支触发域
category: coding-pattern
nature: pitfall
created_at: 2026-11-02T20:09:56
updated_at: 2026-11-02T20:09:56
tags: [emergent-implementation, hook-refactor, trigger-scope, effect-range-shift, hardcode-to-hook, semantic-side-effect]
keywords: [涌现式修复, 钩子重构, 触发范围偏移, 生效范围扩大, 生效范围缩小, 钩子注册点, 硬编码分支触发域, dexterity, counter_stance, HOOK_CALC_BLOCK, HOOK_ON_BLOCKED, HOOK_ON_ATTACK_HIT, 语义副作用, 涌现式修复副作用]
problem_patterns: [把硬编码if改为钩子注册后效果生效范围无意扩大, 钩子注册点的触发域比原硬编码分支更广导致语义改变, 涌现式修复后效果在新场景也生效需用户确认是否设计意图, buff原注册到错误钩子靠硬编码if兜底改注册后才发现原注册无效]
source_sessions: [ses_e64f35208ffe6xv20yby8mfqnh]
project: card-godot
severity: medium
quality_score: 82
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-11-02-emergent-hook-refactor-five-patterns-hardcode-to-hook
  - 2026-11-02-hook-chain-emergent-implementation-audit-methodology
  - 2026-10-16-buff-hook-registration-and-on-hit-trigger-gap
  - 2026-10-30-hook-registered-but-never-triggered-dead-code
---

# 涌现式钩子重构的触发范围偏移陷阱——注册点触发域 ≠ 原硬编码分支触发域

## Scenario

用 `2026-11-02-emergent-hook-refactor-five-patterns-hardcode-to-hook` 的五种模式把偷懒硬编码改为涌现式钩子注册后，编译通过、原测试用例不变——看似等价替换。但实际可能引入**语义副作用**：钩子注册点的触发范围（trigger 域）与原硬编码分支的触发范围（if 域）不一致，导致效果在**原不触发的场景也开始触发**（扩大）或**原触发的场景不再触发**（缩小）。扩大时效果数值"凭空多出来"，缩小时原功能静默失效。这种偏移不会被编译器发现，只在运行时特定场景暴露，且容易被"编译通过=修复成功"的乐观判断掩盖。

本陷阱适用于：已完成涌现式审计（用 `2026-11-02-hook-chain-emergent-implementation-audit-methodology`），正按五种模式把硬编码改为钩子注册的修复阶段。

## Key Signals

- 修复后编译通过、原测试用例不变，但效果在某些**新场景**也生效了（如 buff 原只在回合结束生效，修复后卡牌效果也叠加）。
- buff 原注册到钩子 A 但实际靠硬编码 if 在钩子 B 触发——修复时只改了 if 分支，没检查原注册到 A 是否本就错误。
- 修复后向用户确认"效果应该只在 X 场景生效还是所有场景"——说明修复时已意识到触发范围可能变了，但不确定哪个是设计意图。
- `grep "trigger.*HOOK_XXX"` 命中的触发点数量，与原硬编码 if 分支的执行路径数量不一致。

## Essence

硬编码 if 分支和钩子注册是**两种不同的触发域**：

| 触发机制 | 触发域 | 范围控制 |
|----------|--------|----------|
| 硬编码 `if has_buff("X")` | 仅该 if 所在的单一执行路径 | 由 if 的**位置**决定 |
| 钩子 `register(HOOK_Y, cb)` + `trigger(HOOK_Y)` | 所有 trigger(HOOK_Y) 的执行路径 | 由**钩子的所有触发点**决定 |

改为钩子注册后，触发域 = 该钩子全项目所有 trigger 点的并集。若这个并集 ⊃ 原 if 位置 → 生效范围扩大；若 ⊂ → 缩小。

**关键判别**：修复前先列举"原硬编码 if 在哪些执行路径触发"和"目标钩子在哪些执行路径 trigger"，比较两个集合。若不一致，修复会改变语义，需向用户确认哪个是设计意图。

两种典型偏移：

1. **扩大偏移**（最常见）：硬编码 if 在窄路径（如回合结束方法），钩子 trigger 在宽路径（如 gain_block 被多处调用）。注册到钩子后效果在所有 gain_block 调用处生效。
2. **错误注册暴露**：buff 原注册到钩子 A（但 A 的 trigger 点与效果语义不符），靠硬编码 if 在钩子 B 兜底实际触发。修复时移除 if 改注册到 B 才正确——但若只移除 if 没改注册，效果会注册在错误的 A 上导致**缩小偏移**（原触发点 B 不再有回调）。

## Approach

### 修复前：触发域对照检查

对每条要修复的偷懒红旗，在动手前完成：

1. **列举原 if 触发域**：`grep` 原硬编码 if 所在方法，列出该方法的所有调用方（调用路径）。这些路径就是原触发域。
2. **列举目标钩子 trigger 域**：`grep "trigger.*HOOK_目标钩子"`，列出所有 trigger 点所在方法及其调用方。这是修复后的触发域。
3. **比较两个集合**：
   - 相等 → 等价替换，直接修复。
   - 修复后 ⊃ 修复前 → 生效范围扩大，需向用户确认"效果是否应在新增场景也生效"。
   - 修复后 ⊂ 修复前 → 生效范围缩小，原某些场景会静默失效，需补 trigger 点或换钩子。

### 修复中：错误注册检测

对 buff 类偷懒（模式 A），额外检查：

1. 查该 buff 在 `_register_buff_hook` 原注册到哪个钩子（设为 A）。
2. 查原硬编码 if 实际在哪个方法/钩子触发（设为 B）。
3. 若 A ≠ B → 原注册到 A 是**错误的**（注册了但语义不符，靠 if 在 B 兜底）。修复时应**改注册到 B**（而非保留 A 的注册），否则移除 if 后效果挂在错误的 A 上。

### 修复后：场景矩阵验证

对生效范围扩大的修复，用场景矩阵确认新场景的行为是否符合设计意图：

| 场景 | 原行为 | 修复后行为 | 是否设计意图 |
|------|--------|-----------|-------------|
| 原触发场景 | 生效 | 生效 | ✓ 不变 |
| 新增触发场景 | 不生效 | 生效 | ? 需确认 |

## Faster Next Time

- **修复前 5 分钟触发域对照**：对每条偷懒红旗，`grep` 原触发路径和目标钩子 trigger 点，比较两个集合。不一致就先停下来向用户确认，不要等修复完才发现语义变了。
- **buff 双注册信号**：buff 既有 `_register_buff_hook` 注册到 A 又有 `has_buff` 硬编码在 B 触发 → A 可能是错误注册。修复时优先怀疑原注册错误，改注册到 B，而非盲目保留 A。
- **"编译通过"不等于"语义等价"**：钩子重构的语义偏移不会被编译器发现。涌现式修复后必须做场景矩阵验证，至少脑推"原不触发的场景现在是否触发"。
- **扩大偏移的数值信号**：修复后某些数值"凭空变大"（如格挡值比原来高）→ 可能是 buff 生效范围扩大，检查是否有新路径叠加了该 buff。
- **向用户确认的时机**：发现触发域不一致时**先确认再继续**，不要先合并修复再问——若用户要保留原范围，需回滚或加 guard 条件，返工成本更高。

## Applicability Boundaries

- **适用**：采用钩子链/事件总线架构的效果系统，正把硬编码 if 分支改为钩子注册（模式 A/B/D of `2026-11-02-emergent-hook-refactor-five-patterns-hardcode-to-hook`）。
- **适用**：buff 原有"注册到钩子 A + 硬编码 if 在 B 兜底"的双路径——这种结构极易隐藏错误注册。
- **不适用**：模式 C（直接改数值 → 调 Manager 方法）不涉及触发域变化，方法调用点与原赋值点同路径。模式 E（补 trigger 点）只会扩大触发域（补了 trigger），但扩大的是"钩子从死变活"，通常正是修复目的，不构成偏移陷阱。
- **不适用**：原硬编码 if 和目标钩子 trigger 在同一方法内且该方方法无其他调用方——触发域必然相等，无需对照。
- **局限**：触发域对照依赖 `grep` 找全所有 trigger 点和调用方，若存在动态调用（如 `call("method")`）或间接调用（信号 connect 的回调），grep 可能漏列，导致对照不准。运行时调用图分析更可靠但成本高。
- **与相关经验的关系**：本陷阱是 `2026-11-02-emergent-hook-refactor-five-patterns-hardcode-to-hook`（五种修复路径）的**修复后注意事项**——五种路径回答"如何改"，本陷阱回答"改完要检查什么"。与 `2026-10-16-buff-hook-registration-and-on-hit-trigger-gap`（buff 注册与触发缺口）互参——那个经验是"注册了但 trigger 缺失"，本陷阱是"注册了但 trigger 域与 if 域不重合"。

## Evidence or Examples

项目 `card-godot`（Godot 4 / GDScript 卡牌游戏）涌现式重构完成全部 10 步修复后发现的两个触发范围偏移实例（session `ses_e64f35208ffe6xv20yby8mfqnh`）：

### 实例 1：dexterity 生效范围扩大（扩大偏移）

- **原硬编码触发域**：`dexterity` buff 的 stacks 原本**不生效**（`get_total_block()` 只返回 `base_dexterity`，不读 buff stacks）。`base_dexterity`（基础敏捷属性）只在 `_execute_player_auto_block`（回合结束自动护甲）里通过 `get_total_block()` 生效。触发域 = {回合结束自动护甲}。
- **修复后触发域**：把 dexterity 注册到 `HOOK_CALC_BLOCK`，在 `gain_block` 内部 trigger 该钩子。触发域 = {所有 `gain_block` 调用方} = {回合结束自动护甲, 卡牌的格挡效果, 其他 gain_block 调用}。
- **偏移**：修复后 ⊃ 修复前。卡牌的格挡效果现在也叠加 dexterity stacks。
- **需用户确认**：敏捷 buff 应该影响所有格挡（含卡牌格挡），还是只影响回合结束自动护甲？（Slay the Spire 里敏捷影响所有格挡，但本项目可能有意让敏捷只影响自动护甲——游戏王风格）。

### 实例 2：counter_stance 错误注册暴露

- **原结构**：`counter_stance` 注册到 `HOOK_ON_ATTACK_HIT`（攻击命中时），但反击实际在 `player_manager.take_damage:78` 的格挡分支里硬编码 `if has_buff("counter_stance")` 触发。即注册到 A（ON_ATTACK_HIT）但靠 if 在 B（格挡抵消时）兜底。
- **诊断**：原注册到 `HOOK_ON_ATTACK_HIT` 是**错误的**——反击在受击方格挡时触发，不在攻击方命中时触发。原 `HOOK_ON_ATTACK_HIT` 注册是无效摆设。
- **修复**：改注册到 `HOOK_ON_BLOCKED`（新增的格挡抵消时触发的钩子），移除硬编码 if。修复后反击在正确时机触发。
- **残留问题**：反击伤害目前直接发 `counter_damage` 信号（值=被格挡的伤害），未走 `_resolve_damage` 攻击管线。这意味着反击不会被 `weak`/`vulnerable` buff 修正，也不会触发 `HOOK_ON_ATTACK_HIT` 连锁。需确认：反击是简单固定反击，还是应走完整攻击管线（可被修正和连锁）？

### 修复完成状态

- 全部 10 步修复完成，8 个脚本编译通过（用 `2026-11-02-temporary-autoload-for-script-mode-load-verification` 的临时 autoload 技术验证）。
- 两个触发范围偏移在修复**完成后**向用户确认时才发现——印证"编译通过 ≠ 语义等价"，理想流程应在修复**前**做触发域对照（见 Approach）。
- 运行时战斗验证尚未做（仅编译验证），偏移的实际数值影响待运行时确认。