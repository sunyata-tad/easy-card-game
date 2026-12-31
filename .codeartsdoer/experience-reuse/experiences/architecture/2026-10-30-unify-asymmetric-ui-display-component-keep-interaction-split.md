---
id: 2026-10-30-unify-asymmetric-ui-display-component-keep-interaction-split
title: 统一非对称 UI 显示组件的实现模式——显示层合并为单一 prefab，交互层保持分离
category: architecture
nature: decision
created_at: 2026-10-30T14:03:47
updated_at: 2026-10-30T14:10:29
tags: [ui-unification, display-component, interaction-split, prefab, asymmetric-ui, turn-based]
keywords: [统一UI组件, 显示层统一, 交互层分离, ActorSlot, prefab合并, setup-is-player, _resolve_nodes, 静态节点改实例化, 详细信息框合并, mouse-filter-ignore, size-flags-shrink-center, 非对称UI, 卡牌游戏, 回合制]
problem_patterns: [两方UI显示相似但实现分离导致样式不一致, 静态节点与动态prefab并存维护需改两处, 详细信息框两套独立构建逻辑]
source_sessions: [ses_e77eca833ffeWQQdL7UkbjPz5q]
project: card
severity: medium
quality_score: 82
utility_score: 77
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-29-symmetric-object-unification-layered-tradeoff
  - 2026-10-28-battle-ui-left-right-layout-multi-character-slot
  - 2026-10-30-godot-onready-before-ready-pitfall
  - 2026-10-30-godot-dynamic-child-stretches-layout-container
---

# 统一非对称 UI 显示组件的实现模式——显示层合并为单一 prefab，交互层保持分离

## Scenario

回合制/卡牌游戏中两类角色（如玩家 vs 敌人）的 UI 常以不同方式实现：一方用场景中**静态定义**的节点（`.tscn` 里直接写好子节点），另一方用**独立 prefab 动态实例化**（如 `EnemyUI.tscn`）。两者显示内容高度相似（立绘 + 血条 + 能量 + buff 栏），但实现路径分离会导致：

1. 样式/尺寸/布局不一致——一方 80×120、另一方 100×100，截图才能发现。
2. 维护需改两处——改一方血条样式需同步改另一方，容易遗漏。
3. 详细信息框有两套独立构建逻辑（`_open_player_detail` / `_open_enemy_detail`），结构不完全一致。

需要统一显示，但又不能强行统一交互——因双方交互语义不同（一方可拖拽选目标，另一方由 AI 驱动，`mouse_filter = IGNORE`）。

**与决策经验的关系**：`2026-10-29-symmetric-object-unification-layered-tradeoff` 结论是"UI/交互层维持分离"——但那是指**交互层**（敌人无手牌语义）。本经验补充：**显示层**不涉及语义概念，可以且应该统一为单一 prefab + 单一脚本。这是对决策经验的实现层细化，而非矛盾。

## Key Signals

出现以下信号说明遇到"显示分离但可统一"的实现机会：

1. **两方显示内容相似但实现路径不同**：一方 `.tscn` 静态子节点，另一方独立 prefab（如 `EnemyUI.tscn`）实例化，两者都有立绘/血条/能量/buff 栏。
2. **截图测量双方尺寸/样式不一致**：`.tscn` 中 `custom_minimum_size` 设定不同或运行时动态子节点导致差异。
3. **详细信息框有两套独立构建函数**：`_open_player_detail` 和 `_open_enemy_detail` 各自构建，结构不完全一致（玩家有能量/槽位/力量/敏捷，敌人没有）。
4. **修改一方 UI 需手动同步另一方**：改血条颜色/尺寸需改两处，容易遗漏。
5. **交互已刻意分离**：另一方用同一卡牌 prefab 但 `mouse_filter = IGNORE` 且不连交互信号——说明交互层已分离，显示层统一不会破坏交互。

## Essence

核心区分：**显示组件可以统一，交互层保持分离**。

- **显示层**（立绘 + 血条 + 能量圆点 + buff 栏）是纯渲染，不涉及"手牌/持久状态/决策权"等语义概念，两方需求一致，应合并为单一 prefab + 单一脚本，用 `setup(actor, is_player)` 区分数据源。
- **交互层**（拖拽/选中/目标选择/信号连接）涉及语义概念，两方不同，应在统一脚本的内部用 `if is_player:` 分支处理，而非用两套独立组件。

这个区分是关键：不要因为"交互不同"就放弃"显示统一"。交互差异通过 `mouse_filter` / 信号连接与否在脚本内分支，显示统一通过共用 prefab + 共用 setup 实现。

## Approach

### 1. 创建统一 prefab（如 `ActorSlot.tscn`）

包含双方共有的显示元素：半透明背景 + 立绘 + 血条 + 能量圆点容器 + buff 栏容器。设 `custom_minimum_size` 为双方一致的紧凑尺寸。

### 2. 创建统一脚本（如 `actor_slot.gd`）

```gdscript
class_name ActorSlot
extends Control

var actor           # PlayerManager 或 EnemyUnit
var is_player: bool = false

# 不用 @onready（setup 可能早于 _ready，见 2026-10-30-godot-onready-before-ready-pitfall）
var sprite: TextureRect = null
var hp_bar: ProgressBar = null
var energy_dots: HBoxContainer = null
var buff_bar: HBoxContainer = null

func setup(p_actor, p_is_player: bool = false) -> void:
    actor = p_actor
    is_player = p_is_player
    _resolve_nodes()  # 用 get_node_or_null 手动获取节点引用
    _refresh_display()
    _setup_interaction()  # 交互层在此分支

func _resolve_nodes() -> void:
    sprite = get_node_or_null("Sprite")
    hp_bar = get_node_or_null("HPBar")
    energy_dots = get_node_or_null("EnergyDots")
    buff_bar = get_node_or_null("BuffBar")

func _setup_interaction() -> void:
    if is_player:
        # 玩家：连接点击/悬浮信号
        gui_input.connect(_on_player_input)
    else:
        # 敌人：禁用交互（AI 驱动）
        mouse_filter = Control.MOUSE_FILTER_IGNORE
```

### 3. 场景中改为空容器

原静态节点区域（如 `PlayerArea`）改为空 `VBoxContainer`，运行时实例化 ActorSlot：

```gdscript
# ui_controller.gd
var _player_slot: ActorSlot = null

func _ensure_player_slot() -> void:
    if _player_slot and is_instance_valid(_player_slot):
        return
    _player_slot = actor_slot_scene.instantiate()
    player_area.add_child(_player_slot)
    _player_slot.setup(player_manager, true)

func _create_enemy_node(enemy) -> Control:
    var node = actor_slot_scene.instantiate()
    node.setup(enemy, false)  # is_player = false
    return node
```

### 4. 统一详细信息框

合并 `_open_player_detail` / `_open_enemy_detail` 为 `_open_actor_detail(actor, is_player)`，共用构建逻辑（立绘 + 血条 + 护甲 + 能量 + 槽位 + 速度 + buff 详情），`is_player` 分支仅添加玩家特有字段（力量/敏捷）。

### 5. 动态宽度子节点挂到 root_node

骰子栏等动态宽度子节点**不挂到 Slot 容器内**（会撑宽容器，见 `2026-10-30-godot-dynamic-child-stretches-layout-container`），挂到 `root_node` 用 `_position_bar_above` 绝对定位。

### 6. 防拉伸

ActorSlot 设 `size_flags_horizontal/vertical = SIZE_SHRINK_CENTER`，防止被父 `VBoxContainer` 拉伸。

### 7. 删除旧分离组件

删除不再使用的旧文件（如 `EnemyUI.tscn` / `enemy_ui.gd`），grep 确认无残留引用。

### 8. 截图验证

截图 + 像素测量确认双方 size / 位置 / 元素一致。

### 被否决的替代方案

- **保持两套独立组件 + 手动同步样式**：维护成本高，容易遗漏，否决。
- **完全统一包括交互层（给敌人也接拖拽脚本）**：引入"敌人手牌"语义，属设计变更非重构，否决（见 `2026-10-29-symmetric-object-unification-layered-tradeoff`）。

## Faster Next Time

- **先区分"显示层" vs "交互层"**：显示相似就统一 prefab，交互不同就在脚本内 `if is_player:` 分支——不要因交互不同而放弃显示统一。
- **用 `setup(actor, is_player)` 单一入口**：`is_player` 布尔区分双方，避免两套 setup 方法。
- **`@onready` 一律改为 `_resolve_nodes()`**：实例化后立即 setup 的组件不用 `@onready`（见 `2026-10-30-godot-onready-before-ready-pitfall`）。
- **详细信息框合并为 `_open_actor_detail`**：共用构建逻辑，分支只加特有字段，消除两套独立构建函数。
- **截图测量双方 `size` 确认一致**：代码看 `.tscn` 的 `custom_minimum_size` 相同不够，运行时动态子节点会改变尺寸（见 `2026-10-30-godot-dynamic-child-stretches-layout-container`）。
- **旧文件删除前先 grep 确认无引用**：删除 `EnemyUI.tscn` / `enemy_ui.gd` 前确认无 `load("res://scenes/EnemyUI.tscn")` 残留。

## Applicability Boundaries

- **适用**：两方 UI 显示内容高度相似（立绘 + 血条 + 资源 + buff）但实现分离；需要统一显示样式/尺寸/布局；交互语义不同但可在脚本内分支处理。
- **不适用**：两方显示内容差异极大（一方有手牌区、另一方无）——此时显示层也不宜强行统一；两方都是纯数据对象无 UI；两方交互语义完全一致（此时交互层也可统一，无需分支）。
- **重新评估条件**：当另一方被赋予与第一方相同的交互语义（如敌人变为可操控同伴）时，交互层也可统一，`is_player` 分支可移除。
- **代价**：统一 prefab 需容纳双方所有显示元素，若一方有大量特有元素，prefab 会变臃肿——此时可考虑"统一基类 + 各自扩展 prefab"而非单一 prefab。

## Evidence or Examples

本项目（Godot 4.7.1 卡牌游戏 `card`）的 ActorSlot 实现：

**统一前**：
- 玩家区：`BattleScene.tscn` 中静态定义 `PlayerSprite(44×44) + HPBar(44×5) + EnergyDots`，无背景面板、无名字、buff 栏在 `ui_controller.gd:520` 动态 `add_child`。
- 敌人区：实例化 `EnemyUI.tscn`，有 `Background Panel + Sprite + NameLabel + HPBar + HPLabel + EnergyDots + BlockLabel`，buff 栏在 `enemy_ui.gd:241` 动态创建。
- 详细信息框：`_open_player_detail`（`ui_controller.gd:1371`）和 `_open_enemy_detail`（`:1400`）两套独立构建逻辑。
- 截图测量：玩家 80×120 vs 敌人 100×100，不对称。

**统一后**：
- 新增 `scenes/ActorSlot.tscn` + `scripts/ui/actor_slot.gd`：半透明背景 + 立绘 + 血条 + 能量圆点 + buff 栏，`setup(actor, is_player)` 统一入口。
- `BattleScene.tscn`：`PlayerArea` 改为空 `VBoxContainer`，运行时实例化 ActorSlot。
- `ui_controller.gd`：`_ensure_player_slot` 懒初始化玩家 ActorSlot；`_create_enemy_node` 改为实例化 ActorSlot；`_open_actor_detail` 合并原两套详情框；`show_damage_number` / `flash_player_area` / `set_highlight` 玩家分支改用 `_player_slot`。
- 删除 `scenes/EnemyUI.tscn` + `scripts/ui/enemy_ui.gd`；删除约 150 行死代码（buff 辅助函数）。
- 截图验证：双方均 68×76，垂直对齐 y=202，立绘 56×56、血条 56×4、能量圆点 6×6 单点尺寸完全一致。剩余差异（能量 5 vs 3、buff 有无、骰子有无）是数据/阶段差异，非结构问题。

**关键区分验证**：显示层统一后，交互层仍分离——玩家 ActorSlot 连接 `gui_input` 可点击触发详情/拖拽选目标，敌人 ActorSlot `mouse_filter = IGNORE` 由 AI 驱动。统一显示未破坏交互分离。