---
id: 2026-10-22-battle-system-redesign-small-deck-energy-speed
title: 卡牌战斗系统重构决策：大卡组无能量 → 小卡组 + 能量 + 速度掷骰同时出牌
category: architecture
nature: decision
created_at: 2026-10-22T21:00:00
updated_at: 2026-10-22T21:06:54
tags: [battle-redesign, small-deck, energy-system, speed-dice, simultaneous-play, card-game]
keywords: [battle-system, deck-size, energy, cost, speed-dice, d6, slots, simultaneous-play, turn-flow, pile-simplification, card-balance, roguelike, game-design]
problem_patterns: [large-deck-no-resource-management-shallow-strategy, need-tighter-card-selection-decisions, simultaneous-play-needs-resolution-mechanism]
source_sessions: [ses_f3d554e82ffeeYrSTF0axxkSN8]
project: card
severity: high
quality_score: 85
hit_count: 1
last_hit_at: 2026-11-01T22:21:31
low_quality_hit_count: 0
tier: S
related_experiences: [2026-10-22-card-battle-core-rules-no-energy-yugioh-draw, 2026-10-22-card-numerical-balance-formula-linear-scaling, 2026-10-16-effect-system-three-layer-hook-chain-architecture, 2026-10-16-card-tag-behavior-system-retain-innate-exhaust]
---

# 卡牌战斗系统重构决策：大卡组无能量 → 小卡组 + 能量 + 速度掷骰同时出牌

## Scenario

卡牌 roguelike 游戏的战斗系统设计中，初版采用"大卡组（40-60 张）+ 无能量系统 + 每回合抽 1 张 + 生命即资源"的游戏王式机制。实际游玩后发现：卡组太大导致单局内难以抽到关键卡、无能量系统使出牌选择缺乏资源约束、单方面依次出牌缺乏对抗张力。需要重构战斗核心规则以提升策略深度和游戏手感，同时控制重构范围避免推翻已有效果系统。

## Key Signals

- 大卡组（40-60 张）单局抽牌覆盖率低，关键卡难以触达，玩家感觉"打了半天抽不到想要的牌"
- 无能量系统下出牌无资源约束，每回合最优策略过于明显（打出最强卡即可），缺乏取舍
- 单方面依次出牌（玩家回合→敌人回合）缺乏同时决策的对抗张力
- 初版 `BattleRules` 中 `turn_draw_count=1`、无 `energy` 字段、`CardData` 无 `cost` 字段
- 已有效果系统（HookChain + BuffManager + 标签行为）运行稳定，重构需保留

## Essence

重构的核心决策是将"资源管理维度"从"生命即资源"改为"能量即资源"，同时用"小卡组 + 速度掷骰"压缩决策空间并引入同时出牌机制。三个关键权衡：

1. **卡组规模 40-60 → ~9 张**：小卡组确保每局都能抽遍整副牌，每张卡的选择都有意义。代价是卡组构建（deck building）的多样性下降，需通过战前选卡而非战中抽牌概率来提供构建深度。

2. **无能量 → 能量系统（初始 5、每回合恢复 1）**：能量给出牌引入资源约束，高费卡更强但挤占本回合其他出牌机会。代价是需为所有卡牌补设 `cost` 字段并重新平衡数值。选择"恢复 1"而非"恢复 3"（杀戮尖塔式）是为了配合小卡组——每回合只出 1-2 张牌，能量恢复 1 足够。

3. **依次出牌 → 同时出牌 + 速度掷骰**：双方同时选牌后用速度掷骰（掷 s 个 d6 取最高，s = speed 属性）决定出牌顺序和槽位。速度高者先出且可占用更多槽位。代价是需引入槽位（slots）概念和速度属性，回合流程从"玩家回合→敌人回合"改为"双方选牌→速度排序→依次结算"。

辅助决策：牌堆简化——打出卡牌直接回牌库（不进弃牌堆），消除"牌库耗尽需洗回"的复杂度，配合小卡组使每局牌堆循环可预测。

## Approach

1. **分阶段迁移（B1→B2→B3）**：先改牌堆逻辑（B1：打出回牌库），再加能量系统（B2：PlayerManager/EnemyUnit 加 energy 字段 + 出牌消耗检查），最后加速度/槽位（B3：BattleRules 加掷骰方法 + UI 显示速度/槽位）。每阶段独立可测，避免一次性大改。
2. **B1 牌堆简化**：修改 `CardSystem.play_card()` 使打出卡牌回 `draw_pile` 而非 `discard_pile`；`EffectResolver` 的 `swap_draw_discard` 效果改为洗牌整个牌库（因弃牌堆不再使用）。
3. **B2 能量系统**：`PlayerManager` 和 `EnemyUnit` 添加 `energy` / `max_energy` 字段（初始 5、恢复 1）；`CardData` 添加 `cost` 字段；`BattleController.play_card()` 增加能量检查和消耗；回合开始时恢复能量。
4. **B3 速度+槽位**：`PlayerManager` 和 `EnemyUnit` 添加 `speed` / `slots` 属性；`BattleRules` 添加 `roll_speed_dice(count)` 方法（掷 count 个 d6 取最高值）；双方选牌后按速度排序依次结算，速度高者可占用更多槽位。
5. **数据迁移**：为所有现有卡牌 JSON 补设 `cost` 字段（basic 卡 cost 0-2，高级卡 cost 3-5）；敌人 JSON 补设 `energy` / `speed` / `slots` 字段；默认卡组改为 9 张 basic 卡。
6. **UI 适配**：战斗 UI 显示能量/最大能量、速度/槽位；卡牌显示 cost；出牌时检查能量不足则禁用/提示。

## Faster Next Time

- 重构战斗核心规则时，**先列出所有受影响的字段和方法签名**（PlayerManager、EnemyUnit、CardData、BattleRules、BattleController），避免遗漏联动修改。
- 分阶段迁移时，**每阶段写一个 SceneTree 脚本验证核心流程**（B1 验证打出回牌库、B2 验证能量消耗/恢复、B3 验证速度排序），不要等全部改完才测。
- 为现有卡牌批量补设字段时，**写一个 Python/JSON 脚本自动遍历 data/cards/*.json 并注入默认值**，手动逐个改容易遗漏。
- 小卡组设计时，**初始卡组用最简单的 basic 卡填充**（9 张），后续通过奖励/商店逐步替换，避免初始就给复杂卡导致新手认知过载。

## Applicability Boundaries

- **适用**：卡牌 roguelike 游戏的战斗系统重构；从"无资源约束"转向"有资源约束"的战斗设计；引入同时出牌机制的速度/槽位设计。
- **不适用**：已有成熟能量系统的卡牌游戏（如杀戮尖塔）——其能量恢复值（3）和卡组规模（可变）与本设计的约束不同；非回合制卡牌游戏；纯 PVP 卡牌游戏（本设计的速度掷骰面向 PVE 对抗张力）。
- **重新评估条件**：若能量恢复值改为 3+（杀戮尖塔式），卡组规模需重新放大；若改为纯依次出牌（取消同时出牌），速度/槽位机制可移除；若卡组规模放大回 30+，牌堆简化（打出回牌库）需重新评估是否引入弃牌堆。

## Evidence or Examples

**重构前规则参数**（`scripts/systems/battle_rules.gd`）：
```gdscript
var initial_draw_count: int = 5      # 大卡组首回合抽 5 张
var turn_draw_count: int = 1         # 每回合抽 1 张（游戏王模式）
var max_hand_size: int = 10          # 手牌上限 10
# 无 energy / cost / speed / slots 字段
```

**重构后新增字段**：
```gdscript
# PlayerManager / EnemyUnit
var energy: int = 5
var max_energy: int = 5
var speed: int = 1
var slots: int = 1

# CardData
var cost: int = 0

# BattleRules
func roll_speed_dice(count: int) -> int:
    # 掷 count 个 d6 取最高值
    var best := 0
    for i in count:
        best = max(best, randi_range(1, 6))
    return best
```

**B1 牌堆简化**：`CardSystem.play_card()` 中打出卡牌从 `discard_pile.append(card)` 改为 `draw_pile.append(card)`；`EffectResolver` 的 `swap_draw_discard` 改为 `card_system.draw_pile.shuffle()`。

**B2 能量检查**：`BattleController.play_card()` 增加 `if player.energy < card.cost: return false`，出牌后 `player.energy -= card.cost`；回合开始 `player.energy = player.max_energy`（恢复 1 即 `max_energy` 保持不变，每回合重置到 max）。

**B3 速度排序**：双方选牌后，`roll_speed_dice(player.speed)` 和 `roll_speed_dice(enemy.speed)` 比较决定出牌顺序；速度高者先出并可用更多槽位（`slots` 属性）。

**数据迁移示例**（`data/cards/basic_strike.json`）：
```json
{
    "id": "basic_strike",
    "name": "基础打击",
    "cost": 1,
    "effects": [{"type": "damage", "value": 6}],
    "rarity": "basic"
}
```

**默认卡组**（`data/decks.json`）：9 张 basic 卡（strike×3、defend×3、draw×1、rest×1、special×1）。