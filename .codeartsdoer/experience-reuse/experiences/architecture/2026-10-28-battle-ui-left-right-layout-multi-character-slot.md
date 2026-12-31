---
id: 2026-10-28-battle-ui-left-right-layout-multi-character-slot
title: 回合制战斗 UI 左右对峙布局与角色槽位化（多角色预留 + 资源指示器随角色）
category: architecture
nature: decision
created_at: 2026-10-28T23:11:42
updated_at: 2026-10-29T18:41:18
tags: [battle-ui, layout, multi-character, slot, dice, left-right, vbox, turn-based, card-game]
keywords: 战斗UI, 布局重构, 左右分布, 左右对峙, 角色槽位, PlayerSlot, EnemySlot, 多角色, VBoxContainer, 骰子定位, 资源指示器, 全局浮动, 信息整合, 手牌区, 战场特效区, 回合制, 卡牌战斗
problem_patterns: 骰子栏与信息面板位置冲突, 资源指示器全局浮动与角色脱联, 单个PlayerArea无法支持多友方角色, 敌人横排与玩家单点不对称, 信息分散浮动难维护, dice-bar-global-position-conflict, multi-character-ui-not-extensible
source_sessions: [ses_e7dd8b4d0ffetvlcmF2i0tPtQ0]
project: card
severity: medium
quality_score: 80
hit_count: 2
last_hit_at: 2026-10-29T18:29:34
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-28-godot-tscn-refactor-code-coupling-survey-checklist
  - 2026-10-28-dead-node-visual-occlusion-tscn-pitfall
  - 2026-10-28-pixel-ui-style-migration-three-options-tradeoff
  - 2026-10-22-battle-system-redesign-small-deck-energy-speed
---

# 回合制战斗 UI 左右对峙布局与角色槽位化（多角色预留 + 资源指示器随角色）

## Scenario

回合制/卡牌战斗游戏的战斗界面需要同时展示：我方角色（立绘+血条+护甲+能量+槽位+buff）、敌方角色（立绘+血条+意图+骰子）、手牌、回合按钮、牌库信息。常见初始实现把玩家放在左下角单个 `Control`、敌人放上方 `HBoxContainer` 横排、骰子栏和玩家信息面板用硬编码全局坐标浮动定位（如 `x=140, y=413`）。这种布局在单角色时勉强可用，但会暴露三类问题：

1. **资源指示器与信息面板位置冲突**：骰子栏和玩家信息面板都用全局浮动坐标，同 x 起点垂直仅隔 45px，视觉挤成一团。
2. **资源指示器与角色脱联**：骰子栏全局浮动，不与具体角色绑定，多角色时无法表达"哪个角色的骰子"。
3. **结构不可扩展**：单个 `PlayerArea: Control` 无法支持多友方角色；敌人横排、玩家单点，左右不对称。

需要决定战斗 UI 的整体布局模式和角色信息组织方式，且要为多友方/多敌方角色预留扩展结构。

## Key Signals

出现以下信号说明当前战斗 UI 布局需要重构为左右对峙 + 槽位化：

1. 骰子栏/能量条/buff 栏用 `global_position = Vector2(硬编码x, 硬编码y)` 定位，而非挂在角色节点下。
2. 玩家信息面板（血条/护甲/能量/槽位）分散在多个独立浮动节点，没有统一容器。
3. `PlayerArea` 是单个 `Control`（非容器），无法 `add_child` 第二个角色。
4. `EnemyArea` 是 `HBoxContainer`（横排）而 `PlayerArea` 是 `Control`（单点），左右结构不对称。
5. 截图验证时发现"小框遮挡"——`.tscn` 里遗留的模板死节点（如 `CardTemplate`）与浮动骰子栏位置重叠。
6. 用户提出"多友方角色""骰子在对应角色上方"需求时，当前结构无法直接满足。

## Essence

战斗 UI 布局的核心张力是**"角色信息密度 vs 屏幕空间"与"资源指示器与角色的绑定关系"**。把所有信息平铺给每个角色会爆空间；资源指示器全局浮动定位会与角色脱联且互相冲突。解法是**"左右对峙 + 角色槽位化 + 资源指示器随角色"**：

- **左右对峙**：左友方 `VBoxContainer` 垂直居中 | 中间战场特效区 + 底部手牌 | 右敌方 `VBoxContainer` 垂直居中。左右对称、中间留白给战斗特效。
- **角色槽位化**：每个角色一个 `Slot` 容器（`Control` 或 `VBoxContainer`），骰子栏/立绘/血条/能量/buff 全部作为 Slot 子节点，不再全局浮动。
- **资源指示器随角色**：骰子栏定位用 `slot.global_position + 偏移`，而非屏幕绝对坐标，多角色时每个角色有自己的骰子栏。
- **多角色预留**：友方/敌方都用 `VBoxContainer`，先放 1 个 Slot，后续加角色只需 `vbox.add_child(new_slot)`，结构无需改。

被否决的替代方案：
- **保留单个 PlayerArea + 浮动定位**：不支持多角色，资源指示器与角色脱联，否决。
- **玩家底部横排 + 敌人顶部横排**：手牌区也在底部，与玩家横排冲突；且玩家信息在底部远离视线焦点，否决。
- **所有信息平铺进 Slot**：Slot 空间不足（160×200 放不下骰子+立绘+血条+能量+槽位+意图），需信息密度分层（见 Applicability Boundaries）。

## Approach

### 1. 场景结构改造（`.tscn`）

```
BattleScene (Control)
├── Background
│   ├── EnemyArea: VBoxContainer  (右侧, anchors 右边, 垂直居中)
│   ├── PlayerArea: VBoxContainer (左侧, anchors 左边, 垂直居中)
│   └── HandArea: Control         (中间底部, 手牌区)
├── DeckInfo                      (底部偏左, 牌库)
└── EndTurnButton                 (中间右下)
```

- `PlayerArea`: `Control` → `VBoxContainer`（`alignment = CENTER` 垂直居中，`separation` 控制多角色间距）。
- `EnemyArea`: `HBoxContainer` → `VBoxContainer`（同理）。
- `HandArea` 移到中间底部，不与角色列冲突。

### 2. Slot 内部结构（紧凑常态）

每个 `PlayerSlot` / `EnemySlot`（约 160×200）内部自上而下：

```
┌──────────────┐
│  [骰1][骰2]  │  骰子栏（60×66，挂 Slot 顶部）
├──────────────┤
│    立绘      │  角色立绘（缩小适配 Slot 宽）
├──────────────┤
│ HP ████ 50/50│  血条
├──────────────┤
│ 能量5 槽位2  │  能量/槽位（整合进 Slot，不再浮动）
├──────────────┤
│ [意图:攻击5] │  仅敌人 Slot
└──────────────┘
```

### 3. 资源指示器定位到对应 Slot

骰子栏不再用屏幕绝对坐标，改为相对 Slot 定位：

```gdscript
# 骰子栏挂在 Slot 内顶部居中（非 root_node 全局浮动）
slot.add_child(dice_bar)
dice_bar.position = Vector2((slot.size.x - dice_bar.size.x) / 2.0, 0)
# 或挂在 Slot 上方：
dice_bar.global_position = Vector2(
    slot.global_position.x + (slot.size.x - dice_bar.size.x) / 2.0,
    slot.global_position.y - dice_bar.size.y - 4
)
```

### 4. 骰子尺寸适配 Slot 宽度

2 个骰子水平排列放进 Slot：`2 × dice_w + separation ≤ slot_w`。如 Slot 宽 160，骰子 60×66 + separation 10 → 130 < 160 ✓（原 76×84 → 162 > 160 放不下，需缩小）。

### 5. 多角色扩展

```gdscript
# 先 1 个玩家 Slot
var slot1 = _create_player_slot(player1)
player_area.add_child(slot1)
# 后续加角色只需：
var slot2 = _create_player_slot(player2)
player_area.add_child(slot2)  # VBox 自动垂直排列，无需改结构
```

### 6. 信息密度分层（Slot 装不下时）

若角色信息量大到单个 Slot 装不下所有信息，采用**紧凑常态 + 选中弹出详细信息框**：
- 常态 Slot 只显示：骰子 + 立绘 + 血条 + 蓝量条 + buff 小图标（紧凑）。
- 选中角色/选中骰子时，在对应侧上方弹出半透明详细信息框（HP/能量/槽位/护甲/buff 详情/速度）。
- 点击空白消失，但操作时（打牌、点按钮）不消失。

## Faster Next Time

- **资源指示器一律挂对应角色 Slot，不要全局浮动硬编码坐标**：骰子栏/能量球/buff 栏定位用 `slot.global_position + 偏移`，多角色时自动正确。
- **角色区用 VBox 居中，不要单个 Control + 硬编码位置**：`VBoxContainer` + `alignment=CENTER` 自动处理垂直居中和多角色排列。
- **多角色结构先建后用**：即使当前只有 1 个角色，也用 VBox + Slot 结构，后续加角色零结构改动。
- **左右对称用同种容器**：PlayerArea 和 EnemyArea 都用 VBoxContainer（垂直排列），不要一个 HBox 一个 Control。
- **骰子尺寸先算 Slot 宽**：`N × dice_w + (N-1) × sep ≤ slot_w`，放不下就缩小骰子而非放大 Slot。
- **中间区域留给战场特效 + 手牌**：左右角色列占两边，中间竖向空间给伤害数字/卡牌飞行轨迹/状态提示。
- **重构前先做代码耦合调研**：改 `.tscn` 节点路径/容器类型前，先 grep 所有 `get_node` 硬编码路径，按四类清单同步改代码（见 2026-10-28-godot-tscn-refactor-code-coupling-survey-checklist）。
- **删死节点消除遮挡**：`.tscn` 里遗留的模板节点（如 `CardTemplate`）若代码不引用，直接删除，避免与浮动元素位置重叠造成"小框遮挡"（见 2026-10-28-dead-node-visual-occlusion-tscn-pitfall）。

## Applicability Boundaries

**适用**：
- 回合制/卡牌战斗游戏、Roguelike 战斗界面。
- 需要同时展示我方多角色 + 敌方多角色 + 手牌的场景。
- 资源指示器（骰子/能量/buff）需与具体角色绑定的需求。
- 多友方角色是未来需求需结构预留的场景。

**不适用**：
- 单人主角无多角色扩展需求的战斗（单个 Control 更简单）。
- 实时动作游戏（角色位置随战斗动态移动，非固定槽位）。
- 非战斗 UI（如菜单、设置面板布局需求不同）。
- 角色信息极少（只有立绘+血条），无需槽位化整合。

**重新评估条件**：
- 若角色信息量大到紧凑 Slot 也装不下 → 启用"紧凑常态 + 选中弹出详细信息框"分层（本 session 已设计但未落地，需实测验证）。
- 若战斗需要角色位置动态变化（如位移技能）→ 固定槽位布局不适用，改用自由定位 + 物理引擎。
- 若屏幕极窄（手机竖屏）→ 左右对峙空间不足，改用上下分布（敌方在上、我方在下、手牌底部）。

## Evidence or Examples

- 项目 `card`（Godot 4 卡牌战斗游戏）`BattleScene.tscn` 重构，commit `9456af71`：
  - `PlayerArea`: `Control` → `VBoxContainer`（左侧垂直居中）。
  - `EnemyArea`: `HBoxContainer` → `VBoxContainer`（右侧垂直居中）。
  - 骰子缩小 76×84 → 60×66，定位从全局 `(140, 413)` 改为对应 Slot 内顶部。
  - 玩家信息面板（能量/槽位）整合进 `PlayerArea` 内部，不再右侧浮动。
  - 删除所有 emoji（`⚔`/`🛡` → 纯文字"攻击"/"防御"，`target_marker.gd` 的 `⚔` → "攻"）。
  - `HandArea` 移到中间底部，`EndTurnButton` 移到中间右下。
- 验证：SceneTree + 临时 autoload 脚本截图，analyzeImage 确认小框遮挡已修复、骰子在玩家上方、左右分布成立、emoji 已删（见 2026-10-28-godot-ui-runtime-verify-scenetree-autoload-nav）。
- 用户需求演进过程：初始提"骰子左侧小框被遮挡" → 调研发现死节点 + 浮动定位冲突 → 用户提"多友方角色、骰子在对应角色上方、整合信息面板" → 用户提"左右分布，左友方垂直居中，右敌方垂直居中" → 用户提"紧凑常态 + 选中弹出详细信息框"（未落地）。
- 未落地部分：详细信息框组件（选中角色时弹出半透明完整信息）在 session 中为 pending todo，设计已确认但未实现验证。