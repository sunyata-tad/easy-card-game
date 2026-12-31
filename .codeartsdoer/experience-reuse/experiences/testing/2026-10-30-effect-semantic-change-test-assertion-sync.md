---
id: 2026-10-30-effect-semantic-change-test-assertion-sync
title: 效果语义变更后测试断言同步更新——避免"测试失败但功能正确"的过时断言假象
category: testing
nature: pitfall
created_at: 2026-10-30T14:27:25
updated_at: 2026-10-30T14:27:25
tags: [测试断言同步, 语义变更, 过时断言, 效果重构, 测试维护]
keywords: [stale assertion, semantic change, effect refactor, test assertion sync, discard pile, swap draw discard, shuffle, get_discard_pile_count, hardcoded return zero, test fail but feature correct, 过时断言, 语义变更, 效果重构, 测试失败但功能正确]
problem_patterns: [效果实现从A语义改为B语义后测试断言仍验证A语义导致必然失败, 查询方法硬编码返回值使断言无法反映真实状态]
source_sessions: [ses_e74891871ffe396zCjPRb1GWgy]
project: card
severity: medium
quality_score: 83
hit_count: 2
last_hit_at: 2026-11-03T15:48:37
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-30-git-commit-backtrack-design-intent-review
  - 2026-10-30-dead-code-removal-hidden-side-effects
---

# 效果语义变更后测试断言同步更新——避免"测试失败但功能正确"的过时断言假象

## Scenario

卡牌效果（或任何可测试的功能单元）的**实现语义**发生变更后，引用该效果的测试断言仍验证**旧语义**，导致断言必然失败——但功能本身已按新语义正确工作。这种"测试失败但功能正确"的假象会误导开发者：要么误以为功能有 bug 而回退正确的重构，要么误以为测试有 bug 而删除有效断言。

典型触发条件：
- 效果处理器（effect handler）的语义重构：如"交换抽牌堆与弃牌堆"改为"洗牌"。
- 数据模型变更后查询方法语义改变：如弃牌堆不再使用，`get_discard_pile_count()` 硬编码返回 0。
- 测试断言引用了被重构效果的中间状态（如"弃牌堆增加"），而非最终可观测结果。

## Key Signals

1. **测试失败但功能正常**：运行测试报 FAIL，但手动验证功能行为符合新设计意图——断言验证的是旧语义。
2. **断言引用已废弃的中间状态**：断言检查"弃牌堆数量增加"，但新语义下打出的牌直接回牌库，弃牌堆不再被写入。
3. **查询方法硬编码返回值**：`get_discard_pile_count()` 返回 0（硬编码），`get_draw_pile_count()` 返回真实值——断言对比"抽牌堆==原弃牌堆"时 0==0 恒真或恒假，无法反映真实状态。
4. **效果注释与实现不符**：效果处理器注释写"交换抽牌堆与弃牌堆"，实际实现是"洗牌"——注释未同步更新是断言未同步的先导信号。

## Essence

效果语义变更后测试断言过时的根因是**断言耦合了实现细节而非可观测的行为契约**：

```
旧语义: swap_draw_discard → 弃牌堆获得打出的牌 + 抽牌堆获得原弃牌堆内容
新语义: shuffle_draw_pile → 打出的牌回牌库 + 洗牌（无弃牌堆操作）
```

断言 `get_discard_pile_count() > discard_before` 验证的是旧语义的中间状态（弃牌堆增加），新语义下弃牌堆恒为空，断言必然失败。正确的断言应验证新语义的可观测结果：`get_draw_pile_count()` 不变（洗牌不改变数量）。

**关键约束**：效果语义变更时，必须审计所有引用该效果的测试断言，区分"验证旧实现细节"与"验证新行为契约"——前者需更新，后者可能仍有效。

## Approach

1. **识别语义变更点**：效果处理器重构时，对比新旧实现的可观测行为差异（如"交换两堆"→"洗牌一堆"）。
2. **grep 测试中的效果引用**：搜索测试文件中引用该效果名称（如 `swap_draw_discard`、`生死轮转`）的断言。
3. **逐断言审计**：对每个断言判断——验证的是旧语义的中间状态（需更新）还是新语义的可观测结果（可能仍有效）。
4. **更新断言为新行为契约**：将"弃牌堆增加"改为"牌库数量不变"（洗牌不改变数量）等新语义下的可观测断言。
5. **同步更新效果注释**：效果处理器的注释/文档需与新实现一致——注释过时是断言过时的先导信号。
6. **运行测试验证**：更新后运行测试，确认断言反映新语义且通过。

## Faster Next Time

- **效果重构时立即 grep 测试引用**：重构效果处理器后，立即 `grep <effect_name> test_scene/` 找出所有引用该效果的测试断言——不要等测试失败才发现。
- **断言验证行为契约而非实现细节**：优先断言最终可观测结果（如"牌库数量"），而非中间状态（如"弃牌堆增加"）——前者对实现变更更鲁棒。
- **注释过时 = 断言过时的先导信号**：效果处理器注释与实现不符时，测试断言大概率也未同步——以此作为审计触发点。
- **查询方法硬编码返回值是红旗**：`get_xxx_count()` 硬编码返回 0/常量时，相关断言无法反映真实状态——需检查断言是否仍有意义。

## Applicability Boundaries

- **适用**：任何效果/功能单元的语义重构后测试维护；效果处理器从一种行为契约改为另一种；数据模型变更导致查询方法语义改变。
- **不适用**：纯内部实现优化（语义不变，仅性能/代码结构改善）——断言验证行为契约，不受实现变更影响；新增效果（无旧断言需同步）。
- **关键边界**：并非所有测试失败都是"过时断言"——需先确认功能行为符合新设计意图（手动验证或用户确认），再判断断言是否验证旧语义。若功能本身有 bug，应修功能而非改断言。

## Evidence or Examples

本项目（Godot 4.7.1 卡牌游戏 `card`）的"生死轮转"卡牌效果实例：

**语义变更**：
- 旧语义（`effect_resolver.gd` 注释："交换抽牌堆与弃牌堆所有卡"）：`swap_draw_discard` 交换两堆内容。
- 新语义（注释改为"新模型中打出回牌库，无弃牌堆，改为洗牌"）：`_resolve_swap_draw_discard` 调用 `cs.shuffle_draw_pile()`，不操作弃牌堆。

**过时断言**（`test_new_cards_scene.gd` L131-132）：
```
_check(bc.card_system.get_draw_pile_count() == discard_before, "交换后抽牌堆=原弃牌堆")
_check(bc.card_system.get_discard_pile_count() > discard_before, "交换后弃牌堆增加")
```
- `discard_before = get_discard_pile_count()` = 0（硬编码返回 0）
- 断言1：`get_draw_pile_count() == 0` — 牌库非空，必然 FAIL
- 断言2：`0 > 0` — 必然 FAIL
- 两个断言均验证旧语义（交换两堆），新语义下必然失败。

**修复**：更新断言为新语义的可观测结果：
```
_check(bc.card_system.get_draw_pile_count() == draw_before, "洗牌后牌库数量不变")
```
- 验证洗牌不改变牌库数量（新语义的行为契约），而非旧语义的堆交换。

**验证**：修复后场景2从 2 FAIL 变为 PASS，其他场景的 FAIL 是既有的旧流程兼容问题，与本次修改无关。