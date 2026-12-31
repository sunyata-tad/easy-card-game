---
id: 2026-10-30-godot-dev-verify-artifacts-cleanup-checklist
title: Godot 开发期验证产物清理清单——区分 test_scene 类目录与运行时数据，同步 .gitignore 白名单与文档引用
category: workflow
nature: methodology
created_at: 2026-10-30T14:52:00
updated_at: 2026-10-30T15:19:12
tags: [cleanup, gitignore, dev-artifacts, godot, housekeeping]
keywords: [godot, test_scene, dev-verify-artifacts, runtime-data, gitignore-whitelist, cleanup-checklist, import-file-residue, project-slim, map_id-reference, doc-sync]
problem_patterns: [dev-verify-artifacts-accumulate-and-tracked-by-git, gitignore-whitelist-dangling-after-delete, near-duplicate-name-masks-runtime-data]
source_sessions: ses_e78f74c7affeb3ulsxQaIC37cI
project: card
severity: low
quality_score: 78
hit_count: 7
last_hit_at: 2026-11-02T21:32:03
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-28-godot-temporary-autoload-verify-global-class-dependent-scene, 2026-10-28-godot-ui-runtime-verify-scenetree-autoload-nav, 2026-10-30-godot-multi-entry-scene-id-mismatch]
---

# Godot 开发期验证产物清理清单——区分 test_scene 类目录与运行时数据，同步 .gitignore 白名单与文档引用

## Scenario
Godot 项目在开发期会积累大量验证脚本/截图（如 `test_scene/` 目录下的 `test_*.gd`、`test_*.tscn`、`*.png`、自动化 `.ps1`），这些产物被 git 跟踪（.gitignore 白名单显式放行）。项目需精简时考虑删除这些开发期产物，但需区分哪些是纯开发期产物（可删）vs 运行时数据（不可删），且删除后需同步清理 .gitignore 白名单和文档引用，否则 git 配置出现悬空白名单、文档描述过时。

触发信号：项目根存在大量 `test_*` / `screenshot*` / `tmp*` 文件；.gitignore 采用白名单模式（`/*` 默认忽略 + `!xxx/` 显式放行）；文档中引用了这些测试产物；同时存在名称相似的运行时数据文件（如 `data/maps/test_map.json`）。

## Key Signals
- 项目根存在 `test_scene/` / `test_screenshots/` 类目录，内含大量 `test_*.gd`/`.tscn`/`.png`/`.ps1`，文件数上百。
- `.gitignore` 采用白名单模式：根目录 `/*` 默认忽略所有直接子项，再 `!test_scene/` 显式放行——删目录后若不删白名单条目，留下悬空放行规则。
- 文档（PROJECT_STATE.md、GAME_DESIGN.md）中引用了测试地图/test_scene 相关描述，删后过时。
- 同时存在 `data/maps/test_map.json` 等运行时数据文件，名称含 "test" 但被代码默认参数引用，性质完全不同——名称相似是最易误删的陷阱。

## Essence
清理开发期验证产物的关键不是"删目录"本身，而是**三步区分+同步**：
1. **区分开发期产物 vs 运行时数据**：grep 该文件/目录是否被 `project.godot` autoload、主场景、SCENES 路径表、`go_to_xxx` 默认参数、`.tscn` ext_resource 引用——被引用的是运行时（不可删），未被引用的是开发期（可删）。**不要凭名称猜测**：含 "test" 的不一定是测试产物，可能是运行时数据。
2. **同步 .gitignore 白名单**：白名单模式下删目录必须同步删 `!<目录>/` 条目，否则留下悬空放行规则（虽不报错但造成配置噪音，且新增同名目录会被意外放行）。
3. **同步文档引用**：grep 文档中对该目录的描述，更新或移除。

被否决的替代方案：
1. **直接 rm -rf test_scene/ 不检查引用**：可能误删被运行时引用的数据文件（如 `test_map.json` 被 `go_to_map()` 默认参数引用）。
2. **只删目录不改 .gitignore**：白名单留下悬空条目，git 状态混乱。
3. **保留所有 test_* 文件**：项目体积膨胀，开发期产物与运行时代码混杂，增加新成员理解成本。

## Approach
1. **识别候选清理目录**：`ls` 项目根，找 `test_*` / `screenshots*` / `tmp*` 类目录。
2. **判断开发期 vs 运行时**：对每个候选目录/文件，grep 其路径是否被以下引用：
   - `project.godot` 的 `[autoload]` 段
   - `project.godot` 的 `run/main_scene`
   - 代码中的 SCENES 路径表 / `load()` / `preload()` / `go_to_xxx` 默认参数
   - `.tscn` 场景的 `ext_resource`
   未被任何引用 → 开发期产物（可删）；被引用 → 运行时数据（不可删）。
3. **检查 git 跟踪状态**：若 .gitignore 用白名单模式，找 `!<目录>/` 放行条目及其行号。
4. **检查文档引用**：`grep` 文档（`*.md`）中对该目录/文件的描述。
5. **执行清理**：
   - 删除开发期产物目录。
   - 移除 .gitignore 中对应的 `!<目录>/` 白名单条目。
   - 更新文档中相关描述（标注已清理或移除引用）。
   - 检查是否有 `.import` 文件残留（Godot 资源导入文件，删 `.png`/`.tscn` 后对应 `.import` 可能残留）。
6. **验证**：`git status` 确认无悬空白名单；`godot --path . --quit` 快速确认项目仍能正常启动（无缺失资源报错）。

## Faster Next Time
- 删目录前先 grep 引用关系，不要凭名称猜测——"test_map" 可能是运行时数据（被 `go_to_map()` 默认参数引用）而非测试产物。
- .gitignore 白名单模式下，删目录必须同步删白名单条目——这是最易漏的一步，留下悬空 `!xxx/` 规则。
- Godot 项目额外检查 `.import` 文件：删 `.png`/`.tscn` 后对应的 `.png.import`/`.tscn.import` 可能残留。
- 清理后用 `godot --path . --quit` 快速验证项目仍能启动，比逐个检查引用更快。
- 安排在功能稳定后清理，不要在功能开发中途清理验证产物——可能丢失正在用的调试工具。

## Applicability Boundaries
- **适用**：Godot/游戏项目积累大量开发期验证脚本/截图；.gitignore 白名单模式；需精简项目体积或清理历史产物；验证工作流已完成（对应 autoload 已从 project.godot 移除）。
- **不适用**：开发期产物仍在活跃使用（如 CI/CD 或持续集成依赖）；.gitignore 黑名单模式（删目录无需改 .gitignore）；纯个人项目无文档需同步；验证工作流仍在进行（临时 autoload 仍在 project.godot 中）。
- **重新评估条件**：若开发期验证脚本被 CI/CD 或自动化测试引用，则不可删除（需先迁移引用）；若项目转为多人协作且需保留验证脚本作为回归测试，则不应清理。
- **anti-pattern**：不要在功能开发中途清理验证产物——可能丢失正在用的调试工具；不要批量删所有 `test_*` 而不逐一核对引用——名称相似的运行时数据最易误删。

## Evidence or Examples
- 项目 card 的 `test_scene/` 目录：122 个文件（`test_*.gd`/`.tscn`/`.png` + `auto_test.ps1` + `ext_screenshots.ps1`），被 `.gitignore:33` 的 `!test_scene/` 白名单放行。
- 判断：`test_scene/` 不被 `project.godot` autoload/主场景引用，不被 SCENES 路径表引用，不被任何 `go_to_xxx` 默认参数引用 → 开发期产物，可删。
- 对比：`data/maps/test_map.json` 被 `game_manager.gd:152` 的 `go_to_map()` 默认参数 `"test_map"` 引用 → 运行时数据，**不可删**。两者名称都含 "test"，但性质完全不同。
- 清理需同步：移除 `.gitignore:33` 的 `!test_scene/`、更新 `PROJECT_STATE.md:133,155` 和 `GAME_DESIGN.md:90` 中对 test_scene 的引用、检查 `test_*.png.import` 残留。
- 相关经验：`test_scene/` 中的验证脚本对应"临时 autoload 验证"工作流（见 2026-10-28-godot-temporary-autoload-verify-global-class-dependent-scene、2026-10-28-godot-ui-runtime-verify-scenetree-autoload-nav），清理意味着该验证工作流已完成且临时 autoload 已从 project.godot 移除（当前 project.godot 仅含 8 个正式运行时 autoload，无验证用临时 autoload）。