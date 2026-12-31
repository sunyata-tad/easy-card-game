---
id: 2026-10-16-card-roguelike-design-library-vs-unlock-pool
title: 卡牌 Roguelike 双层内容管理：全量设计库（只读）与运行时解锁池（可写）分离
category: architecture
nature: decision
created_at: 2026-10-16T19:28:55
updated_at: 2026-10-16T19:28:55
tags: [卡牌 Roguelike, 双层内容管理, 设计库, 解锁池, 持久化分离, Godot]
keywords: [card roguelike, design library, unlock pool, card database, card pool, res path, user path, read-only, writable, starter deck, initialize, progressive unlock, get_all_card_ids, content gating]
problem_patterns: [需要区分全量可用内容定义与玩家运行时已解锁子集, 奖励和商店应只从已解锁范围内抽取, 新游戏需用初始内容初始化解锁范围]
source_sessions: [ses_ebc0300bbfferSAjQq6FVGJRgW]
project: card
severity: medium
quality_score: 81
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences: [2026-09-21-settings-panel-split-preference-from-exit-operations, 2026-10-06-godot-battle-init-deck-source-constraint]
---

# 卡牌 Roguelike 双层内容管理：全量设计库（只读）与运行时解锁池（可写）分离

## Scenario

在卡牌 Roguelike（或任何渐进解锁型游戏）中，存在两类本质不同的内容集合：

1. **全量设计库**：策划定义的所有可用内容（卡牌/装备/技能/角色），是游戏的"设计蓝图"，只读、随包发布、不随存档变化。
2. **运行时解锁池**：玩家在当前进度下**实际已解锁**的内容子集，可写、持久化到用户目录、随进度增长、新游戏时重置为初始值。

这两层必须分离，因为它们在**读写权限、持久化生命周期、内容范围控制**三个维度上完全不同。混为一层会导致：奖励从全量库随机抽取（玩家会拿到未解锁的内容，破坏渐进解锁体验）；或设计库被运行时状态污染（存档写入 `res://` 会失败或污染包体）。

典型触发：
- 需要实现"奖励/商店只从已解锁内容中抽取"的内容门控
- 新游戏时需要重置解锁范围为初始值，但设计库不能变
- 玩家问"所有可用卡牌在哪里"——需要区分"设计库全量"和"玩家已解锁"两个回答
- 存档系统需要独立持久化解锁状态，使其不随删档重置（或按设计随删档重置）

## Key Signals

- 存在两个同名方法 `get_all_card_ids()` 返回**不同集合**：设计库返回全量，解锁池返回已解锁子集 → 双层架构的标志
- 设计库从 `res://`（只读包内路径）加载，解锁池持久化到 `user://`（可写用户目录） → 读写权限分离
- 新游戏初始化流程中，解锁池从初始牌组提取 ID 来填充，而非从设计库全量填充 → 解锁范围受控
- 奖励/商店逻辑查询解锁池而非设计库来决定可获取内容 → 内容门控走解锁池
- 设计库是 `class_name` 按需实例化（非 Autoload），解锁池是 Autoload 单例 → 生命周期不同

## Essence

**核心张力：全量设计定义（只读、随包、全量）与运行时解锁状态（可写、随存档、子集）在读写权限、持久化、内容范围三个维度正交，合并会导致内容门控失效或设计库被污染。**

采用方案：**双层分离 + 初始牌组桥接**

| 维度 | 全量设计库（CardDatabase） | 运行时解锁池（CardPoolManager） |
|------|---------------------------|--------------------------------|
| **读写** | 只读，从 `res://` 加载到内存字典 | 可写，持久化到 `user://` JSON |
| **持久化** | 不持久化（随包发布，每次启动重新加载） | 持久化到 `user://card_pool.json` |
| **内容范围** | 全量（所有策划定义的内容） | 子集（玩家已解锁的 ID 列表） |
| **生命周期** | `class_name` 按需 `new()`，非单例 | Autoload 单例，全局可访问 |
| **新游戏行为** | 不变（始终全量） | 重置为初始牌组对应的 ID |
| **用途** | 按 ID 查询单条定义、展开牌组配置 | 控制奖励/商店可获取范围 |

**被否决的方案**：
1. **单层全量库**：奖励直接从全量库随机抽取。否决——玩家会拿到未解锁内容，渐进解锁体验破裂。
2. **单层解锁池 + 每次从存档重建全量**：设计库不独立存在，全量定义散落在解锁池里。否决——无法按 ID 查询未解锁内容的定义（如预览锁定卡牌），且新游戏时无法知道"全量"是多少。
3. **解锁池存入 `res://`**：否决——`res://` 是只读包内路径，运行时写入会失败（Godot 打包后 `res://` 不可写）。

## Approach

1. **设计库层（只读全量）**：
   - 从 `res://data/<content>/` 目录遍历所有 `.json` 定义文件，解析后存入内存字典（键为内容 ID）
   - 使用 `class_name` 声明而非 Autoload，按需实例化（如 `GameData` 在 `_ready()` 中 `card_database = CardDatabase.new()`）
   - 提供 `get_content(id)` / `get_all_ids()` / `get_by_tag(tag)` 等查询方法
   - **不提供任何写入方法**——设计库是只读的
   ```gdscript
   class_name CardDatabase
   const CONTENT_PATH := "res://data/cards/"
   var _items: Dictionary = {}  # { id: raw_data }
   func _init():
       _load_all()  # 遍历目录加载所有 JSON
   func get_all_ids() -> Array:
       return _items.keys()  # 返回全量
   ```

2. **解锁池层（可写子集）**：
   - Autoload 单例，持久化到 `user://<content>_pool.json`
   - 持有已解锁 ID 列表，提供 `add(id)` / `has(id)` / `get_all_ids()` 方法
   - `get_all_ids()` 返回**已解锁子集**（与设计库同名方法返回不同集合——这是有意的 API 对称设计）
   ```gdscript
   extends Node  # Autoload
   const POOL_PATH := "user://card_pool.json"
   var unlocked_ids: Array = []
   func get_all_ids() -> Array:
       return unlocked_ids.duplicate()  # 返回已解锁子集
   ```

3. **初始牌组桥接（新游戏初始化）**：
   - 初始牌组配置定义在 `res://data/decks.json`（如 `[{"card_id": "裂击", "count": 3}, ...]`）
   - 新游戏时：`GameData.initialize_new_run()` 从设计库加载初始牌组为实例 → `CardPoolManager.initialize_with_starter_cards()` 从初始牌组提取 ID 填充解锁池
   - **解锁池不从设计库全量初始化**，而是从初始牌组初始化——这保证了新游戏只解锁初始内容
   ```gdscript
   func initialize_with_starter_cards() -> void:
       if not unlocked_ids.is_empty(): return  # 已有解锁记录则跳过
       var starter_list = _load_decks_json().get("starter_deck", [])
       for entry in starter_list:
           var card_id = entry.get("card_id", "")
           if not card_id.is_empty() and not unlocked_ids.has(card_id):
               unlocked_ids.append(card_id)
       save_pool()
   ```

4. **内容门控（奖励/商店只从解锁池抽取）**：
   - 奖励逻辑调用 `CardPoolManager.get_all_card_ids()` 获取可获取范围，而非 `CardDatabase.get_all_card_ids()`
   - 新解锁内容时调用 `CardPoolManager.add_card(id)` → 持久化 + 发信号

5. **持久化独立性决策**：
   - 解锁池 `user://card_pool.json` 独立于游戏进度存档 `user://savegame.json`
   - 删档（`SaveManager.delete_save()`）是否重置解锁池取决于设计：若解锁视为"成就"则不重置（独立文件），若解锁视为"本局进度"则随删档重置
   - 在本项目 `card` 中，`initialize_with_starter_cards()` 有 `if not unlocked_ids.is_empty(): return` 守卫——即已有解锁记录时不重置，解锁视为跨局成就

## Faster Next Time

- **看到两个同名 `get_all_card_ids()` 方法返回不同集合 → 立即识别为双层内容管理架构**，不要误判为代码重复。
- **设计库用 `res://`（只读），解锁池用 `user://`（可写）**——这是 Godot 的读写权限分界线，打包后 `res://` 不可写，运行时状态必须走 `user://`。
- **设计库用 `class_name` 按需实例化，解锁池用 Autoload 单例**——设计库不需要全局唯一（可被多个持有者实例化），解锁池需要全局可访问且持久化。
- **新游戏初始化解锁池时，从初始牌组提取 ID，而非从设计库全量填充**——这是"渐进解锁"的核心：新游戏只解锁初始内容，其余通过游戏进程逐步解锁。
- **被问"所有可用卡牌在哪里"时，先确认问的是"设计库全量"还是"玩家已解锁"**——两个回答不同，混淆会导致奖励门控错误。
- **初始牌组配置（`decks.json`）同时服务两个用途**：经设计库展开为牌组实例（`create_deck`），以及提取 ID 初始化解锁池——一份配置桥接两层。

## Applicability Boundaries

- **适用**：Roguelike 或任何渐进解锁型游戏（卡牌/装备/技能/角色解锁）；需要区分"全量设计定义"与"玩家已解锁子集"；奖励/商店需从解锁范围内抽取；Godot 4.x（`res://` vs `user://` 读写分离、`DirAccess` 目录遍历、Autoload 单例）。
- **不适用**：固定内容游戏（所有内容一开始就全部可用，无需解锁层）——单层设计库即可；内容定义需要运行时动态修改（设计库只读，修改需走解锁池或另设可写层）；非 Godot 引擎需替换 `res://`/`user://` 为对应的只读包路径/可写用户目录机制。
- **重新评估条件**：若解锁池与设计库的 ID 集合逐渐趋同（玩家最终解锁全部内容），且无"渐进解锁"体验需求，可考虑合并为单层简化维护；若解锁逻辑变得复杂（按条件解锁、限时解锁、分级解锁），解锁池需从简单 ID 列表升级为带元数据的结构。
- **跨引擎**：`res://`/`user://` 是 Godot 4.x 路径约定；Unity 对应 `Resources`/`StreamingAssets`（只读） vs `Application.persistentDataPath`（可写）；思路通用但 API 需替换。

## Evidence or Examples

项目 `card`（Godot 4.7 卡牌 Roguelike）的双层卡牌管理实现（2026-10-16 探索确认）：

- **设计库** `scripts/card_database.gd`（`class_name CardDatabase`，非 Autoload）：
  - `const CARDS_PATH := "res://data/cards/"`，`_init()` 时 `DirAccess.open()` 遍历目录所有 `.json`，解析后存入 `_cards: Dictionary`
  - `get_all_card_ids()` 返回 `_cards.keys()`（全量，当前 16 张卡牌定义）
  - `get_card(id)` 返回 `CardData.new(raw_data)`，`create_deck(deck_data)` 将 `[{"card_id":"裂击","count":3}]` 展开为 CardData 实例数组
  - `GameData` 在 `_ready()` 中 `card_database = CardDatabase.new()` 实例化

- **解锁池** `scripts/card_pool_manager.gd`（Autoload `CardPoolManager`）：
  - `const CARD_POOL_PATH := "user://card_pool.json"`，`unlocked_card_ids: Array = []`
  - `get_all_card_ids()` 返回 `unlocked_card_ids.duplicate()`（已解锁子集）
  - `initialize_with_starter_cards()` 从 `res://data/decks.json` 的 `starter_deck` 提取 `card_id` 填充，有 `if not unlocked_ids.is_empty(): return` 守卫（跨局不重置）
  - `add_card(id)` / `add_cards(ids)` 解锁并持久化 + 发 `card_pool_changed` 信号

- **初始牌组** `data/decks.json`：`{"starter_deck": [{"card_id":"裂击","count":3}, {"card_id":"破绽","count":2}, {"card_id":"压制","count":2}, {"card_id":"铁壁","count":3}]}`（共 10 张）

- **新游戏初始化流程**（`scripts/start.gd` `_start_new_game()`）：`SaveManager.delete_save()` → `GameData.initialize_new_run()`（从设计库加载初始牌组到 `player_deck`）→ `CardPoolManager.initialize_with_starter_cards()`（从初始牌组 ID 初始化解锁池）

- **三文件存档分离**：`user://savegame.json`（游戏进度，删档重置）、`user://settings.json`（用户偏好，删档不重置）、`user://card_pool.json`（解锁状态，删档不重置——由 `initialize_with_starter_cards` 的非空守卫决定）

- **探索发现来源**：本经验由 `@explore` subagent 对项目主界面/设置/卡组/存档/卡库结构的系统调查提取，会话无代码变更，纯架构知识发现。