---
id: 2026-11-02-ui-semantic-color-palette-progressive-migration
title: UI 语义文本色板建立后应渐进式迁移——色板就绪不等于批量替换现有硬编码
category: coding-pattern
nature: technique
created_at: 2026-11-02T22:42:36
updated_at: 2026-11-03T13:31:05
tags: [颜色管理, 语义色板, 渐进式迁移, UI主题, 可读性]
keywords: [语义色板, TEXT_COLORS, positive, negative, info, warn, gold, muted, 颜色常量, 硬编码 Color, 批量替换风险, 渐进式迁移, 对比度回退, add_theme_color_override, 分类着色可读性, UIStyle]
problem_patterns: [color-hardcode-scattered, palette-built-but-batch-replace-risk, category-color-low-contrast-on-dark-bg]
source_sessions: [ses_e63678615ffeYVU6IbmLR6xsDl]
project: card
severity: low
quality_score: 83
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences: [2026-11-02-rarity-display-attribute-single-source-vs-multi-duplicate, 2026-10-28-pixel-ui-style-migration-three-options-tradeoff, 2026-10-30-data-driven-field-chain-audit-no-hardcode, 2026-11-03-godot-theme-default-color-vs-script-override-business-attribute]
---

# UI 语义文本色板建立后应渐进式迁移——色板就绪不等于批量替换现有硬编码

## Scenario

项目 UI 颜色管理长期处于"硬编码散落"状态：grep `Color(` 在 UI 脚本中有数百处匹配，而样式单例（如 UIStyle autoload）只集中了极少数常量。当决定建立语义化文本色板（如 `positive`/`negative`/`info`/`warn`/`gold`/`muted`/`default`）来统一管理文本颜色时，一个常见冲动是"色板建好就一次性把所有 `Color(...)` 替换为 `UIStyle.text_color("xxx")`"。

这种批量替换在大型 UI 代码库中风险很高：每一处 `Color()` 都绑定着具体的视觉语义（数值浮动、buff 描述、按钮态、面板边框……），盲目全局替换容易把"故意为之的局部色"误换成"语义色板里的近似色"，引入难以逐一定位的视觉回退。

## Key Signals

出现以下信号时，应采用"色板就绪 + 渐进式迁移"而非"建好即批量替换"：

1. **硬编码 `Color()` 匹配数远大于样式单例常量数**（如 207 vs 4）：说明颜色管理基本是散落状态，一次性替换影响面太大。
2. **各处 `Color()` 的语义异质**：有的是文本色、有的是边框色、有的是背景色、有的是阴影色——它们不应全部进入"文本色板"，强行替换会语义错位。
3. **项目正在同时进行其他改动**：批量替换会产生巨大的 diff，淹没真正有意义的改动，且难以 code review。
4. **没有逐处的视觉验证手段**：若无法在替换后对每一处变色都做截图对比，批量替换即盲改。

## Essence

色板建立和色板应用是两个独立步骤，不应耦合在一次提交里：

- **色板建立**：在样式单例中定义语义键 → 颜色值的映射（如 `TEXT_COLORS = {"positive": Color(0.3,0.8,0.3), "negative": Color(1.0,0.3,0.3), ...}`）+ 辅助方法（`text_color(key)` 带默认回退）。这一步零风险，只是新增常量。
- **色板应用**：把现有 `Color(...)` 逐处替换为 `text_color("xxx")`。每处替换都需要确认语义匹配，是有风险的改动。

核心结论：**色板就绪后，新增 UI 文本/数值浮动时用语义键引用即可；旧硬编码在后续触及该处代码时顺手替换，或在专门的"颜色清理"迭代中分批替换并逐批验证。** 不要为了"统一"而一次性全局替换。

## Approach

### 1. 建立语义文本色板（零风险新增）

在样式单例（如 UIStyle autoload）中定义：

```gdscript
const TEXT_COLORS := {
    "positive": Color(0.3, 0.8, 0.3),   # 增益绿
    "negative": Color(1.0, 0.35, 0.35), # 减益红
    "info":     Color(0.4, 0.85, 1.0),  # 提示蓝
    "warn":     Color(1.0, 0.7, 0.2),   # 警告橙
    "gold":     Color(1.0, 0.85, 0.5),  # 强调金
    "muted":    Color(0.62, 0.62, 0.7), # 次要灰
    "default":  Color(0.9, 0.88, 0.85), # 默认亮文本
}

static func text_color(key: String) -> Color:
    return TEXT_COLORS.get(key, TEXT_COLORS["default"])
```

### 2. 分类着色文本的可读性回退（关键决策）

当按分类值（稀有度/品质/等级）着色 **文本** 时，不能直接把分类色用作字体色——浅色分类值（如灰 0.6,0.6,0.6、浅灰 0.8,0.8,0.8）在深色背景上对比度不足，文字会糊掉。应提供独立的"名称色"方法，对低对比度分类回退到默认亮文本色：

```gdscript
static func rarity_name_color(rarity: String) -> Color:
    # 仅 uncommon 及以上用稀有度色突出；basic/common 回退到亮文本色保证可读
    if rarity in ["uncommon", "rare", "epic"]:
        return rarity_color(rarity)
    return TEXT_COLORS["default"]
```

判断依据：分类色亮度低于阈值（在目标深色背景上对比度不足）即回退。不要为了"每档都有色"而牺牲可读性。

### 3. 渐进式迁移旧硬编码（分批、低风险）

- **新增代码**：一律用 `UIStyle.text_color("positive")` 等语义键，禁止新增裸 `Color()`。
- **旧代码**：不主动批量替换。在后续因功能改动触及某处代码时，顺手把该处 `Color()` 换成语义键；或在专门的"颜色清理"迭代中按文件/按模块分批替换，每批替换后视觉验证。
- **验证**：替换后用 `grep "Color("` 监控剩余硬编码数下降趋势，而非要求一次性归零。

## Faster Next Time

- **建色板时只新增常量，不改任何现有 `Color()` 调用**：这一步可以独立提交，零风险，立即为后续新代码提供引用入口。
- **新增 UI 文本时强制用语义键**：在 code review 中把"新增裸 `Color()`"列为异味，从源头止住散落。
- **分类着色文本先算对比度**：把分类色直接用作字体色前，目测或计算其在背景上的对比度；亮度低的分类回退到默认亮文本色。
- **不要设"硬编码归零"为短期目标**：207 处 → 0 处不是一次性任务，而是长期漂移过程；用 grep 监控下降趋势即可。
- **区分文本色板与边框/背景/阴影色板**：`TEXT_COLORS` 只收文本色；边框色、背景色、阴影色各有其语义，不应混入同一色板，否则批量替换时语义错位。

## Applicability Boundaries

- **适用**：项目 UI 颜色长期硬编码散落（`Color()` 匹配数 >> 样式单例常量数），需要建立语义色板但无法一次性替换所有旧代码。
- **适用**：分类系统（稀有度/品质/等级）的显示色需用作文本色时，浅色分类在深色背景上对比度不足。
- **不适用**：项目从零开始、尚无硬编码积累——直接全程用语义键，无需渐进式迁移。
- **不适用**：硬编码数量很少（< 20 处）且语义同质——可以直接一次性替换并验证。
- **不适用**：某处 `Color()` 是动态计算的结果（如根据数值插值出的颜色）——不应替换为静态语义键，应保留为计算表达式。
- **重新评估条件**：若旧硬编码集中在单一模块且该模块即将重构，可在重构中一次性替换该模块的 `Color()`，其余模块仍渐进式。

## Evidence or Examples

card 项目（Godot 4 卡牌游戏）2026-11-02 实施字体颜色分级系统时的事实：

- **现状**：grep `Color(` 在 `.gd` 文件中共 207 处匹配，分布在 `ui_controller.gd`/`deck_config_scene.gd`/`pre_battle_card_select.gd`/`card_ui.gd`/`card_info_box.gd`/`relic_list_panel.gd` 等几乎所有 UI 脚本；`scripts/ui_style.gd`（UIStyle autoload）仅集中了 4 个配色常量。
- **实施**：在 UIStyle 新增 `TEXT_COLORS`（7 个语义键）+ `text_color()` 辅助方法 + `rarity_name_color()`（basic/common 回退到 `COLOR_TEXT` 0.9,0.88,0.85，uncommon/rare/epic 用稀有度色）。
- **决策**：未强行替换 207 处硬编码，仅在新增/改动处引用语义键。后续新增 UI 文本/数值浮动时用 `UIStyle.text_color("positive")` 等引用，逐步替换旧硬编码。
- **验证**：Godot 4.7.1 headless 加载项目无脚本错误；grep 确认无遗留旧引用（`_get_rarity_color`/`_get_rarity_text`/裸 `RARITY_CN` 等本地定义已清除）。
- **配套经验**：`2026-11-02-rarity-display-attribute-single-source-vs-multi-duplicate` 记录了"为何要统一稀有度显示属性到单一来源"的诊断与方案取舍；本经验记录"统一后如何渐进式应用语义色板"的执行策略，两者互补。