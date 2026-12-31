---
id: 2026-10-30-tooltip-async-await-position-timing-bug
title: 关键词悬浮框间歇性只显示部分——await process_frame 导致定位时序错乱，改预估高度 + 同步定位
category: debugging
nature: pitfall
created_at: 2026-10-30T17:52:24
updated_at: 2026-10-30T17:52:24
tags: [Godot, tooltip, async-await, layout-timing, get_combined_minimum_size, position]
keywords: [Godot, tooltip, 悬浮框, 间歇性bug, await process_frame, get_combined_minimum_size, 预估高度, 同步定位, 布局未完成, 面板重叠, 时序错乱, RichTextLabel, custom_minimum_size, 行数估算]
problem_patterns: [tooltip间歇性只显示部分内容, await process_frame后get_combined_minimum_size返回不准确, 多面板异步定位导致重叠]
source_sessions: [ses_e79428ec2ffegMdm1nM23nlaxS]
project: card
severity: medium
quality_score: 82
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-29-godot-layout-size-zero-call-deferred-read
  - 2026-10-22-richtextlabel-bbcode-bold-font-size-override
  - 2026-10-22-card-info-box-tooltip-keyword-explanation
---

# 关键词悬浮框间歇性只显示部分——await process_frame 导致定位时序错乱，改预估高度 + 同步定位

## Scenario

卡牌游戏中卡牌有多个关键词（如"力量""易伤""毒"），悬浮卡牌时需为每个关键词弹出独立的 tooltip 面板，垂直排列。实现方式是先创建所有面板添加到场景，然后 `await get_tree().process_frame` 等一帧让布局完成，再用 `panel.get_combined_minimum_size()` 获取每个面板的实际高度，依次设置 `position` 垂直排列。

这种实现出现间歇性 bug：**有时只显示部分关键词面板**，其他面板缺失或位置重叠。

## Key Signals

1. **间歇性显示不全**：同一个悬浮操作，有时显示全部关键词 tooltip，有时只显示 1-2 个，无规律。
2. **`await get_tree().process_frame` 在定位逻辑前**：创建面板后 await 一帧再定位，说明依赖布局完成后才读取尺寸。
3. **`get_combined_minimum_size()` 获取面板高度**：用此 API 读取布局后的实际高度，若布局未完成则返回 (0, 0) 或不准确值。
4. **多面板垂直排列**：`py += ts.y + 4` 依次累加高度定位下一个面板——若前一个面板高度为 0，后续面板位置全部重叠。

## Essence

根因链：

1. **`await get_tree().process_frame` 把定位推迟到下一帧**：当前帧创建面板并添加到场景，await 后在下一帧执行定位。
2. **下一帧时面板状态不确定**：期间其他逻辑（如 `_hide_buff_tooltip`、鼠标移动触发重新悬浮）可能修改/移除面板，`is_instance_valid(panel)` 检查会跳过已失效面板。
3. **`get_combined_minimum_size()` 在布局未完成时返回不准确**：RichTextLabel 的文本布局可能尚未完成，返回的高度为 0 或偏小。
4. **高度为 0 导致位置重叠**：`py += ts.y + 4` 中 `ts.y = 0`，下一个面板的 `py` 与前一个相同，视觉上重叠，看起来"只显示了一个"。

核心问题：**异步等待 + 依赖布局完成后才准确的 API = 时序不可控**。await 期间面板可能被修改，布局可能未完成，导致定位结果不确定。

## Approach

### 1. 预先估算面板高度（不依赖布局完成后才准确的 API）

```gdscript
var panel_width := 170
var chars_per_line := int((panel_width - 16) / 12.0)  # 12px 字宽，16px padding
var full_text := "%s：%s" % [info.name, info.desc]
var line_count := maxi(1, ceili(float(full_text.length()) / chars_per_line))
var panel_height := line_count * 16 + 16  # 16px 行高，16px padding
```

### 2. 创建时直接设置 custom_minimum_size 和 position（同步执行）

```gdscript
for info in infos:
    # 估算高度
    var panel_height := _estimate_panel_height(info, panel_width)
    # 创建面板
    var panel := PanelContainer.new()
    panel.custom_minimum_size = Vector2(panel_width, panel_height)  # 直接设置估算高度
    # ... 添加 RichTextLabel 等 ...
    canvas.add_child(panel)
    # 同步定位（不 await）
    if px + panel_width > vp.x:
        panel.position = Vector2(gp.x - panel_width - 14, py)
    else:
        panel.position = Vector2(px, py)
    if panel.position.y + panel_height > vp.y:
        panel.position.y = vp.y - panel_height - 6
    panel.z_index = 120
    py += panel_height + 4  # 用估算高度累加
```

### 3. 移除 `await get_tree().process_frame`

不需要等一帧让布局完成——预先估算的高度已经足够准确，`custom_minimum_size` 设定后面板尺寸一次到位。

## Faster Next Time

- **grep `await.*process_frame` 后跟 `get_combined_minimum_size` 或 `size`**：这种模式是时序 bug 嫌疑点——await 期间状态可能变化，布局 API 可能不准确。
- **预先估算尺寸替代布局后读取**：文本面板高度 = `行数 × 行高 + padding`，行数 = `ceili(text.length() / chars_per_line)`。比等布局完成更可靠。
- **`custom_minimum_size` 一次设定**：创建面板时直接设置 `custom_minimum_size = Vector2(width, estimated_height)`，不需要等布局完成后再读 `get_combined_minimum_size`。
- **多面板垂直排列用估算高度累加**：`py += estimated_height + gap`，不用 `get_combined_minimum_size().y`——后者在布局未完成时为 0，导致重叠。
- **间歇性 bug 先查异步时序**：同一个操作有时正常有时不正常，首先怀疑 `await` 导致的时序问题——await 期间的其他操作可能修改了依赖的状态。

## Applicability Boundaries

- **适用**：多面板/多 tooltip 垂直排列定位；面板内容是文本（可估算行数）；间歇性显示不全或位置重叠的 bug。
- **不适用**：面板内容包含动态高度的子元素（如自适应图片、可折叠区域）——此时无法预先估算高度，仍需等布局完成。但可用 `call_deferred` 替代 `await process_frame`（至少在同一帧末尾执行，减少跨帧干扰）。
- **估算精度**：`chars_per_line = (panel_width - padding) / char_width` 依赖字体度量。等宽字体（如像素字体）精确；比例字体需用 `font.get_string_size()` 更准。估算误差 ±1 行通常可接受（面板有 padding 余量）。
- **`get_combined_minimum_size` 不是不能用**：在无 await 的同步上下文中，且面板已添加到场景树并至少经过一次布局更新后，它返回的值是准确的。问题出在 `await` 跨帧 + 布局未完成的组合。

## Evidence or Examples

本项目（Godot 4.7.1 卡牌游戏 `card`）的 buff tooltip 修复（commit `9e490ef9`，`scripts/ui/card_ui.gd`）：

**修复前**：
```gdscript
# 创建所有面板
for info in infos:
    var panel := PanelContainer.new()
    panel.custom_minimum_size = Vector2(panel_width, 0)  # 高度设为 0，等布局自适应
    # ...
    tooltip_panels.append(panel)

await get_tree().process_frame  # 等一帧
var py := py_start
for panel in tooltip_panels:
    var ts: Vector2 = panel.get_combined_minimum_size()  # 读取实际高度
    panel.position = Vector2(px, py)
    py += ts.y + 4  # 用实际高度累加
```

**修复后**：
```gdscript
for info in infos:
    var full_text := "%s：%s" % [info.name, info.desc]
    var chars_per_line := int((panel_width - 16) / 12.0)
    var line_count := maxi(1, ceili(float(full_text.length()) / chars_per_line))
    var panel_height := line_count * 16 + 16  # 预估高度

    var panel := PanelContainer.new()
    panel.custom_minimum_size = Vector2(panel_width, panel_height)  # 直接设置
    # ...
    panel.position = Vector2(px, py)  # 同步定位，不 await
    py += panel_height + 4  # 用预估高度累加
```

- 移除了 `await get_tree().process_frame`，改为同步执行。
- 修复"有时只显示部分关键词"的间歇性 bug。
- 相关：`2026-10-29-godot-layout-size-zero-call-deferred-read` 讨论了布局尺寸为 0 的类似问题（用 `call_deferred` 读取）。