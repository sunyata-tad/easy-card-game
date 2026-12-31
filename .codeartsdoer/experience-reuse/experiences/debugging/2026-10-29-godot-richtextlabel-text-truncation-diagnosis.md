---
id: 2026-10-29-godot-richtextlabel-text-truncation-diagnosis
title: "Godot RichTextLabel/Label 文本截断不可见根因诊断清单"
category: debugging
nature: methodology
created_at: 2026-10-29T21:48:47
updated_at: 2026-10-29T21:48:47
tags: [Godot4, RichTextLabel, Label, 文本截断, autowrap, fit_content]
keywords: [Godot 4, RichTextLabel, Label, text truncation, clip, autowrap_mode, fit_content, font_size, 节点尺寸, 行数计算, scale 放大, BBCode, 文本裁剪, 卡牌描述, UI 文本]
problem_patterns: [长文本后半段不可见, autowrap 开启仍截断, 悬停放大后截断依旧, 背景面板有空间但文本节点未占满]
source_sessions: [ses_e78a96d24ffeOo1PckZdcQkIii]
project: card
severity: medium
quality_score: 82
hit_count: 1
last_hit_at: 2026-11-02T22:11:56
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-08-godot-control-size-excludes-scale-custom-marker, 2026-10-22-richtextlabel-bbcode-bold-font-size-override]
---

# Godot RichTextLabel/Label 文本截断不可见根因诊断清单

## Scenario

Godot 4 UI 中文本节点（RichTextLabel / Label）显示较长文本时，部分内容被裁剪不可见。需在多个可能因素中快速定位根因：节点尺寸不足、未启用自适应高度、字体相对宽度偏大、autowrap 未开启，或误以为悬停 `scale` 放大能显示更多内容。常见于卡牌描述、tooltip、固定尺寸面板内的长说明文本等场景。

## Key Signals

1. **文本末尾缺失**：长描述的后半段看不到，节点区域内只显示前几行。
2. **autowrap 已开启仍截断**：`autowrap_mode` 非 0（已按词/字换行），但纵向超出节点高度的部分被裁剪。
3. **悬停放大后截断依旧**：对含文本节点的 Control 做 `scale` 放大（如 1.3×），被裁剪的行依然不可见——放大只放大渲染像素，不增加可显示行数。
4. **背景面板有富余空间**：文本节点的父面板/背景区域明显比文本节点大，文本节点 offset 未撑满可用空间。
5. **无报错无警告**：RichTextLabel/Label 不会提示内容被裁剪，需主动计算容量。

## Essence

文本截断由**节点的本地布局尺寸（offset / size）**决定，而非渲染时的 `scale`。RichTextLabel/Label 的换行和裁剪都在本地坐标系计算：

- **每行可容纳字数** ≈ `floor(节点宽度 / 字体大小)`
- **可显示行数** ≈ `floor(节点高度 / (字体大小 + 行间距))`
- **所需行数** = `ceil(纯文本字符数 / 每行字数)`（BBCode 标签如 `[b][/b]` 不占显示宽度，计算前需先去除）

当所需行数 > 可显示行数时，超出部分被默认裁剪。`scale` 变换只缩放渲染输出，不改变本地布局尺寸（依据：`Control.size` 不含 scale，见 related_experiences），因此放大**不能**让被裁剪的行变为可见。`fit_content = true` 可让节点高度随内容自适应，是解决纵向截断的正路之一（但需配合容器 size_flags 或锚点才能生效）。

## Approach

按以下优先序逐项排查（口诀：**尺寸 → autowrap → fit_content → 字体vs宽度 → 背景空间 → scale 无效**）：

1. **读取节点尺寸**：从 tscn 的 `offset_left/right/top/bottom` 或运行时 `size` 确认宽 × 高。
2. **确认 autowrap_mode**：`0`=关闭（横向溢出）、`1`=WORD、`2`=CHAR、`3`=WORD_SMART；未开启则长文本横向溢出而非换行。
3. **确认 fit_content**：未设置（默认 false）→ 节点高度固定，超出裁剪；`true` → 高度随内容增长。
4. **确认 clip_contents**：`true` 显式裁剪；RichTextLabel 默认裁剪超出区域的内容。
5. **估算容量**（核心计算）：
   - `每行字数 = floor(宽度 / 字体大小)`
   - `可显示行数 = floor(高度 / (字体大小 + 行间距))`（行间距常忽略，近似 `高度 / 字体大小`）
   - `所需行数 = ceil(纯文本字符数 / 每行字数)`（含 BBCode 时先去标签再数字符）
   - 若 `所需行数 > 可显示行数` → 确认截断，并算出被裁剪的行数/字数。
6. **检查背景面板空间利用率**：对比文本节点 offset 与父面板/背景的覆盖区域，确认是否有富余高度未被文本节点占用（offset 未撑满）。
7. **确认 scale 不是解药**：若有人想用悬停放大解决截断，直接否决——引用 `Control.size` 不含 scale 的原理，可显示行数不变。

**修复方向选择**（按侵入性从小到大）：
- 优先扩大文本节点 offset 撑满背景面板富余空间（零风险）。
- 或启用 `fit_content = true` 让高度自适应（注意父容器尺寸约束）。
- 或缩小字体以增加每行字数（权衡可读性）。
- 或为长文本增加独立 tooltip/详情面板（复用已有的悬浮框机制）。
- **不要**用 scale 放大来解决截断。

## Faster Next Time

- **先算两个数再对照文本长度**：`每行字数 = 宽度 / 字号`、`可显示行数 = 高度 / 字号`，10 秒内即可判断是否会截断。
- **去 BBCode 再数字符**：`[b]`、`[/b]`、`[color=...]` 等标签不占显示宽度但占字符数，直接数会高估所需行数。
- **背景面板富余空间是首选信号**：若背景比文本节点大很多，多半是 offset 未撑满，扩大 offset 即可，无需调字体或改结构。
- **悬停放大场景一眼否决**：看到"放大后还是截断"的描述，直接定位到 scale 不改布局尺寸，跳过 scale 相关排查。
- **检索 tscn 中的文本节点**：grep `autowrap_mode`、`fit_content`、`RichTextLabel`、`font_size` 快速审计所有文本节点的显示能力。

## Applicability Boundaries

- **适用**：Godot 4 中 RichTextLabel / Label 文本显示不全、末尾内容缺失的诊断。
- **适用**：含 BBCode 的 RichTextLabel（计算长度前先去除标签）。
- **适用**：存在 `scale` 放大交互的文本节点（用于否决"放大救截断"的误判）。
- **不适用**：文本横向溢出但不裁剪（`autowrap_mode = 0` 且 `clip_contents = false`，文本画出节点边界）——那是溢出而非截断，需另作处理。
- **注意**：`fit_content = true` 时高度自适应，但若父容器有最大尺寸限制仍可能裁剪；需配合 `size_flags_vertical = SIZE_EXPAND` 或锚点撑满。
- **注意**：行间距受主题 `line_separation` 影响，精确计算时应查 `theme_override_constants/line_separation`；粗略估算可忽略。
- **scale 推论依据**：`Control.size` 不含 `scale` 变换（见 `2026-10-08-godot-control-size-excludes-scale-custom-marker`），文本布局在本地坐标系，放大仅缩放渲染输出。

## Evidence or Examples

- 项目 `card` 中 `scenes/Card.tscn` 的 `DescLabel`（RichTextLabel）：offset `(24,144)` 到 `(136,193)` → **112×49px**，`font_size=13`，`bold_font_size=13`，`autowrap_mode=3`（WORD_SMART），`fit_content` 未设置，`bbcode_enabled=true`。
- 容量计算：每行字数 ≈ `112/13 ≈ 8` 字；可显示行数 ≈ `49/13 ≈ 3` 行 ≈ 24 字。
- 最长卡牌"杀意"纯文本 50 字符（`若目标意图不含攻击：造成其已损失生命值50%+10的伤害；若目标意图含攻击：对目标与自己各造成10伤害`）→ 需约 7 行，仅能显示 ~24 字，**后半被裁剪不可见**。
- 次长"薄葬"47 字符（含 `[b]` 标签，去标签后 47 字）同样截断约一半。
- 背景面板 `TextBg` 覆盖 y=104~196（高 92px），`DescLabel` 仅占 y=144~193（高 49px），**有 ~43px 富余空间未利用**——扩大 offset 即可缓解。
- `card_ui.gd` 中悬停 `scale=1.3`、选中 `SELECTED_SCALE=1.35`、手牌默认 `scale=0.72`，均**无法改变可显示行数**（本地布局尺寸 112×49 不变）。
- 同文件 `_show_buff_tooltip()` 弹出的关键词面板用 `fit_content=true` + 200px 宽 + `AUTOWRAP_WORD_SMART`，能完整显示内容——但只展示关键词标签（消耗/保留/固有）和 buff 说明，**不展示卡牌 description 本身**，故长描述仍依赖 DescLabel。
- 数据来源：`scripts/card_data.gd`（实际路径在 `scripts/` 而非 `scripts/data/`）的 `description` 字段，经 `get_description_text()` 替换 `{key}` 占位符后赋给 `desc_label.text`。