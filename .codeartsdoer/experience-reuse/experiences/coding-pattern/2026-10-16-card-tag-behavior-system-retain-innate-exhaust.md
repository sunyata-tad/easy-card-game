---
id: 2026-10-16-card-tag-behavior-system-retain-innate-exhaust
title: 卡牌标签行为系统：可扩展标签驱动回合机制与衍生卡互生
category: coding-pattern
nature: technique
created_at: 2026-10-16T19:18:55
updated_at: 2026-10-16T19:38:11
tags: [card-game, tag-system, gdscript, game-mechanics, extensibility]
keywords: [Retain, Innate, Exhaust, PermanentExhaust, 衍生卡, 标签系统, tag, buff, 回合结束, 初始手牌, 永久消耗, 互生机制, card-game, godot]
problem_patterns: [extensible-tag-behavior-dispatch, mutual-generation-mechanism, tag-behavior-hardcoded-if-else, mutual-generation-infinite-recursion]
source_sessions: [ses_ebbec0a8dffe3oHLPlN85MyQpD]
project: card
severity: medium
quality_score: 80
hit_count: 5
last_hit_at: 2026-11-05T00:59:07
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-16-buff-hook-registration-and-on-hit-trigger-gap, 2026-10-16-effect-system-three-layer-hook-chain-architecture]
---

# 卡牌标签行为系统：可扩展标签驱动回合机制与衍生卡互生

## Scenario

卡牌游戏中需要实现多种卡牌特殊行为：Retain（保留到手牌不弃牌）、Innate（战斗开始即加入初始手牌）、Exhaust（打出后消耗）及其变体 PermanentExhaust（永久消耗，跨战斗不恢复）。同时还需实现衍生卡互生机制——打出某卡时自动将另一张卡加入手牌或弃牌堆，且两张卡之间可双向互生（如"薄葬"打出后生成"薄葬关"，反之亦然）。

核心挑战：标签行为种类会持续扩展，不能为每个标签硬编码 if-else 分支；衍生卡互生关系是双向的，需避免无限递归生成。

## Key Signals

- 标签定义集中在 `data/tags.json`，卡牌通过 `tags` 字段引用标签名。
- 标签行为在回合生命周期多个节点触发：战斗开始（Innate）、回合结束（Retain）、卡牌打出后（Exhaust/PermanentExhaust）。
- 衍生卡通过卡牌 JSON 的 `generates` 字段声明目标卡 ID，互生关系靠双向各声明一次实现。
- buff 系统（`data/buffs.json`）与标签系统正交：标签是卡牌固有属性，buff 是运行时动态状态。

## Essence

标签行为系统本质是**声明式标签 + 生命周期节点分发**模式：标签在数据层声明，行为在代码层按生命周期节点查表分发。衍生卡互生本质是**有向图边声明**，打出时沿边生成目标卡，通过生成计数或"本回合已生成"标记防止递归。

关键设计决策：
1. **标签与 buff 分离**：标签是卡牌静态属性（定义在卡牌 JSON），buff 是运行时动态状态（定义在 buffs.json）。不将标签实现为 buff，避免生命周期管理混乱。
2. **PermanentExhaust 与 Exhaust 区分**：普通 Exhaust 仅当战斗内消耗，战斗结束后卡牌回到卡组；PermanentExhaust 标记跨战斗永久移除，需在 DeckManager 层维护永久消耗列表。
3. **衍生卡互生防递归**：每张衍生卡携带 `is_generated=true` 标记，打出时检查此标记决定是否触发生成逻辑；或用"本回合已生成"集合去重。

## Approach

1. **标签定义层**：在 `data/tags.json` 中声明标签名和描述，标签无行为代码，仅作引用锚点。
2. **卡牌引用层**：卡牌 JSON 的 `tags` 数组引用标签名，如 `"tags": ["Retain", "Innate"]`。
3. **行为分发层**：在战斗控制器的生命周期节点按标签名分发：
   ```gdscript
   # 战斗开始
   for card in deck:
       if card.has_tag("Innate"):
           initial_hand.append(card)
   # 回合结束
   for card in hand:
       if not card.has_tag("Retain"):
           discard_pile.append(card)
   ```
4. **Exhaust 分级处理**：
   ```gdscript
   if card.has_tag("PermanentExhaust"):
       deck_manager.permanently_exhaust(card.id)  # 跨战斗移除
   elif card.has_tag("Exhaust"):
       exhaust_pile.append(card)  # 仅本战斗消耗
   ```
5. **衍生卡互生**：卡牌 JSON 声明 `"generates": "target_card_id"`，打出时：
   ```gdscript
   if card.has("generates") and not card.is_generated:
       var derived = load_card(card.generates)
       derived.is_generated = true
       hand.append(derived)
   ```
6. **互生双向声明**：A 卡 `generates: B`，B 卡 `generates: A`，各自独立声明，不自动反向推导。

## Faster Next Time

- 新增标签时只需在 `tags.json` 加声明 + 在对应生命周期节点加分发分支，无需修改卡牌数据结构。
- 衍生卡互生关系在数据层声明，不写代码逻辑——新增互生对只需在两张卡 JSON 各加 `generates` 字段。
- PermanentExhaust 的跨战斗状态需在 DeckManager 持久化（存 `user://`），否则重开战斗后卡牌会回来。
- 用 `is_generated` 标记防止互生递归时，需在卡牌复制/序列化时保留此字段。

## Applicability Boundaries

- 适用于基于 Godot + GDScript 的卡牌游戏，标签行为与回合生命周期强绑定。
- 标签分发模式适用于标签数量中等（<30）的场景；若标签极多且组合复杂，应考虑策略模式或 ECS。
- 衍生卡互生适用于有向无环图（DAG）或带去重标记的有环图；若互生关系形成复杂图，需引入生成计数上限。
- 不适用于实时游戏中动态 buff 系统——那是运行时状态管理，应用独立的 buff 管理器而非标签系统。

## Evidence or Examples

- 项目 `card` 中实现的标签：Retain、Innate、Exhaust、PermanentExhaust。
- 衍生卡互生实例：`data/cards/薄葬.json` 的 `generates` 指向 `薄葬（关）`，反之亦然。
- PermanentExhaust 实例：打出"杀意"后永久消耗，跨战斗不回到卡组。
- 标签定义文件：`data/tags.json`；buff 定义文件：`data/buffs.json`（残像/薄葬等运行时 buff）。
- 衍生卡 `is_generated` 标记防止"薄葬→薄葬关→薄葬→..."无限递归。