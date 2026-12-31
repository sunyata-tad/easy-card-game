---
id: 2026-10-31-debug-ui-isolate-from-production-scene
title: 调试 UI 应与生产场景隔离而非嵌入正常游戏流程
category: workflow
nature: methodology
created_at: 2026-10-31T01:17:25
updated_at: 2026-10-31T01:17:25
tags: [debug-ui, scene-isolation, production-code, test-scene]
keywords: [debug panel, debug UI, production scene, test scene, scene isolation, debug flag, main menu test button, debug tool placement, game flow contamination]
problem_patterns: [debug-ui-in-production-scene, debug-tool-contaminates-game-flow]
source_sessions: [ses_e72360345ffeOFLWBhdbU2HfTl]
project: card
severity: medium
quality_score: 74
hit_count: 1
last_hit_at: 2026-11-01T19:29:49
low_quality_hit_count: 0
tier: A
related_experiences: []
---

# 调试 UI 应与生产场景隔离而非嵌入正常游戏流程

## Scenario

在游戏开发过程中，为了诊断布局问题、查看运行时状态或验证逻辑，开发者会在游戏场景中添加调试 UI 面板（如信息显示面板、坐标查看器、状态检查器）。开发完成后，这些调试 UI 如果留在生产场景中，会污染正常游戏流程，影响玩家体验，并增加维护负担。

## Key Signals

1. 调试面板在正常游戏流程中可见，玩家能触发或看到调试信息。
2. 调试 UI 的代码与生产代码混在同一场景文件中，难以分离。
3. 发布前需要手动删除调试代码，容易遗漏。
4. 调试面板的信号连接干扰了正常游戏逻辑。

## Essence

调试 UI 与生产 UI 有不同的生命周期和受众：调试 UI 是开发期的临时工具，生产 UI 是面向玩家的正式界面。将两者混合在同一场景中违反了**关注点分离**原则，导致：调试代码可能遗忘在生产中、调试信号干扰生产逻辑、发布前清理成本高。正确做法是将调试 UI 隔离到独立场景或用编译标志/调试标志门控。

## Approach

1. **独立测试场景**：为调试需求创建专门的测试场景（如 `DebugBattleScene.tscn`），在主菜单添加测试入口按钮（仅 debug build 可见）。
2. **调试标志门控**：若必须在生产场景中调试，用 `OS.is_debug_build()` 或自定义 `DebugFlags` 门控所有调试 UI 的创建和显示。
3. **信号隔离**：调试 UI 的信号连接使用独立方法，不与生产信号链耦合，确保移除调试 UI 后生产信号链完整。
4. **提交前检查**：在提交前检查生产场景文件中是否包含调试 UI 节点，发现则移除或迁移到测试场景。

## Faster Next Time

- 添加调试 UI 前先决定归属：`DebugScene` 还是 `debug-flag gated`，不要直接添加到生产场景。
- 在 `.tscn` 文件中搜索 `debug`/`Debug` 命名节点，确认是否应存在于生产场景。
- 用 `OS.is_debug_build()` 自动隐藏调试 UI，release build 中自动移除，无需手动清理。
- 主菜单的"测试入口"按钮用 `OS.is_debug_build()` 控制可见性，release build 中自动隐藏。

## Applicability Boundaries

- **适用**：所有游戏开发项目，尤其是即将发布或已发布的游戏；使用 Godot `.tscn` 场景系统的项目；调试 UI 与生产 UI 混合的场景。
- **不适用**：纯内部工具/原型项目（不会发布给玩家）；调试 UI 本身就是产品功能的项目（如开发者工具应用）。
- **不应使用此方法的场景**：如果调试 UI 已经稳定且计划作为"高级玩家工具"保留在游戏中，则应将其视为正式功能而非调试工具，走正常 UI 开发流程。

## Evidence or Examples

- 在 card 项目中，战斗场景 `BattleScene.tscn` 中添加了调试信息面板用于诊断敌人布局问题。开发完成后面板仍留在场景中，在正常游戏中可见。正确做法是将面板移到 `DebugBattleScene.tscn` 或用 `OS.is_debug_build()` 门控。
- 会话 ID：ses_e72360345ffeOFLWBhdbU2HfTl