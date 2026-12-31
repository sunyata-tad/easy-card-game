---
id: 2026-10-16-buff-hook-registration-and-on-hit-trigger-gap
title: 钩子链效果系统中新增 buff 的三步注册流程与受击触发钩子选择
category: coding-pattern
nature: methodology
created_at: 2026-10-16T19:33:55
updated_at: 2026-10-16T19:33:55
tags: [buff-registration, hook-selection, on-hit-trigger, effect-context, architecture-gap]
keywords: [buff, hook-registration, on-damage-taken, on-attack-hit, trigger-timing, buff-config, buffs-json, context-source, counter-stance, vulnerable, lost-hp, intent-type]
problem_patterns: [new-buff-not-taking-effect, on-hit-buff-cannot-access-attacker, hook-context-missing-source]
source_sessions: [ses_ebc03132affekHMxszTKqHEhgh]
project: card-godot
severity: medium
quality_score: 80
hit_count: 3
last_hit_at: 2026-10-29T15:32:49
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-16-effect-system-three-layer-hook-chain-architecture, 2026-10-06-godot-battle-script-init-and-play-card-flow]
---

# 钩子链效果系统中新增 buff 的三步注册流程与受击触发钩子选择

## Scenario

在采用"三层效果架构 + 钩子链"的系统（详见 `2026-10-16-effect-system-three-layer-hook-chain-architecture`）中，需要新增一个 buff。如果不清楚 buff 的数据配置、显示配置、钩子绑定分别在哪里，容易遗漏某层导致 buff 静默不生效。此外，"受到攻击时触发"类 buff 有多种实现位置，选错钩子会导致效果在错误阶段介入或不触发。

## Key Signals

- 新增 buff 后效果不生效 → 通常遗漏了三层中的某一层（数据层 configs / 显示层 json / 钩子层 match 分支）。
- "受击时对攻击者造成伤害"类 buff 无法实现 → 受击钩子的 context 中没有传入攻击者（source）引用。
- buff 在 `buffs.json` 有显示配置但不在 `_create_buff_from_id` 的 configs 中 → 它通过专用 effect handler 直接创建，不走标准注册路径。
- 意图判断写了 `enemy.is_attacking()` 但方法不存在 → 项目无此辅助方法，需直接读字典。

## Essence

**新增 buff 的三步注册流程**（三层各改一处，缺一不可）：

| 步骤 | 层 | 位置 | 作用 |
|------|----|------|------|
| 1 | 数据层 | `EffectResolver._create_buff_from_id()` 的 `configs` 字典 | 定义 buff 属性（duration/stacks/modifiers/tick_effect/trigger_timing） |
| 2 | 显示层 | `data/buffs.json` 的 `buffs` 对象 | 定义显示信息（name/symbol/color/description/buff_type） |
| 3 | 钩子层 | `BuffManager._register_buff_hook()` 的 `match buff.id:` | 注册到对应钩子（仅当 buff 需要影响伤害计算时） |

**受击触发类 buff 的钩子选择决策**：

| 需求语义 | 应选钩子 | 触发点 | context 内容 |
|----------|----------|--------|--------------|
| 受击时修正伤害数值（如易伤 ×1.5） | `HOOK_ON_DAMAGE_TAKEN` | `take_damage()` 内部，格挡抵消前 | 敌人传 `{}`，玩家传 `{"source_type": "enemy"}` |
| 受击时触发动作（如反击/回血） | 在 `take_damage()` 内部直接检测 | `take_damage()` 内部，格挡结算后 | 可访问 `self`（受击方） |
| 攻击命中时记录信息（如反击值） | `HOOK_ON_ATTACK_HIT` | 攻击方流程命中后 | 攻击方 context |
| 攻击开始时改变行为（如无视格挡） | `HOOK_ON_ATTACK_START` | 攻击方流程开始 | 攻击方 context |

**架构缺口**：`HOOK_ON_DAMAGE_TAKEN` 的 context 中**没有传入 source（攻击者）引用**。因此"受击时对攻击者造成伤害"这类反向作用 buff（如"残像"/"荆棘"）无法仅通过钩子注册实现，必须在 `take_damage()` 方法内部增加检测逻辑，或扩展 context 传入 source。

## Approach

1. **在 `EffectResolver._create_buff_from_id()` 的 configs 字典中加一条配置**：
   ```gdscript
   "新buff_id": {
       "name": "名称", "buff_type": "buff",  # 或 "debuff"
       "duration": -1,  # -1 永久；正数 = 回合数
       "stacks": stacks,  # 从参数传入
       "modifiers": {"damage_mult": 0.75},  # 按需
       "trigger_timing": "on_turn_end",  # passive / on_turn_start / on_turn_end / on_turn_end_remove
       "tick_effect": {"type": "damage", "value": 1},  # 持续型效果按需
   }
   ```
2. **在 `data/buffs.json` 的 `buffs` 对象中加显示配置**：
   ```json
   "新buff_id": {"name": "名称", "symbol": "符", "color": "#RRGGBB", "description": "描述 {stacks}", "buff_type": "buff"}
   ```
3. **在 `BuffManager._register_buff_hook()` 的 `match buff.id:` 中加钩子分支**（仅当需影响计算时）：
   ```gdscript
   "新buff_id":
       hook_chain.register(HookRegistry.HOOK_目标钩子, func(v, c): return 修正后的值, priority, _hook_id("新buff_id"))
   ```
4. **验证三层均已配置**：施加 buff → 检查 `buff_manager.get_buff_by_id("新buff_id")` 非空 → 检查 UI 显示 → 检查钩子效果触发。

## Faster Next Time

- 新增 buff 前先查 `EffectResolver._create_buff_from_id()` 的 configs 和 `buffs.json`，确认 buff id 是否已存在。
- 判断"受击触发"语义：只需修正数值 → `HOOK_ON_DAMAGE_TAKEN`；需要对攻击者反向作用 → 当前需在 `take_damage()` 内检测，且 context 缺 source 是已知缺口。
- 查找已有"受击触发"类 buff：`grep -n "HOOK_ON_DAMAGE_TAKEN\|HOOK_ON_ATTACK_HIT" scripts/effects/buff_manager.gd`。
- 敌人意图是否包含攻击：`enemy.current_intent.get("type", "") == "attack"`（项目无 `is_attacking()` 辅助方法）。
- 已损失生命值：`unit.max_hp - unit.current_hp`（项目无 `get_lost_hp()` 辅助方法，注意遗物觉醒态下 current_hp 可能为负）。

## Applicability Boundaries

- **适用**：采用三层效果架构 + 钩子链的 Godot/GDScript 项目（或同类字典注册 + 责任链架构）。
- **不适用**：未采用钩子链架构的项目（三步流程中的"钩子层"不存在）；buff 纯粹是数据标记而不参与计算（跳过步骤 3）。
- **已知缺口**：受击钩子 context 缺 source 引用，实现"残像/荆棘"类反向作用 buff 需扩展架构——在 `take_damage()` 的 `HOOK_ON_DAMAGE_TAKEN` trigger 调用中补充 `context["source"] = attacker`，或在该方法内部增加 buff 检测逻辑。
- **特殊 buff 路径**：`ignore_block` 和 `counter_stance` 不在 `_create_buff_from_id` configs 中，通过专用 effect handler 直接创建——新增类似 buff 时需确认走标准路径还是专用 handler。

## Evidence or Examples

项目 `card-godot` 中的实例：

- **标准三步注册**：`vulnerable`（易伤）— configs 中定义 `{"buff_type": "debuff", "duration": 2, "modifiers": {"damage_taken_mult": 1.5}}`；buffs.json 有显示配置；`_register_buff_hook` 中 `hook_chain.register(HookRegistry.HOOK_ON_DAMAGE_TAKEN, func(v, _c): return maxi(1, int(v * 1.5)), 20, _hook_id("vulnerable"))`。
- **受击触发但走专用路径**：`counter_stance`（招架）— 在 `HOOK_ON_ATTACK_HIT` 注册记录 `counter_damage` 的回调，但**实际反击触发在 `PlayerManager.take_damage()` 内部**（`if buff_manager.has_buff("counter_stance"): counter_damage.emit(blocked)`），只有被格挡的部分才反击。
- **context 缺 source 的证据**：`EnemyUnit.take_damage()` 传入 `hook_chain.trigger(HookRegistry.HOOK_ON_DAMAGE_TAKEN, amount, {})`；`PlayerManager.take_damage()` 传入 `{"source_type": "enemy"}` 但无攻击者实例。
- **"残像"buff 不存在**：全项目搜索 `残像|after_image|phantom` 无匹配，该 buff 尚未实现，实现时需先解决 context 缺 source 的架构缺口。
- **敌人意图判断**：`EnemyUnit.current_intent` 是字典，`decide_next_intent()` 用 `data.actions.pick_random()` 随机选择，意图类型有 4 种（`attack`/`defend`/`buff`/`debuff`），无枚举无辅助方法。