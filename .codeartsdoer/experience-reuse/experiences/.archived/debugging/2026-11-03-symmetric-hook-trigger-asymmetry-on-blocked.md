---
id: 2026-11-03-symmetric-hook-trigger-asymmetry-on-blocked
title: 对称类（玩家/敌人）钩子触发一致性检查——HOOK_ON_BLOCKED 仅玩家侧触发的静默不对称
category: debugging
nature: pitfall
created_at: 2026-11-03T13:25:12
updated_at: 2026-11-03T16:59:53
tags: [hook-chain, symmetry-check, player-enemy-asymmetry, on-blocked, silent-miss, emergent-hook]
keywords: [hook-on-blocked, symmetric-hook, player-enemy-asymmetry, take_damage, trigger-missing, silent-no-effect, hook-registry, block-resolve, guard-return, emergent-reaction]
problem_patterns: [symmetric-class-hook-trigger-asymmetry, hook-defined-but-one-side-missing-trigger, future-effect-silently-no-op-on-one-side]
source_sessions: [ses_e602c5f0affe0vKrasIiDbQ2dx]
project: card
severity: medium
quality_score: 85
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences:
  - 2026-10-16-buff-hook-registration-and-on-hit-trigger-gap
  - 2026-10-30-hook-registered-but-never-triggered-dead-code
  - 2026-10-16-effect-system-three-layer-hook-chain-architecture
  - 2026-11-03-guard-return-before-emit-silent-signal
---

# 对称类（玩家/敌人）钩子触发一致性检查——HOOK_ON_BLOCKED 仅玩家侧触发的静默不对称

> **已归档（合并）**：本经验已合并入 `coding-pattern/2026-11-03-symmetric-hook-trigger-asymmetry-on-blocked.md`（主文件，内容更全面：含补齐 trigger 的完整修复代码、全格挡/部分破盾的 trigger 语义、静态检查清单）。本文件保留历史视角（预留钩子两侧触发验证、新增反应效果两侧测试、共享基类结构消除建议）。合并时间 2026-11-03T16:59:53。

## Scenario

在采用钩子链架构的战斗系统中，玩家与敌人通常拥有对称的状态结构（都有 `take_damage`/`gain_block`/`hook_chain`/`buff_manager`）。当某个钩子（如 `HOOK_ON_BLOCKED`，全格挡时触发，供格挡反应效果注入）在**一侧的 `take_damage` 中有 `trigger` 调用，另一侧没有**时，未来新增的格挡反应效果（如"格挡时回血""格挡时反击"）会**仅在玩家侧生效，敌人侧静默不触发**——且无任何报错或日志，只能通过"敌人格挡反应效果不生效"的现象才发现。

典型触发条件：准备新增格挡反应类效果（buff/遗物/卡牌），或审计钩子链完整性时发现某钩子定义存在但两侧触发不对称。

## Key Signals

出现以下信号说明可能存在对称钩子触发不对称：

1. 钩子注册表（HookRegistry）中定义了某钩子常量，注释说明"供 X 反应注入"。
2. 该钩子在一侧的 `take_damage`/`gain_block` 等方法中有 `hook_chain.trigger(HOOK_XXX, ...)` 调用。
3. 该钩子在另一侧的对称方法中**没有** `trigger` 调用（grep 仅命中一侧）。
4. 全项目无 `register(HOOK_XXX, ...)` 回调注册——钩子是预留的涌现点，尚未接线。
5. 新增依赖该钩子的效果后，一侧生效、另一侧静默无反应，无报错。

## Essence

**根因链**：钩子链架构中，钩子的"触发"（trigger）和"回调注册"（register）是分离的。预留钩子时只在注释中声明意图，但 trigger 调用必须手动写在每个对称方法的对应位置。若两侧方法（`PlayerManager.take_damage` 与 `EnemyUnit.take_damage`）是分别实现的（而非继承自同一基类），很容易在一侧加了 trigger、另一侧漏加。当未来某效果 `register(HOOK_XXX, 回调)` 时，漏加 trigger 的一侧不会执行回调——**回调注册成功但永不触发**，这是"hook registered but never triggered"的一个变体，且因两侧对称而更隐蔽。

关键约束：**对称类的钩子触发必须对称**。只要两侧共享同一钩子语义（如"全格挡时"），两侧的对称方法中都必须有对应 trigger 调用，否则该钩子无法成为通用的涌现点。

## Approach

### 1. 对称钩子触发一致性检查

对钩子注册表中每个"反应类"钩子（如 `HOOK_ON_BLOCKED`/`HOOK_ON_KILL_ENEMY`/`HOOK_ON_DAMAGE_TAKEN`）：

```
1. grep "HOOK_XXX" 全项目，收集所有命中行
2. 分类命中：定义处（HookRegistry）/ trigger 处（take_damage 等）/ register 处（buff_manager 等）
3. 对每个 trigger 处，确认其所在方法在对称类中是否有对称方法
4. 在对称方法中 grep 同名 trigger，若无 → 不对称缺口
```

### 2. 预留钩子的两侧触发验证

对"已定义但无 register"的预留钩子：

```
1. 确认钩子注释声明的触发条件（如"全格挡时"）
2. 在两侧对称方法中找到该条件分支（如 if block >= actual_damage）
3. 确认两侧该分支内都有 trigger 调用
4. 若仅一侧有 → 标记为不对称缺口，未来加 register 时一侧会静默不生效
```

### 3. 新增反应效果时的两侧验证

新增依赖某钩子的效果后：

```
1. 在一侧施加触发条件（如玩家全格挡）→ 确认效果生效
2. 在另一侧施加触发条件（如敌人全格挡）→ 确认效果生效
3. 若一侧生效另一侧不生效 → 检查 trigger 是否两侧都有
```

## Faster Next Time

- **预留钩子时立即在两侧对称方法都加 trigger**：不要只加一侧，预留钩子的意义在于未来通用，不对称就失去了通用性。
- **审计钩子完整性时做对称检查**：对每个钩子常量，grep trigger 命中数应 ≥ 对称类数量（玩家+敌人=2），若仅 1 → 不对称。
- **新增反应效果后两侧都测**：不要只测玩家侧，敌人侧静默不触发是最常见的遗漏。
- **对称类优先共享基类或提取公共方法**：若 `PlayerManager.take_damage` 与 `EnemyUnit.take_damage` 能共享格挡结算逻辑（提取到公共函数或基类），trigger 不对称问题从结构上消除。
- **grep 快速定位**：`grep -n "HOOK_ON_BLOCKED" scripts/` 看命中分布，若仅 `player_manager.gd` 有 trigger、`enemy_unit.gd` 无 → 确认不对称。

## Applicability Boundaries

**适用**：

- 采用钩子链架构，且玩家/敌人（或任意对称类）有独立实现的对称方法。
- 预留了反应类钩子（全格挡/击杀/受击等），未来会 register 回调。
- 新增依赖某钩子的效果后，发现一侧生效另一侧不生效。

**不适用**：

- 钩子语义本身非对称（如 `HOOK_ON_KILL_ENEMY` 仅玩家击杀敌人时触发，敌人侧不存在对应语义）。
- 对称类共享同一实现（继承基类或调用公共方法），trigger 只写一处——此时不对称问题从结构上不存在。
- 钩子已废弃或确认不会 register 任何回调——不对称 trigger 是死代码而非缺口。

**重新评估条件**：

- 若对称类重构为共享基类/公共方法 → 不对称问题消除，此经验转为"已修复"记录。
- 若确认某钩子语义仅一侧适用 → 不对称是设计意图，应补注释说明而非补 trigger。

## Evidence or Examples

项目 `card`（Godot 4 卡牌战斗游戏）HOOK_ON_BLOCKED 不对称（2026-11-03）：

- **钩子定义**：`scripts/effects/hook_registry.gd:53-54` `HOOK_ON_BLOCKED = "on_blocked"`，注释"供格挡反应效果注入"。
- **玩家侧有 trigger**：`scripts/systems/player_manager.gd:72` 全格挡分支内 `hook_chain.trigger(HOOK_ON_BLOCKED, blocked, {})`。
- **敌人侧无 trigger**：`scripts/systems/enemy_unit.gd:68-76` 全格挡分支（`if block >= actual_damage`）内无 `HOOK_ON_BLOCKED` trigger 调用，仅 `block -= actual_damage; block_changed.emit(block); return 0`。
- **当前无回调注册**：全项目 grep `register(HOOK_ON_BLOCKED` 无命中——钩子是预留涌现点，尚未接线，故当前不对称无可见影响。
- **未来风险**：一旦新增"格挡时回血/反击/护盾充能"等效果并 `register(HOOK_ON_BLOCKED, 回调)`，玩家全格挡时回调执行，敌人全格挡时回调**静默不执行**——无报错，只能通过"敌人格挡反应不生效"才发现。
- **修复方向**：在 `enemy_unit.gd` 全格挡分支（约第 69-72 行）补 `hook_chain.trigger(HOOK_ON_BLOCKED, blocked, {})`，与玩家侧对称。