# 测试场景入口选择与轻量子类绕过 _init

## 陷阱：`extends SceneTree` + `--script` 模式下 `await process_frame` 不触发

用 `--script` 运行 `extends SceneTree` 的测试脚本时，`await get_tree().process_frame` **不会恢复执行**，导致脚本永久挂起、超时卡死。

**根因**：`--script` 模式下 SceneTree 不运行正常的帧循环（没有 MainLoop 的 `_process` 调度），`process_frame` 信号永远不会触发。

**解决方案**：改用 `extends Control` + `.tscn` 场景文件运行：
- 写一个 `extends Control` 的脚本，在 `_ready()` 中执行测试逻辑
- 写一个对应的 `.tscn` 场景文件，根节点为 Control 并挂载该脚本
- 用 `godot --path . res://test_scene/xxx.tscn` 运行
- `_ready()` 中可以正常 `await get_tree().process_frame`（场景模式下帧循环正常运行）
- 测试完成后调用 `get_tree().quit()` 自动退出

**示例 .tscn**：
```
[gd_scene load_steps=2 format=3]
[ext_resource type="Script" path="res://test_scene/test_xxx.gd" id="1"]
[node name="root" type="Control"]
offset_right = 1152.0
offset_bottom = 648.0
script = ExtResource("1")
```

**示例 .gd**：
```gdscript
extends Control

func _ready():
    # ... 设置场景 ...
    await get_tree().process_frame  # 正常工作
    await get_tree().process_frame  # 等布局完成
    # ... 截图、几何检查 ...
    get_tree().quit()
```

## 技巧：轻量内部子类绕过 _init 的 UI 节点查找

**问题**：需要调用某个复杂类（如 UIController）的特定方法，但该类的 `_init(root)` 会调用 `_find_ui_nodes()`、`_setup_signals()` 等假设完整场景树存在的方法。在测试场景中没有这些 UI 节点，直接 `new()` 会报错。

**解决方案**：在测试脚本中定义一个内部类，继承目标类但 override `_init` 只设置必要字段：

```gdscript
class _LightUI extends UIController:
    func _init(root: Control):
        root_node = root  # 只设必要字段，跳过所有 setup

func _ready():
    var ui_controller = _LightUI.new(control)
    # 现在可以调用不依赖 UI 节点查找的方法
    var panels = ui_controller._create_source_panels(texts)
    ui_controller._layout_source_panels_vertical(panels, x, y, true)
```

**适用条件**：
- 目标类有 `class_name`（可用 `extends` 继承）
- 需要调用的方法不依赖 `_init` 中 setup 的状态（如不查 hand_container、enemy_container 等 UI 节点）
- 内部类不调用 `super._init()`，完全跳过父类初始化

**验证方法**：先 grep 目标方法的实现，确认它只使用 `root_node` 和传入参数，不访问 `self` 上其他由 `_init` setup 的字段。
