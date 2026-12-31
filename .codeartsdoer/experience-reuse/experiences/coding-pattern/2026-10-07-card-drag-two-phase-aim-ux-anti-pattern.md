---
id: 2026-10-07-card-drag-two-phase-aim-ux-anti-pattern
title: 卡牌拖拽两阶段瞄准（拖出→飞回→箭头瞄准→释放）反直觉，应统一为拖拽即跟随即瞄准
category: coding-pattern
nature: decision
created_at: 2026-10-07T02:59:35
updated_at: 2026-10-07T02:59:35
tags: [card-game, drag-aim, ux-anti-pattern, interaction-design, mouse-interaction]
keywords: [card game, drag to play, two-phase aim, arrow aiming, card flies back, drag area, unified drag, mouse follow, target selection, ux anti-pattern, interaction feel, 手感, 瞄准, 拖拽]
problem_patterns: [拖拽打出卡牌时两阶段流程反直觉, 拖出后卡牌飞回原位失去控制感, 箭头起点从卡牌原位而非鼠标位置导致箭头过长]
source_sessions: [ses_eeda300c6ffe9dIMe1ToePoqmf]
project: card
severity: medium
quality_score: 80
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences: [2026-09-09-card-drag-interaction-state-tracking, 2026-10-07-card-scale-tier-interaction-feel-tuning, 2026-10-07-hand-relayout-tween-skip-interacting]
---

# 卡牌拖拽两阶段瞄准（拖出→飞回→箭头瞄准→释放）反直觉，应统一为拖拽即跟随即瞄准

## Scenario

卡牌游戏中需要目标的卡牌（攻击牌）通过拖拽打出。一种常见实现采用**两阶段流程**：拖出手牌区 → 卡牌飞回原位 → 进入箭头瞄准模式 → 拖动箭头到目标 → 释放打出。用户反馈"伸出箭头时的感受可能存在问题，玩家拖动卡牌的区域太少了"。

## Key Signals

- 用户反馈"拖动不舒服""伸出箭头感受有问题""拖动区域太少"
- 拖出手牌区后卡牌**飞回原位**，用户视觉上失去对卡牌的控制感，只剩一根箭头
- 手牌区判定范围窄（如从手牌区左上角到屏幕右下角），敌人位于屏幕上方，拖到敌人需跨越大段距离
- 箭头起点是**卡牌原位**而非鼠标当前位置，导致箭头很长且方向不直观
- 拖出 y 坐标阈值（如 y<320）过早触发模式切换，用户还没拖到敌人就进入瞄准模式

## Essence

**两阶段拖拽-瞄准分离设计是 UX 反模式**。根本问题在于将"拖拽"和"瞄准"拆成两个独立阶段，中间插入"卡牌飞回原位"的过渡，破坏了用户对卡牌的持续控制感：

1. **控制感断裂**：卡牌飞回原位后，用户手里"空了"，只剩箭头，从"拖东西"变成"指方向"，认知负担突变
2. **空间浪费**：箭头从卡牌原位出发到鼠标，距离长且与用户手部移动方向不一致
3. **区域狭窄**：手牌区到敌人区的拖拽路径长，中间过早触发模式切换

**正确设计：统一为单阶段拖拽即跟随即瞄准**。卡牌始终跟随鼠标移动，拖到目标身上直接释放打出，箭头仅作辅助指示（从鼠标位置或卡牌当前位置指向目标），不作为独立交互阶段。

## Approach

1. **取消"卡牌飞回原位"过渡**：拖拽状态下卡牌始终跟随 `global_position = get_global_mouse_position()`（可用 lerp 平滑跟随）
2. **取消独立的瞄准模式**：拖拽过程中实时检测鼠标是否在目标区域（敌人 Area2D），高亮悬停目标
3. **释放即打出**：鼠标在目标上释放 → 对该目标打出；鼠标在非目标区释放 → 取消拖拽，卡牌回到手牌原位
4. **箭头辅助而非主导**：如需箭头，从卡牌当前位置（≈鼠标位置）指向最近目标，长度短、方向直观
5. **扩大拖拽判定区域**：拖出手牌区后不立即切换模式，允许在全屏范围内拖拽，仅在释放时判定是否在目标上

## Faster Next Time

- 设计卡牌拖拽交互时，第一反应应是"卡牌始终跟随鼠标"，而非"拖出某个区域后切换到另一种交互"
- 任何"拖拽中物体飞回原位"的设计都应立即警觉——这几乎必然破坏控制感
- 箭头/瞄准线起点应跟随鼠标或当前拖拽物位置，不应固定在原始位置
- 用 `Area2D.mouse_entered/exited` 在拖拽过程中高亮潜在目标，比"拖到特定区域才触发瞄准"更自然
- 交互模式切换越少越好：单阶段拖拽（跟随+检测目标+释放判定）优于多阶段（拖拽→瞄准→释放）

## Applicability Boundaries

- 适用于需要拖拽指定目标的卡牌/棋子/物品交互（卡牌游戏攻击牌、SRPG单位移动、物品拖到角色身上使用）
- 不适用于无需指定目标的拖拽（如拖拽到任意位置即打出，无目标选择）
- 不适用于触屏长按拖拽（触屏无 hover 状态，目标高亮需改用其他反馈）
- 本经验为设计分析与方向建议，统一方案尚未在项目中实施验证，落地时需结合具体框架的 Area2D/mouse 事件能力调整

## Evidence or Examples

- 项目 `card` 中 `card_ui.gd` 的 `_enter_target_aim_mode_from_drag`（406行）实现两阶段：拖出手牌区后卡牌飞回原位，进入箭头瞄准模式
- 箭头从卡牌原位指向鼠标（1001行），起点固定在 `original_position` 而非鼠标位置
- 手牌区判定 `_is_in_hand_area`：从 HandArea 左上角 (192, 320) 到屏幕右下角，敌人区在 y<200，拖拽路径跨越 120+ 像素
- 布局：EnemyArea 上方 (y<200)，PlayerArea 左下 (x:0-192)，HandArea 右下 (x:192-1152, y:320-516)
- 用户反馈原文："伸出箭头时的感受可能存在问题，玩家拖动卡牌的区域太少了。我们或许需要重新规划一下各个区域"
- 关联经验 `2026-09-09-card-drag-interaction-state-tracking` 已覆盖跨实例状态追踪和模式切换的**实现机制**，本经验聚焦于两阶段流程的 **UX 问题诊断与设计方向**