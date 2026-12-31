---
id: 2026-10-29-godot-checkbox-hover-pressed-style-deformation
title: Godot 4 CheckBox/Button 的 hover_pressed 样式未设导致悬停按下时视觉变形——需统一四态
category: debugging
nature: pitfall
created_at: 2026-10-29T18:28:48
updated_at: 2026-10-29T18:41:18
tags: [godot, checkbox, button, hover-pressed, stylebox, ui-pitfall]
keywords: Godot 4, CheckBox, Button, hover_pressed, normal, hover, pressed, StyleBoxFlat, StyleBoxTexture, 四态, 样式变形, 悬停按下, theme.tres, 样式不一致, 主题
problem_patterns: CheckBox悬停时按下视觉变形, hover_pressed样式未设回退到不一致样式, 三态样式设了但第四态遗漏
source_sessions: ses_e78d4b5a9ffeymjD5UB9VfXpSK
project: card
severity: low
quality_score: 75
hit_count: 1
last_hit_at: 2026-11-01T21:55:10
low_quality_hit_count: 0
tier: A
related_experiences: []
---

# Godot 4 CheckBox/Button 的 hover_pressed 样式未设导致悬停按下时视觉变形——需统一四态

## Scenario
Godot 4 中为 CheckBox 或 Button 自定义主题样式时，开发者通常设 normal/hover/pressed 三态 StyleBox。但 Godot 实际有**第四态 hover_pressed**（鼠标悬停时按下），若未显式设置，该态会回退到引擎默认样式或与已设三态不一致的值，导致用户在悬停状态下按下控件时看到视觉跳变——边框颜色突变、圆角变化或大小闪烁。

## Key Signals
- CheckBox/Button 悬停时按下出现样式跳变（边框颜色/圆角/大小瞬间变化）。
- `theme.tres` 或代码中只设了 `normal`/`hover`/`pressed` 三个 StyleBox，缺少 `hover_pressed`。
- 松开鼠标后样式恢复正常（因为回到 hover 态），所以问题只在按下瞬间出现，容易被忽略。
- 用 `--headless` 截图测试难以复现（需要精确的 hover+press 同时状态）。

## Essence
Godot 4 的 CheckBox/Button 有 4 个独立视觉状态：`normal`、`hover`、`pressed`、`hover_pressed`。`hover_pressed` **不是 `pressed` 的子集**——它有独立的 style 属性槽位。未设时不会自动继承 `pressed` 的样式，而是回退到引擎默认值。开发者常犯的错误是只设 3 态（normal/hover/pressed），忘记第 4 态，因为 UI 设计中通常只考虑 3 种交互状态。

四态对应表：

| 状态 | 触发条件 | 常见遗漏 |
|------|---------|---------|
| normal | 默认 | ❌ |
| hover | 鼠标悬停 | ❌ |
| pressed | 按下（非悬停） | ❌ |
| hover_pressed | 悬停时按下 | ✅ 常被遗漏 |

## Approach
1. **识别问题**：手动悬停控件并按下，观察是否有样式跳变。
2. **在 theme.tres 中设全 4 态**：
   - 最简方案（无交互态视觉变化）：4 态用同一个 StyleBox。
   - 常见方案：`hover_pressed = pressed` 的样式（按下时不论是否悬停都一样）。
   ```ini
   # theme.tres 中 CheckBox 样式
   [theme]
   CheckBox/styles/normal = SubResource("StyleBoxFlat_xxx")
   CheckBox/styles/hover = SubResource("StyleBoxFlat_yyy")
   CheckBox/styles/pressed = SubResource("StyleBoxFlat_zzz")
   CheckBox/styles/hover_pressed = SubResource("StyleBoxFlat_zzz")  # ← 常遗漏
   ```
3. **代码设置方式**：
   ```gdscript
   checkbox.add_theme_stylebox_override("hover_pressed", pressed_style)
   ```
4. **验证**：悬停状态下按下控件，确认样式无跳变。

## Faster Next Time
- **设 Godot 按钮/复选框样式时，始终设全 4 态**（normal/hover/pressed/hover_pressed），不要只设 3 态。把"4 态"当作 checklist 项。
- **若 4 态视觉差异不大，直接 4 态用同一 StyleBox**，省去逐态设值的麻烦。
- **手动验证 hover+press**：截图测试难以覆盖，需手动悬停+按下确认。
- **检查 theme.tres 时搜索 `hover_pressed`**：grep 确认所有 Button/CheckBox 都设了该态。

## Applicability Boundaries
- **适用**：Godot 4.x 的 CheckBox、Button、OptionButton、MenuBar 等有 4 态 style 的控件；自定义主题样式的项目。
- **不适用**：使用引擎默认主题（不自定义样式）；控件不需要交互态视觉变化（4 态用同一 StyleBox 时设一次即可）。
- **Godot 版本**：验证于 Godot 4.7.1；4.x 系列一致；3.x 的 hover_pressed 机制可能不同。
- **注意**：`hover_pressed` 在 Godot 文档中常被简写为 `hover_pressed`，在 theme override API 中用 `"hover_pressed"` 字符串。

## Evidence or Examples
- 项目 `card`（Godot 4 卡牌游戏）中 CheckBox 悬停时按下出现边框样式跳变。检查 `theme.tres` 发现只设了 normal/hover/pressed 三态 StyleBoxFlat，缺少 hover_pressed。修复：将 4 态统一为同一 StyleBoxFlat（该 CheckBox 不需要交互态视觉变化），跳变消失。