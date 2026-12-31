---
id: 2026-11-05-clash-damage-cancellation-outside-deal-damage-pipeline
title: 对拼"伤害互相抵消"在 deal_damage 管线外做数值削减，buff/遗物无法对抵消阶段反应——涌现式合规性违规
category: architecture
nature: pitfall
created_at: 2026-11-05T01:24:35
updated_at: 2026-11-05T01:29:47
tags: [对拼结算, 涌现式合规, 伤害抵消模型, deal-damage管线, 钩子链, 卡牌游戏]
keywords: [_resolve_clash_pair, _clone_effects_with_damage_override, deal_damage, 伤害抵消, 同时结算, 护甲抵消, 管线外削减, 涌现式违规, HOOK_ON_DAMAGE, buff反应, 遗物反应, clash pair, _extract_damage_value, value override]
problem_patterns: [对拼伤害抵消在deal_damage管线外做数值削减, 抵消后覆盖value再走管线导致反应钩子看不到原始伤害, 同时结算与抵消模型未区分设计意图]
source_sessions: [ses_e587ffc30ffeilbHeCtTebAyYJ]
project: card
severity: medium
quality_score: 82
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-11-01-clash-pairing-by-connection-not-damage
  - 2026-11-02-battle-resolve-flow-no-independent-enemy-turn
  - 2026-11-02-emergent-audit-supplementary-red-flags
  - 2026-10-16-effect-system-three-layer-hook-chain-architecture
  - 2026-11-05-defensive-effect-applies-to-source-not-target
---

# 对拼"伤害互相抵消"在 deal_damage 管线外做数值削减，buff/遗物无法对抵消阶段反应——涌现式合规性违规

## Scenario

回合制卡牌游戏有"对拼"机制：双方卡牌互相指向对方时触发对拼，伤害高的方实际造成（高-低），低的一方伤害被抵消为 0。项目强制规则（AGENTS.md）要求"效果必须走完整钩子链路：触发→预处理→执行→后处理→结算"，目的是让 buff/遗物能在伤害各阶段反应（涌现）。

陷阱在对拼结算的实现方式：为了做"伤害互相抵消"，代码在进入 `deal_damage` 管线**之前**先用算术削减伤害值（`actual_dmg = dmg_b - dmg_a`），然后通过深拷贝 effects + 覆盖 damage 的 value 字段，再把削减后的值送入管线。这意味着：

1. **"互相削减"发生在管线之外**——buff/遗物的 `HOOK_ON_ATTACK_HIT` / `HOOK_ON_DAMAGE_TAKEN` 等钩子看到的是已削减后的值，无法对"抵消"这个事件本身反应。
2. **原始伤害值丢失**——钩子无法知道"原本要造成 14，被抵消了 10，实际 4"，只能看到"造成了 4"。
3. **无法实现"受到对拼抵消时触发 X""对拼中伤害被完全抵消时触发 Y"等效果**——因为抵消事件没有走管线，没有钩子。

这个陷阱在以下条件同时满足时触发：

1. 项目有涌现式合规规则（效果必须走完整钩子链）。
2. 对拼结算用"先算术削减 value，再覆盖 effects，最后走管线"的实现。
3. 未来要新增"对抵消事件反应"的 buff/遗物（如"对拼中伤害被抵消时获得力量""受到对拼伤害时触发反击"）。

## Key Signals

出现以下任一信号，说明对拼伤害抵消在管线外做：

1. **`_resolve_clash_pair` 函数体含直接算术削减**：`actual_dmg = dmg_b - dmg_a` / `actual_dmg = maxi(dmg_a - dmg_b, 0)`——这是在管线外做数值削减的明确信号。
2. **存在 `_clone_effects_with_damage_override` 或类似的"深拷贝 effects + 覆盖 value"函数**：抵消后不是直接调 `deal_damage(actual_dmg)`，而是构造新的 effects 数组覆盖 value 后交给 `resolve_effects`——说明抵消值是被"塞回"管线而非"管线产出"。
3. **`_extract_damage_value` 在结算前提取伤害值用于抵消计算**：伤害值在进入 `deal_damage` 之前就被读出来做算术，而非在管线内部通过钩子产出。
4. **对拼中 `HOOK_ON_ATTACK_HIT` / `HOOK_ON_DAMAGE_TAKEN` 只触发一次且参数是削减后的值**：若钩子回调里读到的 damage 是抵消后的值，且没有"原始伤害"和"抵消量"字段，说明抵消在管线外。
5. **无法实现"对抵消事件反应"的效果**：新增"对拼中伤害被完全抵消时触发 X"遗物时，发现没有钩子可挂——抵消事件在管线外发生，没有信号。

## Essence

**根因是"抵消模型"与"涌现式管线"的架构冲突**：

- **抵消模型**（当前实现）：对拼 = 双方伤害算术抵消 → 高的一方造成（高-低）→ 把削减后的值送入 deal_damage 管线。抵消是"预处理"，发生在管线之前。
- **同时结算模型**（涌现式合规）：对拼 = 双方都走完整 deal_damage 管线 → 各自触发攻击/受击钩子 → 伤害同时结算 → 护甲抵消未被对方伤害抵消的部分。抵消是"管线内部的后处理"。

两种模型在数值上可能巧合相同（如 10 vs 14，抵消模型算出玩家受 4；同时结算模型算出玩家受 14-10护甲=4），但**机制完全不同**：

| 维度 | 抵消模型（管线外削减） | 同时结算模型（管线内结算） |
|------|------------------------|---------------------------|
| 双方是否都受伤 | 否（低伤害方造成 0） | 是（双方都受伤，再算护甲） |
| 护甲是否参与对拼 | 否（伤害已被算术抵消，护甲只在 take_damage 时抵消残余） | 是（护甲抵消未被对方伤害抵消的部分） |
| buff/遗物能否对抵消反应 | 否（抵消在管线外，无钩子） | 是（抵消是管线内部事件，可挂钩子） |
| 原始伤害值是否保留 | 否（管线只看到削减后值） | 是（管线看到原始值，抵消是后处理） |
| "受到对拼抵消时触发 X"可实现 | 否 | 是 |

**涌现式合规性违规的具体表现**：`_resolve_clash_pair` 的 `actual_dmg = dmg_b - dmg_a` 是直接算术削减，没有走 `deal_damage` 管线做"双方同时受伤"。抵消后的值通过 `_clone_effects_with_damage_override` 覆盖 value 后再走管线——管线看到的是"造成了 4 伤害"，而非"原本 14，被抵消 10，实际 4"。这意味着：

- 新增"受到对拼伤害时触发反击"遗物：钩子看到的是削减后的 4，而非原始 14，反击伤害算错。
- 新增"对拼中伤害被完全抵消时获得力量"遗物：没有"抵消事件"的钩子可挂，无法实现。
- 新增"对拼中双方都受伤时触发 X"buff：抵消模型下低伤害方造成 0，"双方都受伤"条件永不成立。

**这与 AGENTS.md 第 1 条"效果必须走完整钩子链路"冲突**：抵消阶段是"在管线外用算术修改数值"，而非"在管线内通过钩子修改数值"。

## Approach

### 定位：确认对拼抵消是否在管线外

1. **读 `_resolve_clash_pair` 函数体**，找算术削减：`grep -n "actual_dmg\|dmg_a - dmg_b\|dmg_b - dmg_a\|maxi.*dmg" scripts/battle/battle_controller.gd`。命中且在 `deal_damage` / `resolve_effects` 调用之前 → 管线外削减。
2. **找 value 覆盖函数**：`grep -n "_clone_effects_with_damage_override\|damage_override\|override.*value" scripts/battle/`。存在即说明抵消值被"塞回"管线而非管线产出。
3. **追踪钩子触发点**：在 `_resolve_clash_pair` 内 grep `hook_chain.trigger\|HOOK_ON_ATTACK_HIT\|HOOK_ON_DAMAGE`。若抵消算术附近无 trigger，只有覆盖 value 后的 `resolve_effects` 内部有 trigger → 抵消在管线外。
4. **对比抵消模型和同时结算模型的数值**：构造"攻 10 vs 攻 14 + 护甲 10"场景，两种模型算出"玩家受伤"可能巧合相同（都 4），但"敌人受伤"不同（抵消模型 0，同时结算模型 10）。数值巧合会掩盖机制差异。

### 评估：是否需要改为同时结算模型

这是**设计决策**，不是纯 bug。两个模型各有合理性：

- **抵消模型**适合"两把剑对砍，高伤害方突破低伤害方"的语义（类似 Yu-Gi-Oh 攻守对比）。
- **同时结算模型**适合"双方同时挥剑都受伤，护甲挡残余"的语义（类似 Slay the Spire 同时回合）。

决策依据：

1. 游戏设计文档定义的"对拼"语义是哪种？
2. 是否需要"对抵消事件反应"的 buff/遗物？（需要→必须同时结算模型）
3. 护甲是否应参与对拼抵消？（抵消模型下护甲只挡残余，同时结算模型下护甲挡全部后减对方伤害）
4. AGENTS.md 涌现式合规是否硬性要求？（要求→抵消阶段必须走管线）

### 修复（若决定改为同时结算模型）

1. **去掉管线外的算术削减**，让双方都走完整 `deal_damage` 管线：
   ```gdscript
   # 不再 actual_dmg = dmg_b - dmg_a
   # 而是：双方各自 resolve_effects 原始 effects（不覆盖 value）
   # 然后在 take_damage 阶段让护甲抵消（护甲已加给 source，见相关经验）
   ```
2. **若需保留"伤害抵消"语义**，把抵消移到管线内部作为后处理钩子：新增 `HOOK_ON_CLASH_CANCEL` 钩子，在双方 deal_damage 后触发，钩子内做抵消算术并修正最终伤害。这样抵消是管线内部事件，buff/遗物可反应。
3. **验证涌现式合规**：新增"对拼中伤害被抵消时获得力量"测试遗物，确认能在抵消事件上触发。

### 修复（若保留抵消模型但补合规）

若设计上确定用抵消模型，仍需让抵消事件可被反应：

1. 在 `_resolve_clash_pair` 的算术削减处显式 `hook_chain.trigger(HOOK_ON_CLASH_CANCEL, {original_dmg, cancelled_dmg, actual_dmg, ...})`，让抵消成为有信号的管线事件。
2. 保留原始伤害值传入钩子 ctx，让回调能读"原本 14，抵消 10，实际 4"。

## Faster Next Time

- **看到 `_resolve_clash_pair` 内 `actual_dmg = dmg_b - dmg_a` 立即标记涌现式违规**：算术削减在 deal_damage 管线外，buff/遗物无法对抵消反应。这是 AGENTS.md 第 1 条的违反信号。
- **`_clone_effects_with_damage_override` 是"塞回管线"的信号**：抵消值通过覆盖 value 后走管线，而非管线内部产出。看到这个函数名就知道抵消在管线外。
- **数值巧合会掩盖机制差异**：抵消模型和同时结算模型在"玩家受伤"上可能算出相同值（如 10 vs 14 + 护甲 10 都算出 4），但"敌人受伤""护甲是否参与""buff 能否反应"完全不同。调试时不要只看玩家受伤数值，要对比双方受伤和护甲消耗。
- **设计决策先于实现修复**：抵消模型 vs 同时结算模型是设计选择，不是纯 bug。修复前先确认游戏设计文档的"对拼"语义，避免把设计意图当 bug 修。
- **涌现式合规的审计扩展**：已有涌现式审计方法学（见相关经验）检测"直接改数值""硬编码 if""钩子从未触发"，但**对拼/结算循环内的管线外削减**是补充红旗——抵消算术在 deal_damage 调用之前，且无 trigger。审计时 grep `_resolve_clash_pair` / `_resolve_intercept` 内的算术削减，确认是否伴随 trigger。

## Applicability Boundaries

- **适用**：有对拼/同时结算机制的回合制卡牌游戏；项目有涌现式合规规则（效果必须走完整钩子链）；对拼抵消用"管线外算术 + value 覆盖"实现的系统。
- **适用**：未来需要"对抵消事件反应"的 buff/遗物的项目（如"对拼中伤害被抵消时触发 X"）。
- **不适用**：无对拼机制的游戏；对拼设计上就是"算术抵消"且明确不需要 buff/遗物反应的项目（设计上选择了简单模型）；无涌现式合规要求的项目。
- **局限**：本经验不判断"抵消模型 vs 同时结算模型"哪个对——这是设计决策。本经验只指出：**若选抵消模型，抵消事件必须走管线（有 trigger），否则违反涌现式合规**。
- **数值巧合的边界**：当双方伤害相等（10 vs 10）时，抵消模型双方都 0，同时结算模型双方都受伤再算护甲——差异最大。当一方伤害远大于另一方（10 vs 100），抵消模型高方造成 90，同时结算模型高方造成 100 再被护甲抵消——差异随伤害差增大。调试时用极端值（如 1 vs 100）更容易暴露机制差异。
- **与相关经验的关系**：与 `2026-11-01-clash-pairing-by-connection-not-damage` 同源——该经验讲配对判定不看伤害值，本经验讲配对后的伤害抵消不走管线。与 `2026-11-02-battle-resolve-flow-no-independent-enemy-turn` 互补——该经验讲结算流程的命名误导，本经验讲结算内部的涌现式违规。与 `2026-11-02-emergent-audit-supplementary-red-flags` 的"补充红旗"同构——都是已有审计方法学漏检的类别，本经验补入"结算循环内的管线外削减"红旗。修复路径参考 `2026-10-16-effect-system-three-layer-hook-chain-architecture` 的三层架构，抵消应作为管线内部的后处理钩子。

## Evidence or Examples

项目 `card`（Godot 4 / GDScript 卡牌游戏）的实测证据（session `ses_e587ffc30ffeilbHeCtTebAyYJ`）：

- **管线外削减的代码位置**：
  - `scripts/battle/battle_controller.gd:906-912` — `_resolve_clash_pair` 的伤害抵消核心：
    ```gdscript
    var dmg_a = _extract_damage_value(play_a.card)  # 玩家攻守兼备 = 10
    var dmg_b = _extract_damage_value(play_b.card)  # 敌人攻击 = 14
    # 伤害抵消：高伤害方实际造成 (高-低)，低伤害方伤害为0
    if dmg_b > dmg_a:
        actual_dmg_b = dmg_b - dmg_a  # = 14 - 10 = 4
    ```
    这是直接算术削减，在 `deal_damage` / `resolve_effects` 调用之前。
  - `scripts/battle/battle_controller.gd:924-935` — 抵消后通过 `_clone_effects_with_damage_override` 覆盖 value 再走管线，非管线内部产出。

- **用户报告的场景**：攻防 10 对拼攻 14，结果受到 4 伤害。
  - 抵消模型（当前）：玩家伤害 10 vs 敌人伤害 14 → 抵消后玩家造成 0，敌人造成 4 → 玩家受 4，**护甲没参与**（伤害已被抵消为 4，远小于护甲 10）。
  - 同时结算模型（用户期望）：双方同时受伤 → 敌人受 10，玩家受 14 → 玩家护甲 10 抵消 14 中的 10 → 玩家最终受 4。
  - **数值巧合**：两种模型算出"玩家受伤"都是 4，但"敌人受伤"不同（抵消 0 vs 同时结算 10），"护甲是否参与"不同（抵消没参与 vs 同时结算参与了）。

- **涌现式违规的具体后果**：
  - 新增"受到对拼伤害时触发反击"遗物：钩子看到的是削减后的 4，而非原始 14，反击伤害算错。
  - 新增"对拼中伤害被完全抵消时获得力量"遗物：没有"抵消事件"的钩子可挂，无法实现。
  - 新增"对拼中双方都受伤时触发 X"buff：抵消模型下低伤害方造成 0，"双方都受伤"条件永不成立。

- **AGENTS.md 合规性**：项目 `AGENTS.md` 第 1 条要求"效果必须走完整钩子链路：触发→预处理→执行→后处理→结算"。`_resolve_clash_pair` 的算术削减在管线外，无 trigger，违反此条。这与 `2026-11-02-emergent-audit-supplementary-red-flags` 检测的"治疗钩子缺失""跨层同名双实现""非战斗路径绕过"是同类问题——都是"效果在管线外发生，buff/遗物无法反应"。

- **注意**：本 session 是 explore 探索任务，仅定位问题未修复。抵消模型 vs 同时结算模型是设计决策，修复前需确认 `GAME_DESIGN.md` 的"对拼"语义。若设计上确定用抵消模型，仍需把抵消事件改为管线内部钩子（新增 `HOOK_ON_CLASH_CANCEL`）以合规。