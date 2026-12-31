---
id: 2026-10-28-godot-scenetree-screenshot-correct-pattern
title: Godot 4 SceneTree 脚本截图正确写法（process_frame 替代 create_timer + 非 headless + get_root 即 viewport）
category: coding-pattern
nature: pitfall
created_at: 2026-10-28T21:41:41
updated_at: 2026-10-28T21:41:41
tags: [godot, scenetree, screenshot, process-frame, headless]
keywords: Godot 4, SceneTree, _init, create_timer, process_frame, timeout, 不触发, --headless, dummy渲染, get_root, get_viewport, null, viewport, get_texture, root.size, 100x100, 截图, 渲染验证, quit-after
problem_patterns: SceneTree脚本create_timer不触发截图超时, --headless模式截图空白, get_root().get_viewport()返回null, 截图分辨率100x100而非预期尺寸
source_sessions: ses_e7d4ac8ecffeiBkzIJmNaFnP9C
project: card
severity: medium
quality_score: 80
hit_count: 10
last_hit_at: 2026-11-02T14:36:59
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-28-godot-ui-runtime-verify-scenetree-autoload-nav, 2026-10-06-godot-scenetree-script-autoload-identifier-not-found, 2026-10-06-godot-scenetree-script-autonomous-screenshot-test]
---

# Godot 4 SceneTree 脚本截图正确写法（process_frame 替代 create_timer + 非 headless + get_root 即 viewport）

## Scenario
用 `extends SceneTree` 的脚本（通过 `godot -s script.gd` 运行）做 UI 渲染截图验证时，常见的写法是 `_init()` 里 `create_timer(1.0).timeout.connect(_shot)` 等待一帧后截图。但这种写法在实测中**定时器不触发**，脚本静默挂起直到超时。此外 `--headless` 模式和 viewport 获取方式也有反直觉行为，需逐一修正才能可靠截图。

## Key Signals
1. **create_timer 不触发**：`create_timer(1.0).timeout.connect(_shot)` 在 `extends SceneTree` 的 `_init()` 中连接后，`_shot` 永不调用，脚本挂起至 60s 超时。日志只打印到 `INIT timer set`，无 `SHOT` 输出。
2. **--headless 截图空白**：`godot --headless -s script.gd` 运行时，渲染驱动是 dummy（无 GPU 上下文），`get_texture().get_image()` 返回空或全黑。
3. **get_viewport() 返回 null**：`get_root().get_viewport()` 报 `Cannot call method 'get_visible_rect' on a null value`。
4. **截图 100×100**：未显式设置时 `get_root().size` 默认 100×100，截图分辨率不是项目配置的窗口尺寸。

## Essence
四个反直觉行为的根因与修正：
1. **create_timer 时序**：`SceneTree._init()` 执行时事件循环尚未完全启动，`create_timer` 创建的定时器可能不被调度。改用 `await process_frame`（等待一帧让事件循环就绪）+ 帧计数循环，可靠触发截图。
2. **--headless 渲染驱动**：headless 模式用 dummy 渲染驱动，不实际执行 GPU 渲染。截图必须用非 headless 模式 + `--quit-after <frames>` 自动退出。
3. **get_root() 即 viewport**：`SceneTree.get_root()` 返回的是 Window（继承 Viewport），本身就是根 viewport，无需再 `.get_viewport()`。直接 `get_root().get_texture().get_image()`。
4. **root.size 默认值**：`get_root().size` 默认 100×100，需显式 `get_root().size = Vector2(W, H)` 设为预期分辨率。

## Approach
**正确写法模板（process_frame + 非 headless + 显式尺寸）**
```gdscript
extends SceneTree

var _frame := 0

func _init():
    print("INIT start")
    get_root().size = Vector2(1152, 648)  # 显式设窗口尺寸（关键！默认100x100）
    var root = Control.new()
    root.name = "TestRoot"
    root.set_anchors_preset(15)
    get_root().add_child(root)
    # ... 添加待验证的节点 ...
    print("INIT root added")

func _process(_delta):
    _frame += 1
    if _frame == 30:  # 等30帧确保渲染完成
        _shot()

func _shot():
    print("SHOT start, frame=", _frame)
    var img = get_root().get_texture().get_image()  # get_root() 即 viewport
    var err = img.save_png("user://screenshot.png")
    print("SAVED err=", err)
    quit()
```

**运行命令（非 headless + 自动退出）**
```bash
godot --path <project> -s test_scene/render_check.gd --quit-after 60
```
- 不加 `--headless`（需真实渲染驱动）。
- `--quit-after 60` 防止脚本异常时挂起。

**对比：错误写法（不工作）**
```gdscript
# ❌ create_timer 在 _init 中不触发
func _init():
    get_root().add_child(root)
    create_timer(1.0).timeout.connect(_shot)  # _shot 永不调用

# ❌ --headless 截图空白
godot --headless --path <project> -s script.gd  # dummy 渲染，空图

# ❌ get_viewport() 返回 null
var img = get_root().get_viewport().get_texture().get_image()  # null 错误
```

## Faster Next Time
- **看到脚本挂起超时**：立即检查是否用了 `create_timer` in `_init`，改用 `process_frame` 信号 + `_process` 帧计数。
- **看到截图空白/全黑**：检查是否加了 `--headless`，去掉它改用 `--quit-after`。
- **看到 null viewport 错误**：`get_root()` 本身就是 viewport，直接 `.get_texture()`，不要再 `.get_viewport()`。
- **看到截图 100×100**：`get_root().size` 未设置，加 `get_root().size = Vector2(W, H)`。
- **调试输出**：`_init` 和 `_shot` 都加 `print`，确认执行流到达每一步。

## Applicability Boundaries
- 适用：Godot 4、`extends SceneTree` 脚本做渲染截图验证、CLI/Agent 环境。
- 不适用：在 `_ready()`（而非 `_init()`）中 `create_timer` 可正常工作（此时事件循环已启动）；编辑器内运行脚本（有 GUI 渲染上下文）。
- `await process_frame` 在 `_init` 中可用但需 GDScript 2.0 协程支持；`_process` 帧计数方式更通用。
- 此写法验证的是渲染外观，不验证依赖 autoload 的游戏逻辑（ autoload 在 `-s` 模式不加载，见 2026-10-28-godot-ui-runtime-verify-scenetree-autoload-nav）。

## Evidence or Examples
- 项目 `card` 实测字体验证：`render_button_check.gd` 首版用 `create_timer(1.0).timeout.connect(_shot)`，60s 超时无截图。改用 `_process` 帧计数 + `get_root().size = Vector2(1152,648)` + 非 headless 后，`SAVED ... err=0` 成功输出 1152×648 截图。
- 试错记录：`--headless` 运行无截图生成；`get_root().get_viewport()` 报 null；`get_root().size` 打印为 (100,100)；`create_timer` 后只打印 `INIT timer set` 无 `SHOT`。
- 此发现已反向更新到 `pixel-art-ui-asset-generation` skill 的"验证渲染"部分（修正 create_timer 写法为 process_frame）。