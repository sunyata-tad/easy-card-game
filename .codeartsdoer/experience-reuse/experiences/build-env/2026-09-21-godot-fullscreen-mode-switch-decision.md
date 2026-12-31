---
id: 2026-09-21-godot-fullscreen-mode-switch-decision
title: Godot 4 全屏功能方案选择：运行时切换优于启动即全屏
category: build-env
nature: decision
created_at: 2026-09-21T14:49:47
updated_at: 2026-09-21T15:59:59
tags: [Godot 4, 全屏, DisplayServer, 方案权衡, 设置选项]
keywords: [Godot 4, fullscreen, DisplayServer, window_set_mode, MODE_FULLSCREEN, MODE_EXCLUSIVE_FULLSCREEN, MODE_WINDOWED, fullscreen toggle, Alt+Enter, project.godot fullscreen, runtime fullscreen switch, platform detection]
problem_patterns: [全屏实现方案选择, 全屏与窗口模式切换, 平台区分桌面与移动]
source_sessions: [ses_f3d554e82ffeeYrSTF0axxkSN8]
project: card
severity: low
quality_score: 84
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences: [2026-09-09-godot-window-auto-scale-stretch-config, 2026-09-21-godot-platform-detection-three-api-levels]
---

# Godot 4 全屏功能方案选择：运行时切换优于启动即全屏

## Scenario

游戏需要全屏功能以提供沉浸式体验。存在两种实现路径：通过 `project.godot` 配置启动即全屏，或通过代码运行时切换。需要决定采用哪种方案，并确定具体的全屏模式枚举选择。用户希望在设置中提供全屏选项（桌面平台），同时需要区分桌面和移动平台以决定是否暴露该选项。

## Key Signals

- 项目已有 stretch 配置（`canvas_items` + `keep`），窗口缩放无需代码
- 用户需求：在设置中加入"是否全屏"选项（电脑平台）
- 用户追问：如何区分电脑和手机
- 两种方案不冲突，可都做，但推荐运行时切换

## Essence

**全屏功能两种方案对比**：

| 方案 | 做法 | 适用场景 |
|---|---|---|
| **启动即全屏** | `project.godot` 设 `display/window/size/fullscreen=true` | 强制全屏体验，无切换需求 |
| **运行时切换**（推荐） | 代码 `DisplayServer.window_set_mode(MODE_FULLSCREEN / MODE_WINDOWED)`，绑 Alt+Enter 或设置项 | 给玩家选择，灵活 |

**推荐运行时切换**：默认窗口模式（如 1152×648），提供快捷键/设置项切全屏。理由：
1. 给玩家选择权，避免强制全屏引起反感
2. 可持久化用户偏好到存档/设置文件
3. 与设置界面集成更自然

**全屏模式枚举选择**：
- `MODE_FULLSCREEN`：独占全屏（改变显示器分辨率）
- `MODE_EXCLUSIVE_FULLSCREEN`：无边框全屏（更现代，不改变分辨率，推荐）
- `MODE_WINDOWED`：窗口模式

**平台区分**（桌面 vs 移动）：全屏选项仅在桌面平台暴露，移动平台默认全屏。平台检测 API 的选择（`OS.has_feature` 优先于 `DisplayServer.get_name()`，按语义选择）参见相关经验 `2026-09-21-godot-platform-detection-three-api-levels`。

## Approach

1. **运行时全屏切换代码**（绑 Alt+Enter 快捷键）：
   ```gdscript
   func _unhandled_input(event: InputEvent) -> void:
       if event is InputEventKey and event.pressed and event.alt_pressed and event.keycode == KEY_ENTER:
           _toggle_fullscreen()

   func _toggle_fullscreen() -> void:
       if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_WINDOWED:
           DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
       else:
           DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
   ```
2. **设置界面集成**（仅桌面平台）：
   ```gdscript
   # 判断是否为桌面平台（推荐 OS.has_feature，API 选择详见 platform-detection 经验）
   var is_desktop := OS.has_feature("pc")
   # 仅桌面平台显示全屏选项
   fullscreen_checkbox.visible = is_desktop
   ```
3. **持久化用户偏好**：将全屏状态存入设置文件，启动时读取并应用
4. **启动即全屏**（如需强制）：`project.godot` 设 `display/window/size/fullscreen=true`

## Faster Next Time

- 全屏需求第一步：决定是否需要切换。需要切换 → 运行时方案；强制全屏 → 配置方案
- 全屏模式选择：优先 `MODE_EXCLUSIVE_FULLSCREEN`（无边框全屏），除非需要独占改变分辨率
- 平台区分：用 `OS.has_feature("pc")` 判断桌面，全屏选项仅桌面暴露；完整 API 选择规则参见 `2026-09-21-godot-platform-detection-three-api-levels`
- 设置选项仅桌面暴露：移动平台默认全屏，无需切换选项
- 全屏切换 + stretch 配置可共存：全屏时 stretch 仍然生效，内容自动适配分辨率

## Applicability Boundaries

- 适用于 Godot 4.x（`DisplayServer` API 是 Godot 4 新增，Godot 3 用 `OS.window_fullscreen`）
- `MODE_EXCLUSIVE_FULLSCREEN` 需要 Godot 4.0+，部分旧驱动可能不支持，可回退 `MODE_FULLSCREEN`
- 平台区分方法 `OS.has_feature("pc")` 适用于 Godot 4.x；API 选择细节（has_feature vs get_name vs DisplayServer）委托给 `2026-09-21-godot-platform-detection-three-api-levels`
- 本经验为方案权衡性质，代码示例未经实际运行验证，使用时需根据项目结构调整信号绑定和设置持久化逻辑
- 全屏选项仅桌面平台的结论适用于大多数游戏；若移动平台也需窗口/全屏切换则不适用

## Evidence or Examples

- 项目 `card` 的需求：在设置中加入"是否全屏"选项（电脑），用户确认方向为运行时切换 + 设置集成
- 项目 `card` 当前 `project.godot` 未设 `display/window/size/fullscreen`，默认窗口模式 1152×648
- 用户追问"如何区分电脑和手机" → 需要在设置界面根据平台条件显示全屏选项
- 注：本经验来自讨论阶段，全屏功能尚未实现，代码示例为方案设计待验证