---
id: 2026-10-16-deck-builder-ui-dynamic-filter-search-persist
title: 卡组构建界面：动态多维筛选 + 部分匹配搜索 + 本地持久化
category: coding-pattern
nature: technique
created_at: 2026-10-16T19:18:55
updated_at: 2026-10-16T19:38:11
tags: [deck-builder, ui, gdscript, filtering, persistence]
keywords: [卡组配置, deck-config, 筛选, 搜索, 持久化, user-dir, 动态检测, 词条, 稀有度, 卡库, godot, ItemList]
problem_patterns: [config-ui-multi-dimension-filter, partial-match-search, local-json-persistence]
source_sessions: [ses_ebbec0a8dffe3oHLPlN85MyQpD]
project: card
severity: low
quality_score: 76
hit_count: 16
last_hit_at: 2026-11-03T09:49:07
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-16-card-roguelike-design-library-vs-unlock-pool]
---

# 卡组构建界面：动态多维筛选 + 部分匹配搜索 + 本地持久化

## Scenario

卡牌游戏需要卡组构建/配置界面，让玩家从完整卡库中选卡组建卡组。卡库可能包含数十至上百张卡，每张卡有类型（攻击/技能/诅咒）、稀有度、词条标签等多个维度。玩家需要按维度筛选 + 按名称/效果搜索来快速定位目标卡，配置完成后保存到本地以便后续加载。

核心挑战：筛选维度中"词条"是动态的——卡牌可能携带任意标签，筛选器需从卡库实时提取所有可用标签而非硬编码；搜索需支持卡名和效果描述的部分匹配；保存路径用 Godot 的 `user://` 路径确保跨平台可写。

## Key Signals

- 卡库数据来自 `data/cards/*.json`，每张卡有 `type`、`rarity`、`tags`、`name`、`description` 等字段。
- 筛选器类型维度和稀有度维度是固定枚举，词条维度需从卡库动态扫描 `tags` 字段聚合。
- 搜索需同时匹配 `name` 和 `description`（效果描述），支持部分子串匹配。
- 保存路径 `user://decks/<deck_name>.json`，Godot 的 `user://` 映射到各平台用户数据目录。

## Essence

卡组构建界面的核心模式是**双面板 + 筛选管道 + 搜索管道**：

1. **双面板布局**：左侧显示当前卡组（已选卡 + 数量），右侧显示卡库（可选卡）。从右面板添加卡到左面板，从左面板移除卡回卡库。
2. **筛选管道**：多个筛选条件以 AND 逻辑串联，每个条件是一个谓词函数。卡库列表经过所有谓词过滤后显示。词条筛选器的选项从过滤后的卡库动态聚合（而非全库），避免显示无结果的词条。
3. **搜索管道**：搜索框文本与卡牌 `name` 和 `description` 做大小写不敏感的子串匹配，与筛选条件 AND 组合。
4. **持久化**：卡组数据序列化为 JSON，用 `FileAccess.open("user://decks/<name>.json", FileAccess.WRITE)` 写入。加载时用 `DirAccess` 扫描 `user://decks/` 目录列出所有已存卡组。

关键设计决策：
- 筛选和搜索结果实时更新（每次筛选条件或搜索文本变化时重新执行管道），而非按按钮触发。
- 词条筛选选项动态聚合自当前卡库，而非硬编码标签列表，确保新增标签自动出现在筛选器中。

## Approach

1. **双面板 UI 搭建**：左面板 `ItemList` 显示当前卡组，右面板 `ItemList` 显示卡库筛选结果。各面板挂载添加/移除按钮或双击交互。
2. **筛选条件收集**：
   ```gdscript
   var filters = {
       "type": selected_type,      # null = 不筛选
       "rarity": selected_rarity,  # null = 不筛选
       "tags": selected_tags       # 空数组 = 不筛选
   }
   ```
3. **筛选管道执行**：
   ```gdscript
   func get_filtered_cards() -> Array:
       var result = all_cards.duplicate()
       if filters.type: result = result.filter(func(c): return c.type == filters.type)
       if filters.rarity: result = result.filter(func(c): return c.rarity == filters.rarity)
       if filters.tags.size() > 0:
           result = result.filter(func(c): return filters.tags.all(func(t): return t in c.tags))
       if search_text:
           var st = search_text.to_lower()
           result = result.filter(func(c): return st in c.name.to_lower() or st in c.description.to_lower())
       return result
   ```
4. **词条选项动态聚合**：
   ```gdscript
   func get_available_tags() -> Array:
       var tags = {}
       for card in get_filtered_cards_excluding_tag_filter():
           for tag in card.tags: tags[tag] = true
       return tags.keys()
   ```
5. **保存卡组**：
   ```gdscript
   DirAccess.make_dir_recursive_absolute("user://decks")
   var path = "user://decks/%s.json" % deck_name
   var f = FileAccess.open(path, FileAccess.WRITE)
   f.store_string(JSON.stringify(deck_data))
   ```
6. **加载卡组列表**：
   ```gdscript
   var dir = DirAccess.open("user://decks")
   dir.list_dir_begin()
   var files = []
   while true:
       var fn = dir.get_next()
       if fn == "": break
       if fn.ends_with(".json"): files.append(fn)
   ```

## Faster Next Time

- 筛选管道用函数式 `filter` 链而非逐卡 if-else，新增筛选维度只需加一个 filter 谓词。
- 词条选项动态聚合自卡库，新增标签无需修改筛选器代码——自动出现。
- 搜索同时匹配 name 和 description，避免玩家用效果关键词搜索时无结果。
- 保存前用 `DirAccess.make_dir_recursive_absolute` 确保目录存在，避免首次保存失败。
- 用 `user://` 路径而非 `res://`——`res://` 在导出后只读，`user://` 跨平台可写。

## Applicability Boundaries

- 适用于 Godot 4 + GDScript 的配置/构建类界面，需要从大量条目中筛选 + 搜索 + 保存。
- 筛选管道模式适用于筛选维度 <10 的场景；维度极多时考虑 faceted search 或数据库查询。
- 动态词条聚合适用于标签集合不固定的数据；若标签固定且已知，硬编码枚举更简单。
- `user://` 持久化适用于单机游戏本地存档；需云端同步或多人共享时不适用。
- ItemList 适用于条目数 <500 的场景；更大列表需虚拟滚动或分页。

## Evidence or Examples

- 项目 `card` 中实现：`scripts/deck_config_scene.gd` + `scenes/DeckConfigScene.tscn`。
- 卡库来源：`data/cards/*.json` 目录下所有卡牌 JSON 文件。
- 卡组管理：`scripts/deck_manager.gd` 负责卡组的增删改查和持久化。
- 保存路径：`user://decks/<deck_name>.json`。
- 筛选维度：类型（攻击/技能/诅咒）、稀有度（普通/稀有/史诗）、词条（从卡库动态扫描）。
- 搜索匹配：卡牌 `name` 字段和 `description` 字段的部分子串匹配。