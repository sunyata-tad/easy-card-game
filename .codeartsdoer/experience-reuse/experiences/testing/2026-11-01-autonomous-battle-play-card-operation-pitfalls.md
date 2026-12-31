---
id: 2026-11-01-autonomous-battle-play-card-operation-pitfalls
title: 自主战斗测试出牌操作序列与四类陷阱清单
category: testing
nature: methodology
created_at: 2026-11-01T22:40:24
updated_at: 2026-11-01T22:40:24
tags: [battle-test, game-cli, play-card-flow, dice-load, cost-slot-constraint]
keywords: [game_cli.py, dice, play, enemy_dice, 回合开始, 回合准备, PLAYER_SELECT, TURN_PREPARE, slot_index out of range, skill类型伤害卡, awaiting_dice_target, cost与槽位, 烈斩cost3, 攻守兼备, 出牌操作序列]
problem_patterns: [enemy_dice slot_index越界报错, skill类型伤害卡未选目标卡牌未装载, cost超过可用骰子槽位卡牌无法打出, TURN_PREPARE阶段直接操作不生效]
source_sessions: [ses_e687c405affe80qNc7mJSpsh9Q]
project: card
severity: medium
quality_score: 72
hit_count: 2
last_hit_at: 2026-11-05T00:58:12
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-30-godot-battle-resolve-flow-runtime-test
  - 2026-11-01-battle-multi-attack-card-same-slot-damage-swallowed
---

# 自主战斗测试出牌操作序列与四类陷阱清单

## Scenario

用 `python test_scene/game_cli.py` 一步步自主操作战斗时，出牌流程跨越多个状态和命令，每一步都有静默失败的可能。测试者按直觉顺序操作常踩四类坑：阶段未推进、目标 slot 越界、skill 伤害卡漏选目标、cost 超过可用槽位。这些陷阱都不报明显错误（或报错后操作静默不生效），导致测试者误以为卡牌已打出而点击"回合开始"，结算时才发现伤害/护甲未生效。

典型触发条件：
- 通过 CLI 逐步操作战斗（非脚本一次跑完）。
- 战斗系统有 TURN_PREPARE → PLAYER_SELECT 阶段切换。
- 攻击卡需主动选目标，skill 类型卡可能也含伤害需选目标。
- 骰子槽位有限（如 2 槽），高 cost 卡受槽位约束。

## Key Signals

1. **`slot_index 1 out of range`**：`enemy_dice 0 1` 报错，敌人骰子 slot 数 = 1，合法 slot_index 只有 0。
2. **`awaiting_dice_target: 1`（非 -1）**：play 卡牌后 state 显示 `awaiting_dice_target` 为槽位号，表示该槽的卡需选目标，未选目标直接点"回合开始"则该卡不结算。
3. **TURN_PREPARE 阶段 `dice`/`play` 命令静默不生效**：state 显示 `battle_state: TURN_PREPARE` 时，`dice`/`play` 命令返回 success 但 state 中 `dice` 数组仍为 null。
4. **高 cost 卡在手牌但无法装载**：烈斩 cost=3，可用骰子槽=2，`play "烈斩"` 后无法装载到任何槽（cost 超过剩余槽位），无明确报错。

## Essence

出牌完整操作序列（每一步都需在前一步生效后执行）：

```
click "回合准备"          # TURN_PREPARE → PLAYER_SELECT（必须先推进）
state                      # 确认 battle_state: PLAYER_SELECT
dice <slot_index>          # 选骰子槽（0~可用槽-1）
play "<卡牌名>"            # 装载卡牌到该槽
# 若卡牌含伤害（attack 类型 或 skill 类型含伤害）：
enemy_dice <enemy_index> <slot_index>   # 选目标，slot_index 0~敌人槽-1
# 重复以上装载更多卡
click "回合开始"           # 结算
wait 3.0                   # 等结算动画
state                      # 校验结果
```

四类陷阱本质：
- **阶段陷阱**：TURN_PREPARE 是"等待玩家按回合准备"的状态，此阶段所有出牌操作静默不生效。必须先 `click "回合准备"` 推进到 PLAYER_SELECT。
- **slot 越界陷阱**：`enemy_dice` 的 slot_index 是**敌人骰子槽**索引（不是玩家槽），范围 0~敌人 slot 数-1。单敌人通常 slot 数=1，只能用 0。
- **skill 伤害卡选目标陷阱**：卡牌类型（attack/skill）不决定是否需选目标，**是否含伤害**才决定。攻守兼备是 skill 类型但含 10 伤害，play 后 `awaiting_dice_target` 非 -1，必须选目标。
- **cost 槽位陷阱**：卡牌 cost = 需要的骰子槽位数。可用槽=2 时，cost=3 的烈斩无法打出（需 3 槽但只有 2 槽）。

## Approach

1. **每回合开始先推进阶段**：`state` 确认 `battle_state`，若为 TURN_PREPARE，`click "回合准备"` → `wait 1.0` → `state` 确认变为 PLAYER_SELECT。
2. **装载前查 cost 与可用槽**：`state` 查 `hand` 中各卡 cost 和 `dice` 数组长度（可用槽）。cost > 可用槽的卡本回合无法打出，换低 cost 卡或留到下回合。
3. **装载后查 awaiting_dice_target**：`play "<卡名>"` 后 `state`，若 `awaiting_dice_target != -1`，必须 `enemy_dice <enemy_index> 0` 选目标（单敌人单 slot 时 enemy_index=0, slot_index=0）。
4. **enemy_dice slot_index 从 0 试到越界**：不确定敌人 slot 数时，slot_index 从 0 开始，遇到 "out of range" 报错则该敌人 slot 数 = 当前尝试值。单敌人通常 slot=1，直接用 0。
5. **结算前最终 state 校验**：点"回合开始"前 `state` 确认所有装载卡的 `dice_targets` 都已填充（非 null），`awaiting_dice_target == -1`。有未选目标的卡不会结算。
6. **避免同 slot 多卡**：参见 `2026-11-01-battle-multi-attack-card-same-slot-damage-swallowed`——多张攻击卡指向同一敌人同一 slot 只结算一次伤害。

## Faster Next Time

- **出牌前检查清单**（按顺序，任一不满足则不装载）：
  1. `battle_state == PLAYER_SELECT`？（否 → `click "回合准备"`）
  2. 卡 `cost <= 可用骰子槽`？（否 → 换卡）
  3. 装载后 `awaiting_dice_target == -1`？（否 → `enemy_dice 0 0` 选目标）
  4. 该 slot 未被本回合其他攻击卡占用？（否 → 换 slot 或换回合）
- **skill 类型卡也要查伤害**：不要假设 skill 类型卡不需选目标。`play` 后查 `awaiting_dice_target`，非 -1 就要选目标——含伤害的 skill 卡（攻守兼备）和 attack 卡一样需选目标。
- **cost 与槽位速查**：可用槽=2 时，cost 0/1/2 可打，cost 3+ 不可打；烈斩(cost=3)在 2 槽配置下永远无法打出，需用重斩(cost=1)+斩击(cost=0)替代（但注意同 slot 限制）。
- **敌人 slot 数探测**：`enemy_dice 0 0` 成功 → slot 数 ≥1；`enemy_dice 0 1` 报 "out of range" → slot 数 =1。记住结果，后续不再越界尝试。

## Applicability Boundaries

- **适用**：通过 `game_cli.py` 或类似 CLI 逐步操作战斗的自主测试；战斗系统有 TURN_PREPARE/PLAYER_SELECT 阶段切换；攻击卡需主动选目标；骰子槽位有限。
- **不适用**：脚本一次跑完的集成测试（不需逐步检查 state）；战斗系统无阶段切换或自动选目标；无骰子槽位约束的系统。
- **项目特定部分**：命令名（`dice`/`play`/`enemy_dice`/`click`）、状态名（TURN_PREPARE/PLAYER_SELECT）、槽位数（2）、卡牌名（烈斩/重斩/斩击/攻守兼备）因项目而异——但"阶段先推进""选目标看伤害不看类型""cost 受槽位约束"三个模式通用。

## Evidence or Examples

本项目（card，2026-11-01 自主战斗测试，session ses_e687c405affe80qNc7mJSpsh9Q）第2轮战斗：

**阶段陷阱**：TURN_PREPARE 阶段 `dice 0`/`dice 1` 返回 success 但 state 中 `dice: [null, null]` 未变；`click "回合准备"` 后 `battle_state` 变为 PLAYER_SELECT，`dice` 命令才生效。

**slot 越界陷阱**：`enemy_dice 0 1` 返回 `{error: "slot_index 1 out of range", success: false}`；`enemy_dice 0 0` 成功——敌人 slot 数=1。

**skill 伤害卡选目标陷阱**：`play "攻守兼备"`（type=skill, cost=2, 10伤害+10护甲）后 state 显示 `awaiting_dice_target: 1`，需 `enemy_dice 0 0` 选目标；若不选直接点"回合开始"，10伤害不生效。

**cost 槽位陷阱**：手牌含烈斩(cost=3)，可用骰子槽=2（`dice` 数组长度=2），烈斩无法装载（需3槽但只有2槽）；改用重斩(cost=1)+斩击(cost=0)装载到 dice[1]和dice[0]。

**完整成功序列**（第2回合，击杀 HP=1 敌人）：
```
click "回合准备" → wait 1.0 → state(PLAYER_SELECT)
dice 0 → dice 1 → play "攻守兼备" → state(awaiting_dice_target=1)
enemy_dice 0 0 → click "回合开始" → wait 3.0 → state(敌人击杀)
```