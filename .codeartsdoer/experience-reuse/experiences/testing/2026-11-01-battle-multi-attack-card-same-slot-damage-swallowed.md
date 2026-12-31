---
id: 2026-11-01-battle-multi-attack-card-same-slot-damage-swallowed
title: 多张攻击卡指向同一敌人同一骰子槽时仅结算一次伤害
category: testing
nature: pitfall
created_at: 2026-11-01T22:40:24
updated_at: 2026-11-01T22:40:24
tags: [battle-test, damage-resolution, dice-slot, attack-card, counterintuitive-behavior]
keywords: [多张攻击卡, 同一slot, 伤害被吞, dice_targets, slot_index, 重斩, 斩击, enemy_dice, 结算伤害, 攻击卡装载]
problem_patterns: [多张攻击卡同一敌人同一slot只结算一次伤害, 第二张攻击卡伤害静默不生效]
source_sessions: [ses_e687c405affe80qNc7mJSpsh9Q]
project: card
severity: high
quality_score: 78
hit_count: 1
last_hit_at: 2026-11-02T17:46:48
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-31-godot-card-play-new-flow-dice-load-silent-loss
  - 2026-10-31-multi-layer-root-cause-card-swallowed
  - 2026-10-30-godot-battle-resolve-flow-runtime-test
---

# 多张攻击卡指向同一敌人同一骰子槽时仅结算一次伤害

## Scenario

自主战斗测试中，玩家在一回合内装载多张攻击卡到骰子槽，并将它们都指向同一个敌人的同一个 slot，期望伤害累加击杀敌人。实际结算时只有先结算的那张卡的伤害生效，后续指向同一 slot 的攻击卡伤害静默不生效——敌人剩余血量明显高于"应扣总伤害"的预期，测试者会误以为伤害计算错误或敌人有减伤 buff。

典型触发条件：
- 一回合内装载 ≥2 张攻击卡（如重斩 cost=1 + 斩击 cost=0）。
- 两张卡的 `dice_targets` 都设为 `{enemy_index: 0, slot_index: 0}`（同一敌人同一 slot）。
- 期望总伤害 = 各卡伤害之和，用于判断是否能击杀敌人。

## Key Signals

1. **结算后敌人 HP 与预期不符**：重斩(14) + 斩击(5) = 19 > 敌人 HP 15，预期击杀，实际敌人 HP 15→1（只扣了 14，斩击的 5 没生效）。
2. **state 中 dice_targets 看似正常**：两张卡的 `dice_targets` 都正确显示 `{enemy_index: 0, is_player: false, slot_index: 0}`，装载阶段无任何报错，问题只在结算时暴露。
3. **无任何错误日志**：伤害被吞是静默的，没有 warning/error，只能通过结算前后 HP 差值反推发现。
4. **单张卡结算正常**：若只装载一张攻击卡指向该 slot，伤害正常生效——问题仅在多卡同 slot 时出现。

## Essence

战斗结算按"敌人 slot"维度组织，同一敌人同一 slot 在一次结算中被命中一次，后续指向该 slot 的攻击卡伤害不累加。这是确定性行为（非时序/并发问题），每次同 slot 多卡必现。

与"卡牌数据被吞"（`2026-10-31-godot-card-play-new-flow-dice-load-silent-loss`）不同：此处卡牌正常打出、正常进入结算流程，只是**伤害数值不生效**，卡牌本身的生命周期正常。两者症状相似（预期伤害未生效）但根因层级不同。

## Approach

1. **测试设计阶段避免同 slot 多卡**：每张攻击卡应指向不同 slot（若敌人有多个 slot），或分回合打出（若敌人只有 1 个 slot）。在 `enemy_dice <enemy_idx> <slot_idx>` 选目标时，确认该 slot 未被本回合其他攻击卡占用。
2. **结算后立即校验 HP 差值**：`结算前 HP - 结算后 HP` 应等于本回合所有已结算攻击卡伤害之和。若差值小于预期，按"哪张卡的伤害没生效"排查——优先怀疑同 slot 多卡。
3. **确认敌人 slot 数量**：`state` 命令的 `enemies` 数组中每个敌人有几个 slot（通过 `enemy_dice` 越界报错反推：slot_index 从 0 递增直到 "out of range"）。当前项目单敌人 slot 数 = 1，只能用 slot_index=0，因此单回合最多一张攻击卡对该敌人生效。
4. **需要多卡伤害时改用高伤单卡或分回合**：如需 19 伤害击杀 15HP 敌人，用烈斩(26)单卡而非重斩+斩击双卡；或第一回合重斩(14)，第二回合斩击(5)。

## Faster Next Time

- **同 slot 多卡是伤害浪费信号**：看到 `dice_targets` 中两张卡 `slot_index` 相同且 `enemy_index` 相同，立即预期只有一张生效，调整击杀策略。
- **击杀判定用"单卡最大伤害"而非"多卡伤害和"**：当敌人只有 1 个 slot 时，单回合能造成的最大伤害 = 最强单卡伤害，不是所有攻击卡伤害之和。
- **结算后 HP 校验清单**：结算后 `state` 查敌人 HP，对比预期扣减值；不符时第一步检查是否有同 slot 多卡。
- **敌人 slot 数 = 1 时的策略**：高 cost 高伤害卡（烈斩 cost=3）优于多张低 cost 卡叠加，因为同 slot 限制使叠加失效。

## Applicability Boundaries

- **适用**：战斗系统按"敌人 slot"维度结算伤害、单敌人 slot 数有限（如 1）、测试期望多卡伤害累加的场景。
- **不适用**：结算按"每张卡独立结算"设计的系统（多卡同 slot 伤害正常累加）；敌人有多个 slot 且测试已分配不同 slot 的场景；非伤害类卡牌（护甲/buff 不受此限制）。
- **待确认**：此行为是 bug 还是设计意图未在本次会话确认。若是 bug，修复后此经验需更新；若是设计，此经验长期有效。

## Evidence or Examples

本项目（card，2026-11-01 自主战斗测试，session ses_e687c405affe80qNc7mJSpsh9Q）第2轮战斗第1回合：

- 敌人：暗影刺客 HP 15/15
- 装载：重斩(cost=1, 14伤害) → dice[1]，斩击(cost=0, 5伤害) → dice[0]
- 选目标：两张卡都 `enemy_dice 0 0`（enemy_index=0, slot_index=0）
- state 确认 `dice_targets`：
  ```
  dice_targets: [
    {enemy_index: 0, is_player: false, slot_index: 0},  // 斩击
    {enemy_index: 0, is_player: false, slot_index: 0}   // 重斩
  ]
  ```
- 点击"回合开始"结算，wait 3.0s 后 state：
  ```
  enemies: [{hp: 1, hp_max: 15, name: "暗影刺客"}]  // 15→1，只扣14
  player: {hp: 41, hp_max: 50}  // 玩家被敌人扣9
  ```
- 预期：15 - 19 = -4（击杀）；实际：15 - 14 = 1（重斩生效，斩击5被吞）
- 第2回合用攻守兼备(10伤害)单卡击杀 HP=1 的敌人，验证单卡结算正常