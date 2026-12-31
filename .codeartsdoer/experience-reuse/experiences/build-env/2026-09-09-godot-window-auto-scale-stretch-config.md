---
id: 2026-09-09-godot-window-auto-scale-stretch-config
title: Godot 4 窗口自适应缩放：stretch 配置即可无需 autoload
category: build-env
nature: pitfall
created_at: 2026-09-09T14:47:03
updated_at: 2026-09-21T16:04:24
tags: [Godot 4, 窗口缩放, stretch 配置, project.godot, 编辑器限制]
keywords: [Godot 4, window resize, stretch mode, canvas_items, aspect keep, project.godot, auto scale, autoload unnecessary, editor runtime window lock, display stretch]
problem_patterns: [过度工程化自适应逻辑, 引擎内置功能被忽略]
source_sessions: [ses_f9828b599ffehqTpG3dV8NTMlb]
project: card
severity: medium
quality_score: 80
hit_count: 3
last_hit_at: 2026-10-06T21:34:36
low_quality_hit_count: 0
tier: A
related_experiences: [2026-09-21-godot-fullscreen-mode-switch-decision, 2026-09-21-godot-export-packaging-config-and-behavior]
---

# Godot 4 窗口自适应缩放：stretch 配置即可无需 autoload

## Scenario

卡牌游戏需要窗口缩放时 UI 和游戏元素自动适配。最初方案是写 autoload 脚本监听 `viewport.size_changed` 信号，手动计算缩放因子并调整所有节点。实际发现 Godot 4 引擎内置的 stretch 配置已完全覆盖此需求。

## Key Signals

- 初始方案：autoload + `get_viewport().size_changed` + 手动遍历节点调整缩放
- 关键发现：`project.godot` 中 `display/window/stretch/mode` 和 `aspect` 两个配置项即可实现自动适配
- 验证限制：Godot 编辑器运行游戏时窗口大小被锁定，无法在编辑器内测试缩放效果，必须独立运行可执行文件验证

## Essence

**Godot 4 的 stretch 系统是引擎级自动缩放方案**，配置两个项即可：
- `display/window/stretch/mode = "canvas_items"`：以 canvas items 为基准缩放，UI 和 2D 元素自动适配
- `display/window/stretch/aspect = "keep"`：保持宽高比，避免拉伸变形

**无需 autoload、无需手动信号监听、无需遍历节点**。引擎在窗口大小变化时自动处理 viewport 缩放和坐标映射。

**编辑器运行时窗口锁定**是 Godot 编辑器的已知限制，不影响实际打包后的行为。测试缩放必须用独立运行的工程或导出的可执行文件。

## Approach

1. 在 `project.godot` 中设置（或通过 Project Settings → Display → Window → Stretch）：
   ```ini
   [display]
   window/stretch/mode="canvas_items"
   window/stretch/aspect="keep"
   ```
2. 删除任何为窗口缩放编写的 autoload 脚本
3. 设置设计基准分辨率：`display/window/size`（如 `1280×720`）
4. 验证缩放效果：**不要在编辑器内运行测试**（窗口锁定），改为：
   - 导出独立可执行文件运行
   - 或用命令行 `godot --path <project_dir>` 独立运行
5. 拖拽窗口边缘调整大小，确认 UI 和游戏元素自动适配且不变形

## Faster Next Time

- 窗口自适应需求第一步：检查 `project.godot` 的 `display/window/stretch/` 配置，而非写 autoload
- Godot 编辑器内无法测试窗口缩放——直接用命令行独立运行或导出测试，避免在编辑器内反复尝试
- `stretch/mode` 选项速查：
  - `"disabled"`：不缩放（像素级精确）
  - `"canvas_items"`：UI 和 2D 元素缩放（最常用）
  - `"viewport"`：整个 viewport 缩放（含 3D）

## Applicability Boundaries

- 适用于 Godot 4.x（Godot 3 配置路径不同：`display/stretch/mode`）
- 适用于 UI 和 2D 游戏元素的自动缩放
- 不适用于需要非均匀缩放（宽高独立拉伸）的场景——`aspect = "keep"` 会保持宽高比
- 不适用于需要动态切换设计分辨率的场景——stretch 配置是静态的
- 编辑器内运行无法测试窗口缩放，这是编辑器限制而非配置问题

## Evidence or Examples

- 项目 `card` 的 `project.godot` 配置：
  ```ini
  [display]
  window/size/width=1280
  window/size/height=720
  window/stretch/mode="canvas_items"
  window/stretch/aspect="keep"
  ```
- 原方案 autoload 脚本已删除，改用纯配置
- 编辑器内运行时窗口大小固定，用命令行 `godot --path .` 独立运行验证缩放正常