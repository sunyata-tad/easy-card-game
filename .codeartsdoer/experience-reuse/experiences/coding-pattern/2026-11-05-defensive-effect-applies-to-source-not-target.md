---
id: 2026-11-05-defensive-effect-applies-to-source-not-target
title: 防御性效果（block/heal/shield）的施加目标应是 source 而非 target——effect_resolver 把 target 一律当效果对象会导致护甲加给敌人
category: coding-pattern
nature: pitfall
created_at: 2026-11-05T01:24:35
updated_at: 2026-11-05T01:29:47
tags: [效果目标语义, 防御性效果, effect-resolver, source-vs-target, 护甲加错目标, 卡牌游戏]
keywords: [block, target, source, effect_resolver, _resolve_block, gain_block, target_type, single_enemy, self, 防御性效果, 护甲, 格挡, 施加目标, 反直觉API, damage-then-block复合效果]
problem_patterns: [防御性效果加给target而非source, target_type-single-enemy导致护甲加给敌人, effect-handler把target当效果施加对象, 复合效果共用target语义但攻防语义不同]
source_sessions: [ses_e587ffc30ffeilbHeCtTebAyYJ]
project: card
severity: high
quality_score: 88
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences:
  - 2026-11-01-clash-pairing-by-connection-not-damage
  - 2026-11-02-emergent-audit-supplementary-red-flags
  - 2026-10-16-effect-system-three-layer-hook-chain-architecture
  - 2026-11-05-clash-damage-cancellation-outside-deal-damage-pipeline
---

# 防御性效果（block/heal/shield）的施加目标应是 source 而非 target——effect_resolver 把 target 一律当效果对象会导致护甲加给敌人

## Scenario

卡牌游戏中一张卡牌可同时包含攻击效果和防御效果（如"造成 10 伤害，获得 10 护甲"）。effect_resolver 通常以 `resolve_effects(effects, source, target)` 的二元目标模型分发：`source` 是出牌者，`target` 是攻击对象。每个 effect handler 接收 `(effect, source, target)`。

陷阱出现在**防御性效果**（block/护甲、heal/治疗、shield/护盾、draw/抽牌等作用于自身的效果）的 handler 里：若 handler 一律把 `target` 当作效果施加对象，则当卡牌的 `target_type` 是 `single_enemy` 时，护甲会被加给敌人而非出牌者自己。症状是 UI 上护甲条涨在敌人头上，但出牌者自己没有护甲。

这个陷阱在以下条件同时满足时触发：

1. effect_resolver 对所有效果类型使用统一的 `(effect, source, target)` 签名，且 handler 内部对防御性效果也调 `target.gain_block(...)` / `target.heal(...)`。
2. 卡牌的 `target_type` 不是 `self`（如 `single_enemy`），导致上层把 `target` 设为敌人。
3. 卡牌 effects 数组同时含 damage 和 block（复合效果），两者共用同一个 `target`。

## Key Signals

出现以下任一信号，说明防御性效果的 target 语义被误用：

1. **防御性效果 handler 的函数体对 target 调用施加方法**：`target.gain_block(...)` / `target.heal(...)` / `target.add_buff(...)`——而非对 source。grep `target.gain_block\|target.heal\|target.add_shield` 命中防御性 handler 即可疑。
2. **效果处理器注册时把 target 透传给内部函数**：`register_effect_handler("block", func(e, s, t): return _resolve_block(e.value, s, t))`——内部函数第三个参数是 target，若函数体用这个参数施加，就是陷阱。
3. **纯防御卡（铁壁/格挡）的 target_type 是 `self`**：这是"靠 target_type=self 把 target 设为自己来绕过 bug"的隐性补偿——说明系统知道防御效果该加给自己，但靠上层 target 选择来凑对，而非在 handler 层表达正确语义。
4. **复合卡（damage+block）的 target_type 是 `single_enemy`**：damage 需要 target=敌人，block 也跟着用 target=敌人，护甲加错。对比纯防御卡（target_type=self）和复合卡（target_type=single_enemy）的 block 行为差异即可定位。
5. **卡牌模板/示例的 description 写"获得 N 点护甲"（指自己）但 target_type 是 single_enemy**：模板本身就错，复制模板会批量传播 bug。
6. **UI 症状**：出牌后护甲条涨在敌人头上，或敌人受到 0 伤害却显示获得护甲。

## Essence

**根因是"二元目标模型"对"效果语义"的过度统一**：

- 攻击性效果（damage/debuff）的施加对象 = `target`（敌人）。
- 防御性效果（block/heal/shield/buff-self/draw）的施加对象 = `source`（出牌者自己）。
- effect_resolver 若把所有效果的施加对象都设为 `target`，就混淆了"效果的攻击目标"和"效果的施加对象"这两个语义。

**关键区分**：`target` 表达的是"这张卡的攻击指向谁"，而非"每个效果施加给谁"。复合卡（damage+block）的 attack target 是敌人，但 block 的施加对象是 source。这两个语义在二元目标模型里被错误地合并为同一个 `target`。

**为什么纯防御卡没暴露 bug**：纯防御卡（铁壁/格挡）的 `target_type = self`，上层把 `target` 设为 `player_manager`（出牌者自己），所以 `target.gain_block()` �巧合地加给了正确的人。这是"靠上层 target 选择补偿下层 handler 语义错误"的隐性补偿——一旦出现复合卡（target_type=single_enemy），补偿失效，bug 显形。

**修复方向**：防御性效果的 handler 应对 `source` 施加，而非 `target`。两种修法：

1. **改 handler 注册**：`register_effect_handler("block", func(e, s, _t): return _resolve_block(e.value, s, s))`——在注册层把施加对象固定为 source。
2. **改 handler 语义**：`_resolve_block(base_block, source, _target)` 内部对 `source` 调 `gain_block`，target 参数保留但不用于施加（供未来"窃取护甲"等效果扩展）。

修法 1 更彻底但需逐个防御性效果改注册；修法 2 改一处函数体即可，但若其他地方复用 `_resolve_block` 仍传 target 施加会回退。

## Approach

### 定位：确认防御性效果是否加给 target

1. **grep 防御性 handler 的施加调用**：
   ```
   grep -n "target.gain_block\|target.heal\|target.add_shield\|target.gain_energy" scripts/battle/effect_resolver.gd
   ```
   命中即可疑——防御性效果对 target 施加是语义错误的高概率信号。

2. **对比纯防御卡和复合卡的 target_type**：
   ```
   grep -rn "effect_type.*block" data/cards/  # 找所有含 block 的卡
   ```
   对每张卡检查 `target_type`：`self` 的卡靠上层补偿凑对，`single_enemy`/`all_enemies` 的卡护甲加错。

3. **追踪 target 的来源**：在 `play_card` / `resolve_effects` 调用处，确认 `target` 是如何确定的。若 `if card.target_type == "self": target = player_manager else: target = enemy`，则纯防御卡靠这个 if 凑对，复合卡不进 if 分支导致 target=enemy。

4. **检查模板卡牌**：读 `data/cards/_模板_卡牌名.json`，看模板里复合效果的 target_type 和 description 是否一致。模板错会批量传播。

### 修复：把防御性效果的施加对象改为 source

1. **逐个防御性效果改 handler 注册**，把施加对象固定为 source：
   ```gdscript
   # 错误（施加给 target）
   register_effect_handler("block", func(e, s, t): return _resolve_block(e.value, s, t))
   # 正确（施加给 source）
   register_effect_handler("block", func(e, s, _t): return _resolve_block(e.value, s, s))
   ```
   对 block / heal / gain_energy / draw / apply_buff_self 等所有"作用于自身"的效果统一处理。

2. **修复安全性验证**：grep 全项目含该效果的卡牌，逐个确认修复后行为不变：
   - 纯防御卡（target_type=self）：修复前 source=player，修复后 source=player，行为不变 ✓
   - 复合卡（target_type=single_enemy）：修复前 block 加给敌人（bug），修复后 block 加给自己 ✓
   - 敌人出该卡：修复前 source=enemy，block 加给敌人自己（巧合正确），修复后 source=enemy，行为不变 ✓

3. **检查模板并修正**：若模板的复合效果 target_type 是 single_enemy + block，模板本身就错，需修正模板或加注释说明 block 效果的施加对象与 target_type 无关。

### 验证：UI 和数值双确认

1. 复合卡出牌后，检查出牌者（source）的 block 值增加，敌人（target）的 block 值不变。
2. 对拼场景下，确认护甲加给出牌方后能正确抵消对拼伤害。

## Faster Next Time

- **看到 effect handler 对 target 调 `gain_block`/`heal`/`add_shield` 立即判定可疑**：防御性效果的施加对象应是 source，对 target 施加几乎必错。grep 一行即可全项目扫描。
- **纯防御卡 target_type=self 是隐性补偿信号**：如果系统里所有防御卡都是 target_type=self，要警惕——这往往意味着 handler 层的 target 语义是错的，靠上层补偿凑对。一旦新增复合卡（damage+block, target_type=single_enemy）就会暴露。
- **对比纯防御卡和复合卡的 target_type 是最快定位法**：两者 target_type 不同（self vs single_enemy）但都含 block 效果 → 复合卡的 block 大概率加错目标。
- **检查模板卡牌**：模板错会批量传播，修模板比逐张修卡牌更高效。
- **二元目标模型的扩展方向**：若未来要支持"窃取敌人护甲""把护甲加给友方"等效果，需要在 effect 字典里加 `apply_target` 字段（`source`/`target`/`self`/`custom`），而非靠 handler 硬编码。在 handler 层区分施加对象是过渡方案，长期应让每个 effect 显式声明施加对象。

## Applicability Boundaries

- **适用**：采用 `(effect, source, target)` 二元目标模型的 effect_resolver；卡牌可含复合效果（攻击+防御）；防御性效果 handler 对 target 施加的系统。
- **适用**：卡牌 JSON 有 `target_type` 字段且影响上层 target 选择的系统。
- **不适用**：每个效果自带 `apply_target` 字段显式声明施加对象的系统（无歧义）；单效果卡牌（无复合，target_type 与效果语义一致）；防御性效果 handler 已对 source 施加的系统。
- **局限**：本经验基于"防御性效果总是加给 source"的假设。若游戏有"把护甲加给友方""窃取敌人护甲转为己用"等效果，需在 effect 字典里区分施加对象，不能一律改 source。
- **与相关经验的关系**：与 `2026-11-01-clash-pairing-by-connection-not-damage` 同属对拼结算链路的陷阱——该经验讲配对判定，本经验讲效果施加目标。与 `2026-11-02-emergent-audit-supplementary-red-flags` 的"跨层同名双实现"同源——都是"语义在不同层被错误合并"。修复路径参考 `2026-10-16-effect-system-three-layer-hook-chain-architecture` 的三层架构，施加对象应在 effect 语义层声明。

## Evidence or Examples

项目 `card`（Godot 4 / GDScript 卡牌游戏）的实测证据（session `ses_e587ffc30ffeilbHeCtTebAyYJ`）：

- **bug 链路**（5 步）：
  1. `data/cards/攻守兼备.json:8` — `"target_type": "single_enemy"`
  2. `scripts/battle/battle_controller.gd:511-516` — `play_card` 中，target_type 不是 `"self"`，故 `target_to_use` 保持为敌人
  3. `scripts/battle/battle_controller.gd:520` — `effect_resolver.resolve_effects(card.effects, player_manager, target_to_use)` 用 target=敌人 调用
  4. `scripts/battle/effect_resolver.gd:511` — `register_effect_handler("block", func(e, s, t): return _resolve_block(e.get("value", 0), s, t))` 把 **target（敌人）** 传给 `_resolve_block`
  5. `scripts/battle/effect_resolver.gd:177-185` — `_resolve_block` 把 block 加给 target：`elif target is EnemyUnit: target.gain_block(final_block)`

- **三张含 block 的卡牌对比**（确认 bug 模式）：

  | 卡牌 | 文件 | target_type | block 行为 | 是否正确 |
  |------|------|-------------|-----------|---------|
  | 铁壁 | `data/cards/铁壁.json:8,16` | `self` | 加给自己（靠上层补偿） | 巧合正确 |
  | 格挡 | `data/cards/格挡.json:8,16` | `self` | 加给自己（靠上层补偿） | 巧合正确 |
  | 攻守兼备 | `data/cards/攻守兼备.json:8,20` | `single_enemy` | **加给敌人** | **错误** |

- **模板也错**：`data/cards/_模板_卡牌名.json:137,147` — 模板的复合效果示例 `target_type: "single_enemy"` + block 效果，description 写"获得3点护甲"（指自己），但按当前实现会加给敌人。模板错会批量传播到所有复制模板新建的卡牌。

- **修复方案**（已验证安全性）：
  ```gdscript
  # scripts/battle/effect_resolver.gd:511 修改为：
  register_effect_handler("block", func(e, s, _t): return _resolve_block(e.get("value", 0), s, s))
  ```
  grep 确认全项目仅 `铁壁`、`格挡`、`攻守兼备` 三张卡牌含 block 效果。铁壁/格挡是 self 类型，修复后 source=player_manager，行为不变；攻守兼备修复后 block 加给玩家，bug 修复。敌人出这三张牌时 source=enemy，block 加给敌人自己，符合预期。

- **用户报告的症状**：攻守兼备出牌后，UI 上护甲条涨在敌人头上（攻击目标），而非玩家自己头上。