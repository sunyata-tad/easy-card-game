---
id: 2026-10-22-card-text-normalization-mechanics-vs-explanation
title: 卡牌文本规范化：机械效果与解释文本分离 + BBCode 格式化
category: coding-pattern
nature: methodology
created_at: 2026-10-22T21:00:00
updated_at: 2026-10-22T21:00:00
tags: [card-text, normalization, bbcode, richtextlabel, ui-text, card-game]
keywords: [card-description, text-normalization, BBCode, RichTextLabel, bold-tag, mechanics-text, explanatory-text, tooltip-separation, card-data, json-description, Godot]
problem_patterns: [card-description-mixes-mechanics-and-explanation, text-too-long-for-card-area, inconsistent-text-formatting-across-cards]
source_sessions: [ses_f3d554e82ffeeYrSTF0axxkSN8]
project: card
severity: medium
quality_score: 75
hit_count: 1
last_hit_at: 2026-11-02T22:11:56
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-22-richtextlabel-bbcode-bold-font-size-override, 2026-10-22-card-info-box-tooltip-keyword-explanation, 2026-10-16-deck-builder-ui-dynamic-filter-search-persist]
---

# 卡牌文本规范化：机械效果与解释文本分离 + BBCode 格式化

## Scenario

卡牌游戏中卡牌描述文本常出现两类问题：（1）机械效果（如"造成 6 点伤害"）和解释性文本（如"此伤害不受减伤影响"）混在一起，导致描述过长溢出卡牌文字区域；（2）不同卡牌的文本格式不统一，有的用纯文本有的用 BBCode，关键数值未加粗导致视觉层次缺失。需要一套规范化方法使卡牌文本简洁、格式统一、关键信息突出。

## Key Signals

- 卡牌描述文本超过 2 行，在卡牌文字区域内被裁剪或溢出
- 同一关键词在不同卡牌中解释方式不同（有的在描述中加括号，有的无解释）
- 关键数值（伤害、格挡、抽牌数）与普通文字无视觉区分
- `Label` 节点不支持 BBCode 格式化，需改用 `RichTextLabel`
- 已有 `tags.json` / `buffs.json` 定义文件含描述字段，可移至 tooltip

## Essence

规范化的核心原则是"机械效果留在卡牌描述、解释文本移到 tooltip"：

1. **文本分离**：卡牌描述（`description` 字段）只保留机械效果（数值、动作、目标），如"造成 6 点伤害"、"抽 2 张牌"。解释性文本（机制说明、使用建议、例外情况）移到标签/buff 的 `description` 字段，通过 CardInfoBox tooltip 展示。

2. **BBCode 格式化**：卡牌描述使用 `RichTextLabel`（而非 `Label`），关键数值用 `[b]` 标签加粗，如"造成 [b]6[/b] 点伤害"。统一所有卡牌的格式化规则：数值加粗、关键词名加粗、普通文字不加粗。

3. **模板化描述**：同类效果使用统一描述模板。如伤害效果统一为"造成 [b]{value}[/b] 点伤害"，格挡效果统一为"获得 [b]{value}[/b] 点格挡"。避免"打出 6 伤害"和"造成 6 点伤害"混用。

4. **clip_contents 陷阱**：`RichTextLabel` 设 `clip_contents = true` 时会裁剪多行文字只显示 1 行。若需显示完整多行描述，移除 `clip_contents` 或设为 `false`，并确保文字区域大小足够。

## Approach

1. **审计现有文本**：遍历 `data/cards/*.json`，列出每张卡的 `description` 字段，标记包含解释性文本的卡牌（通常有括号、逗号长句、或超过 30 字的描述）。
2. **分离解释文本**：将解释性文本从 `description` 移到对应标签/buff 的 `description` 字段。如"衡生（回合结束不弃牌）"→ `description` 改为空或纯效果描述，"回合结束不弃牌"移到 `tags.json` 的 `Retain.description`。
3. **改用 RichTextLabel**：将卡牌场景中的 `Label` 节点替换为 `RichTextLabel`，设 `bbcode_enabled = true`。注意需显式覆盖 `bold_font_size` 使 `[b]` 标签内文字与普通文字同大小（详见相关经验）。
4. **应用 BBCode 模板**：为每张卡的 `description` 应用统一模板，关键数值用 `[b]` 包裹。可在 `CardData` 的 `get_formatted_description()` 方法中程序化生成，而非在 JSON 中硬写 BBCode。
5. **验证显示**：逐张卡检查 RichTextLabel 显示效果，确保无溢出、无裁剪、加粗生效。注意 `clip_contents` 必须为 `false`。

## Faster Next Time

- 规范化前**先定义描述模板**（伤害/格挡/抽牌/治疗各一个模板），再批量应用，避免逐张卡手动改格式。
- 用 `CardData.get_formatted_description()` 程序化生成 BBCode，而非在 JSON 中硬写 `[b]` 标签——JSON 保持纯文本，显示时再格式化。
- `Label` → `RichTextLabel` 替换后，**立即检查 `clip_contents`**——此属性默认裁剪多行文字是常见陷阱。
- 解释文本移到 tooltip 后，**在 JSON 定义文件中统一补设 `description` 字段**，不要在代码中硬编码解释。

## Applicability Boundaries

- **适用**：卡牌游戏中卡牌描述文本需规范化；有标签/buff 定义文件可承载解释文本；使用 Godot RichTextLabel。
- **不适用**：卡牌描述极简无解释需求（如纯数字卡）；非 Godot 项目（BBCode 是 Godot 特有格式）；无标签/buff 系统的简单卡牌游戏。
- **重新评估条件**：若卡牌描述需支持动态插值（如"{value} 点伤害"中 value 运行时计算），需在 `get_formatted_description()` 中做模板替换；若需多语言，BBCode 模板需配合翻译系统。

## Evidence or Examples

**规范化前**（`data/cards/counter_stance.json`）：
```json
{
    "name": "反击姿态",
    "description": "获得 3 点格挡。本回合受到攻击时，对攻击者造成 4 点反击伤害（反击伤害不受增伤影响）"
}
```

**规范化后**：
```json
{
    "name": "反击姿态",
    "description": "获得 3 点格挡",
    "tags": ["CounterStance"]
}
```
解释文本"本回合受到攻击时，对攻击者造成 4 点反击伤害"移到 `tags.json`：
```json
{
    "CounterStance": {
        "name": "反击姿态",
        "description": "本回合受击时对攻击者造成 4 点反击伤害（不受增伤影响）"
    }
}
```

**程序化 BBCode 生成**（`scripts/card_data.gd`）：
```gdscript
func get_formatted_description() -> String:
    var desc = description
    # 将数值加粗
    desc = desc.replace(str(get_effect_value("damage")), "[b]%d[/b]" % get_effect_value("damage"))
    desc = desc.replace(str(get_effect_value("block")), "[b]%d[/b]" % get_effect_value("block"))
    return desc
```

**RichTextLabel 配置**（`scenes/Card.tscn`）：
```
[RichTextLabel]
bbcode_enabled = true
clip_contents = false    # 必须为 false，否则多行文字被裁剪
bold_font_size = 14      # 显式覆盖，使 [b] 内文字与普通文字同大小
```