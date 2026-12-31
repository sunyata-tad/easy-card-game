---
id: 2026-10-28-godot-ui-runtime-verify-scenetree-autoload-nav
title: Godot 4 UI 改动运行时验证：SceneTree -s 单节点快验 + 临时 autoload 完整导航
category: testing
nature: methodology
created_at: 2026-10-28T20:06:40
updated_at: 2026-10-28T20:31:25
tags: [godot, ui-testing, runtime-verify, scenetree, autoload]
keywords: Godot 4, SceneTree script, -s flag, autoload, current_scene, transition, ConfirmationDialog, start_battle, screenshot, analyzeImage, UI render verify, 单节点验证, 完整导航, 存档确认框, 转场null
problem_patterns: UI改动后需快速验证渲染效果但完整游戏导航慢且易卡, SceneTree脚本报autoload Identifier not found, 转场中current_scene为null找不到节点, 存档确认框阻断自动化导航
source_sessions: ses_e7da0cf7cffeNWXVd5RD6LwhFh
project: card
severity: low
quality_score: 80
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-28-godot-ui-runtime-verify-scenetree-autoload-nav]
---

> **归档说明**：本经验已合并入 `debugging/2026-10-28-godot-ui-runtime-verify-scenetree-autoload-nav.md`（quality_score 88/tier S，内容更完整，含方法演进路径与前置失败链）。本文件保留历史记录，活跃检索请查阅主文件。

# Godot 4 UI 改动运行时验证：SceneTree -s 单节点快验 + 临时 autoload 完整导航

## Scenario
修改了 Godot 4 的 UI 资源（theme.tres、*.tscn 节点结构、StyleBox 替换）后，需要验证渲染效果无报错。完整游戏从主菜单导航到目标界面（如战斗）流程长、转场慢、易被存档确认框等模态对话框阻断；但又需要确认 UI 在真实运行时（非仅 headless 解析）渲染正确。需要两种粒度的验证方法：快速单节点验证 + 完整流程导航。

## Key Signals
- `godot --headless` 只验证场景解析，不渲染画面，无法确认 UI 观感。
- `godot -s script.gd` 运行 SceneTree 脚本，但**不加载 autoload**，脚本中引用 `TransitionManager`/`GameManager` 等 autoload 单例会报 `Identifier not found`。
- 完整游戏导航中，点击"开始游戏"可能弹存档覆盖确认框（`ConfirmationDialog`），阻断后续导航。
- 场景转场过程中 `get_tree().current_scene` 为 `null`，直接取当前场景会失败。
- 地图界面节点动态生成，导航逻辑复杂，自动化点击坐标易失效。

## Essence
两种验证粒度互补：**SceneTree `-s` 单节点验证**适合不依赖 autoload 的纯渲染检查（实例化单个 Card/Button/Panel 截图），快且隔离；**临时 autoload 完整导航**适合验证端到端流程（主菜单→地图→战斗），需处理存档确认框、转场 null、动态节点。两者结合既快又全。

## Approach
**方法 1：SceneTree -s 单节点快速验证（不依赖 autoload）**

写一个继承 SceneTree 的脚本，实例化目标场景/节点，加到 root，等一帧截图，退出：
```gdscript
extends SceneTree
func _init():
    var card = load("res://scenes/Card.tscn").instantiate()
    root.add_child(card)
    await process_frame  # 等一帧渲染
    get_viewport().size = Vector2(1152, 648)
    # 截图
    var img = get_viewport().get_texture().get_image()
    img.save_png("user://card_check.png")
    print("SAVED ", img.get_width(), "x", img.get_height())
    quit()
```
运行：`godot --path <project> -s script.gd`
- 优点：快（<2s）、隔离、不依赖 autoload。
- 限制：脚本中不能引用 autoload 单例（会报 Identifier not found）；适合验证单节点渲染（卡框、按钮、面板外观）。
- 若节点 `_ready` 依赖 autoload，需在脚本里先 mock 或跳过该方法。

**方法 2：临时 autoload 完整导航验证**

在 `project.godot` 的 `[autoload]` 段临时加一个验证脚本 autoload：
```ini
[autoload]
NavVerify="*res://test_scene/nav_verify.gd"
```
脚本在 `_ready` 中用 `call_deferred` / `await` 链导航：
```gdscript
extends Node
func _ready():
    call_deferred("_step1")

func _step1():
    await get_tree().create_timer(1.0).timeout  # 等场景就绪
    # 找主菜单按钮并点击
    var btn = _find_node_by_text(root, "开始游戏")
    if btn: btn.pressed.emit()
    await get_tree().create_timer(0.5).timeout
    # 处理存档确认框
    var dialog = _find_node(root, "ConfirmationDialog")
    if dialog:
        dialog.get_cancel_button().visible = false  # 或点确认
        dialog.confirmed.emit()
    await get_tree().create_timer(2.0).timeout  # 等转场
    _step2()

func _step2():
    # current_scene 转场中可能为 null，用 root 递归找
    var map = _find_node_by_name(root, "MapScreen")
    # ... 导航或直接调 GameManager.start_battle() 进战斗
    await get_tree().create_timer(2.0).timeout
    _screenshot("battle_check.png")
    get_tree().quit()
```
运行：`godot --path <project>`（正常启动，autoload 会加载）
- 验证完**务必从 project.godot 删除临时 autoload**，避免残留。

**关键导航坑处理**：
1. **存档确认框**：点击"开始游戏"后若弹 `ConfirmationDialog`，需 `dialog.confirmed.emit()` 确认覆盖存档，否则卡住。
2. **转场 current_scene null**：`TransitionManager` 转场中 `get_tree().current_scene` 为 null，改用 `_find_node(root, "NodeName")` 递归从 root 查找。
3. **动态节点**：地图节点按钮动态生成，坐标点击易失效，优先用 `button.pressed.emit()` 信号触发而非模拟点击。
4. **直接调 API 跳过复杂导航**：若只需验证战斗 UI，直接 `GameManager.start_battle([])` 进战斗，绕过地图导航。

**截图验证**：保存 PNG 后用 `analyzeImage` 工具（或人工）检查渲染效果：像素边框、文字可读性、无白块/拉伸/报错。

## Faster Next Time
- **先用方法 1 快验**：UI 改动后先 SceneTree `-s` 单节点截图（<2s），确认渲染无报错、观感正确，再决定是否需要完整导航。
- **autoload 脚本模板化**：把导航验证脚本做成可复用模板，改场景名/按钮文本即用，避免每次重写。
- **转场等待时间留足**：转场动画 1-2s，`await timer` 给 2s+，避免截图截到转场黑屏。
- **递归查找节点 helper**：`_find_node(root, name)` 递归遍历，应对 current_scene null 和动态节点。
- **清理检查**：验证完 grep `project.godot` 确认临时 autoload 已删，git diff 检查无残留。

## Applicability Boundaries
- 适用：Godot 4、UI 渲染验证、需要截图确认观感、完整流程端到端验证。
- 不适用：纯逻辑单元测试（用 GUT/pytest 等）；无头 CI 无显示环境（截图需有显示）；Godot 3（SceneTree API 不同）。
- 方法 1 限制：目标节点 `_ready` 重度依赖 autoload 时需 mock，否则用方法 2。
- 方法 2 限制：导航逻辑随项目变化大，脚本需适配；适合本项目验证，跨项目复用需改导航步骤。

## Evidence or Examples
- 项目 `card` 实测（验证像素 UI 接入）：
  - 方法 1：`test_scene/render_card_check.gd`（SceneTree 脚本）实例化 Card.tscn 截图，`render_button_check.gd` 实例化带 theme 的按钮截图，均 <2s 完成，analyzeImage 确认像素金边/角宝石/立体高光正常。
  - 方法 2：临时 autoload `nav_battle_check.gd` 从主菜单→点开始游戏→确认存档覆盖→地图→`GameManager.start_battle()`→战斗截图。踩坑：首版 `-s` 模式报 `Identifier not found: TransitionManager`（ autoload 不加载）；改 autoload 模式后 `current_scene` 转场中为 null，改 root 递归查找；存档确认框阻断导航，加 `dialog.confirmed.emit()` 处理。
  - 验证完从 project.godot 删除临时 autoload，git diff 确认无残留。
- 对照：已有经验 2026-10-06-godot-scenetree-script-autoload-identifier-not-found 记录了 `-s` 不加载 autoload 的报错，本经验补充其作为验证策略的用法边界和完整导航替代方案。