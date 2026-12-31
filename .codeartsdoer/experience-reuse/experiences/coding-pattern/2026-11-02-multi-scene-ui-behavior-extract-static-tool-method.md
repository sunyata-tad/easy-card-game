---
id: 2026-11-02-multi-scene-ui-behavior-extract-static-tool-method
title: 多界面同一套 UI 行为时抽取静态工具方法统一实现
category: coding-pattern
nature: technique
created_at: 2026-11-02T21:08:29
updated_at: 2026-11-02T21:08:29
tags: [ui-reuse, static-method, multi-scene, tooltip, deduplication]
keywords: [多界面复用, 静态工具方法, UI 行为统一, tooltip 抽取, 消除重复实现, create_tooltip_panels, free_tooltip_panels]
problem_patterns: [same-ui-behavior-duplicated-across-scenes, tooltip-logic-copy-pasted, drift-between-duplicate-implementations]
source_sessions: [ses_e63d9057cffefeVlw7B3mi3s5Y]
project: card
severity: medium
quality_score: 82
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-22-card-info-box-tooltip-keyword-explanation, 2026-10-30-unify-asymmetric-ui-display-component-keep-interaction-split]
---

# 多界面同一套 UI 行为时抽取静态工具方法统一实现

## Scenario

同一个 UI 行为（如"卡牌悬浮时在旁边显示关键词解释小框"）需要在多个界面出现：手牌/骰子（战斗中）、卡组配置界面（牌库）、战前卡牌选择界面。若每处独立实现，会产生三份近乎相同的代码（面板创建/样式/定位/释放），后续改一处忘改另两处导致行为漂移。

## Key Signals

- grep 同一个 UI 行为关键词（如 "PanelContainer.new()" + "StyleBoxFlat" + tooltip）出现在 3+ 个文件
- 各处实现略有差异（合并面板 vs 独立小框、点击触发 vs 悬浮触发），但本质是同一需求
- 一处修复 bug 后，用户在另一界面发现同样 bug（实现漂移信号）

## Essence

UI 行为的复用粒度应是"一套完整的创建+定位+释放逻辑"，而非"一个数据源类"。仅共享数据源（如 CardInfoBox 提供数据）不够，若各调用方各自渲染面板，样式/定位/生命周期管理仍会漂移。

解法：把"创建面板组 + 定位 + 返回面板列表"抽成静态工具方法，调用方只需传入锚点位置/尺寸/视口，得到面板列表挂到 canvas；释放时调配套的 free 方法。数据源 + 渲染逻辑 + 生命周期统一在一处。

## Approach

1. **识别重复**：grep 找到 3+ 处实现同一 UI 行为的代码，确认本质需求相同（差异只在触发方式/位置参数）。
2. **设计静态方法签名**（输入只含纯参数，不依赖调用方实例状态）：
   ```gdscript
   static func create_tooltip_panels(card, anchor_pos: Vector2, anchor_size: Vector2, viewport: Vector2, panel_width: int = 170) -> Array:
       # 返回 [panel1, panel2, ...] 已定位的面板列表，调用方 add_child 到 canvas
   static func free_tooltip_panels(panels: Array) -> void:
       # 遍历 queue_free 并清空数组
   ```
3. **把最成熟的实现迁入静态方法**：选已有实现中行为最正确的一版（如手牌的独立小框 vs 卡组配置的合并面板，选前者），把创建/样式/定位逻辑整体搬入。
4. **各调用方简化为两行**：触发时 `panels = CardInfoBox.create_tooltip_panels(...)` + `for p in panels: canvas.add_child(p)`；隐藏时 `CardInfoBox.free_tooltip_panels(panels)`。
5. **触发方式各界面可不同**：手牌用 mouse_entered/exited，卡组配置可用 hover，战前选择可用 hover——触发逻辑留在调用方，渲染逻辑统一。
6. **验证三处行为一致**：同一张卡在三界面悬浮，小框数量/内容/样式/相对位置应完全相同。

## Faster Next Time

- **看到 3+ 处相似 UI 代码立即抽静态方法**：不要等漂移 bug 出现才抽，第三处实现出现就是抽取信号。
- **静态方法签名只收纯参数**：不传 self/节点引用（除非必须 add_child），保证可被任何场景/类调用。
- **配套提供 free 方法**：创建和释放成对提供，避免调用方自己写释放逻辑漏掉 queue_free/is_instance_valid 检查。
- **数据源类同时承担渲染**：若已有 CardInfoBox 这样的数据源类，把渲染静态方法也放进去，而非新建工具类——减少类数量。

## Applicability Boundaries

- **适用**：
  - 同一 UI 行为在 3+ 界面出现
  - 渲染逻辑可纯参数化（不依赖调用方实例状态）
  - 各界面触发方式不同但渲染结果应一致
- **不适用**：
  - 各界面渲染结果应不同（如战斗中带动画、配置界面静态——应抽数据源但保留各自渲染）
  - 渲染逻辑强依赖调用方上下文（如需要访问调用方的特定节点树）
  - 仅 2 处且差异大（直接各自实现更清晰）
- **GDScript 注意**：静态方法不能访问实例成员，所有数据通过参数传入；`static var` 用于类级缓存（如已加载的 JSON 数据）。

## Evidence or Examples

本项目 `scripts/ui/card_info_box.gd`：
- 抽出 `static func create_tooltip_panels(card, anchor_pos, anchor_size, viewport, panel_width=170) -> Array` 和 `static func free_tooltip_panels(panels)`
- `scripts/ui/card_ui.gd:_show_buff_tooltip` 简化为调用静态方法（手牌/骰子行为不变）
- `scripts/deck_config_scene.gd:_on_card_hover_entered` 加 `_show_card_tooltip` 调用同一静态方法（从原来的合并面板 + 点击触发，改为独立小框 + 悬浮触发，与手牌一致）
- `scripts/pre_battle_card_select.gd` 同样接入
- 三处现在共享同一套创建/样式/定位/释放逻辑，改一处全改