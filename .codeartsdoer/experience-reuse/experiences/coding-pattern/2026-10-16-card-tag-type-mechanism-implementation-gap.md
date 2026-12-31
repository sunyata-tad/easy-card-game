---
id: 2026-10-16-card-tag-type-mechanism-implementation-gap
title: 卡牌标签/类型/机制定义与实现差距审计：tags.json 声明 ≠ 代码生效
category: coding-pattern
nature: pitfall
created_at: 2026-10-16T19:48:55
updated_at: 2026-10-17T01:06:24
tags: [card-game, tag-system, implementation-gap, dead-definition, gdscript]
keywords: [tags.json, Exhaust, Retain, Innate, Ethereal, Unplayable, target_type, rarity, type, power, epic, single_ally, all_enemies, 永久消耗, 衍生卡, add_card_to_hand, has_tag, exhaust_pile, implementation-status, dead-config]
problem_patterns: [config-defined-but-not-implemented, design-doc-concept-without-code, enum-value-declared-but-unused, silent-tag-no-effect]
source_sessions: [ses_ebc0328ffffelsUpmcFHEJykPV]
project: card
severity: medium
quality_score: 85
utility_score: 74
hit_count: 4
last_hit_at: 2026-11-01T22:17:24
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-16-card-tag-behavior-system-retain-innate-exhaust, 2026-10-16-effect-system-three-layer-hook-chain-architecture, 2026-10-16-card-roguelike-design-library-vs-unlock-pool]
---

# 卡牌标签/类型/机制定义与实现差距审计：tags.json 声明 ≠ 代码生效

## Scenario

在数据驱动的卡牌系统中，标签/类型/稀有度等枚举值通常在配置文件（如 `tags.json`）或模板注释中集中声明。开发者或 AI 在阅读这些声明后会自然认为"这些标签已生效"，从而在卡牌 JSON 中使用 `Retain`/`Innate` 等标签，期望回合结束时保留或初始手牌行为自动触发。但如果代码层未在对应生命周期节点分发这些标签，卡牌会**静默无效果**——无报错、无警告，仅行为缺失。

本经验适用于：对卡牌系统做结构调查或准备使用某标签/类型/机制前，需要确认"声明"与"实现"是否一致。

## Key Signals

- `data/tags.json` 的 `tag_properties` 定义了 5 种关键词标签（Exhaust/Retain/Innate/Ethereal/Unplayable），每种都有 description/priority/conflicts 元数据 → 看起来像完整系统。
- 卡牌模板 `_模板_卡牌名.json` 注释中列出 type 的 3 种值、rarity 的 5 种值、target_type 的 4 种值 → 看起来全部可用。
- 设计文档 `开发计划.md` 描述了"永久消耗""衍生卡"等机制 → 可能误以为已实现。
- **反直觉信号**：在 `scripts/` 全目录 grep `Retain`/`Innate`/`Ethereal`/`Unplayable` 的**处理逻辑**（非定义/非注释），无任何匹配 → 标签声明存在但行为代码不存在。

## Essence

**数据驱动系统的核心陷阱：配置声明层（tags.json / 模板注释 / 设计文档）与行为实现层（scripts/ 中的生命周期分发）是分离的。声明一个标签只需加一行 JSON，但让它生效需要在代码层的对应生命周期节点写分发分支。两者不一致时，系统不会报错，只会静默忽略。**

判定方法：对每个声明值，在代码层验证是否存在"读取该值并产生行为"的代码路径，而非仅存在"定义该值"的配置。

## Approach

1. **审计标签实现状态**：对 `tags.json` 中每个标签名，在 `scripts/` 目录搜索 `has_tag("标签名")` 调用，区分"定义处"与"消费处"：
   ```bash
   # 在 scripts/ 搜索标签的消费逻辑（has_tag 调用）
   rg 'has_tag\("Exhaust"\)' scripts/        # 有匹配 → 已实现
   rg 'has_tag\("Retain"\)' scripts/         # 无匹配 → 未实现
   rg 'has_tag\("Innate"\)' scripts/         # 无匹配 → 未实现
   ```

2. **审计枚举值使用状态**：对 type/rarity/target_type 的每个声明值，在 `data/cards/*.json` 中搜索实际使用：
   ```bash
   rg '"type":\s*"power"' data/cards/        # 无匹配 → 该类型无卡牌使用
   rg '"rarity":\s*"epic"' data/cards/       # 无匹配 → 该稀有度无卡牌使用
   rg '"target_type":\s*"single_ally"' data/cards/  # 无匹配 → 该目标类型无卡牌使用
   ```

3. **审计设计文档机制实现状态**：对设计文档中的机制概念（如"永久消耗""衍生卡"），在 `scripts/` 搜索对应英文关键词：
   ```bash
   rg -i 'permanent.*exhaust|永久消耗' scripts/   # 无匹配 → 仅设计概念
   rg -i '衍生|derive|generated_card' scripts/     # 无匹配 → 无独立机制
   ```

4. **确认已实现的行为边界**：对已实现的标签，确认其行为语义边界。例如 Exhaust 仅在 `CardSystem.play_card()` 中将卡牌移入 `exhaust_pile`，是**单场战斗内消耗**（`initialize_deck` 每次战斗从原始 deck 深拷贝），并非跨战斗永久移除。

## Faster Next Time

- **使用任何标签前，先 grep `has_tag("标签名")` 确认消费逻辑存在**——这是最快的"声明 vs 实现"一致性检查，5 秒内可判定。
- **看到 `tags.json` / 模板注释 / 设计文档中声明的能力，不要假设已实现**——数据驱动系统的声明层与实现层分离，声明不等于生效。
- **区分"设计意图经验"与"实现状态经验"**：已存在的 `card-tag-behavior-system-retain-innate-exhaust` 经验描述的是设计方案（如何实现），本经验描述的是当前实现状态（哪些已落地）——两者正交，需对照阅读。
- **静默无效果是数据驱动系统的典型故障模式**：卡牌 JSON 用了未实现的标签，不会报错，只会行为缺失——排查时应优先审计标签实现状态。
- **`add_card_to_hand` 效果 + `CardSystem.add_to_hand()` 可作为衍生卡基础**：虽然无独立衍生卡机制，但此效果已实现（`effect_resolver.gd` 第 438 行注册），可直接用于"打出 A 生成 B 加入手牌"的衍生卡逻辑。

## Applicability Boundaries

- **适用**：数据驱动卡牌/内容系统，配置声明与行为实现分离的架构；准备使用某标签/类型/机制前的可行性确认；排查"卡牌用了标签但无效果"的静默故障。
- **不适用**：硬编码系统（无配置声明层，所有行为直接在代码中，不存在声明与实现的分离）；非 Godot/非 GDScript 项目需替换 grep 目标路径。
- **时效性边界**：本经验记录的是 2026-10-16 的实现快照。随着 Retain/Innate/Ethereal/Unplayable 被逐步实现，差距会缩小。使用前应重新运行 Approach 步骤 1 的 grep 验证当前状态。
- **不适用作为设计文档**：本经验描述"当前未实现什么"，而非"应该如何实现"——设计实现方案见 `card-tag-behavior-system-retain-innate-exhaust`。

## Evidence or Examples

项目 `card`（Godot 4 / GDScript）2026-10-16 探索审计结果：

**标签实现状态**（`data/tags.json` 定义 vs `scripts/` 消费）：

| 标签 | 定义处 | 消费处（has_tag 调用） | 状态 |
|------|--------|----------------------|------|
| Exhaust | `tags.json` tag_properties | `card_system.gd:79` `if card.has_tag("Exhaust")` | ✅ 已实现（单场战斗消耗） |
| Retain | `tags.json` tag_properties | 无 | ❌ 未实现 |
| Innate | `tags.json` tag_properties | 无 | ❌ 未实现 |
| Ethereal | `tags.json` tag_properties | 无 | ❌ 未实现 |
| Unplayable | `tags.json` tag_properties | 无 | ❌ 未实现 |

**枚举值使用状态**（模板注释声明 vs `data/cards/*.json` 实际使用）：

| 字段 | 声明值 | 实际有卡牌使用的值 | 未使用值 |
|------|--------|-------------------|----------|
| type | attack/skill/power | attack/skill | power |
| rarity | basic/common/uncommon/rare/epic | basic/common/uncommon/rare | epic |
| target_type | self/single_enemy/single_ally/all_enemies | self/single_enemy | single_ally/all_enemies |

**设计文档机制 vs 代码实现**：

| 机制 | 设计文档出处 | 代码实现 | 状态 |
|------|-------------|---------|------|
| 永久消耗 | `开发计划.md:22` 薄葬卡 | `scripts/` 无 permanent_exhaust 匹配 | ❌ 未实现 |
| 衍生卡 | `开发计划.md:23` 薄葬（关） | 无独立机制；`add_card_to_hand` 效果可作基础 | ⚠️ 基础能力已实现，机制未落地 |
| Exhaust（单场） | — | `card_system.gd:79-81` 移入 `exhaust_pile` | ✅ 已实现 |

**CardSystem 四堆结构**（`scripts/systems/card_system.gd`）：
- `draw_pile`（抽牌堆）/ `hand`（手牌）/ `discard_pile`（弃牌堆）/ `exhaust_pile`（消耗堆）
- Exhaust 卡牌打出后进 `exhaust_pile`，本场战斗不再回到抽牌/弃牌堆
- 但 `initialize_deck()` 每次战斗从原始 deck 深拷贝 → 战斗结束后牌组恢复 → 当前 Exhaust 是**单场战斗内消耗**，非永久

**探索来源**：本经验由 `@explore` subagent 对卡牌系统结构的系统调查提取，会话无代码变更，纯现状审计。