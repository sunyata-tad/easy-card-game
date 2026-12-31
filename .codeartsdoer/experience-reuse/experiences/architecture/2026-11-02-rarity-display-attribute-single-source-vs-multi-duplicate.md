---
id: 2026-11-02-rarity-display-attribute-single-source-vs-multi-duplicate
title: 分类系统显示属性应单一来源定义——多处重复导致颜色与命名不一致
category: architecture
nature: pitfall
created_at: 2026-11-02T22:33:53
updated_at: 2026-11-02T22:33:53
tags: [稀有度, 颜色管理, 单一来源, 代码一致性, UI主题]
keywords: [rarity, color, 稀有度, 颜色不一致, 中文名不一致, 单一来源, 重复定义, UIStyle, 代码异味, 分类系统]
problem_patterns: [multi-source-display-attribute-drift, duplicate-config-inconsistency]
source_sessions: [ses_e6365c43dffe3xn7nH19wTJlu4]
project: card
severity: medium
quality_score: 79
hit_count: 1
last_hit_at: 2026-11-03T09:49:07
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-22-card-frame-rarity-pil-composition, 2026-10-30-data-driven-field-chain-audit-no-hardcode, 2026-10-30-database-autoload-singleton-reuse]
---

# 分类系统显示属性应单一来源定义——多处重复导致颜色与命名不一致

## Scenario

当项目有分类系统（如卡牌稀有度、物品品质、装备等级、技能类型）需要在多个 UI 组件中显示对应的颜色、中文名、排序、图标时，开发者容易在不同 UI 脚本中各自定义一份"分类值 → 显示属性"的映射字典。随着 UI 入口增多（卡牌战斗场景、牌组配置场景、战前选牌场景……），每处独立维护一份映射，必然随时间漂移产生不一致。

这种不一致极其隐蔽：编译不报错、运行不崩溃，只有逐文件对比具体颜色值和中文名时才能发现"同一稀有度在不同界面颜色不同、名字不同"。

## Key Signals

出现以下任一信号即应警惕多处重复定义问题：

1. **同名映射字典出现在多个文件**：如 `RARITY_COLORS`、`RARITY_CN`、`_get_rarity_color()` 同时存在于 2 个以上脚本。
2. **同一分类值在不同 UI 下颜色不同**：如 `uncommon` 在卡牌场景是绿色、在牌组配置是蓝色。
3. **同一分类值的中文名在不同地方不同**：如 `epic` 一处叫"史诗"、一处叫"唯一"。
4. **集中配色单例只定义了极少数常量**：如 UIStyle autoload 仅有 3-5 个颜色常量，而 grep `Color(` 在 UI 脚本中有数百处匹配，说明绝大多数颜色散落在各脚本硬编码。
5. **同一资源存在命名歧义文件**：如美术目录有 `frame_unique.png` 但代码加载的是 `frame_epic.png`，暗示命名体系本身未统一。

## Essence

分类系统的显示属性（颜色、中文名、排序权重、图标路径）属于**被多处消费的共享配置**，其本质矛盾是"一致性 vs 局部便利"：

- 多处各自定义：短期写起来快、不用跨文件引用，但随入口增多必然漂移，且不一致难以自动检测。
- 单一来源定义：前期需建立引用机制，但后续新增分类值只改一处，所有 UI 自动一致。

核心结论：**只要一个分类系统的显示属性被 2 个以上 UI 入口消费，就必须单一来源定义**。这是"DRY 应用于显示配置"的具体表现，但容易被忽视，因为每处定义看起来都"合理"——问题不在单处定义，而在多处定义之间的不一致。

## Approach

### 审计与定位

1. **grep 所有按分类值返回显示属性的代码**：搜索 `RARITY_COLORS`、`RARITY_CN`、`_get_rarity_color`、`_get_rarity_text`、`rarity` 配合 `Color(` 或字典定义的模式，列出每处定义的文件路径和行号。
2. **制作对比表**：行 = 分类值（basic/common/uncommon/rare/epic），列 = 各定义位置，单元格 = 具体颜色值或中文名。标记所有不一致项。
3. **确认消费方**：对每处定义，确认它被哪些 UI 组件使用（战斗卡牌、牌组配置、战前选牌……）。

### 统一到单一来源

4. **选定单一来源**（见下方替代方案取舍）。
5. **在单一来源中定义唯一映射**：包含颜色、中文名、排序权重、卡框资源路径等所有显示属性。
6. **逐文件替换**：所有 UI 脚本删除本地映射字典/本地函数，改为引用单一来源。
7. **验证**：再次 grep 确认无残留本地定义；逐分类值在所有 UI 入口下视觉确认显示一致。

### 替代方案及取舍

| 方案 | 做法 | 优点 | 缺点 | 适用 |
|---|---|---|---|---|
| A. 集中到已有样式单例 | 在 UIStyle autoload 加 `RARITY_COLORS`/`RARITY_CN` 常量 | 已有单例，改动最小；全局可访问 | UIStyle 职责膨胀，颜色/分类逻辑混入通用样式 | 分类少（≤5）、项目小 |
| B. 新建专门模块 | 新建 `rarity_theme.gd`，提供 `get_color(rarity)`/`get_name(rarity)` | 职责分离清晰；可扩展排序/图标/卡框路径 | 多一个文件；需注册 autoload 或显式 load | 分类多、显示属性维度多 |
| C. 放入 Theme 资源 | 在 `theme.tres` 中定义 | 引擎原生主题机制 | **Theme 不支持自定义命名颜色映射**，只覆盖控件样式，无法表达"rarity → color"业务映射 | 不适用 |
| D. 数据驱动 JSON | 在 `data/rarity.json` 定义颜色/中文名，运行时加载 | 数据与代码分离；非程序员可调 | 颜色用 hex 字符串需解析；增加加载步骤 | 需要非程序员调整显示属性 |

**推荐**：分类值 ≤5 且仅颜色+中文名两个维度时用方案 A；分类多或显示属性维度多（颜色/名称/排序/图标/卡框/光晕）时用方案 B。方案 C 不适用（Theme 无法表达业务映射）。

## Faster Next Time

- **新增任何"按分类值返回显示属性"的代码前，先 grep 是否已有同名定义**：发现 2 处以上同名字典即视为异味，先合并再新增。
- **建立命名约定**：分类显示属性字典统一命名（如 `RARITY_COLORS`），便于一键 grep 审计。
- **定期一致性检查**：用脚本自动对比各定义位置的映射，值不一致即报警。
- **code review 检查项**：review 涉及分类显示的 PR 时，确认改动是否引入了新的本地映射而非引用单一来源。
- **警惕信号清单**：`Color(` 匹配数 >> 样式单例常量数（如 207 vs 4）即说明颜色管理基本是散落硬编码状态。

## Applicability Boundaries

- **适用**：项目有分类系统（稀有度/品质/等级/类型/阵营）且需在 2 个以上 UI 入口显示对应属性。
- **适用**：分类值的显示属性被多个组件消费，且"各处显示一致"是正确需求。
- **不适用**：显示属性仅在一处使用（无需集中，局部定义即可）。
- **不适用**：显示属性**故意**按上下文变化（如同一卡牌在战斗中受 debuff 时变红、在牌组配置中保持原色——这是有意区分，不是不一致）。
- **不适用**：分类系统本身还在频繁变动、入口尚未稳定（过早抽象单一来源可能增加改动成本，但应在稳定后立即统一）。
- **重新评估条件**：当 UI 入口从 1 个增加到 2 个时，即应从"局部定义"切换到"单一来源"。

## Evidence or Examples

以下为本次探索在 card 项目中发现的具体事实（2026-11-02 探索报告）：

**稀有度颜色——3 套定义且不一致**：

| 位置 | basic | common | uncommon | rare | epic |
|---|---|---|---|---|---|
| `scripts/ui/card_ui.gd` `_get_rarity_color()` | 灰 0.7,0.7,0.7 | 灰白 0.72,0.72,0.75 | **绿 0.3,0.8,0.5** | **蓝 0.35,0.6,1.0** | **紫 0.7,0.4,0.95** |
| `scripts/deck_config_scene.gd` `RARITY_COLORS` | 灰 0.6,0.6,0.6 | 浅灰 0.8,0.8,0.8 | **蓝 0.3,0.7,1.0** | **橙 1.0,0.7,0.2** | **紫 0.8,0.3,1.0** |
| `scripts/pre_battle_card_select.gd` 内联 | 灰 0.6,0.6,0.6 | **绿 0.3,0.8,0.3** | 蓝 0.3,0.5,0.9 | **紫 0.8,0.5,0.9** | **橙 1.0,0.7,0.2** |

三套颜色明显不一致：uncommon 在 card_ui 是绿、在 deck_config 是蓝；rare 在 card_ui 是蓝、在 deck_config 是橙、在 pre_battle 是紫。

**稀有度中文名——2 套定义且不一致**：

| 位置 | epic 中文名 |
|---|---|
| `scripts/ui/card_ui.gd` `_get_rarity_text()` | 史诗 |
| `scripts/deck_config_scene.gd` `RARITY_CN` | 唯一 |

**颜色硬编码散落**：grep `Color(` 在 `.gd` 文件中共 207 处匹配，分布在 `ui_controller.gd`、`deck_config_scene.gd`、`pre_battle_card_select.gd`、`card_ui.gd`、`card_info_box.gd`、`relic_list_panel.gd` 等几乎所有 UI 脚本。而 `scripts/ui_style.gd`（UIStyle autoload）仅集中了 4 个配色常量（`COLOR_PANEL`/`COLOR_PANEL_BORDER`/`COLOR_GOLD_BRIGHT`/`COLOR_TEXT`）。

**卡框资源命名歧义**：`art_assets/frames/` 下有 `frame_basic/frame_uncommon/frame_rare/frame_epic/frame_unique.png`，存在 `frame_unique.png` 但代码加载的是 `frame_epic.png`，暗示 epic/unique 命名体系本身未统一。

**遗物系统缺失分级**：`RelicData`（`scripts/systems/relic_data.gd`）只有 id/name/description/flavor_text/repeatable 字段，无 rarity/color/art。遗物 UI（`relic_choice_card.gd`/`relic_list_panel.gd`）用 `Label` 而非 `RichTextLabel`，描述不支持 bbcode。若未来为遗物增加稀有度分级，应直接采用单一来源方案，避免重蹈卡牌的覆辙。

**现有相关经验**：`2026-10-22-card-frame-rarity-pil-composition` 记录了卡框 PNG 的生成，但未涉及颜色映射的一致性；`2026-10-30-data-driven-field-chain-audit-no-hardcode` 记录了数据驱动字段链审计方法，可作为统一时的审计手段参考。