---
id: 2026-10-28-godot-temporary-autoload-verify-global-class-dependent-scene
title: Godot 临时 autoload 验证依赖全局类的场景（-s 模式不加载 autoload 的替代方案）
category: testing
nature: methodology
created_at: 2026-10-28T21:47:00
updated_at: 2026-11-02T19:46:04
tags: [godot, autoload, testing, SceneTree, verification, global-class]
keywords: [autoload, 临时autoload, -s模式, SceneTree, 全局类, TransitionManager, 验证脚本, project.godot, 场景导航, 增量回退, identifier-not-found, compile-error]
problem_patterns: [autoload-not-loaded-in-script-mode, global-class-identifier-not-found]
source_sessions: ses_e7dd8b4d0ffetvlcmF2i0tPtQ0
project: card
severity: medium
quality_score: 73
hit_count: 1
last_hit_at: 2026-10-29T17:40:57
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-06-godot-scenetree-script-autoload-identifier-not-found
  - 2026-10-28-godot-scenetree-screenshot-correct-pattern
  - 2026-11-02-temporary-autoload-for-script-mode-load-verification
---

# Godot 临时 autoload 验证依赖全局类的场景

## Scenario

需要验证一个依赖 autoload 全局类（如 `TransitionManager`、`GameManager`、`UIStyle`）的场景能否正常加载和运行。直接用 `godot -s script.gd` 运行 SceneTree 脚本时，autoload 全局类未注册，脚本编译报 `Identifier not found` 错误，无法实例化目标场景进行验证。

## Key Signals

- 运行 `godot -s test_script.gd` 时报错：`SCRIPT ERROR: Compile Error: Identifier not found: TransitionManager`
- `ERROR: Failed to load script "res://scripts/start.gd" with error "Compilation failed".`
- 目标场景的 `_ready()` 或按钮回调中引用了 autoload 全局类（如 `TransitionManager.is_transitioning()`）
- `-s` 模式只加载主场景（或无主场景），不执行 `[autoload]` 段注册的全局节点

## Essence

`-s` 模式跳过了 `project.godot` 的 `[autoload]` 注册流程，全局类标识符在编译时不可用。解决方案是临时在 `project.godot` 的 `[autoload]` 段添加验证脚本作为 autoload 节点，这样 Godot 启动时会先注册所有原有 autoload（全局类可用），再执行验证脚本。验证完成后回退临时 autoload 配置。

## Approach

1. **写验证脚本**：`extends Node`（autoload 必须是 Node），在 `_ready()` 中执行验证逻辑（导航场景、截图、调用 API）
2. **临时加 autoload**：在 `project.godot` 的 `[autoload]` 段末尾加一行 `NavBattleCheck="*res://test_scene/nav_battle_check.gd"`
3. **运行游戏**：`godot --path . --quit-after <frames>`（非 headless，需要渲染；`--quit-after` 自动退出）
4. **处理交互流程**：脚本中用 `call_deferred` + 帧延迟模拟用户操作（点击按钮、处理确认框、导航场景）
5. **截图验证**：在验证流程关键节点 `get_viewport().get_texture().get_image().save_png(path)` 保存截图
6. **回退配置**：验证完成后从 `project.godot` 删除临时 autoload 行，`git checkout project.godot` 或手动编辑
7. **清理产物**：删除验证脚本和截图文件，确认 `git status` 无残留

## Faster Next Time

- 遇到 `-s` 模式 `Identifier not found: <全局类名>` 报错时，立即切到临时 autoload 方案，不要尝试在脚本中 `load()` 单个全局类（依赖链无法手动满足）
- 验证脚本用 `extends Node` 不是 `extends SceneTree`（autoload 节点必须是 Node）
- 用 `call_deferred` + `create_timer` 延迟操作，避免在 `_ready()` 中场景树尚未稳定时访问节点
- 导航流程中遇到模态对话框（如存档覆盖确认）时，用 `call_deferred` 在下一帧查找并点击确认按钮
- 如果只需验证单个控件渲染（不依赖全局类），仍用 `-s` + SceneTree 脚本更轻量
- 验证完立即回退 autoload + 清理文件，避免临时配置被误提交

## Applicability Boundaries

- **适用**：Godot 4 场景依赖 autoload 全局类（TransitionManager、GameManager、UIStyle 等）；需要通过完整游戏流程导航到目标场景验证；`-s` 模式编译报 `Identifier not found`
- **不适用**：验证单个控件渲染且不依赖全局类（用 `-s` + SceneTree 脚本更简单）；验证纯算法/数据逻辑（直接单元测试）；CI 环境（临时改 project.godot 不适合自动化）
- **与 `2026-11-02-temporary-autoload-for-script-mode-load-verification` 的区分**：两者核心技术相同（临时将脚本加为 autoload 绕过 `-s`/`--script` 不加载 autoload），但应用场景不同——本经验用于**运行时场景导航验证**（非 headless，需渲染+截图+`call_deferred` 模拟用户操作导航到目标场景）；该经验用于**编译时批量 `load()` 脚本验证**（`--headless`，不渲染，检查脚本能 load 成功）。检索时若目标是"场景运行/导航验证"命中本经验，若目标是"脚本编译检查"命中该经验。
- 如果目标场景的 autoload 依赖很深（10+ 个全局类互引），临时 autoload 方案仍可行，因为所有 autoload 都会被注册

## Evidence or Examples

- 项目 `card` 验证从主菜单到战斗的完整流程：
  - `-s` 模式报错：`SCRIPT ERROR: Compile Error: Identifier not found: TransitionManager` → `Failed to load script "res://scripts/start.gd"`
  - 切换为临时 autoload：`project.godot` 加 `NavBattleCheck="*res://test_scene/nav_battle_check.gd"`
  - 验证脚本 `extends Node`，`_ready()` 中 `call_deferred("run")` 延迟执行导航
  - 导航流程：点击「开始游戏」→ 处理存档确认框 → 进入地图 → 点击地图节点 → 调用 `GameManager.start_battle()` 进入战斗 → 截图
  - 验证通过后：`git checkout project.godot` 回退 autoload + 删除验证脚本和截图
- 已知坑：`-s` 模式下 `current_scene` 在转场动画中为 null，需用 `get_tree().root` 递归查找当前活跃场景节点