---
id: 2026-10-31-battle-config-extract-as-unit-not-individual
title: 多实体位置配置应整体抽取为单元而非逐个抽取
category: architecture
nature: decision
created_at: 2026-10-31T01:17:25
updated_at: 2026-10-31T01:28:44
tags: [data-driven, config-extraction, positional-layout, battle-config]
keywords: [config extraction, whole unit, individual entity, positional relationship, coordinate system, elite battle, data-driven layout, JSON config, battle arrangement]
problem_patterns: [positional-relationship-lost-in-individual-extraction, coordinate-system-fragmentation]
source_sessions: [ses_e72360345ffeOFLWBhdbU2HfTl]
project: card
severity: medium
quality_score: 77
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-30-data-driven-position-layout-replace-algorithm
  - 2026-10-30-enemy-config-to-runtime-transfer-chain
---

# 多实体位置配置应整体抽取为单元而非逐个抽取

## Scenario

当游戏从算法驱动的实体布局重构为数据驱动的坐标布局时，需要将现有的布局配置抽取到数据文件（如 JSON）。对于包含多个实体且实体间有固定位置关系的场景（如精英战中敌人的交错排列），抽取策略面临选择：逐个抽取实体配置，还是将整个场景作为一个单元抽取。

## Key Signals

1. 逐个抽取实体后，运行时实体位置关系与原始设计不一致。
2. 坐标系在抽取过程中被碎片化：每个实体使用独立的坐标基准，丢失了整体坐标系的统一性。
3. 精英战的特殊排列（如交错/staggered）在逐个抽取后无法还原。
4. 修改一个实体的位置需要修改多个独立配置文件，而非一个统一文件。

## Essence

当多个实体之间存在**位置关系约束**（如交错排列、对称排列、固定间距）时，这些关系是**整体属性**而非个体属性。逐个抽取会将整体关系拆散到独立配置中，导致：坐标系碎片化、关系隐式化、修改不一致。正确做法是将整个场景（所有实体 + 位置 + 场景参数）作为一个**不可分割的单元**抽取到单一配置文件。

核心决策规则：**有位置关系 → 整体抽取；无位置关系（独立随机） → 可逐个抽取。**

## Approach

1. **识别位置关系**：检查实体间是否存在固定位置关系（排列模式、间距、对称性）。存在则标记为"整体抽取"。
2. **整体抽取**：将整个场景的所有实体及其位置坐标、场景参数写入单一 JSON 文件，使用统一坐标系。
3. **运行时整体加载**：加载配置时一次性读取整个场景配置，按坐标创建所有实体，保持位置关系完整。
4. **不支持逐个覆盖**：整体抽取的配置不允许运行时逐个替换实体位置，必须替换整个配置文件。

## Faster Next Time

- 抽取前先问：这些实体的位置是独立的还是相关的？相关的 → 整体抽取。
- 精英战、Boss 战、特殊排列战 → 默认整体抽取。
- 普通随机战（位置无固定关系） → 可逐个抽取或算法生成。
- 配置文件命名体现抽取策略：`elite_staggered.json`（整体）vs `enemy_goblin.json`（个体）。

## Applicability Boundaries

- **适用**：多实体场景且实体间有固定位置关系（排列模式、对称性、间距）；需要精确还原特定布局的精英战/Boss 战；从算法布局重构为数据驱动布局。
- **不适用**：实体位置完全独立随机生成；实体数量动态变化且无固定排列；单一实体场景。
- **重新评估条件**：如果未来精英战的位置关系变为动态算法生成，则可回退为逐个抽取 + 算法排列。

## Evidence or Examples

- 在 card 项目中，精英战"staggered"排列需要敌人交错坐标（如 (0,0), (1,1), (2,0), (3,1)）。逐个抽取敌人配置时，交错关系丢失，运行时无法还原。改为整体抽取整个战斗配置到 `data/battles/elite_staggered.json`，包含所有敌人的 position_x/position_y，运行时一次性加载还原排列。
- 对比：普通战敌人位置由算法随机生成，不需要整体抽取。
- 会话 ID：ses_e72360345ffeOFLWBhdbU2HfTl