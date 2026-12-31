---
id: 2026-10-28-godot-ui-runtime-verify-scenetree-autoload-nav
title: Godot 4 UI 运行时渲染验证方法演进（PowerShell坐标→gdmcp→-s脚本→临时autoload→直接调API）
category: debugging
nature: methodology
created_at: 2026-10-28T20:21:41
updated_at: 2026-10-28T20:31:25
tags: [godot, ui-verification, scenetree-script, autoload, runtime-test]
keywords: Godot 4, UI runtime verification, SceneTree script, -s flag, autoload, TransitionManager, current_scene null, ConfirmationDialog, start_battle, analyzeImage, headless, screenshot, 运行时验证, 场景导航, 截图验证
problem_patterns: 修改UI后需验证渲染效果但无法直接看到画面, godot -s脚本autoload不加载报Identifier not found, 场景转场中current_scene为null无法定位节点, 模态确认框阻断自动导航
source_sessions: [ses_e7dd8b4d0ffetvlcmF2i0tPtQ0, ses_e7da0cf7cffeNWXVd5RD6LwhFh]
project: card
severity: medium
quality_score: 88
hit_count: 7
last_hit_at: 2026-11-02T16:06:34
low_quality_hit_count: 0
tier: S
related_experiences: [2026-10-28-godot-pixel-texture-stylebox-integration-pitfalls, 2026-10-08-gdmcp-cli-runtime-testing-pitfalls, 2026-10-22-windows-godot-process-screenshot-pitfalls, 2026-10-06-godot-scenetree-script-autoload-identifier-not-found, 2026-10-06-visual-feedback-screenshot-keep-target-alive]
---

# Godot 4 UI 运行时渲染验证方法演进（PowerShell坐标→gdmcp→-s脚本→临时autoload→直接调API）

## Scenario
修改 Godot 4 UI（如替换 StyleBox、调整节点结构）后，需要验证渲染效果是否符合预期（像素风边框、按钮三态、面板分层等）。但 CLI 环境无法直接看到画面，需找到一种可靠的"修改→运行→截图→分析"闭环验证方法。项目有 autoload 全局管理器（GameManager/TransitionManager/UIStyle 等）和转场系统，增加了自动导航复杂度。

## Key Signals
验证方法逐级失败的症状链：
1. **PowerShell 坐标点击失效**：`auto_test.ps1` 用 `SetCursorPos`+`mouse_event` 模拟点击固定坐标，截图仍是主菜单（窗口位置/缩放变化导致坐标偏移，见 2026-10-22-windows-godot-process-screenshot-pitfalls）。
2. **gdmcp CLI 不可用**：`gdmcp` 不在当前 Agent 工具集，无法通过 MCP 调用引擎运行时（见 2026-10-08-gdmcp-cli-runtime-testing-pitfalls）。
3. **`-s` 脚本 autoload 不加载**：`godot --path <proj> -s script.gd` 运行 SceneTree 脚本时，报 `Identifier not found: TransitionManager`，`start.gd` 编译失败——`-s` 模式不加载 project.godot 的 autoload（见 2026-10-06-godot-scenetree-script-autoload-identifier-not-found）。
4. **current_scene 转场中为 null**：改用临时 autoload 后导航成功，但 `get_tree().current_scene` 在转场动画期间返回 null，无法定位目标场景节点。
5. **存档确认框阻断**：点击"开始游戏"后弹出 ConfirmationDialog（"检测到已有存档！"），模态框阻断场景切换，自动导航卡住。

## Essence
Godot 4 有四种 UI 运行时验证路径，可靠性递增：①外部坐标模拟（脆弱）→ ②MCP CLI（依赖工具集）→ ③`-s` 脚本（不加载 autoload）→ ④临时 autoload 脚本（可靠）。路径④的三个关键点：a) 脚本须声明为 `extends Node` 并临时注册到 project.godot 的 `[autoload]`；b) 转场中用 `get_tree().root` 递归查找节点而非 `current_scene`；c) 模态对话框需脚本主动查找并点击确认按钮。若只需验证单节点渲染（不依赖全局管理器），可绕过导航直接实例化场景节点截图。最终验证用截图 + analyzeImage 工具做视觉确认。

## Approach
**方法 0：单节点渲染验证（不依赖 autoload，最轻量）**
```gdscript
# render_card_check.gd — 用 -s 运行，实例化单个场景节点截图
extends SceneTree
func _init():
    var card = load("res://scenes/Card.tscn").instantiate()
    root.add_child(card)
    await process_frame
    await create_timer(0.2).timeout
    get_viewport().size = Vector2(1152, 648)  # 显式设视口尺寸确保截图分辨率
    var img = root.get_texture().get_image()
    img.save_png("user://card_frame_check.png")
    quit()
```
```bash
godot --path <project> -s test_scene/render_card_check.gd
```
适用：验证单节点外观（卡框、按钮、面板），不触发场景切换/ autoload 逻辑。

**方法 1：完整流程导航验证（临时 autoload，可靠）**
1. 写导航脚本 `extends Node`，`_ready()` 中用 `call_deferred` 启动第一步（避免 `_ready` 内直接 await 时序问题），后续用 `await` + 定时器逐步点击。
2. 临时加到 `project.godot`：
   ```
   [autoload]
   NavCheck="*res://test_scene/nav_battle_check.gd"
   ```
3. 正常启动游戏（不加 `-s`）：`godot --path <project>`，autoload 自动加载。
4. 脚本内导航：
   ```gdscript
   # 点击按钮（用信号而非坐标）
   var btn = get_node_or_null("root/Control/MenuCenter/MenuBox/Button_start")
   btn.pressed.emit()  # 或 btn.emit_signal("pressed")
   await get_tree().create_timer(2.0).timeout  # 等转场
   ```
5. **处理模态确认框**：点击后查找 ConfirmationDialog 并确认：
   ```gdscript
   var dialog = get_tree().root.find_child("ConfirmationDialog", true, false)
   if dialog: dialog.get_ok_button().pressed.emit()
   ```
6. **转场中定位节点**：`current_scene` 为 null 时用 root 递归：
   ```gdscript
   var map = get_tree().root.find_child("MapScreen", true, false)
   var node_container = map.find_child("NodeContainer", true, false) if map else null
   ```
7. **直接调 API 进战斗**（绕过地图导航复杂度）：
   ```gdscript
   GameManager.start_battle([], true)  # test_mode=true
   await get_tree().create_timer(1.0).timeout
   ```
8. 截图：`get_viewport().get_texture().get_image().save_png("user://scr.png")`。
9. 验证后**移除临时 autoload**，清理验证产物。

**方法 2：截图视觉确认**
- 用 analyzeImage 工具（或人工）检查截图：像素边框、角宝石、分层、无白块/拉伸/报错。
- headless 场景解析作为快速前置检查：`godot --path <project> --headless` 无报错再跑完整验证。

## Faster Next Time
- **先判断验证目标**：只需看单节点外观 → 方法 0（`-s` + instantiate，30秒出结果）；需验证完整流程 → 方法 1（临时 autoload）。
- **`-s` 模式 autoload 坑**：看到 `Identifier not found: XxxManager` 立即判断脚本依赖 autoload，改用临时 autoload 方式，不要在 `-s` 脚本里尝试引用全局管理器。
- **转场 null 坑**：导航后 `current_scene` 为 null → 改用 `get_tree().root.find_child("NodeName", true, false)` 递归查找，不要依赖 current_scene。
- **模态框阻断坑**：自动导航卡住 → 检查是否有 ConfirmationDialog/AcceptDialog 弹出，脚本主动 emit 确认按钮的 pressed 信号。
- **直接调 API 短路**：地图/关卡导航复杂时，直接调 `GameManager.start_battle()` 等高层 API 跳过中间导航，只验证目标场景。
- **增量验证**：每步改动后先 `--headless` 解析无报错，再单节点截图，最后完整流程，定位问题到单次改动。
- **autoload 脚本模板化**：把导航验证脚本做成可复用模板，改场景名/按钮文本即用，避免每次重写。
- **递归查找节点 helper**：封装 `_find_node(root, name)` / `_find_node_by_text(root, text)` 递归遍历 helper，应对 current_scene null 和动态节点，比硬编码节点路径更健壮。

## Applicability Boundaries
- 适用：Godot 4、需验证 UI 渲染效果、CLI/Agent 环境无法直接看画面、项目有 autoload 全局管理器。
- 不适用：有 GUI 编辑器可直接预览（直接看即可）；验证逻辑而非渲染（用单元测试/GUT 框架）；Godot 3（autoload 和 SceneTree API 不同）。
- 方法 0 限制：实例化的节点若在 `_ready()` 中依赖 autoload 全局变量会报错，需确保目标场景自包含或 autoload 已加载。
- 方法 1 限制：临时修改 project.godot 有遗忘清理风险，务必在验证后移除 autoload 条目并确认 git diff 干净。

## Evidence or Examples
- 项目 `card` 实测验证像素 UI 修改（3 次增量提交 404ab7b7/aaacaa93/1c265c03）：
  - 方法 0 验证卡框：`test_scene/render_card_check.gd` 用 `-s` 实例化 Card.tscn 截图，analyzeImage 确认"像素金边+角宝石+艺术/文本分层正常"。
  - 方法 0 验证按钮：`test_scene/render_button_check.gd` 实例化带 theme 的按钮截图，首版 128×40 图高光不可见，换 256×56 后确认立体感。
  - 方法 1 验证完整流程：`test_scene/nav_battle_check.gd` 临时 autoload 导航 主菜单→存档确认→地图→`start_battle`→战斗，截图确认手牌卡牌显示像素金边卡框。
  - 试错记录：auto_test.ps1 坐标点击截图仍是主菜单；`-s` 模式报 `Identifier not found: TransitionManager`；autoload 模式 `current_scene` 为 null 改用 root.find_child；存档确认框阻断后加确认按钮 emit 逻辑。
- 产物清理：验证后移除临时 autoload、删除验证截图和脚本（git diff 确认 project.godot 无残留空行）。