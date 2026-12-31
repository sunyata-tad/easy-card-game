---
id: 2026-10-07-godot-art-assets-integration-four-dimension-audit
title: Godot 项目美术资源接入状态四维度审计方法（场景节点 + 脚本加载 + 数据字段 + 孤儿资源）
category: agent-ops
nature: methodology
created_at: 2026-10-07T18:40:57
updated_at: 2026-10-08T00:00:57
tags: [godot, exploration, art-assets, texture-audit, placeholder-detection]
keywords: [godot, art-assets, texture, placeholder, texture-rect, ext-resource, preload, load, json-image-field, orphan-assets, icon-map, scene-audit, data-driven-game]
problem_patterns: [need-to-audit-art-assets-integration-status, unknown-which-art-is-placeholder, unknown-which-art-assets-unused]
source_sessions: [ses_eea139a7dffe6ueHbbT7O0WUBX]
project: card
severity: medium
quality_score: 85
hit_count: 1
last_hit_at: 2026-10-29T22:38:51
low_quality_hit_count: 0
tier: S
related_experiences: [2026-10-06-battle-feedback-completeness-exploration-method]
---

# Godot 项目美术资源接入状态四维度审计方法（场景节点 + 脚本加载 + 数据字段 + 孤儿资源）

## Scenario

接手或审查一个 Godot 游戏项目时，需要快速弄清"美术资源接入状态"：哪些已真正接入、哪些是占位（纯色/文字/emoji/空 TextureRect）、assets 目录里哪些美术未被引用（孤儿资源）。项目通常数据驱动（JSON + GDScript `class_name`），美术可能挂在场景节点、脚本 `load/preload`、JSON 数据字段三处之一，分散导致逐文件通读效率低。

本场景：Godot 卡牌游戏，需查明卡牌/敌人/玩家/背景/buff 五类元素的美术接入现状，以及 `assets/` 下 Raven Fantasy Icons 库（数千张）是否被使用。

## Key Signals

- 任务问"美术资源怎么引用的 / 是占位还是已有美术"，但项目里"接入"可能体现在三个互相独立的位置：`.tscn` 的 `texture = ExtResource(...)`、`.gd` 的 `load("res://...")` / `preload(...)`、`.json` 的 `image`/`art`/`icon` 字段。只查一处会漏判。
- 场景里存在 `TextureRect` 节点但 `texture` 字段为空 → 这是"设计上预留了美术位但尚未填充"的强信号，比"完全没有节点"更值得标记。
- 数据驱动项目里，JSON 数据结构（`*_data.gd` 的 `var` 声明）没有图片字段 → 即使场景有 TextureRect，也无法按数据动态加载美术，需要同时改数据结构和 UI 脚本。
- `assets/` 目录很大但代码中 `load/preload` 命中很少 → 可能存在大量孤儿资源（已导入但未使用）。
- 存在 `ICON_MAP.md` 之类的"建议映射"文档但代码未引用 → 现成可用但未接入的资源，是高价值发现。

## Essence

**四维度并行审计，每个维度一条 grep/读取命令，约 8-12 次工具调用覆盖完整个项目美术接入状态**：

1. **场景节点维度**：grep 所有 `.tscn` 中的 `TextureRect` + `texture =` ，区分"有节点且有 texture"（已接入）vs"有节点但 texture 空"（预留占位）vs"无节点"（纯文字/StyleBox 占位）。
2. **脚本加载维度**：grep 所有 `.gd` 中的 `load("res://` / `preload("res://`，提取资源路径，这是"已接入美术"的真实清单。
3. **数据字段维度**：读 `*_data.gd` 的 `var` 声明 + 抽查 JSON 文件，判断数据结构是否有图片字段。无字段 → 即使前端想动态加载也无从挂载。
4. **孤儿资源维度**：`ls assets/` 列出全部美术文件，与维度 2 提取的路径清单做差集，差集即孤儿资源。

被否决的替代方案：
1. **逐场景文件通读**：场景文件含大量布局属性，通读上下文消耗高，且容易漏掉脚本运行时 `load()` 的资源。
2. **只看 `assets/` 目录**：只知有什么美术，不知接入与否，无法回答"占位还是已有美术"。
3. **只 grep `load/preload`**：会漏掉场景文件 `ext_resource` 直接挂载的背景图（本场景背景图就是 `.tscn` 直接引用，脚本中只在 `ui_style.gd` 集中管理路径）。

## Approach

1. **列目录结构**：`ls` 项目根 + `assets/` + `art_assets/`（若有），识别美术资源存放位置和分类。
2. **维度一·场景节点审计**：`grep "TextureRect" scenes/*.tscn` 找所有图片节点；对每个命中场景 `read` 检查对应节点的 `texture =` 行——空 = 预留占位，`ExtResource(...)` = 已接入。同时 `grep "ext_resource type=\"Texture2D\""` 列出场景直接引用的图片路径。
3. **维度二·脚本加载审计**：`grep "load(\"res://\|preload(\"res://" scripts/` 提取所有运行时加载的资源路径，这是"已接入美术"的权威清单。注意区分 `load("res://scenes/...tscn")`（场景加载，非美术）和 `load("res://assets/...png")`（美术加载）。
4. **维度三·数据字段审计**：`read scripts/*_data.gd`（如 `card_data.gd`/`enemy_data.gd`）查看 `var` 声明，判断是否有 `icon`/`art`/`image`/`portrait` 字段；抽查 1-2 个对应 JSON 确认字段是否被使用。无字段 → 标记"数据层不支持美术接入"。
5. **维度四·孤儿资源审计**：`ls -R assets/` 列出全部美术文件路径，与维度二+维度一提取的路径清单做差集。差集非空 → 孤儿资源。若存在 `ICON_MAP.md` 之类的映射文档，`read` 确认是"已实现映射"还是"仅建议映射"。
6. **占位手段识别**：对"未接入美术"的元素，确认其占位方式——`StyleBoxFlat`（纯色面板）/ `Label` 文字 / emoji 字符（如 `symbol: "⚔"`）/ 空 TextureRect。这决定后续接入工作量。
7. **返回结构化报告**：按元素类别（卡牌/敌人/玩家/背景/buff/UI）列表，每类填"已接入/占位/缺失 + 位置 + 占位手段"。最后给"需要美术的地方"汇总表带优先级。

## Faster Next Time

- 收到"美术资源怎么引用的"任务，第一步直接 `grep "TextureRect\|ext_resource type=\"Texture2D\"" scenes/` + `grep "load\|preload" scripts/` 两条并行，不要先逐场景通读。
- "TextureRect 节点存在但 texture 为空"是最高价值信号——说明设计上预留了美术位，只需填资源不需改结构；优先标记这类。
- 数据驱动游戏必查 `*_data.gd` 的 `var` 声明：有图片字段 → 数据层已就绪，只需填 JSON + 加载逻辑；无字段 → 需同时改数据结构、JSON、UI 三处。工作量差一个量级。
- `assets/` 目录大但 `load/preload` 命中少 → 大概率有孤儿资源。若同时存在 `ICON_MAP.md` 之类的映射文档，几乎可以确定是"现成但未接入"的高价值发现。
- 占位手段决定接入成本：emoji/文字占位 → 替换为 TextureRect + load；StyleBox 占位 → 加 TextureRect 子节点；空 TextureRect → 直接填 texture。报告里标注占位手段能让主 Agent 直接拆任务。
- 背景图常在 `.tscn` 直接挂载且在 `ui_style.gd` 之类样式脚本集中管理路径，grep `load/preload` 会漏，必须配合维度一的场景审计。

## Applicability Boundaries

- 适用：Godot 项目（`.tscn` + `.gd` + JSON 数据驱动）；美术分散在场景/脚本/数据多处；需区分"已接入/占位/孤儿"。数据驱动项目尤佳，因为维度三（数据字段）能提前判断接入工作量。
- 不适用：纯代码项目无美术；美术全部集中在一个 `Sprite` 节点或单一资源管理器（直接读那一个文件更快）；非 Godot 引擎（维度一的场景节点审计方法不通用，但维度二/四的"脚本加载路径 + 孤儿资源差集"思路可迁移到 Unity/Godot 之外的项目）。
- 重新评估条件：若 `assets/` 文件数 > 1000，维度四的差集计算需先按子目录分组再差集，避免一次性清单过大；若项目用 ResourceLoader 异步加载或 `callv("load", ...)` 动态构造路径，grep `load/preload` 会漏，需配合运行时断点或 `ResourceLoader.load_threaded_request` 的 grep。

## Evidence or Examples

- 本会话工具调用序列：`ls` 项目根 → `read data/` `scripts/` `art_assets/` `assets/` `scenes/` 目录 → `read` 全部 15 个卡牌 JSON + 5 个敌人 JSON → `read card_data.gd` `enemy_data.gd`（数据结构）→ `read Card.tscn` `EnemyUI.tscn` `BattleScene.tscn`（场景节点）→ `grep "Texture2D\|ext_resource" scenes/`（维度一）→ `grep "load\|preload" scripts/`（维度二）→ `read ICON_MAP.md`（孤儿资源映射文档）→ `ls assets/Large 1024x1024/` 各子目录（维度四）。约 18 次调用完成五类元素审计。
- 维度一关键发现：`Card.tscn` 无 TextureRect，纯 StyleBoxFlat + Label → 卡牌完全无美术节点；`EnemyUI.tscn` 有 `EnemySprite`(TextureRect) 但无 `texture =` 行 → 预留占位；`BattleScene.tscn` 第 96 行 `PlayerSprite` 同样 texture 空 → 预留占位；5 个场景的 Background 均有 `texture = ExtResource(...)` → 背景已接入。
- 维度二关键发现：`grep "load\|preload" scripts/` 命中 61 处，但绝大多数是 `load("res://scenes/...tscn")`（场景加载）和 `preload("res://scripts/...gd")`（脚本加载），真正的美术加载只在 `ui_style.gd:14-66` 集中管理背景路径。卡牌/敌人 UI 脚本无任何美术 load。
- 维度三关键发现：`card_data.gd` 的 `var` 声明有 id/name/type/description/rarity/target_type/effects/tags/treated_as/play_condition，无任何图片字段；`enemy_data.gd` 同样无图片字段。敌人 JSON 有 `intent_icon` 字符串字段（"sword"/"shield"）但 `grep "intent_icon" scripts/` 无命中 → 数据层定义了但 UI 层未使用。
- 维度四关键发现：`assets/Free - Raven Fantasy Icons/Separated Files/64x64/` 含 2192 个图标已导入 Godot，但维度二无任何 `load("res://assets/Free - Raven Fantasy Icons/...")` 命中 → 全部孤儿。`ICON_MAP.md` 存在"石甲卫兵→fc1、暗影刺客→fc3"等建议映射但代码未实现 → 现成可用但未接入。
- 占位手段汇总：卡牌=StyleBoxFlat+Label（无节点）；敌人/buff/意图=emoji 字符（`symbol: "⚔🛡破架"`，`enemy_ui.gd` 作 Button 文字显示）；玩家/敌人立绘=空 TextureRect（节点已预留）；背景=已接入 ExtResource。这五类占位手段对应三档接入工作量。