---
id: 2026-10-30-source-annotation-callback-separated-from-numeric-hook
title: 数值钩子与来源标注回调分离注册——在责任链中保持计算纯度同时支持显示溯源
category: architecture
nature: decision
created_at: 2026-10-30T12:57:58
updated_at: 2026-10-30T12:57:58
tags: [hook-chain, annotation-callback, separation-of-concerns, source-tracking, display-decoupling]
keywords: [hook-chain, annotation-callback, numeric-hook, source-annotation, responsibility-chain, value-passing, data-ui-separation, buff-display, _register_buff_hook, HOOK_CALC_ATTACK, trigger-vs-register, separation-of-concerns]
problem_patterns: [numeric-hook-polluted-by-display-concerns, annotation-merging-across-multiple-buffs, buff-logic-coupled-to-ui]
source_sessions: [ses_e781640d3ffek5vRYUnOCuRQ0u]
project: card
severity: medium
quality_score: 86
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences:
  - 2026-10-16-effect-system-three-layer-hook-chain-architecture
  - 2026-10-06-godot-signal-defined-but-unconnected-feedback-gap
---

# 数值钩子与来源标注回调分离注册——在责任链中保持计算纯度同时支持显示溯源

## Scenario

在已采用"责任链钩子"架构的效果系统中（数值修正通过 `hook_chain.register(hook_name, callback, priority)` 注册、`hook_chain.trigger(hook_name, value, context)` 触发），当需要向玩家展示**伤害来源标注**（如卡牌上显示"力量+2"、"蓄力+3"表示各 buff 贡献了多少伤害）时，面临一个设计决策：标注信息如何与数值钩子集成？

这不是一个有默认答案的问题——三种方案各有代价：

1. **数据驱动**：让数值钩子回调返回复合类型（`{value: int, annotation: String}`），责任链传递复合值，末端拆分出数值和标注。
2. **纯回调式**：buff 在修正数值的同时直接调用 `show_annotation(text)` 显示标注。
3. **分离标注回调**：`_register_buff_hook` 在注册数值钩子之外，**额外注册一个标注回调**，标注回调接收上下文 `(has_damage, has_block, is_source)` 返回文本或 null，由独立的标注收集流程调用。

## Key Signals

- 责任链的回调签名是 `func(current_value: Variant, context: Dictionary) -> Variant`——数值在回调间链式传递，若返回复合类型则所有回调都需感知标注字段。
- 多个 buff 在同一钩子叠加修正（如力量 +N、蓄力 +N 都在 `calc_attack_damage` 阶段），每个 buff 需独立贡献一条标注——标注天然是多源的，不能由单一回调决定。
- 标注只需在"有伤害/有格挡"时显示，且需区分是否为伤害来源（`is_source`）——标注的显示条件与数值计算逻辑不同步。
- 若 buff 逻辑直接调 UI 显示标注，则 buff 代码需持有 UI 引用——破坏数据/UI 分层，且测试时需 mock UI。

## Essence

核心张力是**计算纯度 vs 显示溯源**：数值钩子需要保持纯函数语义（输入数值 → 输出数值，链式传递），但标注信息只有 buff 自己知道（"我贡献了 +2，因为力量层数为 2"），无法从最终数值反推。

**决策：分离标注回调（方案 3）**

数值钩子与标注回调是两个正交关注点，不应塞进同一个回调：

| 关注点 | 注册方式 | 调用方式 | 返回值 |
|--------|----------|----------|--------|
| 数值修正 | `hook_chain.register(HOOK_CALC_ATTACK_DAMAGE, calc_cb, priority, id)` | `hook_chain.trigger(HOOK_..., base_value, context)` 链式传递 | `int`（修正后的数值） |
| 来源标注 | `_register_buff_hook(..., annotation_cb)` 存入 buff 元数据 | 标注收集流程遍历已注册 buff，调 `annotation_cb(context)` | `String` 或 `null`（无标注时返回 null） |

标注回调签名：`func(has_damage: bool, has_block: bool, is_source: bool) -> String`——接收显示条件标志，返回标注文本或 null（表示该 buff 在此场景下无标注）。

**否决方案 1（数据驱动）的理由**：
- 责任链的值传递契约被破坏：所有回调必须处理复合类型，即使大多数回调不关心标注。
- 多 buff 标注合并需额外逻辑：复合值中的标注字段如何合并？拼接？覆盖？引入新的合并语义复杂度。
- 数值计算与标注显示条件不同步：标注需判断 `has_damage`/`has_block`/`is_source`，但这些信息不在数值链的传递值中。

**否决方案 2（纯回调式）的理由**：
- buff 逻辑耦合 UI：buff 需持有 `annotation_display` 引用，破坏数据/UI 分层。
- 来源溯源困难：UI 被直接调用后无法区分标注来源（哪个 buff 贡献的），难以做布局/排序。
- 测试需 mock UI：buff 单元测试需 mock 标注显示组件，增加测试复杂度。

## Approach

1. **在 buff 注册时同时注册标注回调**：`_register_buff_hook(hook_name, calc_callback, priority, buff_id, annotation_callback)`——数值钩子注册到 `HookChain`，标注回调存入 `BuffManager` 的 buff 元数据。
2. **标注回调签名约定**：`func(has_damage: bool, has_block: bool, is_source: bool) -> String`——返回非空字符串为标注文本，返回 null 表示该 buff 在此场景下不产生标注。
3. **独立的标注收集流程**：在需要显示标注时（如卡牌伤害计算后），遍历目标单位所有已激活 buff，逐一调用其标注回调，收集非 null 结果，拼接为标注列表。
4. **标注显示条件由回调内部判断**：回调根据 `has_damage`/`has_block`/`is_source` 参数决定是否返回标注——这使标注的显示逻辑与数值计算解耦，数值钩子无需感知标注。
5. **新增 buff 零成本获得标注**：新 buff 只需在注册时传入标注回调，标注自动出现在显示中——无需修改 `battle_controller` 或任何中心化显示逻辑。

## Faster Next Time

- 识别此决策的信号：责任链架构中需要展示"各修正源的贡献"时，不要试图从最终数值反推——数值是叠加后的标量，来源信息已丢失。
- 判断"是否需要分离回调"的检查清单：①标注是多源的（多个 buff 各贡献一条）？②标注有独立显示条件（≠数值计算条件）？③buff 不应持有 UI 引用？三者皆是 → 分离标注回调。
- 标注回调返回 null 而非空字符串表示"无标注"——收集流程过滤 null，避免空标注占位。
- 新增 buff 时检查：注册了数值钩子但未传标注回调 → 该 buff 修正不显示来源，玩家无法感知——确认这是预期行为还是遗漏。

## Applicability Boundaries

- **适用**：已采用责任链/钩子链架构的效果系统；需要向用户展示各修正源独立贡献（伤害来源、属性加成来源、状态来源）；数值修正与标注显示条件不同步的场景。
- **不适用**：无钩子链的简单系统（直接函数调用即可标注）；标注只有一个来源（无需多源收集，直接在计算处标注）；标注与数值计算条件完全同步且单一（数据驱动方案足够，分离回调引入不必要的复杂度）。
- **重新评估条件**：若标注回调数量超过 10 且大多数返回 null（多数 buff 不产生标注），遍历开销可能不值得——可改为只遍历"声明了标注回调"的 buff。若标注需要排序/去重/合并，需在收集流程中引入标注优先级和合并策略。

## Evidence or Examples

项目 `card`（Godot 4 / GDScript 卡牌游戏）的实现：

- **注册入口**：`BuffManager._register_buff_hook(hook_name, calc_cb, priority, buff_id, annotation_cb)`——`annotation_cb` 为可选参数，不传则该 buff 不产生标注。
- **标注回调示例**（力量 buff）：
  ```gdscript
  func _strength_annotation(has_damage: bool, has_block: bool, is_source: bool) -> String:
      if has_damage and is_source:
          return "力量+%d" % _stacks
      return null
  ```
- **标注收集**：`battle_controller` 在卡牌伤害计算后，遍历 `player_manager.buff_manager.get_active_buffs()`，对每个 buff 调用其标注回调，收集非 null 结果传入 `ui_controller.show_source_annotations(annotations)`。
- **对应提交**：`06a40633`（来源标注回调注册）+ `6c4a47b0`（清理 HOOK_CALC_BLOCK 死注册，见相关经验）。
- **否决过程**：用户明确否决"数据驱动"（"不适合多钩子 buff"——多 buff 标注合并语义复杂）和"纯回调式"（"影响溯源"——直接调 UI 后无法追踪来源），确认"分离标注回调"方案。