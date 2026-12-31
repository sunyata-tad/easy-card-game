---
id: 2026-09-09-card-drag-interaction-state-tracking
title: 卡牌拖拽交互中跨实例状态追踪与模式切换设计
category: coding-pattern
nature: technique
created_at: 2026-09-09T14:47:03
updated_at: 2026-09-09T14:52:39
tags: [Godot, 卡牌游戏, 拖拽交互, 状态追踪, 静态变量]
keywords: [Godot, card drag, static variable, interaction state, hand zone, target aiming, selection mode, drag mode, _interacting_card, cross-instance tracking]
problem_patterns: [跨实例状态同步, 拖拽与选中模式互斥, 手牌区域判定]
source_sessions: [ses_f9828b599ffehqTpG3dV8NTMlb]
project: card
severity: medium
quality_score: 82
hit_count: 4
last_hit_at: 2026-10-29T21:47:14
low_quality_hit_count: 0
tier: A
related_experiences: [2026-09-09-drag-arrow-residual-after-play, 2026-09-09-signal-never-emitted-due-to-missing-flag-set]
---

# 卡牌拖拽交互中跨实例状态追踪与模式切换设计

## Scenario

卡牌游戏中需要同时支持"拖拽打出"和"短按选中放大"两种交互模式。同一张卡牌在不同鼠标行为下应进入不同模式，且进入任一模式时必须防止其他卡牌被误激活。手牌区域形状不规则（排除左侧角色区、下方填满区），不能用简单矩形判定。

## Key Signals

- 多张卡牌同时放大：缺少跨实例状态追踪，每张卡牌独立判断 mouse_entered/exit，无法互斥
- 拖拽中误放大其他卡牌：鼠标拖拽经过其他卡牌时触发其 mouse_entered 信号
- 弃牌后仍处于选中模式：模式切换缺少明确的退出条件
- 手牌区域判定误触：用全屏矩形判定时，鼠标在角色区或填满区也被判定为"回到手牌"

## Essence

**跨实例互斥状态必须用静态变量追踪**。GDScript 中 `static var` 在所有同类实例间共享，适合记录"当前正在交互的唯一卡牌"。每个卡牌实例在进入交互前检查静态变量是否已被占用，退出时清空。

**模式切换应基于鼠标行为差异化判断**：
- 鼠标按下 + 移动距离超过阈值 → 拖拽模式（目标瞄准）
- 鼠标按下 + 释放且移动距离未超阈值 → 选中模式（放大展示）
- 拖拽中鼠标回到手牌区域 → 恢复拖拽模式（取消瞄准）

**手牌区域判定需用多边形或组合矩形**，不能用单一 `Rect2`，因为手牌区是不规则形状（排除左侧角色区、下方填满区）。

## Approach

1. 在卡牌类中声明静态变量追踪当前交互卡牌：
   ```gdscript
   static var _interacting_card: Card = null
   ```
2. `_gui_input` 中根据鼠标事件类型和移动距离区分模式：
   - `MOUSE_BUTTON_DOWN`：记录按下位置，暂不进入任何模式
   - `MOUSE_MOTION`：若移动距离超阈值且未在选中模式，进入拖拽模式，设置 `_interacting_card = self`
   - `MOUSE_BUTTON_UP`：若未进入拖拽模式，进入选中模式（放大 1.55x）
3. 进入交互前检查互斥：
   ```gdscript
   if _interacting_card != null and _interacting_card != self:
       return  # 已有其他卡牌在交互，忽略
   ```
4. 退出交互时清空静态变量：`_interacting_card = null`
5. 手牌区域判定使用组合矩形或 `Geometry2D.is_point_in_polygon()`，排除非手牌区域

## Faster Next Time

- 任何需要"同一时刻只有一个实例处于特殊状态"的交互，第一反应就应使用静态变量追踪，而非尝试用信号连接/断开来互斥
- 模式切换先画状态机图（拖拽模式 ↔ 选中模式 ↔ 无模式），明确每个事件的转换条件，再写代码
- 不规则区域判定优先考虑 `Geometry2D.is_point_in_polygon()`，组合矩形是退路

## Applicability Boundaries

- 适用于 Godot 4.x GDScript，`static var` 是 Godot 4 引入的特性
- 适用于同类多个实例需要互斥进入特殊状态的场景（卡牌、棋子、列表项等）
- 不适用于跨不同类实例的互斥（静态变量只在同类实例间共享，跨类需要 autoload 或单例）
- 不适用于需要同时多选的场景（互斥逻辑与多选冲突）

## Evidence or Examples

- 项目 `card` 中 `Card.gd` 使用 `static var _interacting_card: Card` 防止拖拽时误放大其他卡牌
- 选中放大倍数 1.55x，拖拽模式进入目标瞄准（显示箭头指向目标）
- 手牌区域判定排除左侧 20% 宽度（角色区）和下方 25% 高度（填满区）
- 鼠标从拖拽状态回到手牌区域时，取消目标瞄准恢复为普通拖拽，避免误打出