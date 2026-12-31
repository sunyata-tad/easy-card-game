---
id: 2026-11-03-battle-actor-state-visibility-audit-gap
title: 战斗角色槽位状态可见性审计——block/血条数字/状态色/受击特效的 UI 显示缺口识别
category: architecture
nature: methodology
created_at: 2026-11-03T13:25:12
updated_at: 2026-11-03T13:31:05
tags: [battle-ui, state-visibility, actor-slot, block-display, hp-bar, status-color, impact-effect, audit-gap]
keywords: [actor-slot, block-visibility, hp-bar-no-number, status-color-hardcoded, block-no-visual, shield-effect-missing, detail-panel-only, state-display-gap, ui-audit, battle-feedback]
problem_patterns: [critical-state-invisible-on-main-ui, status-color-not-state-driven, feedback-effect-skeleton-without-asset]
source_sessions: [ses_e602c5f0affe0vKrasIiDbQ2dx]
project: card
severity: medium
quality_score: 83
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-30-battle-ui-multi-character-landing-audit
  - 2026-10-06-godot-floating-damage-number-tween-pattern
  - 2026-10-06-godot-impact-feedback-tiered-by-damage-amount
---

# 战斗角色槽位状态可见性审计——block/血条数字/状态色/受击特效的 UI 显示缺口识别

## Scenario

回合制/卡牌战斗游戏中，角色槽位（ActorSlot）需要向玩家传达多项状态：血量、格挡（block）、能量、buff、受击反馈。实现这些状态显示时容易遗漏某一项，导致**关键状态在主界面对玩家不可见**——例如有格挡时主界面看不出、血条不显示具体数值、血条颜色不随状态变化、受击无专用特效。这种缺口不会导致崩溃或报错，只在"玩家无法感知某状态"时才被发现，容易长期遗留。

典型触发条件：准备为角色槽位增加状态显示（如加 block 图标、血条数字、低血变色、格挡光效），需要先确认当前各项状态显示的落地情况与缺口位置。

## Key Signals

出现以下信号说明需要做角色状态可见性审计：

1. 玩家/敌人有格挡（block > 0）但主界面看不出——既无数字也无图标也无盾条叠加。
2. 血条仅进度条填充，`show_percentage = false`，无具体数值文本。
3. 血条颜色硬编码为单一颜色（如固定红色），无低血/满血/有盾/无盾的状态分支。
4. 受击反馈仅有飘字 + 屏幕震动，无格挡专用特效（盾光/破盾动画/粒子）。
5. 某状态只在"点击角色弹出的详情框"中以文本显示，主战斗界面不显示。
6. 钩子已预留（如 `HOOK_ON_BLOCKED`）但无回调注册，特效骨架存在但未接线。

## Essence

角色状态可见性缺口的核心原因是**状态数据层与 UI 显示层的映射不完整**：状态字段（如 `block`）在数据模型中存在且有信号发射（`block_changed`），但 UI 层的 `_on_block_changed` 回调仅触发了血条刷新（或空操作），没有独立的 block 显示节点更新。审计需按"状态字段 → 信号 → UI 回调 → 显示节点"四段链路逐项确认映射完整性。

关键张力：**简略显示 vs 详细显示**。角色槽位空间有限，设计上可能有意在主界面只显示核心信息（血条 + buff），把 block/数值等放进详情框。但当 block 是核心战斗机制（影响伤害结算）时，主界面不可见会让玩家无法做决策——这是缺口而非有意简化。判断标准：**该状态是否影响玩家当回合的决策**。影响决策的必须在主界面可见。

## Approach

### 1. 状态显示链路四段审计

对每个角色状态字段，按以下四段确认映射完整性：

| 段 | 审计方法 | 判定 |
|----|----------|------|
| 状态字段 | 读取数据模型（PlayerManager/EnemyUnit），确认字段存在 | `block` 字段是否存在 |
| 信号 | grep 信号定义与 emit 调用 | `block_changed` 是否定义且在 `gain_block`/`take_damage` 中 emit |
| UI 回调 | grep 信号 connect 与回调实现 | `block_changed.connect(_on_block_changed)` 是否存在，回调内做了什么 |
| 显示节点 | 读取 .tscn，确认有对应显示节点 | 是否有 BlockLabel/BlockIcon/ShieldBar 节点 |

任一段缺失即定位为显示缺口。

### 2. 主界面 vs 详情框显示分类

对每个状态确认显示位置：

- **主界面 ActorSlot 上**：血条、能量点、buff 栏（这些有独立节点）。
- **仅详情框**：block 数值（文本"护甲: X"）、血条具体数值（"x / y"）。
- **缺口判定**：影响当回合决策的状态（block 影响伤害结算）仅在详情框显示 → 主界面缺口。

### 3. 血条状态色审计

确认血条颜色是否状态驱动：

- 读取 .tscn 中 HPBar 的 fill StyleBox 颜色 → 确认是否硬编码。
- grep 代码中是否有 `block_color`/`shield_color`/低血变色/满血变绿逻辑。
- 若颜色为单一硬编码常量且无状态分支 → 缺口。

### 4. 受击特效骨架审计

确认受击反馈的完整度：

- 飘字系统：`show_damage_number` 是否覆盖 damage/heal/block 三种 kind。
- 屏幕震动：是否仅伤害触发，格挡是否也震动。
- 专用特效：glob 查找 `block*`/`shield*`/`hit*`/`impact*` 美术资源；grep 查找粒子/Shader/独立动画节点。
- 钩子预留：grep `HOOK_ON_BLOCKED` 等格挡反应钩子，确认是否有回调注册。

## Faster Next Time

- **审计前先列状态清单**：血量/格挡/能量/buff/受击反馈，逐项过"四段链路"，避免遗漏。
- **判断缺口 vs 有意简化的标准**：该状态是否影响玩家当回合决策——影响决策的必须在主界面可见。
- **block 显示缺口的快速确认**：grep `_on_block_changed` 回调实现，若回调体内只有 `_update_hp_display()` 或空操作 → block 无独立视觉。
- **血条状态色的快速确认**：grep `block_color\|shield_color\|low_hp` 无结果 → 血条颜色非状态驱动。
- **特效骨架的快速确认**：glob `art_assets/**/block*` + grep `CPUParticles\|GPUParticles` 无结果 → 无格挡专用特效。
- **详情框不是主界面的替代**：玩家战斗中不会点击角色看详情框来确认 block，主界面必须可见。

## Applicability Boundaries

**适用**：

- 回合制/RPG/卡牌战斗游戏，角色槽位需显示多项状态。
- 准备增加状态显示（block 图标/血条数字/状态色/受击特效），需先确认缺口。
- 状态数据层已实现（字段+信号），但不确定 UI 层映射是否完整。

**不适用**：

- 状态数据层本身未实现（应先实现数据层再审计 UI）。
- 有意不在主界面显示某状态（如 buff 详细数值放详情框是合理设计，非缺口）。
- 实时动作游戏（状态显示模式不同，如血条常悬头顶）。

**重新评估条件**：

- 若审计后新增了 block 显示/状态色/特效 → 应重新审计确认缺口已闭合。
- 若设计决策变更（如确定 block 不在主界面显示）→ 缺口转为有意简化，应记录决策而非继续视为缺口。

## Evidence or Examples

项目 `card`（Godot 4 卡牌战斗游戏）角色状态可见性审计（2026-11-03）：

- **block 主界面完全不可见**：`scenes/ActorSlot.tscn` 无 BlockLabel/BlockIcon/ShieldBar 节点；`scripts/ui/actor_slot.gd:82-83` 的 `_on_block_changed()` 仅调用 `_update_hp_display()`，无 block 视觉更新。block 仅在详情框 `ui_controller.gd:1480` 以文本 `"护甲: %d"` 显示。
- **血条不显示数字**：`ActorSlot.tscn:59` `show_percentage = false`；详情框 `_add_detail_hp_bar`（`ui_controller.gd:1370`）有 "x / y" 数字。
- **血条颜色硬编码**：`ActorSlot.tscn:18` fill 颜色 `Color(0.85, 0.25, 0.25, 1)` 红色；`ui_controller.gd:1381` 详情框血条同色。grep `block_color\|shield_color\|low_hp` 无结果，无状态变色逻辑。
- **无格挡专用特效**：glob `art_assets/**/block*`/`shield*`/`hit*` 无结果；grep `CPUParticles\|GPUParticles` 无结果。仅有蓝色 "+X" 飘字（`actor_slot.gd:348` kind="block"）和受击闪红（`_animate_damage`）。
- **HOOK_ON_BLOCKED 钩子预留无回调**：`hook_registry.gd:53` 定义 `HOOK_ON_BLOCKED`，注释"供格挡反应效果注入"，但全项目无 `register(HOOK_ON_BLOCKED, ...)` 调用。
- **已有骨架可复用**：飘字系统（`show_damage_number`）、屏幕震动（`screen_shake`）、打击感分档（`ImpactConfig`）已就位，未来加格挡特效可复用同一套 Tween/震动机制。