---
id: 2026-10-22-card-info-box-tooltip-keyword-explanation
title: 卡牌游戏关键词/buff 上下文解释悬停提示模式（CardInfoBox）
category: coding-pattern
nature: technique
created_at: 2026-10-22T21:00:00
updated_at: 2026-10-22T21:06:54
tags: [card-game, tooltip, keyword-explanation, hover, ui-pattern, godot]
keywords: [CardInfoBox, tooltip, hover, keyword, buff, explanation, card-description, RichTextLabel, Control, mouse_entered, mouse_exited, card-game-ui, contextual-help, dynamic-content]
problem_patterns: [card-keyword-too-complex-for-inline-text, buff-effect-not-self-explanatory, need-contextual-explanation-without-cluttering-card]
source_sessions: [ses_f3d554e82ffeeYrSTF0axxkSN8]
project: card
severity: medium
quality_score: 78
hit_count: 3
last_hit_at: 2026-11-05T00:59:07
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-22-card-text-normalization-mechanics-vs-explanation, 2026-10-22-richtextlabel-bbcode-bold-font-size-override, 2026-10-16-deck-builder-ui-dynamic-filter-search-persist]
---

# 卡牌游戏关键词/buff 上下文解释悬停提示模式（CardInfoBox）

## Scenario

卡牌游戏中卡牌描述常包含专有关键词（如"衡生"、"消耗"、"固有"）和 buff 效果（如"易伤"、"反击"）。这些术语对新手不直观，但在卡牌描述中逐个解释会使文本冗长。需要一个轻量级的上下文解释机制：卡牌描述保持简洁，玩家悬停时弹出小框查看关键词/buff 的详细解释。

## Key Signals

- 卡牌描述中出现专有名词（标签名、buff 名），新玩家不知道含义
- 在描述文本中加括号解释（如"衡生（回合结束不弃牌）"）导致文本过长溢出
- 已有 `tags.json` 和 `buffs.json` 定义文件，包含每个标签/buff 的 `description` 字段
- 卡牌 UI 已有 `mouse_entered` / `mouse_exited` 信号用于悬停缩放

## Essence

CardInfoBox 是一个轻量 Control 节点，根据卡牌的标签和 buff 动态生成解释内容，在卡牌悬停时显示、离开时隐藏。核心设计点：

1. **数据驱动**：从 `tags.json` 和 `buffs.json` 读取描述文本，不硬编码解释内容。新增标签/buff 时只需更新 JSON 文件，CardInfoBox 自动适配。

2. **动态内容构建**：根据当前卡牌实例的 `tags` 列表和 `active_buffs` 列表，动态创建 Label 子节点填充解释文本。无标签/buff 时不显示。

3. **悬停触发**：复用卡牌已有的 `mouse_entered` / `mouse_exited` 信号，在 enter 时构建并显示 CardInfoBox，exit 时隐藏。避免新增输入处理逻辑。

4. **定位策略**：CardInfoBox 定位在卡牌下方或上方（根据卡牌在屏幕中的位置自动翻转），避免遮挡卡牌本身。使用 `global_position` + `size` 计算偏移。

## Approach

1. **创建 CardInfoBox 类**：继承 `Control`，包含 `VBoxContainer` 作为内容容器。提供 `setup(card_data: CardData, active_buffs: Array)` 方法，根据卡牌标签和 buff 动态构建解释内容。
2. **从 JSON 读取描述**：`setup()` 中遍历 `card_data.tags`，对每个标签查 `tags.json` 获取 `description`；遍历 `active_buffs`，查 `buffs.json` 获取描述。为每条解释创建 `Label` 子节点加入 VBoxContainer。
3. **悬停绑定**：在卡牌 UI 的 `_ready()` 中连接 `mouse_entered` → `show_info_box()`、`mouse_exited` → `hide_info_box()`。`show_info_box()` 调用 `CardInfoBox.setup()` 并设 `visible = true`；`hide_info_box()` 设 `visible = false`。
4. **定位计算**：`show_info_box()` 中计算卡牌在屏幕中的位置，若卡牌在屏幕下半部则 CardInfoBox 显示在卡牌上方，否则显示在下方。用 `global_position.y + size.y` 或 `global_position.y - info_box.size.y` 决定 y 坐标。
5. **样式设置**：CardInfoBox 设半透明背景（`Color(0, 0, 0, 0.85)`）、内边距、圆角（如需）、解释文字用较小字号（如 12px）与卡牌描述（如 14px）区分。

## Faster Next Time

- 卡牌 UI 已有 `mouse_entered` / `mouse_exited` 信号时，**直接复用**，不要新增 `_input()` 处理鼠标位置判断。
- 标签/buff 描述已在 JSON 定义文件中时，**直接读取**，不要在代码中硬编码解释文本——新增标签时 JSON 加一条即可自动适配。
- CardInfoBox 内容为空（卡牌无标签无 buff）时**直接不显示**，避免弹出空框。
- 多张卡牌共用一个 CardInfoBox 实例（放在父容器上），不要每张卡牌各创建一个——节省节点数量。

## Applicability Boundaries

- **适用**：卡牌游戏中有专有关键词/buff 需要解释；已有标签/buff 的 JSON 定义文件含描述字段；卡牌 UI 已有悬停信号。
- **不适用**：关键词含义可通过图标直观表达（如用 🛡️ 表示格挡）；卡牌描述极简无专有名词；非 Godot Control 体系（HTML/React 可用 CSS tooltip 替代）。
- **重新评估条件**：若关键词数量超过 10 个导致 CardInfoBox 内容过长，需改为滚动或分页；若需在移动端使用，悬停不可用，需改为长按或点击切换。

## Evidence or Examples

**CardInfoBox 类结构**（`scripts/ui/card_info_box.gd`）：
```gdscript
extends Control

var _content_container: VBoxContainer

func _ready():
    _content_container = VBoxContainer.new()
    _content_container.set_anchors_preset(Control.PRESET_FULL_RECT)
    add_child(_content_container)
    visible = false

func setup(card_data, active_buffs: Array):
    _clear_content()
    # 添加标签解释
    for tag in card_data.tags:
        var tag_def = GameManager.get_tag_definition(tag)
        if tag_def and tag_def.has("description"):
            _add_explanation_line(tag_def.name, tag_def.description)
    # 添加 buff 解释
    for buff in active_buffs:
        var buff_def = GameManager.get_buff_definition(buff.id)
        if buff_def and buff_def.has("description"):
            _add_explanation_line(buff_def.name, buff_def.description)
    visible = _content_container.get_child_count() > 0

func _add_explanation_line(title: String, desc: String):
    var label = Label.new()
    label.text = "%s：%s" % [title, desc]
    label.add_theme_font_size_override("font_size", 12)
    _content_container.add_child(label)
```

**悬停绑定**（`scripts/ui/card_ui.gd`）：
```gdscript
func _ready():
    mouse_entered.connect(_on_hover_enter)
    mouse_exited.connect(_on_hover_exit)

func _on_hover_enter():
    _info_box.setup(card_data, _get_active_buffs())
    _position_info_box()

func _on_hover_exit():
    _info_box.visible = false
```

**定位计算**：
```gdscript
func _position_info_box():
    var card_bottom = global_position.y + size.y
    var screen_height = get_viewport_rect().size.y
    if card_bottom + _info_box.size.y > screen_height:
        # 卡牌在屏幕下半部，InfoBox 显示在上方
        _info_box.global_position.y = global_position.y - _info_box.size.y
    else:
        _info_box.global_position.y = card_bottom
    _info_box.global_position.x = global_position.x
```

**数据源**（`data/tags.json`）：
```json
{
    "Retain": {"name": "固有", "description": "回合结束时不弃置此牌"},
    "Exhaust": {"name": "消耗", "description": "打出后移除出本场战斗"},
    "Innate": {"name": "先天", "description": "战斗开始时必定在手牌中"}
}
```