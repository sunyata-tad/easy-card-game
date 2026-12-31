---
id: 2026-10-29-symmetric-object-unification-layered-tradeoff
title: 对称对象统一决策：数据模型层统一基类 vs UI/交互层统一的分层张力
category: architecture
nature: decision
created_at: 2026-10-29T22:01:37
updated_at: 2026-10-29T22:01:37
tags: [symmetric-object, unification, layered-tradeoff, base-class, ui-separation, design-intent, card-game, turn-based]
keywords: [对称对象, 统一基类, 分层权衡, 数据模型对称, UI交互分离, 设计意图证据, 置空函数, mouse-filter-ignore, 临时实例化, 持久节点, 手牌概念, 状态变量分离, 统一决策, 架构对称性, 卡牌游戏]
problem_patterns: [symmetric-data-model-but-separated-ui, no-common-base-class-despite-high-overlap, unified-factory-but-divergent-lifecycle]
source_sessions: [ses_e7815ce4fffeOv1CiWVsVrZy1K]
project: card
severity: medium
quality_score: 83
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-28-battle-ui-left-right-layout-multi-character-slot
  - 2026-10-22-battle-system-redesign-small-deck-energy-speed
  - 2026-10-16-effect-system-three-layer-hook-chain-architecture
---

# 对称对象统一决策：数据模型层统一基类 vs UI/交互层统一的分层张力

## Scenario

回合制/卡牌游戏中常出现两类对象在**数据模型层高度对称**（属性、方法、伤害流程几乎一致），但在 **UI 显示与交互层刻意分离**的情况：一方有完整生命周期（持久节点、手牌、拖拽、目标选择），另一方无持久 UI、仅临时实例化、交互被显式禁用。当需要判断"是否应将二者统一为同类对象"时，容易陷入非此即彼的争论——要么全统一、要么全分离——而忽略了**统一与否取决于统一哪一层**这一关键事实。

典型触发条件：
- 两个对象的核心属性重合度极高（hp/block/energy/speed/slots/buff_manager/hook_chain/take_damage），但无共同基类。
- 代码注释或文档多处承认"结构对称"。
- 其中一方的 UI 节点持久存在并承载完整交互，另一方仅在悬浮/结算时临时实例化。
- 状态变量完全分离（无任何统一集合），但渲染工厂已统一（同一 prefab + 同一创建函数）。

## Key Signals

出现以下信号说明遇到"对称但分离"的分层张力，需要做分层统一决策而非整体统一/分离：

1. **数据模型对称证据**：两个 class 的属性列表几乎一一对应，take_damage/gain_block/heal/reset_block/spend_energy 等方法签名一致或仅差几个可选参数。
2. **注释/文档承认对称**：源码注释写"与 X 结构对称"、设计文档写"X/Y 对称"。
3. **UI 生命周期不对称**：一方节点存入持久集合（如 `current_hand_cards`），另一方节点存入按索引分隔的嵌套结构（如 `_enemy_dice_bars[idx].card_nodes`），且仅悬浮时才实例化。
4. **交互被显式禁用**：另一方虽用同一 UI prefab 实例，但 `mouse_filter = IGNORE` 且不连接任何交互信号——绕过了交互脚本的全部能力。
5. **设计意图被"置空函数 + 注释"记录**：某个曾实现过统一显示的函数被改为空函数，注释说明"已取消…显示，改为…预览"——这是开发者主动放弃统一的直接证据。
6. **渲染工厂已统一**：双方卡牌本体通过同一个 `_create_card_node` 工厂、同一个 prefab 创建，差异仅在生命周期管理与交互连接。

## Essence

核心张力是：**数据模型层的对称性是"已存在的事实"，UI/交互层的分离是"刻意的设计选择"**。统一决策必须分层评估，而非整体一刀切：

- **数据模型层统一**（抽取共同基类）：成本低、收益明显。两者属性/方法重合度极高，抽基类可消除重复代码、统一 take_damage/hook_chain 流程，且不破坏现有 UI 分离。
- **UI/交互层统一**：成本高、需先解决**语义差异**。关键障碍是"另一方是否有手牌概念"——如果一方有持久手牌（手牌→骰子→结算→弃牌的完整生命周期），另一方只有"AI 决策的出牌列表"且每回合临时创建/销毁 CardSystem，那么 UI 统一意味着要先为另一方引入"手牌"语义，这是设计层面的根本变更，而非简单重构。

**判断准则**：当且仅当两方的"核心语义概念"（如手牌、持久状态、玩家决策权）对齐后，UI/交互层统一才值得推进；在此之前，数据模型层统一基类是独立且低风险的改进。

## Approach

做"对称对象是否统一"决策时，按以下分层探索与判断：

1. **确认数据模型对称性**：列出双方属性/方法清单，计算重合度。查找源码注释和设计文档中"对称"字样，确认对称是已认定的事实而非巧合。
2. **确认 UI 生命周期差异**：追踪双方 UI 节点的存储位置（持久集合 vs 嵌套临时结构）、创建时机（启动时 vs 悬浮时临时实例化）、销毁时机（场景退出 vs 回合结束 clear）。
3. **确认交互差异**：检查双方是否连接同一交互脚本的信号；若另一方用同一 prefab 但 `mouse_filter=IGNORE` 且不连信号，则交互层已刻意分离。
4. **挖掘设计意图证据**：搜索被置空的函数（`func xxx(): pass` 配合"已取消/已弃用"注释）、TODO/FIXME 中"统一"字样、设计文档中的取舍说明。置空函数 + 注释是"开发者曾尝试统一后主动放弃"的最强证据。
5. **确认渲染工厂是否已统一**：grep prefab 的 `instantiate()` 调用点，若双方共用同一工厂函数，则"卡片本体"层已统一，差异仅在生命周期与交互。
6. **分层下结论**：
   - 数据模型层：若对称性高且无语义冲突 → 建议抽基类（低风险）。
   - UI/交互层：仅当双方"核心语义概念"（手牌/持久状态/决策权）对齐后才推进；否则维持分离，记录语义差异为统一的前置条件。

## Faster Next Time

- **先找"置空函数 + 注释"再下结论**：`grep -n "func.*pass" ` 配合阅读其上方注释，能最快定位"开发者主动放弃某设计"的证据，避免误判"分离是待重构的临时方案"。
- **先确认渲染工厂是否已统一**：若双方共用同一 `_create_node` 工厂 + 同一 prefab，则"卡片本体统一"已是既成事实，讨论应聚焦"生命周期 + 交互"而非"渲染"。
- **用"语义概念对齐"作为 UI 统一的前置门**：不要被数据模型对称误导而直接推进 UI 统一；先问"另一方是否有手牌/持久状态/决策权"，若没有，UI 统一是设计变更不是重构。
- **状态变量归属表**：列出每个集合变量归属哪一方，若完全分离且无统一集合，说明当前架构刻意分离而非待统一。

## Applicability Boundaries

- **适用**：回合制/卡牌游戏中"玩家角色 vs 敌人"的统一决策；任何"两个对象数据模型对称但 UI/交互分离"的分层权衡；需要判断"分离是设计意图还是技术债"的场景。
- **不适用**：两方数据模型本就不对称（属性/方法重合度低）的场景——此时不存在"分层张力"，统一与否是全新设计问题；两方都是纯数据对象无 UI 的场景——直接按数据模型统一即可。
- **重新评估触发条件**：当另一方被赋予"手牌/持久状态/玩家可操控"语义时（如敌人变为可被玩家操控的同伴），UI/交互层统一的前置门被打开，应重新评估。

## Evidence or Examples

本项目（Godot 卡牌游戏 `card`）的玩家与敌人差异分析，作为上述模式的实例：

**数据模型对称证据**：
- `scripts/systems/player_manager.gd:2` 注释：`## 与 EnemyUnit 结构对称，但多了"选择目标"等玩家特有机制。`
- `PROJECT_STATE.md:219`：`**take_damage 内部（玩家/敌人对称）：**`
- `EFFECT_HOOKS.md:73`：`攻击发起方（玩家/敌人对称）：`
- 两者均为纯 RefCounted class（不继承 Node/Control），无共同基类，但属性重合度极高：current_hp/max_hp/block/energy/max_energy/energy_regen/speed/slots/buff_manager/hook_chain/is_dead 完全一致。
- 玩家特有：base_strength/base_dexterity/relic_manager/selected_target；敌人特有：data(EnemyData)/current_intent。

**UI 生命周期不对称**：
- 玩家卡牌节点持久存于 `current_hand_cards`（Dictionary {CardData: Control}）和 `_dice_card_nodes`（Array）。
- 敌人卡牌节点存于 `_enemy_dice_bars[enemy_idx].card_nodes[index]`（Dictionary 套 Array），仅悬浮时临时实例化（`ui_controller.gd:784` `_on_dice_hover` → `_create_card_node`），取消悬浮时 `visible=false` 不释放，回合结束 `clear_dice_ui` 才 queue_free。
- 敌人 CardSystem 每回合临时 `new`（`battle_controller.gd:236`），结算后 `_enemy_card_systems.clear()`（`battle_controller.gd:853`）；玩家 CardSystem 持久存在。

**交互被显式禁用**：
- 敌人卡牌虽用同一 Card.tscn 实例，但 `mouse_filter = MOUSE_FILTER_IGNORE`（`ui_controller.gd:827`，`_show_dice_card_preview` 中设置），且不连接 card_ui.gd 的任何交互信号（drag_started/drag_updated/card_play_requested 等）。
- 敌人出牌由 `EnemyAI.decide_plays`（`enemy_ai.gd:7`）静态决策 → `_add_pending_play` 直接入队，不经 UI 交互。

**设计意图证据（置空函数 + 注释）**：
- `ui_controller.gd:1880-1883`：
  ```
  ## 显示敌人出牌意图（同时出牌模式下）
  ## 已取消底部意图卡牌显示（不适配多个骰子情形），敌人出牌通过骰子装载的卡牌悬浮预览查看
  func show_enemy_intent(enemy_idx: int, plays: Array) -> void:
      pass
  ```
  开发者曾尝试给敌人显示意图卡牌，后主动取消，原因是"不适配多个骰子情形"。

**渲染工厂已统一**：
- `ui_controller.gd:201`：`card_scene = load("res://scenes/Card.tscn")`
- `ui_controller.gd:391`：`card_scene.instantiate() as Control`（在 `_create_card_node`）——唯一战斗内实例化点，被三处调用：玩家手牌、敌人骰子悬浮、结算兜底。
- `show_resolve_animation(card, is_player, ...)` 已用同一套结算动画，按 is_player 分支仅决定 y 坐标。
- `show_damage_number(target, amount, kind)` 已统一入口，target 可为 PlayerManager 或 EnemyUnit。

**状态变量完全分离**：
- 仅玩家：`current_hand_cards`、`_dice_card_nodes`、`_dice_cards`、`_dice_nodes`
- 仅敌人：`_enemy_dice_bars`、`current_enemy_nodes`、`_enemy_card_systems`
- 无任何统一集合。

**战前选牌界面的先例**：`pre_battle_card_select.gd:151` 敌人信息卡用 `PanelContainer + Label` 自拼而非 Card.tscn——战前预览阶段敌人就不被当作"卡牌对象"处理，进一步印证 UI 层的刻意分离。

**分层结论（本项目实例）**：
- 数据模型层：PlayerManager 与 EnemyUnit 可抽共同基类（如 `BattleUnit`），统一 hp/block/energy/buff_manager/hook_chain/take_damage，低风险。
- UI/交互层：敌人无"手牌"概念（CardSystem 临时创建/销毁、无持久卡牌节点、AI 决策非玩家操控），UI 统一需先为敌人引入手牌语义，属设计变更，当前维持分离合理。