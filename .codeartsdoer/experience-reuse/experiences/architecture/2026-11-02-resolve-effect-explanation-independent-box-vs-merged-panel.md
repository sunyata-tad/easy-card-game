---
id: 2026-11-02-resolve-effect-explanation-independent-box-vs-merged-panel
title: 结算时效果解释小框"每条独立成框"vs"按来源分类合并面板"的形态选择
category: architecture
nature: decision
created_at: 2026-11-02T21:14:56
updated_at: 2026-11-02T21:24:59
tags: [ui-structure, effect-explanation, resolve-flow, data-driven-ui, independent-box]
keywords: [结算小框, 效果解释, 独立成框, 合并面板, source-panel, 每条独立, 按分类合并, PanelContainer, VBoxContainer, resolve-animation, per-item-container, merge-vs-split]
problem_patterns: [design-intent-per-item-box-but-impl-merged-panel, array-input-single-container-return, lose-per-item-independence-for-simpler-code]
source_sessions: [ses_e63cf9c01ffeoGiyyl6II4tDk6]
project: card
severity: medium
quality_score: 86
utility_score: 80
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences: [2026-11-02-clash-paired-cards-tooltip-wing-layout, 2026-11-02-json-config-driven-replace-hardcoded-lambda-annotation, 2026-10-22-card-info-box-tooltip-keyword-explanation, 2026-10-30-source-annotation-callback-separated-from-numeric-hook]
---

# 结算时效果解释小框"每条独立成框"vs"按来源分类合并面板"的形态选择

## Scenario

卡牌游戏结算时，设计意图是"每个效果影响**单独一个小框**解释"（数据驱动，每个效果从配置自动生成一个独立小框，玩家能直观看到结算过程中受到了哪些独立影响）。但实现中常见退化是"按来源方分类合并成两个面板（player sources / enemy sources），每个面板内 VBoxContainer 放多个 Label"——多个效果挤在同一个框里，丧失了每条的独立性。

此偏差在"结算/审计/日志"类 UI 中反复出现：设计想要"每条数据一个独立卡片"，实现却退化为"按某维度分组 + 组内多行文本"，因为后者代码更简单（一个循环加 Label）。

## Key Signals

- 设计文档/需求说"每个影响单独一个小框"，但代码里是**一个面板内多个 Label**
- 函数签名是 `_create_xxx(src_texts: Array) -> PanelContainer`（**数组入参、单容器返回**）——这是合并模式的强信号；独立成框应返回 `Array[PanelContainer]`
- 调用方按分类维度拆分传入：`left_panel = _create_source_panel(sources.get("player", []))`、`right_panel = _create_source_panel(sources.get("enemy", []))`——按来源方分两组而非每条独立
- 视觉上多个效果挤在一个框里，无法单独定位/动画/淡入/交互每个效果
- 对比同项目正确实现：查看卡牌场景的 `_show_buff_tooltip` 为每个关键词创建独立 PanelContainer 并 append 到数组——这是独立成框模式

## Essence

核心区分：**"每条数据一个独立 UI 容器"** vs **"按分类维度分组，组内多行文本"**。

两种方案的权衡：

| 维度 | 每条独立成框 | 按分类合并面板 |
|---|---|---|
| 代码复杂度 | 较高（每条创建容器 + 独立定位） | 较低（一个循环加 Label） |
| 涌现式动画 | 支持（每条可依次淡入展示影响链） | 不支持（整框统一动画） |
| 对拼/并排拆分 | 支持（每条可独立推到卡牌左/右侧） | 不支持（合并面板无法拆分） |
| 每条独立交互 | 支持（如点击查看某效果详情） | 不支持 |
| 数据驱动纯度 | 高（每条数据 → 一个 UI 元素，1:1） | 中（数据 → 文本行，丢失容器独立性） |

设计意图选择**独立成框**的理由：
1. **涌现式体验**：每个效果可能需要独立动画（依次淡入展示影响链），合并面板只能整框动画
2. **对拼场景必需**：两张卡各自的效果小框需要独立摆放（翅膀式外挂防重叠），合并面板无法拆分到两侧
3. **未来扩展**：每个效果小框可能需要独立交互（点击查看详情/跳转到 buff 定义）
4. **数据驱动纯度**：设计意图是"每个效果从配置自动生成一个小框"（1:1 映射），合并面板破坏了这个映射

## Approach

1. **审计现有实现**：grep 结算 UI 中创建解释面板的函数，检查签名是否为 `Array -> PanelContainer`（合并模式）。若是，识别其分类维度（如 player/enemy）。
2. **改为每条独立成框**：把 `_create_source_panel(texts: Array) -> PanelContainer` 改为 `_create_source_panels(texts: Array) -> Array`，每个文本返回一个独立 PanelContainer。
3. **调用方接收数组**：不再按 player/enemy 分两组，而是把所有来源标注扁平化为一个列表，每条生成独立小框。
4. **独立定位每个小框**：单卡结算时垂直堆叠在卡牌一侧；对拼结算时用翅膀式外挂（卡 A 的小框全推到卡 A 左侧，卡 B 的全推到卡 B 右侧）。
5. **动画独立处理**：每个小框独立淡入/淡出/清理，支持依次淡入展示影响链。
6. **验证**：确认多个效果时视觉上是多个独立框而非一个框内多行；对拼时两侧小框不重叠。

## Faster Next Time

- **看到函数签名 `_create_xxx(texts: Array) -> PanelContainer`（数组入参单容器返回）立即识别为合并模式**——独立成框应返回容器数组
- **设计意图说"每个X单独一个Y"时**，检查实现是否是"每条一个独立容器"而非"一个容器内多行 Label"
- **对拼/并排场景必须独立成框**：合并面板无法拆分到两侧，翅膀式外挂布局的前提是每条可独立定位
- **对比同项目正确实现**：若项目中已有"每条独立成框"的参考实现（如查看卡牌场景的 tooltip），结算场景应复用同一形态而非另写合并版
- **审计时同时检查数据驱动纯度**：数据驱动不仅是"从 JSON 加载"，还包括"每条数据 → 一个独立 UI 元素"的 1:1 映射

## Applicability Boundaries

- **适用**：
  - 设计意图明确"每个影响独立小框"
  - 需要对拼/并排场景独立摆放（合并面板无法拆分）
  - 需要每条独立动画/交互（依次淡入、点击详情）
  - 效果数量可变且可能较多（独立成框可滚动/分页，合并面板内多行不易单独操作）
- **不适用**：
  - 效果数量少（1-2 个）且无需独立交互，合并面板更简洁
  - 纯静态文本列表展示（如日志行），无需独立容器
  - 空间极度受限（每条独立容器的边距/圆角开销大于合并面板）
- **需重新评估**：若效果数量增长到需要滚动，独立成框 + 滚动容器优于合并面板内超长 VBox

## Evidence or Examples

**合并模式（当前实现，与设计意图偏差）**：
- `scripts/battle/ui_controller.gd:2132-2158` `_create_source_panel(src_texts: Array) -> PanelContainer`：接收文本数组，返回单个 PanelContainer（内含 VBoxContainer + 多个 Label）
- `scripts/battle/ui_controller.gd:2085-2086` 调用方按来源方分两组：
  ```gdscript
  var left_panel := _create_source_panel(sources.get("player", []))
  var right_panel := _create_source_panel(sources.get("enemy", []))
  ```
- 结果：player 方的所有效果挤在左框，enemy 方的所有效果挤在右框，每个效果无法独立定位/动画

**独立成框模式（同项目正确参考）**：
- `scripts/ui/card_ui.gd:748-807` `_show_buff_tooltip`：为每个关键词创建独立 PanelContainer 并 append 到 `tooltip_panels` 数组（`card_ui.gd:798`），垂直堆叠在卡牌右侧
- 这是需求 1（查看卡牌时的小框）的正确实现形态，结算场景应复用此模式

**设计意图来源**：需求定义"战斗结算时，小框显示该卡牌结算过程中受到哪些效果影响，**每个影响单独一个小框解释**"，且"每个效果从 JSON/数据配置自动生成一个小框"（数据驱动 1:1 映射）

**对拼场景的连带影响**：合并面板无法拆分到两侧，是 `2026-11-02-clash-paired-cards-tooltip-wing-layout` 翅膀式外挂布局的前提缺失——翅膀式要求每条小框可独立推到卡牌左/右侧，合并面板只能整组移动