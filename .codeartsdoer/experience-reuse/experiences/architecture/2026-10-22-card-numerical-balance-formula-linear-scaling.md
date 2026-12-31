---
id: 2026-10-22-card-numerical-balance-formula-linear-scaling
title: 卡牌数值线性公式设计：base + coefficient × (cost_factor + rarity_factor)
category: architecture
nature: decision
created_at: 2026-10-22T21:00:00
updated_at: 2026-10-22T21:00:00
tags: [card-balance, numerical-design, linear-formula, cost-scaling, rarity-scaling]
keywords: [card-numerical, balance-formula, linear-scaling, cost-coefficient, rarity-bonus, base-value, power-curve, card-cost, card-rarity, game-balance, roguelike, design-formula]
problem_patterns: [card-values-manually-tuned-inconsistently, need-systematic-formula-for-card-balance, cost-and-rarity-not-reflected-in-card-power]
source_sessions: [ses_f3d554e82ffeeYrSTF0axxkSN8]
project: card
severity: medium
quality_score: 76
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-22-battle-system-redesign-small-deck-energy-speed, 2026-10-16-card-tag-type-mechanism-implementation-gap]
---

# 卡牌数值线性公式设计：base + coefficient × (cost_factor + rarity_factor)

## Scenario

卡牌游戏中引入能量系统后，需为所有卡牌设定 `cost`（费用）和效果数值（伤害、格挡等）。手动逐张调数值容易导致：同费卡强度不一致、高费卡不够强、低费卡过强、稀有度未体现在数值上。需要一套系统化公式使数值与费用和稀有度挂钩，减少手动调参并保证平衡基线。

## Key Signals

- 引入能量系统后所有卡牌需补设 `cost` 字段，但效果数值仍为旧值（未按费用重新平衡）
- 同费卡的效果数值差异大（如两张 cost=2 的卡，一张 6 伤害一张 10 伤害）
- 高稀有度卡与普通卡数值差距不明显，稀有度未体现在强度上
- 手动逐张调数值耗时且容易反复修改

## Essence

使用线性公式 `数值 = base + coefficient × (cost_factor + rarity_factor)` 系统化生成卡牌效果数值：

1. **base（基础值）**：确保 0 费用普通卡也有基本可用数值。设为 2，使 0 费卡至少有 2 点效果（如 2 点格挡），不会完全无用。

2. **coefficient（系数）**：控制整体数值曲线的斜率。设为 3，使每增加 1 点费用系数，效果增加 3 点。系数过大导致高费卡碾压低费卡，过小则费用差异不显著。

3. **cost_factor（费用系数）**：直接取卡的 `cost` 值。cost=0 → factor=0，cost=1 → factor=1，以此类推。线性映射，简单直观。

4. **rarity_factor（稀有度加成）**：按稀有度等级映射为加成值。如 basic=0、common=0、rare=0.5、epic=1、legendary=1.5。稀有度加成小于费用系数，确保费用是主导因素、稀有度是微调。

**最终公式**：`数值 = 2 + 3 × (cost + rarity_factor)`

示例：
- cost=0, common: 2 + 3 × (0 + 0) = 2
- cost=1, common: 2 + 3 × (1 + 0) = 5
- cost=2, rare: 2 + 3 × (2 + 0.5) = 9
- cost=3, epic: 2 + 3 × (3 + 1) = 14
- cost=5, legendary: 2 + 3 × (5 + 1.5) = 21

## Approach

1. **确定公式参数**：根据游戏期望的数值范围确定 base、coefficient、rarity_factor 映射表。原则：0 费卡可用（base ≥ 2）、每费增加约 3 点效果（coefficient = 3）、稀有度加成不超过 1.5（避免稀有卡碾压普通卡）。
2. **实现生成函数**：在 `CardData` 或工具脚本中实现 `calculate_value(cost, rarity, effect_type) -> int`，按公式计算并取整。不同效果类型（伤害/格挡/抽牌）可微调 base 和 coefficient。
3. **批量应用**：遍历 `data/cards/*.json`，对每张卡的效果数值用公式重新计算并写入。保留手动微调能力——公式生成后可个别调整。
4. **验证平衡**：用 SceneTree 脚本模拟战斗，检查不同费用/稀有度卡的实战表现是否符合预期（高费卡强但费用约束明显、低费卡弱但灵活）。
5. **文档化公式**：在项目设计文档中记录公式和参数选择理由，方便后续新卡设计时参考。

## Faster Next Time

- 引入能量系统时**同步设计数值公式**，不要先补 cost 字段再手动调数值——公式一步到位减少反复。
- 公式参数确定后**写脚本批量生成**，不要手动逐张计算——12 张卡以上手动算容易出错。
- 稀有度加成用**小数（0.5/1.0/1.5）**而非整数，避免稀有度对数值的影响超过费用。
- 公式生成后**保留手动微调空间**，公式是基线而非铁律——个别卡可因特殊机制偏离公式值。

## Applicability Boundaries

- **适用**：卡牌游戏引入费用系统需批量设定数值；卡牌有明确的费用和稀有度维度；希望数值与费用/稀有度系统化挂钩。
- **不适用**：卡牌效果非纯数值（如条件触发、状态附加）；非卡牌游戏的数值平衡；卡牌费用非整数（如 1.5 费）；效果类型差异大需不同公式（如抽牌效果不适用伤害公式）。
- **重新评估条件**：若 coefficient 调大到 5+，高费卡可能碾压低费卡需重新评估；若引入额外维度（如卡牌类型加成），公式需扩展为 `base + c × (cost + rarity + type_bonus)`；若效果类型多样化，需为每种效果类型设独立 base/coefficient。

## Evidence or Examples

**公式实现**（`scripts/card_data.gd` 或工具脚本）：
```gdscript
const BASE_VALUE = 2
const COEFFICIENT = 3

const RARITY_FACTORS = {
    "basic": 0.0,
    "common": 0.0,
    "rare": 0.5,
    "epic": 1.0,
    "legendary": 1.5
}

func calculate_effect_value(cost: int, rarity: String) -> int:
    var rarity_factor = RARITY_FACTORS.get(rarity, 0.0)
    return int(BASE_VALUE + COEFFICIENT * (cost + rarity_factor))
```

**批量应用脚本**（Python）：
```python
import json, glob

BASE = 2
COEF = 3
RARITY = {"basic": 0, "common": 0, "rare": 0.5, "epic": 1.0, "legendary": 1.5}

for path in glob.glob("data/cards/*.json"):
    card = json.load(open(path, encoding="utf-8"))
    cost = card.get("cost", 0)
    rarity = card.get("rarity", "common")
    for effect in card.get("effects", []):
        if effect["type"] in ("damage", "block"):
            effect["value"] = int(BASE + COEF * (cost + RARITY.get(rarity, 0)))
    json.dump(card, open(path, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
```

**生成结果示例**：
| 卡牌 | cost | rarity | 伤害值 |
|------|------|--------|--------|
| 基础打击 | 1 | basic | 5 |
| 基础格挡 | 1 | basic | 5 |
| 重击 | 2 | common | 8 |
| 精准打击 | 2 | rare | 9 |
| 旋风斩 | 3 | epic | 14 |
| 终极一击 | 5 | legendary | 21 |

**不同效果类型的微调**：
```gdscript
func calculate_effect_value(cost: int, rarity: String, effect_type: String) -> int:
    var rarity_factor = RARITY_FACTORS.get(rarity, 0.0)
    match effect_type:
        "damage": return int(2 + 3 * (cost + rarity_factor))   # 伤害用标准公式
        "block":  return int(2 + 3 * (cost + rarity_factor))   # 格挡用标准公式
        "draw":   return int(1 + 1 * (cost + rarity_factor))   # 抽牌数较小，用更平缓的系数
        _:        return int(2 + 3 * (cost + rarity_factor))   # 默认
```