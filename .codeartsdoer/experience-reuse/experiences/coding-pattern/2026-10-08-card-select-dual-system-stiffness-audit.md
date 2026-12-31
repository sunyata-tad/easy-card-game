---
id: 2026-10-08-card-select-dual-system-stiffness-audit
title: 卡牌选择界面双系统代码地图与手感生硬来源审查清单
category: coding-pattern
nature: pitfall
created_at: 2026-10-08T04:00:53
updated_at: 2026-10-08T04:00:53
tags: [godot, card-select, ux-stiffness, dynamic-ui, code-audit, gdscript]
keywords: [card_select, discard_select, is_select_mode, auto_confirm, enter_card_select_mode, enter_discard_select_mode, card-select-screen, discard-phase, flow-reversal, dynamic-ui-no-tscn, select-mode, choose-cards]
problem_patterns: [card-select-ui-stiff, dual-parallel-select-system]
source_sessions: [ses_ee81f0820ffebLJoN7MI6gEHmy]
project: card
severity: medium
quality_score: 84
hit_count: 13
last_hit_at: 2026-11-02T22:10:07
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-07-game-feel-diagnosis-from-code-audit, 2026-10-07-card-drag-two-phase-aim-ux-anti-pattern, 2026-10-07-hand-zone-drag-scroll-overflow]
---

# 卡牌选择界面双系统代码地图与手感生硬来源审查清单

## Scenario

卡牌游戏中"选择 X 张卡牌"类界面（弃牌攻击选牌、回合末手牌过多弃牌、卡牌效果选牌）手感生硬，需要从代码定位问题来源。典型触发：玩家反馈选牌交互"突兀""割裂""容易误操作"，或开发者准备优化卡牌选择界面手感前需要完整代码地图。本场景：Godot 卡牌游戏已有扇形手牌 + 拖拽打出 + 目标瞄准交互，但进入"选牌"模式后体验断裂。

## Key Signals

- 选择界面无独立 `.tscn` 文件 → 纯代码动态构建（`PanelContainer.new()` / `Button.new()`），搜索 `.tscn` 找不到入口
- `grep "is_select_mode"` 命中 `card_ui.gd` → 卡牌选择模式通过标志位切换，非独立场景
- `grep "enter_card_select_mode\|enter_discard_select_mode"` 命中两个不同函数 → 存在两套并行选择系统
- 选中卡牌 `modulate = Color(1, 0.7, 0.7, 1)` 淡粉色 → 在深色卡面（`CARD_BG_COLOR=Color(0.13,0.14,0.18,1)`）上对比度低，选中状态容易看漏
- `auto_confirm = true` → 选中即确认无反悔机会，误点即弃牌不可撤回
- 选择模式下 `_animate_hover` 直接 return → 悬停放大和 buff tooltip 被禁用，玩家无法阅读卡牌

## Essence

**卡牌选择界面存在两套并行系统，视觉割裂 + 交互不统一 + 选中反馈弱 + 选择模式禁用阅读功能 = 手感生硬的根源。**

两套系统对比：

| 系统 | 用途 | 视觉形态 | 入口函数 |
|------|------|----------|----------|
| `_card_select_*` | 从**手牌**中选牌（弃牌攻击、回合末弃牌、逆流选5张） | 复用手牌区卡牌节点，选中后 tween 飞到屏幕中央 | `enter_card_select_mode` / `enter_attack_card_select` |
| `_discard_select_*` | 从**弃牌堆/墓地**中选牌（逆流第二步） | 独立弹窗，纯文本 Button 列表（无卡牌图形） | `enter_discard_select_mode` |

**核心反模式**：选择模式下禁用了卡牌悬停放大（`_animate_hover` 在 `is_select_mode` 时 return）和 buff tooltip（`_show_buff_tooltip` 同样 return），玩家在"弃哪张"的决策场景中**信息不足**——这是手感生硬的最隐蔽来源，不是动画不够花哨，而是决策所需信息被切断。

## Approach

1. **定位选择界面代码**（无 `.tscn` 时）：
   - `grep -rn "is_select_mode\|_card_select_active\|enter_card_select_mode" scripts/` → 定位手牌选择系统
   - `grep -rn "enter_discard_select_mode\|_discard_select_panel" scripts/` → 定位弃牌堆选择系统
   - `grep -rn "auto_confirm" scripts/` → 找到"选中即确认"的触发点
2. **按 12 条生硬来源清单逐条审查**（见 Evidence 节完整清单，每条含代码行号）
3. **三个触发场景代码定位**：
   - 弃牌攻击：`battle_controller.gd` → `enter_attack_card_select`（`auto_confirm=true`，选中即提交）
   - 回合末弃牌：`battle.gd` → `enter_card_select_mode`（`min=0` 可跳过，取消按钮文字是"跳过"）
   - 卡牌效果（逆流）：`effect_resolver.gd` → 先 `enter_card_select_mode` 选5张手牌，再 `enter_discard_select_mode` 从墓地选至多3张（两套系统混用）
4. **优先级建议**（基于代码分析推断，未经实测）：
   - P0：解除选择模式下 `_animate_hover` / `_show_buff_tooltip` 的 return 守卫 → 让玩家选牌时能悬停阅读卡牌和 buff 详情
   - P1：统一两套系统交互范式 → 消除视觉割裂
   - P2：增强选中视觉反馈 → 边框高亮/光晕/勾选标记，替代单一淡粉色

## Faster Next Time

- 搜索卡牌选择界面时**不要找 `.tscn`**，直接 `grep "enter_card_select_mode\|enter_discard_select_mode"` 定位入口函数，再 `grep "is_select_mode"` 定位卡牌节点侧的交互守卫
- 优化选择界面手感前，先确认走的是哪套系统（`_card_select_*` 复用手牌区 vs `_discard_select_*` 独立弹窗），两套系统优化策略不同
- **最高优先级**：解除选择模式下 `_animate_hover` 和 `_show_buff_tooltip` 的 `is_select_mode` return 守卫——这是"选牌时无法阅读卡牌"的根源，比动画花哨度更重要
- 检查 `auto_confirm` 标志：若为 true，选中即提交无反悔，误操作风险高，考虑加确认步骤或撤销窗口
- 两套系统统一交互范式前，不要只优化其中一套，否则视觉割裂加剧
- 选中卡牌飞到屏幕中央（`center_y = vp_size.y/2 - card_node.size.y/2 - 50`）会遮挡战场，若后续需选目标（如弃牌攻击），考虑飞到屏幕底部或侧边

## Applicability Boundaries

- **适用**：Godot 卡牌/策略游戏中"选择 N 张卡牌"类界面手感优化；动态构建 UI（无 `.tscn`）的代码定位；存在多套并行选择系统的架构审查
- **不适用**：独立场景文件构建的选择界面（`.tscn` 存在时直接编辑场景树）；非卡牌类选择的 UI 优化；选择界面已重构为统一实现的项目
- **证据强度限制**：12 条生硬来源基于代码静态审查识别，尚未经玩家实测验证每条的体感影响程度；优先级排序基于代码分析推断，非 A/B 测试数据
- **重新评估条件**：若两套系统已合并为统一实现，本清单需重新审查；若选择模式已解除悬停/buff tooltip 禁用，第 6 条不再适用；若选中视觉反馈已增强（边框/光晕/勾选），第 1 条不再适用

## Evidence or Examples

- **完整代码地图**（本项目 `D:/游戏开发/项目文件/card/`）：
  - `scripts/battle/ui_controller.gd`：选择界面核心实现（行 36-49 状态声明、行 1158-1263 弃牌堆选择弹窗 `_build_discard_select_ui`、行 1265-1495 手牌选择模式 `enter_card_select_mode` / `_select_card` / `_on_card_select_confirm` / `_on_card_select_cancel` / `_exit_card_select_mode`）
  - `scripts/ui/card_ui.gd`：卡牌选择模式交互（行 33 `is_select_mode` 声明、行 232 `_animate_hover` 守卫、行 276/327 `_gui_input` 拖拽禁用、行 373-377 释放发射 `card_clicked`、行 667 `_show_buff_tooltip` 守卫）
  - `scripts/battle/battle_controller.gd`：弃牌攻击触发（行 247 `enter_attack_card_select`）+ 选择模式守卫（行 474 `_on_card_played`、行 546 `_on_ui_card_clicked`）
  - `scripts/battle.gd`：回合末弃牌触发（行 214-223 `_on_discard_phase_started` → `enter_card_select_mode`）
  - `scripts/battle/effect_resolver.gd`：逆流效果触发（行 355 `enter_card_select_mode` 选5张、行 372 `enter_discard_select_mode` 从墓地选3张）

- **12 条手感生硬来源清单**（每条含代码定位）：
  1. **选中视觉反馈单一且不明显**：`_select_card`（ui_controller.gd:1365-1393）仅 `modulate=Color(1,0.7,0.7,1)`（淡粉）+ `scale=1.1`，无边框/光晕/勾选标记/序号，深色卡面上对比度低
  2. **提示栏无入场动画**：`enter_card_select_mode` 中 `root_node.add_child(bar)` 后直接显示，`ColorRect(0,0,0,0.5)` 半透明黑底突然出现无淡入 tween
  3. **`_discard_select_*` 弹窗与手牌视觉割裂**：`_build_discard_select_ui`（ui_controller.gd:1173-1218）用纯文本 Button（`btn.text = "%s\n%s" % [card.name, card.get_description_text()]`），无卡牌图形/颜色/费用，与手牌区精美卡牌 UI 完全两种风格
  4. **选中即确认无反悔**：`enter_attack_card_select`（ui_controller.gd:1339-1340）封装 `enter_card_select_mode(prompt, 1, 1, callback, false, true)`，`auto_confirm=true` 选中1张立即 `_on_card_select_confirm()` 提交，`discard_attack_available` 立即置 false 不可撤回
  5. **取消按钮文字与语义混乱**：`enter_card_select_mode` 取消按钮文字是"跳过"（行1318）；`enter_attack_card_select` 把"普通攻击"按钮改成"取消选择"（行1343）；`_on_card_select_cancel` 中 `min==0` 时取消=确认提交空数组（行1465-1466），"跳过"和"确认不选"行为合并语义不清
  6. **选择模式下禁用悬停与 buff tooltip**：`card_ui.gd:232` `_animate_hover` 在 `is_select_mode` 时 return；`card_ui.gd:667` `_show_buff_tooltip` 同样 return → **选牌时无法放大阅读卡牌、无法查看 buff 详情**（决策信息不足）
  7. **选中卡牌飞到屏幕中央遮挡战场**：`_select_card` 中 `center_y = vp_size.y/2 - card_node.size.y/2 - 50`，多张时 `_reposition_selected_cards` 横向铺开遮挡敌人血条/战场信息，而弃牌攻击紧接着要选目标，视线被遮挡
  8. **手牌不重排导致"扯出"感**：`update_hand_display`（ui_controller.gd:434-436）选中卡牌 `continue` 跳过扇形重排，其他手牌仍在原扇形位置，选中卡牌单独飞到中央，中间留空隙
  9. **`end_turn_button` 禁用无提示**：ui_controller.gd:1327 `end_turn_button.disabled = true` 仅置灰，无 tooltip 说明为何不可点
  10. **确认按钮 disabled 无原因提示**：`_update_card_select_ui`（行1446）仅 `_card_select_confirm_btn.disabled = count < min`，未达最小值时置灰但无 tooltip 说明"还需选 X 张"
  11. **进入选择模式时无全屏遮罩/聚焦指示**：系统一只在顶部加 40px 高半透明黑条（`offset_top=10, offset_bottom=50`），战场其余区域无遮罩/无变暗，玩家可能未意识到进入选择模式，弃牌攻击时手牌外观几乎没变容易误操作
  12. **两套系统交互不统一**：系统一点击卡牌 toggle 选中飞到中央，系统二用 `btn.toggle_mode = true` 的 Button 切换按下态；确认/取消按钮样式位置一致但交互范式割裂，玩家在不同选择场景下要适应两套操作

- **选择模式守卫完备性**：`is_card_select_active()` 在 `battle_controller.gd:474/546` 和 `ui_controller.gd:333/361/533/538/1066` 多处守卫，保证选择模式下卡牌只能被"选中"不能被"打出/拖拽"，逻辑完备但无视觉提示告知"现在只能点击选中"

- **方法论来源**：本次代码审查采用了 `2026-10-07-game-feel-diagnosis-from-code-audit` 的"代码审查清单逐维度定位缺陷"方法论，将其应用于卡牌选择界面这一特定子系统，产出 12 条具体生硬来源