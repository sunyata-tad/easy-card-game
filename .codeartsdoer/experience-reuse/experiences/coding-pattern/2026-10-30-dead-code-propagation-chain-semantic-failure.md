---
id: 2026-10-30-dead-code-propagation-chain-semantic-failure
title: 死代码传播链——标志门控死代码经调用链传播，使活代码语义静默失效（比死代码更危险）
category: coding-pattern
nature: pitfall
created_at: 2026-10-30T14:42:40
updated_at: 2026-10-30T14:46:41
tags: [死代码, 语义失效, 传播链, 标志门控, GDScript]
keywords: [死代码传播链, 语义失效, 活代码, 标志门控, use_new_flow, current_intent, 写入入口废弃, 读取端未同步, 静默错误, 卡牌效果失效, decide_next_intent, GDScript, propagation chain]
problem_patterns: [标志门控死代码经调用链传播使数据字段永远为默认值, 依赖该字段的读取代码不报错但语义错误]
source_sessions: [ses_e78f2ad8bffeayMd8r6ZzlM0tq]
project: card
severity: high
quality_score: 86
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences:
  - 2026-10-29-flag-gated-dead-code-identification
  - 2026-10-30-dead-code-removal-hidden-side-effects
  - 2026-10-26-gdscript-dead-code-three-patterns
  - 2026-10-30-godot-aggregate-stat-all-zero-disconnected-record-chain
---

# 死代码传播链——标志门控死代码经调用链传播，使活代码语义静默失效（比死代码更危险）

## Scenario

项目用布尔标志（如 `use_new_flow = true`）渐进迁移到新流程。标志门控的旧流程分支是已知的死代码（见 `2026-10-29-flag-gated-dead-code-identification`）。但一个容易被忽视的延伸风险是：**死代码会沿调用链传播**——旧流程分支调用的方法、该方法写入的字段、读取该字段的代码，形成一条传播链。链条末端的读取代码**不是死代码**（它仍会被执行），但因字段永远为默认值而**语义静默失效**——条件分支永远走同一支，效果与设计不符，却无任何报错或崩溃。

这比纯死代码更危险：死代码至少不执行、可通过 grep 标志名定位；而"语义失效的活代码"会执行、会产出错误结果，且没有任何编译/运行时信号暴露问题——只有对照设计文档或实际测试卡牌效果才能发现。

典型触发条件：
- 标志门控的死代码分支中调用了某方法（如 `_decide_all_enemy_intents`），该方法是某字段（如 `current_intent`）的**唯一写入入口**。
- 该字段被其他**仍活跃的代码**读取（如卡牌效果 `_resolve_intent_damage`）。
- 读取代码基于字段值做条件分支，默认值恰好使某一分支永远命中——代码"正常执行"但语义错误。

## Key Signals

1. **卡牌/技能效果与设计描述不符但不报错**：如"若目标意图含攻击则 A，否则 B"——实际永远走 B，无任何错误日志。
2. **字段永远为默认值**：读取 `target.current_intent.get("type", "")` 永远返回 `""`，因为写入入口 `decide_next_intent` 的唯一调用者被标志门控为死代码。
3. **条件分支永远走同一支**：`if intent_type == "attack":` 永远为 false，`else:` 永远执行——代码看起来在处理两种情况，实际只处理一种。
4. **grep 字段名有读写两端，但写入端全部不可达**：`grep current_intent` 显示有 `set_intent`（写入）和 `.get("type")`（读取），但所有 `set_intent` 调用链回溯到标志门控死代码。
5. **设计文档描述的行为与运行时行为不一致**：设计说"若意图含攻击则对双方造成伤害"，实际永远只走"造成 lost_hp*0.5+10 伤害"分支。

## Essence

死代码传播链有 **4 层结构**，每一层将"不可达"转化为下一层的"语义失效"：

```
第1层：标志门控死代码
  use_new_flow = true  →  if not use_new_flow: _decide_all_enemy_intents()  [永不执行]

第2层：唯一调用者不可达 → 被调方法也是死代码
  _decide_all_enemy_intents() 是 decide_next_intent() 的唯一调用者
  → decide_next_intent() 也是死代码（虽无标志直接门控）

第3层：唯一写入入口不可达 → 字段永远为默认值
  decide_next_intent() 是 current_intent 的唯一写入入口
  → current_intent 永远为 {} （初始默认值）

第4层：读取端是活代码但语义失效
  _resolve_intent_damage 读取 current_intent.get("type", "")
  → 永远返回 ""，条件分支永远走 else
  → 代码执行、不报错、不崩溃，但效果与设计不符
```

**关键区别**（与 `2026-10-30-dead-code-removal-hidden-side-effects` 的副作用二）：
- 现有经验：**显式删除**数据结构的写入逻辑 → 读取逻辑遍历空集合 → 计算静默错误。
- 本经验：写入入口被**间接废弃**（标志门控，方法仍存在、仍被声明）→ 字段保留但永远为默认值 → 读取逻辑走默认分支 → 语义静默失效。
- 方向相反但结果相似：都是"写入端与读取端不同步"。本经验更隐蔽——因为字段、写入方法、读取代码**全部存在**，grep 不到"缺失"，只有追踪**写入入口的可达性**才能发现。

**"语义失效的活代码"概念**：这是死代码传播链的终端产物。它有三个特征：① 代码会执行（非死代码）；② 无报错无崩溃（非 bug 显性信号）；③ 行为与设计不符（语义错误）。识别它需要从设计文档或功能测试反推，而非从代码静态分析发现。

## Approach

1. **从标志门控死代码出发**：`grep -rn "<flag_name>" --include="*.gd"` 找到所有 `if not <flag>:` 分支，列出分支内调用的方法。
2. **追踪每个方法的调用者**：对步骤1的方法，`grep -rn "<method_name>(" --include="*.gd"` 找所有调用点。若唯一调用者已在死代码分支内 → 该方法也是死代码（第2层传播）。
3. **追踪方法写入的字段**：对步骤2的死代码方法，检查其函数体中赋值/修改的字段（如 `current_intent = ...`、`set_intent(...)`）。
4. **确认字段是否还有其他写入入口**：`grep -rn "<field_name>" --include="*.gd"` 找所有写入点。若所有写入点的调用链都回溯到死代码 → 字段永远为默认值（第3层传播）。
5. **追踪字段的读取端**：`grep -rn "<field_name>" --include="*.gd"` 找所有读取点。这些读取代码**不是死代码**——它们仍会被执行。
6. **分析读取端的条件分支**：检查读取代码是否基于字段值做条件分支。若默认值使某一分支永远命中 → **语义失效的活代码**（第4层）。对照设计文档/卡牌描述确认实际行为是否与设计不符。
7. **功能测试验证**：对受影响的卡牌/技能做功能测试，对比"设计描述的行为"与"实际运行的行为"——这是发现语义失效的唯一可靠手段（静态分析无法发现）。

## Faster Next Time

- **清理标志门控死代码时必查传播链**：不要只删 `if not <flag>:` 分支就收工——追踪分支内方法 → 字段 → 读取端，确认无"语义失效的活代码"残留。
- **grep 字段写入点的可达性，而非仅 grep 字段名**：字段存在 ≠ 字段被有效写入。对每个写入点回溯调用链，确认至少有一个可达的写入入口。
- **对照设计文档验证卡牌效果**：语义失效的活代码只有"设计 vs 实际"对比才能发现——卡牌描述中的"若 X 则 A 否则 B"是最佳检测线索。
- **"字段有读有写"不代表"字段有效"**：grep 到读写两端都有匹配是最容易产生安全感的信号，但若写入端全部不可达，字段等同常量——这是传播链最隐蔽的一环。
- **删除前先决定依赖卡牌如何重做**：若语义失效的活代码是卡牌效果（如杀意/截除），删除意图系统前必须先重做这些卡牌——否则删除后卡牌效果完全丢失。

## Applicability Boundaries

- **适用**：使用布尔标志渐进迁移的项目；标志门控死代码中调用了某方法的场景；该方法写入的字段被仍活跃的代码读取。GDScript/Python/JS 等无编译期可达性分析的语言尤为适用——静态语言编译器可能（但不保证）标记不可达方法。
- **不适用**：标志门控死代码内不调用任何方法（无传播链）；被调方法有多个调用者且至少一个可达（字段仍被有效写入）；字段读取端不做条件分支（永远使用字段值，默认值不导致语义错误）。
- **与 `2026-10-29-flag-gated-dead-code-identification` 的关系**：该经验覆盖第1层（标志门控死代码的识别与清理）；本经验覆盖第2-4层（传播链与终端语义失效）——清理标志门控死代码时应顺沿传播链检查是否有语义失效的活代码。
- **与 `2026-10-30-dead-code-removal-hidden-side-effects` 的关系**：该经验是"显式删除写入逻辑→读取端读空集合"；本经验是"间接废弃写入入口→字段保留但为默认值→读取端走默认分支"——机制不同但都导致静默语义错误，清理时都需同步处理读取端。
- **与 `2026-10-30-godot-aggregate-stat-all-zero-disconnected-record-chain` 的关系**：两者同属"写入端与读取端断链→静默错误"大类，但触发路径不同——本经验是"标志门控间接废弃写入入口"，该经验是"信号未 connect / 回调不记录 / 包装函数无调用方"的直接断链。排查时若症状是"字段永远为默认值"先查传播链（本经验），若症状是"聚合统计恒为 0"先 grep 记录函数调用方（该经验）。

## Evidence or Examples

本项目（Godot 4.7.1 卡牌游戏 `card`）的"攻击目标/敌人意图"遗留代码探索中发现完整 4 层传播链：

**第1层（标志门控死代码）**：
- `scripts/battle.gd:86`：`battle_controller.use_new_flow = true`（硬编码为 true）
- `scripts/battle/battle_controller.gd:185-189`：`else: _decide_all_enemy_intents()` 在 `if use_new_flow:` 的 else 分支中，永不执行。

**第2层（唯一调用者不可达）**：
- `scripts/battle/battle_controller.gd:531-533`：`_decide_all_enemy_intents()` 内调用 `enemy.decide_next_intent()`
- `grep decide_next_intent` 确认唯一调用者是 `_decide_all_enemy_intents`（第1层死代码）→ `decide_next_intent` 也是死代码。

**第3层（字段永远为默认值）**：
- `scripts/systems/enemy_unit.gd:150-156`：`decide_next_intent()` 是 `current_intent` 的唯一有效写入入口（调用 `set_intent(action)`，action 来自 `data.actions`）。
- 所有敌人 JSON（`data/enemies/哥布林.json` 等）均无 `actions` 字段 → `data.actions` 为空 → 即使 `decide_next_intent` 被调用也会 `clear_intent()`。
- `current_intent` 初始值为 `{}`，永远保持 `{}`。

**第4层（语义失效的活代码）**：
- `data/cards/杀意.json`：效果 `intent_damage`，描述"若目标意图含攻击：对目标与自己各造成10伤害；否则造成已损失生命值50%+10伤害"。
- `scripts/battle/effect_resolver.gd:394`：`var intent_type = target.current_intent.get("type", "")` → 永远返回 `""`。
- `effect_resolver.gd:395`：`if intent_type == "attack":` → 永远 false → "若目标意图含攻击"分支永不触发，永远走 else（造成 lost_hp*0.5+10）。
- **无报错、无崩溃**，但卡牌效果与设计描述不符——"若意图含攻击则对双方造成伤害"的分支形同虚设。
- 同理 `data/cards/截除.json`（`damage_and_stun_intent`）：`intent_type != "attack"` 永远为 true → 永远触发 `set_intent` 晕眩，但新流程用 `show_enemy_intent` 显示意图，这个 set_intent 设置的晕眩不会被显示——效果语义双重失效。

**发现方式**：@explore subagent 用 very thorough 级别探索"攻击目标"遗留代码，从 `use_new_flow` 标志出发，沿调用链追踪到 `current_intent` 字段，再追踪到杀意/截除卡牌的读取端，对照卡牌 JSON 描述发现"设计 vs 实际"不一致。