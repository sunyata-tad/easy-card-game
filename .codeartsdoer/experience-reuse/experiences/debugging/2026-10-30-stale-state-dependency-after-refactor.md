---
id: 2026-10-30-stale-state-dependency-after-refactor
title: 重构后效果依赖已废弃状态字段——杀意/截除读取从未设置的 current_intent
category: debugging
nature: pitfall
created_at: 2026-10-30T16:38:12
updated_at: 2026-10-30T17:07:23
tags: [重构回归, 废弃状态, stale-dependency, effect-system, godot, derived-data-sync]
keywords: [current_intent, set_intent, stale-state, refactor-regression, effect-dependency, _pending_plays, enemy-ai, kill-intent, intercept, derive-from-new-source, unsynced-field, condition-failure, derived-data-not-recomputed]
problem_patterns: [effect-reads-deprecated-state, refactor-removed-setter-but-effects-still-read, stale-field-never-set-after-refactor, condition-depends-on-stale-field, derived-data-not-recomputed]
source_sessions: [ses_e741efbbcffeaKADHGRBnTMXOo, ses_e74db77ecffeNxQ4H3bGBzbWFf]
project: card
severity: high
quality_score: 85
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences:
  - 2026-10-30-dead-code-propagation-chain-semantic-failure
  - 2026-10-30-stale-state-field-condition-failure
  - 2026-10-30-turn-flow-refactor-signal-chain-break
  - 2026-10-30-persistent-state-rebuild-per-cycle
---

# 重构后效果依赖已废弃状态字段——杀意/截除读取从未设置的 current_intent

## Scenario

回合制游戏中，敌人意图（intent）原通过 `set_intent()` 显式设置到 `EnemyUnit.current_intent` 字段，效果系统（如"杀意""截除"）读取该字段判断敌人是否攻击、伤害值多少。当出牌流程重构为 AI 选牌新机制后，`set_intent()` 不再被调用，`current_intent` 字段从未被赋值——但效果系统中仍有代码读取 `current_intent` 判断敌人意图。

此类 Bug 的危险在于：效果系统表面正常运转（不报错），但依赖 `current_intent` 的效果（杀意/截除）永远走默认分支或空值分支，静默失效。

## Key Signals

1. **效果静默失效**：杀意/截除效果不触发，但无报错、无异常日志。
2. **字段从未赋值**：`grep set_intent` 零命中（或只在死代码中），`grep current_intent` 命中读取点但无写入点。
3. **误导性线索**：`current_intent` 在 `EnemyUnit` 中有声明（`var current_intent: Dictionary = {}`），看似有效字段——但默认空字典 `{}` 永远不会被更新。
4. **重构痕迹**：git 历史显示出牌流程从"set_intent 显式设置"重构为"AI 选牌 + _pending_plays"，但效果系统未同步更新。

## Essence

**根因链**：重构改变了状态的生产方式（从 `set_intent()` 显式设置改为 AI 选牌 `_pending_plays` 隐式推断），但状态的消费方（效果系统读取 `current_intent`）未同步更新。状态字段成为"孤儿"——有声明、有读取、无写入。

**通用模式**：重构后检查三类一致性：
1. **生产方**：谁写入这个状态？（重构后可能已移除写入方）
2. **消费方**：谁读取这个状态？（效果系统可能仍在读取）
3. **替代来源**：新流程中 equivalent 信息从哪里获取？（如 `_pending_plays` 中推断意图）

若生产方消失但消费方仍在，状态字段为废弃孤儿——消费方必须改为从新来源获取信息。

**两种修复思路**：
1. **补回字段设置**（治标）：在新流程中补回 `set_intent()` 调用，需确保所有路径都补，易遗漏。
2. **从权威数据源推断**（治本，推荐）：效果条件改为从 `_pending_plays`（权威数据）推断意图，而非依赖可能未同步的 `current_intent` 字段，消除同步依赖。

**泛化**：此模式适用于任何"派生数据未随权威数据更新"的场景——症状在消费层，根因在生产层。缓存失效、视图未刷新、派生字段未重算均属此模式。

## Approach

1. **定位废弃字段**：`grep <field_name>` 分离读取点和写入点；若写入点为零（或仅在死代码中），该字段已废弃。
2. **追溯重构历史**：`git log --oneline -- <file>` 查看字段写入方何时被移除，确认是设计意图还是遗漏。
3. **定位新数据来源**：重构后的新流程中，equivalent 信息存储在哪里？（如 `_pending_plays` 数组中每个元素包含卡牌信息，可推断敌人是否攻击）。
4. **改写消费方**：将效果系统中对废弃字段的读取改为从新来源推断。例如：
   - 旧：`if enemy.current_intent.type == "attack":` 
   - 新：`if _is_enemy_attacking(enemy_idx):`（从 `_pending_plays[enemy_idx]` 推断）
5. **验证**：编写测试让敌人选择攻击型卡牌，确认杀意/截除效果正确触发。
6. **清理废弃字段**：若确认 `current_intent` 无任何有效写入方，删除该字段声明（避免未来再次误用）。

## Faster Next Time

- **重构后立即检查状态一致性**：对重构涉及的每个状态字段，`grep` 读写点，确认"有写有读"或"无写无读"——"有读无写"是孤儿信号。
- **grep 写入点优先**：`grep "current_intent ="` / `grep "set_intent"` 确认有有效赋值，再看读取点。
- **重构清单**：重构状态生产方式时，同步列出所有消费方（`grep <field>` 读取点），逐个确认是否需要改写。
- **空字典/零值陷阱**：字段声明带默认值（`= {}` / `= 0`），读取不报错但永远返回默认值——这是静默失效的温床。

## Applicability Boundaries

- **适用**：任何涉及状态生产方式重构的项目（从显式设置改为隐式推断、从同步改为异步、从字段改为计算属性）；效果系统依赖状态字段但状态写入方被重构移除。
- **不适用**：状态字段仍在使用（有有效写入方）；重构未涉及状态生产方式（纯算法重构）。
- **判断标准**：`grep <field> =`（赋值）零命中且 `grep <field>`（读取）有命中 → 孤儿状态，消费方需改写。
- **与 `2026-10-30-dead-code-propagation-chain-semantic-failure` 的关系**：两者描述同一类 Bug（重构后状态字段废弃致效果静默失效，典型实例同为杀意/截除读取 `current_intent`），但视角与抽象层次不同——该经验从"死代码传播链"抽象出 4 层结构（标志门控→方法不可达→字段默认值→读取端语义失效），适用于"清理标志门控死代码时顺沿传播链排查"；本经验从"重构回归诊断"视角给出生产方/消费方/替代来源三步检查框架，适用于"重构后效果失效症状出现时的根因定位"。排查时若入口是"已知标志门控死代码"先用该经验追踪传播链，若入口是"效果静默失效症状"先用本经验检查状态字段读写一致性。

## Evidence or Examples

本项目（Godot 卡牌游戏 `card`）的修复实例：

- **废弃字段**：`EnemyUnit.current_intent: Dictionary = {}`——声明带默认空字典。
- **写入方消失**：`grep set_intent` 零命中（重构后 `set_intent()` 已移除），`current_intent` 从未被赋值。
- **消费方仍在**：杀意/截除效果中 `if enemy.current_intent.get("type") == "attack":` 读取空字典，永远返回 `null`，走默认分支。
- **新数据来源**：重构后 AI 选牌结果存储在 `_pending_plays[enemy_idx]`，每个元素包含 `{card_id, target_idx, ...}`，可从卡牌类型推断敌人是否攻击。
- **修复提交**：`da625304` 将杀意/截除效果中对 `current_intent` 的读取改为从 `_pending_plays` 推断敌人意图。
- **验证**：确认敌人选择攻击型卡牌时杀意效果正确触发。