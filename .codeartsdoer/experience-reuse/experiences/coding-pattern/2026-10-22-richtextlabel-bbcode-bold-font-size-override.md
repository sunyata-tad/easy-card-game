---
id: 2026-10-22-richtextlabel-bbcode-bold-font-size-override
title: "Godot RichTextLabel BBCode [b] 粗体字号缩水：需显式覆盖 bold_font_size"
category: coding-pattern
nature: pitfall
created_at: 2026-10-22T20:23:48
updated_at: 2026-10-22T20:23:48
tags: [Godot4, RichTextLabel, BBCode, 字体, 卡牌文本]
keywords: [RichTextLabel, BBCode, bold font size, bold_font_size, font override, [b] tag, text formatting, Godot 4.x, 卡牌描述, 文本规范化]
problem_patterns: [BBCode粗体文字字号与普通文字不一致, RichTextLabel格式化后文字变小]
source_sessions: [ses_f3d554e82ffeeYrSTF0axxkSN8]
project: card
severity: medium
quality_score: 75
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences: []
---

# Godot RichTextLabel BBCode [b] 粗体字号缩水：需显式覆盖 bold_font_size

## Scenario

在 Godot 4.x 中使用 RichTextLabel 的 BBCode 功能对文本加粗（`[b]文字[/b]`），发现粗体文字的字号明显小于普通文字，导致同一行内文字大小不一致，视觉上像是粗体文字"缩水"了。这在卡牌描述、UI 标签等需要混合粗体和普通文字的场景中尤为明显。

## Key Signals

1. **粗体文字视觉偏小**：`[b]关键词[/b] 普通文字` 中，"关键词"的字号比"普通文字"小。
2. **无任何警告或报错**：RichTextLabel 不提示 bold_font_size 未设置。
3. **设置 font_size 不影响粗体**：即使设置了 `add_theme_font_size_override("font_size", 24)`，粗体文字仍然偏小。
4. **编辑器中同样复现**：在 tscn 中设置 BBCode 后运行，行为与代码中一致。

## Essence

RichTextLabel 的字体系统对普通文字和粗体文字使用**独立的 font override 槽位**：

- 普通文字：`theme_override_font_sizes/font_size`
- 粗体文字：`theme_override_font_sizes/bold_font_size`

当只设置了 `font_size` override 而未设置 `bold_font_size` override 时，粗体文字回退到默认主题的粗体字号（通常比 override 值小），导致视觉不一致。

这是 Godot 主题系统的设计：每种字体变体（normal、bold、italic、bold_italic）都有独立的 override 槽位，未覆盖的变体使用主题默认值而非 normal 的 override 值。

## Approach

### 方案：同时覆盖 font_size 和 bold_font_size

```gdscript
# ❌ 错误：只设 font_size，粗体文字偏小
var label = RichTextLabel.new()
label.bbcode_enabled = true
label.add_theme_font_size_override("font_size", 24)
label.text = "[b]关键词[/b] 普通文字"  # "关键词"字号偏小

# ✅ 正确：同时设 font_size 和 bold_font_size
var label = RichTextLabel.new()
label.bbcode_enabled = true
label.add_theme_font_size_override("font_size", 24)
label.add_theme_font_size_override("bold_font_size", 24)  # 关键！
label.text = "[b]关键词[/b] 普通文字"  # 两者字号一致
```

### 在 tscn 中设置

```
Inspector → Theme Overrides → Font Sizes →
  - font_size: 24
  - bold_font_size: 24  ← 必须显式设置
```

### 卡牌文本规范化模式

将卡牌描述中的关键词加粗、解释性文字用普通字号的模式：

```gdscript
# 卡牌描述：关键词加粗，数值加粗，其余普通
func format_card_text(card_data: Dictionary) -> String:
    var text = ""
    text += "[b]%s[/b]" % card_data.name  # 卡名加粗
    text += "\n"
    text += "造成 [b]%d[/b] 点伤害" % card_data.damage  # 数值加粗
    return text

# 设置 RichTextLabel 时必须同时覆盖两种字号
func setup_label(label: RichTextLabel, font_size: int = 18):
    label.bbcode_enabled = true
    label.add_theme_font_size_override("font_size", font_size)
    label.add_theme_font_size_override("bold_font_size", font_size)
```

## Faster Next Time

- **封装 RichTextLabel 创建**：写一个 helper 函数统一设置 font_size 和 bold_font_size，避免遗漏。
- **Code review 检查**：搜索 `add_theme_font_size_override("font_size"` 后检查同一处是否有 `bold_font_size` 覆盖。
- **tscn 检查**：在 Inspector 中展开 Theme Overrides → Font Sizes，确认 bold_font_size 已设置。
- **同时设置 italic 和 bold_italic**：若使用 `[i]` 或 `[b][i]` 标签，需额外覆盖 `italic_font_size` 和 `bold_italic_font_size`。

## Applicability Boundaries

- **适用**：Godot 4.x 项目中使用 RichTextLabel + BBCode + `[b]` 标签的场景，且通过 theme override 设置字号。
- **不适用**：使用自定义 Theme 资源（.tres）且已统一设置所有字体变体大小的场景；不使用 BBCode 的普通 Label。
- **版本约束**：Godot 4.x 全系列。Godot 3.x 的字体系统不同，此问题不存在。

## Evidence or Examples

- 项目 `card` 中卡牌描述使用 RichTextLabel + BBCode，`[b]` 标签内的卡名和数值文字比普通描述文字小约 30%。
- 设置 `add_theme_font_size_override("bold_font_size", 18)` 后，粗体和普通文字字号一致。
- Card.tscn 中需在 Inspector → Theme Overrides → Font Sizes 下同时设置 `font_size` 和 `bold_font_size` 为 18。
- 卡牌文本规范化：卡名和数值用 `[b]` 加粗，描述用普通文字，词条解释移到独立的 CardInfoBox 小框中。