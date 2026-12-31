---
id: 2026-10-30-godot-battle-endturn-button-reuse-state-dispatch
title: Godot 战斗界面 EndTurnButton 复用与状态分发模式
category: coding-pattern
nature: technique
created_at: 2026-10-30T15:14:30
updated_at: 2026-10-30T15:19:12
tags: [godot, button-reuse, state-dispatch, battle-ui, ui-controller]
keywords: [end-turn-button, show-end-turn-button, turn-prepare, player-select, state-machine, on-ui-end-turn-clicked, use-new-flow, ui-controller, battle-controller, dice-load, hand-visible]
problem_patterns: [button-role-reuse, state-driven-dispatch, hidden-interaction-flow]
source_sessions: [ses_e7921d4fdffe16XRwgdQnZ1uhA]
project: card
severity: medium
quality_score: 84
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-22-card-battle-core-rules-no-energy-yugioh-draw, 2026-10-07-godot-card-fan-hand-layout-algorithm, 2026-10-28-battle-ui-left-right-layout-multi-character-slot]
---

# Godot 战斗界面 EndTurnButton 复用与状态分发模式

## Scenario
在具有多阶段回合流程的战斗系统中（如"回合准备 → 玩家选牌 → 结算"），需要在不同阶段向玩家提供不同的操作入口按钮。直接为每个阶段创建独立按钮会导致 UI 拥挤、布局重复、生命周期管理复杂。该模式出现在使用状态机驱动回合流程的 Godot 战斗项目中。

## Key Signals
- 战斗场景 `.tscn` 中只定义了一个 `EndTurnButton`，但实际游戏体验中按钮文字会在"结束回合" / "回合准备" / "回合开始"之间切换
- 全局搜索找不到单独的"回合准备"或"回合开始"按钮创建代码
- 按钮点击后的行为随当前回合阶段不同而不同，但绑定的是同一个 `pressed` 信号
- 按钮有时灰色不可点（结算阶段），但节点始终存在

## Essence
**模式：单一按钮节点 + 动态文字 + 状态机分发**

按钮的语义角色由状态机当前状态决定，而非由按钮自身决定。按钮只是一个输入入口，真正的行为分发在 controller 层按状态分支执行。这样避免了多按钮的布局冲突和生命周期管理，代价是按钮语义隐式化（看场景文件无法直接知道按钮在每个阶段做什么）。

关键约束：阶段间必须互斥（同一时刻只有一个阶段活跃），否则单一按钮无法承载多语义。

## Approach
1. 场景中定义单一按钮节点，绑定统一的 `pressed` 信号到 controller 的分发方法
2. 在 UIController 中提供 `show_end_turn_button(text: String, enabled: bool)` 方法修改文字和 `disabled` 状态
3. 在分发方法中按状态机当前状态分支：
   ```gdscript
   func _on_ui_end_turn_clicked() -> void:
       if use_new_flow and state_machine.is_turn_prepare():
           on_turn_prepare_clicked()  # 投骰 + 揭示速度
           return
       if use_new_flow and state_machine.is_player_select():
           on_turn_start_clicked()    # 进入结算
           return
       end_player_turn()              # 旧流程：结束回合
   ```
4. 每次状态切换时调用 `show_end_turn_button` 更新按钮文字与可用状态
5. 不可交互阶段（如结算中）设 `enabled=false`，视觉提示玩家不可操作

## Faster Next Time
- 新增回合阶段时，不要新建按钮；在 `_on_ui_end_turn_clicked` 中新增状态分支 + 在状态切换处调用 `show_end_turn_button` 更新文字
- 查找"某阶段按钮做了什么"时，不要搜按钮名，直接搜 `_on_ui_end_turn_clicked` 分发方法
- 按钮文字不匹配预期时，检查 `show_end_turn_button` 的调用点，确认状态切换时是否正确更新了文字


## Applicability Boundaries
- 适用于多阶段流程共用同一屏幕区域操作入口、且阶段间互斥的场景
- 不适用于需要同时显示多个操作按钮的场景（如同时可"攻击"和"防御"）
- 不适用于旧流程（`use_new_flow=false`），旧流程按钮固定为"结束回合"，无状态分发
- 骰子装载交互仅适用于 `use_new_flow=true` 且状态机处于 `PLAYER_SELECT` 状态
- 该模式牺牲了按钮语义的显式性：仅看场景文件无法判断按钮在各阶段的行为，必须阅读分发方法

## Evidence or Examples
- `scripts/battle/ui_controller.gd` 第 1747-1750 行 `show_end_turn_button(text, enabled)` 方法
- `scripts/battle/battle_controller.gd` 第 801-810 行 `_on_ui_end_turn_clicked` 分发逻辑
- 阶段-文字映射：`TURN_PREPARE` → "回合准备"(enabled)、`PLAYER_SELECT` → "回合开始"(enabled)、`RESOLVING` → "回合开始"(disabled)
- `scenes/BattleScene.tscn` 第 135-148 行 EndTurnButton 定义（右下角 anchors_preset=3，130×40）
- 骰子交互：`ui_controller.gd` 第 639-660 行 `_on_dice_input`（左键激活/取消，右键卸载）；第 667-693 行 `load_card_to_dice`（装载流程，含能量检查与飞入动画）
- 手牌区可见性：`BattleScene.tscn` 中 HandArea 无 `visible=false` 属性（对比 DeckInfo 第 115 行有 `visible=false`）；`ui_controller.gd` 中无 `show_hand` / `hide_hand` / `set_hand_visible` 方法
- 卡牌尺寸关联：`Card.tscn` 第 28 行 `custom_minimum_size = Vector2(160, 210)`；`ui_controller.gd` 第 388 行 `original_scale = Vector2(0.72, 0.72)`；`hand_layout_presets.gd` 第 7 行 `CARD_WIDTH := 115.0`
- 动态按钮（不复用）：`battle.gd` 第 34-42 行秒杀按钮（仅 test_mode）、第 50-58 行遗物按钮（始终显示），这两个是独立创建的 `Button.new()`，定位左上角- 同会话附带记录的项目约束（与按钮复用模式无直接关系，仅供同项目后续任务参考）：
  - 骰子-手牌装载交互：骰子左键激活（设 `_active_dice_index`）→ 点击手牌卡牌 → `load_card_to_dice` 装载 → 卡牌飞入骰子动画 → 手牌移除；右键卸载。敌人骰子左键不响应
  - 手牌区可见性：手牌区一直可见，无 `show_hand` / `hide_hand` 方法。不要假设有显隐控制；若需隐藏手牌需自行新增
  - 卡牌尺寸修改：`Card.tscn` 原始尺寸与 `HandLayoutPresets.CARD_WIDTH` 必须同步，`CARD_WIDTH` 对应缩放后宽度（原始 160 × 0.72 ≈ 115）