---
id: 2026-10-30-godot-aggregate-stat-all-zero-disconnected-record-chain
title: 聚合统计全为0：记录函数无调用方 + 信号已emit未connect 的断链诊断
category: debugging
nature: pitfall
created_at: 2026-10-30T14:39:46
updated_at: 2026-10-30T14:46:41
tags: [Godot, 统计, 信号断链, 死代码, 数据流]
keywords: [aggregate stat zero, record function no caller, signal emit not connect, battle stats, damage_dealt, cards_played, orphan wrapper, disconnected data flow, GDScript, Godot 4]
problem_patterns: [统计记录包装函数已定义但全项目无调用方, 信号已 emit 但消费者未 connect 导致数据流断链]
source_sessions: [ses_e78dd10c8ffeVTbLc2zgdZZ5xE]
project: card
severity: high
quality_score: 88
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences: [2026-09-09-signal-never-emitted-due-to-missing-flag-set, 2026-10-26-gdscript-dead-code-three-patterns, 2026-10-30-hook-registered-but-never-triggered-dead-code, 2026-10-30-dead-code-propagation-chain-semantic-failure]
---

# 聚合统计全为0：记录函数无调用方 + 信号已emit未connect 的断链诊断

## Scenario

游戏结束时统计界面显示"总伤害: 0"、"使用卡牌: 0"，但玩家明明打出了卡牌、造成了伤害。只有部分字段（胜场数、最终HP）正确，而所有"累计型聚合统计"恒为 0。

这类问题在卡牌/战斗类游戏中很常见：显示层逻辑正确、数据结构正确、甚至记录函数都写好了，但聚合结果始终是初始值。症状出现在 UI 显示层，根因却分散在信号连接层和函数调用层。

## Key Signals

1. **症状不对称是关键线索**：部分统计字段正确（如 `battles_won`、`final_hp`），部分恒为 0（如 `total_damage`、`cards_played`）。这说明显示逻辑和数据结构都没问题，问题出在"哪些字段的记录函数被实际调用了"。
2. **记录函数存在但 grep 不到调用方**：`record_damage_dealt()` / `record_card_played()` 有定义，但全项目搜索只有定义点和它们内部调用的下游，没有任何上游调用方。
3. **信号有 emit 但 grep 不到 connect**：`effect_resolver.damage_dealt` 信号在多处 emit，但搜索 `.connect(damage_dealt` 或 `_on_damage_dealt` 无连接点。
4. **误导性线索**：最初可能怀疑显示层取错字段名（如 `total_damage` vs `damage_dealt` 键名不匹配），或怀疑数据源混乱（reward_screen 同时接收传入数据又改读全局）。这些是真实存在的次要问题，但不是"恒为 0"的主因——主因是数据从未被写入。

## Essence

聚合统计恒为 0 的根因是**数据写入链路完全断开**，而非读取或显示链路问题。本次案例存在三个独立的断链点，任何一个都足以让对应字段恒为 0：

**断链点 1 — 信号已 emit 未 connect（伤害统计）**
- 生产端：`effect_resolver` 在造成伤害时 `damage_dealt.emit(target, amount)`（多处 emit，信号确实发射了）
- 消费端：`battle_controller._connect_signals()` 连接了 `healing_done`、`block_gained`、`enemy_damaged` 等信号，但**漏连了 `effect_resolver.damage_dealt`**
- 结果：伤害事件在内存中飞过，无人接收，`total_damage_dealt` 永不递增

**断链点 2 — 信号已 connect 但回调不记录（出牌统计）**
- `card_system.card_played` 信号**已**连接到 `battle_controller._on_card_played`
- 但该回调只做 `ui_controller.remove_card_from_hand(card)`（更新 UI），**不调用任何 record 函数**
- 结果：出牌事件被消费了，但只用于 UI，统计计数器不动

**断链点 3 — 包装函数孤立（双重保险失效）**
- 场景脚本 `battle.gd` 定义了 `record_damage_dealt()` / `record_card_played()` 包装函数（内部再调 `GameData.record_*`）
- 但全项目 grep：**没有任何地方调用这两个包装函数**
- 结果：即使有人想"通过 battle.gd 记录统计"，这条路也是断的

**根因链**：UI 显示 0 → `get_battle_stats()` 返回初始值 → `total_damage_dealt` / `cards_played` 从未递增 → `record_*` 函数从未被调用 → 信号未 connect / 回调不记录 / 包装函数无调用方。

## Approach

当聚合统计恒为初始值时，按以下决策树排查（从最可能到最不可能）：

1. **先确认症状不对称**：列出所有统计字段，区分"正确的"和"恒为0的"。如果全部为0，怀疑数据源/初始化；如果部分正确，几乎可以锁定是"部分记录函数未被调用"。
2. **grep 记录函数的调用方**（最快的一步）：
   - 搜索 `record_damage_dealt`、`record_card_played` 等函数名
   - 如果只有定义点和内部下游调用，没有上游调用方 → **确认写入链路断裂**，无需继续查显示层
3. **若记录函数有调用方，再查调用方是否被触发**：
   - 调用方所在函数是否被信号/事件驱动？
   - 驱动信号是否被 `connect`？（grep `信号名.connect`）
4. **若信号已 connect，再查回调是否真的调用了 record**：
   - 回调函数体是否只做 UI 更新而漏了统计记录？（本次断链点 2）
5. **最后才查显示层**：字段名映射、数据源选择（传入 vs 全局读取）、键名拼写。
   - 注意：显示层的次要问题（如 reward_screen 忽略传入数据改读全局）应单独记录，不要与"恒为0"主因混淆。

**验证方法**：在记录函数入口加 `print()` 或断点，跑一场战斗，观察是否打印。不打印 = 确认断链。

## Faster Next Time

- **第一步永远 grep 调用方，而不是读显示逻辑**：`聚合统计为0` 的根因 90% 在写入端，不在读取端。先读显示代码会浪费大量时间在键名、数据源等次要问题上。
- **建立"信号连接清单"对照检查**：对一个聚合器（如 EffectResolver），列出它声明的所有 signal，逐一确认 `_connect_signals()` 中是否有对应 `.connect`。漏连一个 signal 不会报错，只会静默丢数据。
- **回调函数体审计**：信号连了不代表统计被记录。打开回调函数体，确认它调用了 record 函数，而不只是 `update_ui()` / `remove_card()`。
- **包装函数的"存在感陷阱"**：场景脚本里定义了包装函数会给人"已经接好了"的错觉。grep 包装函数名确认有调用方，否则它只是死代码。
- **不对称症状是定位加速器**：`battles_won` 正确而 `total_damage` 为0 → 立刻聚焦"两者的 record 函数调用链差异"，而非通查整个统计系统。

## Applicability Boundaries

- **适用**：任何"累计/聚合型统计恒为初始值"的场景（伤害总量、出牌总数、击杀数、金币获取量、资源消耗量等）。特别是基于"事件 → 信号 → 回调 → record → 聚合器"链路的架构。
- **适用**：Godot / 任何信号驱动框架中"信号已声明已 emit 但未 connect"的静默断链。
- **不适用**：统计值"偏小但不为0"——那通常是计算逻辑错误（如覆盖而非累加、整数截断、条件过滤过严），不是断链。
- **不适用**：所有字段全为0——那更可能是数据源未初始化、单例未加载、或 `get_battle_stats()` 返回了空字典，应先查数据源。
- **不适用**：显示层取错字段名导致显示0但内部值正确——grep record 调用方会发现有调用，此时才需查显示层键名映射。

## Evidence or Examples

本项目（card）的具体断链点：

- `scripts/battle.gd:277-285` — `record_damage_dealt()` / `record_card_played()` 包装函数已定义，全项目无调用方（grep 仅命中定义点和内部 `GameData.record_*` 调用）。
- `scripts/battle/battle_controller.gd:42-58` — `_connect_signals()` 连接了 `card_system.card_played`、`enemy_system.enemy_damaged`、`effect_resolver.healing_done`、`effect_resolver.block_gained`，但**未连接 `effect_resolver.damage_dealt`**。
- `scripts/battle/battle_controller.gd:582-584` — `_on_card_played()` 回调仅 `ui_controller.remove_card_from_hand(card)`，不调用任何 record 函数。
- `scripts/battle/battle_controller.gd:595-597` — `_on_enemy_damaged()` 回调仅更新 UI 和显示飘字，不调用任何 record 函数。
- `scripts/battle/effect_resolver.gd:26,125,141,147,151` — `damage_dealt` 信号声明并在多处 emit，但无 connect 消费者。
- `scripts/game_data.gd:150-166` — `record_battle_won()` 被调用（battle.gd:161）所以胜场正确；`record_damage_dealt()` / `record_card_played()` 从未被调用所以恒为0。
- 次要问题：`scripts/reward_screen.gd:28` 接收了 `_battle_stats` 却改读 `GameData.get_battle_stats()`，且不显示 `total_damage` / `cards_played` 字段——这是显示层独立问题，非"恒为0"主因。

修复方向（未在本 session 实施）：在 `_connect_signals()` 补连 `effect_resolver.damage_dealt`，在回调中按 source 过滤后调用 `GameData.record_damage_dealt()`；在 `_on_card_played` 中补调 `GameData.record_card_played()`。