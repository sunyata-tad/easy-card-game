---
id: 2026-10-29-scene-transition-consistency-audit
title: 场景切换过渡一致性审计——grep 直接跳转调用排除 TransitionManager 行找出缺失过渡
category: debugging
nature: methodology
created_at: 2026-10-29T18:28:48
updated_at: 2026-10-29T18:47:11
tags: [scene-transition, audit, grep, transition-manager, consistency]
keywords: 场景切换, 过渡动画, TransitionManager, go_to_battle, go_to_menu, 直接跳转, grep审计, 一致性检查, 缺失过渡, 黑屏跳转, 过渡管理器, change_scene
problem_patterns: 部分场景切换走TransitionManager有过渡动画, 部分直接调go_to_xxx无过渡, 用户感知不一致
source_sessions: ses_e78d4b5a9ffeymjD5UB9VfXpSK
project: card
severity: low
quality_score: 82
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences: []
---

# 场景切换过渡一致性审计——grep 直接跳转调用排除 TransitionManager 行找出缺失过渡

## Scenario
项目中引入了 TransitionManager（或类似过渡管理器）统一处理场景切换的淡入淡出/滑动等过渡动画。但在迭代过程中，部分代码直接调用 `get_tree().change_scene()` 或自定义 `go_to_xxx()` 函数跳转场景，绕过了 TransitionManager。这导致部分场景切换有过渡动画、部分硬切黑屏，用户体验不一致。这类问题不会产生任何错误或警告，只能通过系统性审计发现。

## Key Signals
- 用户反馈某些场景切换有淡入淡出过渡、某些没有（硬切）。
- 代码中同时存在两种跳转方式：`TransitionManager.transition_to("xxx")` 和直接 `go_to_battle()` / `get_tree().change_scene_to_file("res://scenes/xxx.tscn")`。
- TransitionManager 自身内部也调用 `change_scene`（这是正常的），需要与绕过过渡的直接调用区分。

## Essence
场景切换过渡的一致性需要系统性审计而非逐文件目检。核心方法是用 grep 搜索所有场景跳转调用，然后排除 TransitionManager 内部实现行（它合法地调用 `change_scene`），剩余的就是绕过过渡的跳转点。这种"grep 全部 → 排除合法 → 剩余即问题"的审计模式可复用于任何"统一入口 vs 绕过入口"的一致性检查。

## Approach
1. **搜索所有场景跳转调用**：
   ```bash
   grep -rn "change_scene_to_file\|change_scene_to_packed\|go_to_battle\|go_to_menu\|go_to_title" scripts/ scenes/
   ```
   或用 Grep 工具搜索 `change_scene|go_to_` 模式。

2. **排除 TransitionManager 自身的行**：
   - TransitionManager 脚本内部的 `change_scene` 调用是合法实现，不是绕过。
   - 在 grep 结果中排除文件路径含 `transition_manager` 或 `TransitionManager` 的行。

3. **逐个检查剩余调用点**：
   - 每个剩余调用都是潜在缺失过渡的跳转。
   - 判断该跳转是否应该走 TransitionManager（大部分应该）。

4. **修复**：将直接跳转改为 `TransitionManager.transition_to(xxx)` 或对应过渡方法。

5. **验证**：触发每个修复后的场景切换，确认过渡动画出现。

## Faster Next Time
- **审计模式可复用**：任何"统一入口 vs 绕过入口"的一致性问题（如统一日志、统一错误处理、统一资源加载）都可用"grep 全部 → 排除合法入口 → 剩余即违规"模式审计。
- **新增跳转时 review**：在 code review 中检查新增的场景跳转是否走 TransitionManager，从源头阻止不一致。
- **用 lint 规则**：若项目有自定义 lint，可加规则禁止在 TransitionManager 之外直接调用 `change_scene`。

## Applicability Boundaries
- **适用**：有 TransitionManager/场景过渡管理器的项目；项目迭代中渐进引入过渡管理器但旧代码未全量迁移；需要审计过渡一致性的场景。
- **不适用**：无过渡需求的项目（直接 `change_scene` 即可）；TransitionManager 尚未引入（先引入再审计）；所有跳转已确认走 TransitionManager（无需审计）。
- **语言/引擎无关**：grep 审计方法适用于任何语言/引擎，只需替换搜索的模式和排除的文件名。

## Evidence or Examples
- 项目 `card`（Godot 4 卡牌游戏）中审计发现多处直接 `go_to_battle` / `go_to_menu` 调用绕过 TransitionManager，部分场景切换无过渡动画。通过 grep 搜索 `go_to_` 模式并排除 `transition_manager.gd` 内部行，定位所有缺失过渡的跳转点，统一改为走 TransitionManager。