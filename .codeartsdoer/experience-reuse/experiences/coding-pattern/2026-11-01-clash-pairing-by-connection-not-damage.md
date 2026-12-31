---
id: 2026-11-01-clash-pairing-by-connection-not-damage
title: 对拼配对只看连线关系与速度不看伤害值，无伤害卡仍参与对拼抵消
category: coding-pattern
nature: methodology
created_at: 2026-11-01T05:27:29
updated_at: 2026-11-01T05:27:29
tags: [对拼结算, 配对判定, 伤害抵消, 无伤害卡, 连线关系, 卡牌游戏]
keywords: [clash pair, intercept pair, target_dice, _is_clash_pair, _is_intercept_pair, _resolve_clash_pair, _extract_damage_value, damage offset, no-damage card joins clash, connection-based pairing, speed-based intercept, effect_type damage, 高低抵消]
problem_patterns: [pairing-judgment-ignores-damage-value, no-damage-card-silently-joins-clash, damage-cancellation-high-minus-low, non-damage-effects-still-run-after-offset]
source_sessions: [ses_e6c4b4e58fferbo2W66UjZS7dE]
project: card
severity: medium
quality_score: 82
hit_count: 1
last_hit_at: 2026-11-02T17:46:48
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-30-async-effect-in-sync-resolve-loop
  - 2026-10-16-buff-hook-registration-and-on-hit-trigger-gap
---

# 对拼配对只看连线关系与速度不看伤害值，无伤害卡仍参与对拼抵消

## Scenario

回合制卡牌游戏中存在"对拼"机制：双方卡牌互相指向对方骰子时触发对拼，伤害高的方实际造成（高-低），低的一方伤害被抵消为 0。在分析或修改对拼结算代码时，容易产生两个错误假设：

1. **假设"无伤害的卡不参与对拼"**——实际上无伤害但有指向的卡会完整参与对拼配对与结算。
2. **假设"配对判定会考虑伤害值"**——实际上配对判定只看连线关系（target_dice）和速度，完全不看伤害。

这两个假设会导致修改对拼逻辑时遗漏无伤害卡的非伤害效果（格挡、抽牌、buff 等）的执行，或在新增配对条件时错误地把伤害值加入判定。

## Key Signals

- 配对判定函数 `_is_clash_pair` / `_is_intercept_pair` 的参数是两个 play 字典，但**只读取 `target_dice`、`is_player`、`enemy_index`、`slot_index`、`speed` 字段，从不读取 `card.effects` 或伤害值**。
- 伤害提取函数 `_extract_damage_value(card)` 遍历 `card.effects` 找第一个 `effect_type == "damage"` 的 `value`，**没有 damage 效果则返回 0**——判定"有伤害"只看 effect_type 字符串是否存在，不看数值是否 >0。
- 抵消后通过 `_clone_effects_with_damage_override` **深拷贝 effects 并覆盖 damage 的 value 字段**，而非移除 damage 效果——因此即使伤害被抵消为 0，卡牌的其他非 damage 效果（block/draw/buff/heal）仍会通过 `resolve_effects` 正常执行。
- 一张有 `target_dice`（有指向）但无 damage 效果的卡，会与对面对应骰子的卡配对（若对方也指向它），配对后它贡献 0 抵消，但它的非伤害效果照常执行。

## Essence

**对拼结算三步流程**（`_resolve_all_plays`）：

1. **检测双向连线对拼对**：遍历 pending_plays，`target_dice == null` 的直接进 unlinked；其余用 `_is_clash_pair` 找互指对方骰子的配对。判定条件 = `a→b 且 b→a`（互相指向对方骰子），**不含伤害值判断**。
2. **检测单向拦截对**：对 unlinked 中剩余的 play，用 `_is_intercept_pair(a, b)` 判定（a 指向 b 的骰子 **且 a.speed > b.speed**）。拦截时**强制把被拦截方的 target 改为拦截方的 source**，然后作为对拼对处理。**判定也不含伤害值**。
3. **按速度↓排序依次执行**：对拼对的 sort_speed = max(双方 speed)；clash 类型调 `_resolve_clash_pair`，single 类型调 `_resolve_single_play`。

**伤害抵消规则**（`_resolve_clash_pair`）：
```
dmg_a = _extract_damage_value(play_a.card)  # 无 damage 效果则 0
dmg_b = _extract_damage_value(play_b.card)
if dmg_a > dmg_b: actual_dmg_a = dmg_a - dmg_b
elif dmg_b > dmg_a: actual_dmg_b = dmg_b - dmg_a
# 相等则双方都为 0
```
然后深拷贝 effects 覆盖 damage value，**非 damage 效果不动**，交给 effect_resolver 执行。

**关键决策**：配对判定与伤害抵消是**两个独立阶段**——先按连线关系配对（不看伤害），再对配对内的伤害做抵消。无伤害卡在配对阶段被正常纳入，在抵消阶段贡献 0，在效果执行阶段其非伤害效果照常运行。

## Approach

1. **定位对拼结算代码**：`grep -rn "_resolve_all_plays\|_is_clash_pair\|_is_intercept_pair\|_resolve_clash_pair" scripts/battle/`。
2. **确认配对判定字段**：读取 `_is_clash_pair` / `_is_intercept_pair` 函数体，列出它读取的 play 字段。若只有 target_dice/speed/is_player/slot_index/enemy_index，则**配对不含伤害判断**——修改配对逻辑时不要加伤害条件，除非明确需要。
3. **确认伤害提取逻辑**：读取 `_extract_damage_value`，确认它只找 `effect_type == "damage"` 的第一个效果。无 damage 效果的卡返回 0，但仍参与配对。
4. **修改抵消规则时**：只改 `_resolve_clash_pair` 中的 actual_dmg 计算，不要改配对判定函数。
5. **新增"无伤害不参与对拼"需求时**：必须在配对判定函数中显式加入伤害检查（如 `if _extract_damage_value(play.card) == 0: return false`），否则无伤害卡默认仍参与。
6. **验证非伤害效果执行**：对拼结算后检查无伤害卡的 block/draw/buff 是否生效——若被误删，说明深拷贝覆盖逻辑错误地移除了非 damage 效果。

## Faster Next Time

- **配对判定 ≠ 伤害判定**：看到 `_is_clash_pair` / `_is_intercept_pair` 先检查它读哪些字段，默认假设它不看伤害——这能避免"以为无伤害卡不参与对拼"的错误。
- **深拷贝覆盖 value ≠ 移除效果**：抵消为 0 时是覆盖 damage 的 value=0，非 damage 效果仍在——修改时要区分"抵消伤害"和"跳过整张卡"。
- **`_extract_damage_value` 只取第一个 damage 效果**：若卡有多个 damage 效果，只有第一个参与抵消计算，其余原样执行——多段伤害卡的对拼行为可能不符预期。
- **拦截的 target 改写**：单向拦截会把被拦截方的 target 改为拦截方 source，后续效果作用对象随之改变——调试"效果打错人"时检查是否被拦截改写。

## Applicability Boundaries

- **适用**：基于"连线/指向 + 速度"配对的回合制对拼结算系统；伤害抵消用高-低规则的系统。
- **不适用**：按伤害值大小配对的系统（如"伤害最高的一对互拼"）；无连线关系、纯按速度排序执行的结算循环。
- **项目特定**：`_is_clash_pair` 要求 `a.is_player and not b.is_player`（玩家 vs 敌人），同阵营互指不算对拼——这是本项目的阵营规则，迁移时需确认。
- **多段伤害限制**：`_extract_damage_value` 只取第一个 damage 效果的 value，若卡牌有多段伤害，对拼抵消只抵消第一段，其余段原样执行——这是当前实现的边界。

## Evidence or Examples

本项目（Godot 4 卡牌游戏 `card`）的实现证据：

- **`scripts/battle/battle_controller.gd`**
  - `_resolve_all_plays`（行 717-818）：三步流程主入口。
  - `_is_clash_pair`（行 821-834）：只读 target_dice/is_player/enemy_index/slot_index，返回 `a_to_b and b_to_a`。
  - `_is_intercept_pair`（行 837-848）：读 target_dice + speed，条件 = a 指向 b 的骰子 且 a.speed > b.speed。
  - `_resolve_clash_pair`（行 889-930）：`dmg_a > dmg_b` 时 `actual_dmg_a = dmg_a - dmg_b`，相等双方为 0。
  - `_extract_damage_value`（行 851-856）：遍历 effects 找第一个 `effect_type == "damage"` 返回 value，无则 0。
  - 拦截改写（行 757-771）：`play_b.target = play_a.source` 强制改目标。
- **`scripts/battle/effect_resolver.gd`**
  - damage 效果注册（行 511）：`register_effect_handler("damage", func(e, s, t): return _resolve_damage(e.get("value", 0), s, t))`——对拼抵消覆盖的就是这个 value。
- **反直觉实例**：一张"格挡 5 + 抽 1 牌"的卡（无 damage 效果）指向敌方骰子，敌方"伤害 6"卡也指向我方骰子 → 构成对拼对 → 抵消后敌方造成 6-0=6 伤害，我方格挡 5 和抽 1 牌效果仍正常执行。