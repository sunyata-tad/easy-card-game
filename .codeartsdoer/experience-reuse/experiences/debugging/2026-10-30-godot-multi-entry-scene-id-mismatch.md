---
id: 2026-10-30-godot-multi-entry-scene-id-mismatch
title: 多入口场景标识符不一致导致静默跳错地图——grep 所有跳转调用核对 map_id 字符串，区分内置 vs 数据驱动地图
category: debugging
nature: methodology
created_at: 2026-10-30T14:52:00
updated_at: 2026-10-30T15:19:12
tags: [scene-transition, map-id, consistency, multi-entry, silent-bug]
keywords: [godot, map_id, go_to_map, test-map, json-map, builtin-map, default-param, multi-entry, silent-wrong-target, scene-id-mismatch, consistency-audit]
problem_patterns: [multi-entry-hardcode-scene-id-inconsistent, near-duplicate-identifiers-point-to-different-implementations, default-param-implicit-dependency-hides-wrong-target]
source_sessions: ses_e78f74c7affeb3ulsxQaIC37cI
project: card
severity: medium
quality_score: 84
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-29-scene-transition-consistency-audit, 2026-10-30-godot-scene-transition-dual-manager-architecture, 2026-10-30-godot-dev-verify-artifacts-cleanup-checklist]
---

# 多入口场景标识符不一致导致静默跳错地图——grep 所有跳转调用核对 map_id 字符串，区分内置 vs 数据驱动地图

## Scenario
项目中存在多套"同名近似"的地图/场景（如内置代码生成的测试地图 vs JSON 数据驱动的测试地图），多个入口（战斗准备返回、奖励返回、战斗退出、遗物选择返回等）各自硬编码场景标识符。当某入口用了错误的标识符时，会跳到另一套地图，且**无任何报错**——因为标识符都合法、都能加载，只是不是预期的那套。这类"静默跳错"只能通过系统性核对标识符发现。

## Key Signals
- 同一概念存在多个相似标识符字符串：如 `"test"`（内置代码生成地图）vs `"test_map"`（JSON 数据文件地图），名称相似但指向不同实现。
- 某些入口用 `go_to_map()` 无参数，依赖默认值（如 `map_id: String = "test_map"`），而默认值可能与非该入口预期的地图一致。
- 测试模式下从某些界面返回时跳到了"看起来对但其实不是同一套"的地图（布局/内容/交互物与预期不符）。
- 无报错、无异常、无 push_error——map_id 都能合法加载，仅行为不符合预期。
- 误导线索：最初可能怀疑过渡动画或存档状态问题，但实际是传入的 map_id 字符串指向了错误的地图实现。

## Essence
根因链：多套近似地图共用相似标识符 → 多入口各自硬编码 map_id → 部分入口用 A 套标识符、部分用 B 套 → 测试模式下本应回 A 套却回了 B 套。这是**静默跳错**——无报错因为 map_id 都合法、都能加载，只是不是预期的那套。

检测方法：grep 所有 `go_to_map`/`change_scene` 调用，逐一核对传入的 map_id 字符串，并区分每个标识符指向哪套地图实现（内置代码 vs JSON 数据）。重点关注无参数调用（隐式依赖默认值）和测试模式分支。

**与"过渡动画一致性"正交**：scene-transition-consistency-audit 检查"是否走过渡管理器"（调用方式），本经验检查"传入参数是否指向预期目标"（调用参数）。两者需同时审计才能覆盖场景切换的全部一致性。

## Approach
1. **枚举所有地图标识符**：`grep -rn "go_to_map\|go_to_test_map\|load_map"` 列出所有 map_id 字符串字面量，去重得到标识符集合。
2. **区分每个标识符指向的实现**：对每个 map_id 追踪加载路径——是走代码内置生成（如 `if map_id == "test": return _init_test_map()`）还是走 JSON 数据文件（如 `map_database.get_map(map_id)`）。建立"标识符 → 实现来源 → 内容描述"对照表。
3. **grep 所有跳转调用点**：`grep "go_to_map"` 所有调用，记录每处的 map_id 传参（含无参数走默认值的情况）及其上下文（是否 test_mode 分支、是否保存了地图状态、是否走 TransitionManager）。
4. **核对一致性**：对每处调用，判断其上下文应指向哪套地图，与实际传参比对。重点关注三类：
   - **无参数调用**（依赖默认值）——默认值是否与该入口预期一致？测试模式入口尤其要查。
   - **测试模式分支**——是否用了测试地图标识符（"test"）而非 JSON 地图（"test_map"）？
   - **硬编码字符串**——是否拼错或用了近似但不同的标识符？
5. **修复**：统一标识符或显式传参，消除对默认值的隐式依赖；确保测试模式分支一律用测试地图标识符。
6. **验证**：在测试模式下从每个入口返回，确认跳到正确的地图（布局/交互物/内容符合预期），而非仅确认"无报错"。

## Faster Next Time
- 看到 `go_to_map()` 无参数调用立即警觉——查默认参数指向哪套地图，与调用点预期是否一致。
- 项目中存在 `"test"` / `"test_map"` / `"test_xxx"` 等近似标识符时，第一时间建对照表区分各自指向的实现（内置代码 vs JSON 数据），不要凭名称猜测。
- 多入口场景切换审计两个维度同时做：①是否走过渡管理器（见 scene-transition-consistency-audit）②传入参数是否指向预期目标（本经验）。
- **map_id 都能合法加载、无报错 =/= 跳对了地图**。静默跳错只能靠核对标识符发现，不要被"无报错"误导而跳过此检查。
- 测试模式返回逻辑是高发区：测试模式有独立的 map_id（如 "test"），但非测试模式的默认参数（如 "test_map"）会"渗透"到测试模式入口，除非显式分支。

## Applicability Boundaries
- **适用**：存在多套近似同名的场景/地图（内置 vs 数据驱动、测试 vs 正式、A 区域 vs B 区域）；多入口各自硬编码场景标识符；go_to_map 有默认参数且被无参数调用。
- **不适用**：单一地图/单一入口；标识符唯一且无近似歧义；所有入口都显式传参且无默认值依赖。
- **重新评估条件**：若新增一套地图（如 "endless" 无尽模式），需重新核对所有入口的 map_id 传参是否覆盖新场景的正确返回；若重构为单一地图系统（消除内置 vs JSON 双轨），本检查可简化。

## Evidence or Examples
- 项目 card 发现的 map_id 对照表：

  | 标识符 | 实现来源 | 加载方式 | 内容 |
  |--------|----------|----------|------|
  | `"test"` | 内置代码 3 层 | `map_controller.gd:55-57` → `_init_test_map()` | 营地/普通战斗/精英战斗 |
  | `"test_map"` | JSON 4 房间 | `map_database.get_map("test_map")` → `data/maps/test_map.json` | 入口大厅/竞技场/储物室/奖励房 |
  | `"endless"` | 内置无尽模式 | `_init_endless()` | 逐层推进 |

- 不一致调用点（`go_to_map` 默认参数为 `"test_map"`，见 `game_manager.gd:152`）：

  | 位置 | 传参 | 上下文 | 问题 |
  |------|------|--------|------|
  | `pre_battle_card_select.gd:277` | 无参数 → `"test_map"` | 返回地图按钮 | 未走 TransitionManager、未保存状态、默认指向 JSON 地图 |
  | `reward_screen.gd:57` | 硬编码 `"test_map"` | 战斗奖励返回 | 测试模式下应回 `"test"` 却回 `"test_map"` |
  | `battle.gd:268` | 硬编码 `"test_map"` | 胜利继续 | 同上 |
  | `battle.gd:148` | `"test"` | 测试模式退出 | 正确指向内置测试地图 |
  | `relic_reward_screen.gd:77` | `"test"`（test_mode 时） | 遗物选择返回 | 正确 |

- 潜在 bug：测试模式下从战斗准备/奖励返回会跳到 JSON 地图（`"test_map"`，4 房间）而非内置测试地图（`"test"`，3 层），且 `pre_battle_card_select.gd:277` 还额外缺失过渡动画和地图状态保存。