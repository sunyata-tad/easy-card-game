# Debug 面板：交互式布局测试

当 headless 验证无法覆盖交互式/视觉方面（如点击按钮添加敌人、观察实时重排）时，
在游戏场景中嵌入 debug 面板，以非 headless 模式启动，让用户手动测试。

## 适用场景

- 布局算法需要动态添加/删除元素验证重新排列
- 需要观察动画/过渡效果的视觉正确性
- headless 下无法触发的交互路径（如按钮点击 → 状态变更 → UI 重排）

## 实现模式

### 1. 在 controller 中加 debug 方法

```gdscript
func _debug_add_enemy() -> void:
    # 创建敌人加入系统
    enemy_system.add_enemy(enemy_data)
    # 触发 UI 重新排列
    ui_controller.update_enemy_display(enemy_system.get_alive_enemies())
    ui_controller._debug_update_label()
```

### 2. 在 ui_controller 中加 debug 面板

```gdscript
func _setup_debug_panel() -> void:
    var layer = CanvasLayer.new()
    layer.layer = 100  # 最上层
    root_node.add_child(layer)
    
    _debug_panel = PanelContainer.new()
    # 半透明样式...
    layer.add_child(_debug_panel)
    
    # VBox: 标题 + 状态标签 + 操作按钮
    var btn_add = Button.new()
    btn_add.text = "+1 敌人"
    btn_add.pressed.connect(_on_debug_add)
    vbox.add_child(btn_add)
    # ...更多按钮
```

### 3. 通过 root_node 获取 controller

```gdscript
func _get_bc() -> Object:
    return root_node.get("battle_controller")
```

### 4. 后台启动游戏窗口

```bash
start "" "Godot.exe" --path "project" --window-size 1152x648
```

用 `start` 命令后台启动，窗口保持打开供用户交互。

## 与 headless 验证的分工

| 验证类型 | 方法 | 覆盖能力 |
|---------|------|---------|
| 节点属性/位置/重叠 | headless + 断言脚本 | 完全覆盖 |
| 状态推进时序 | headless + on_turn_prepare_clicked | 完全覆盖 |
| 动画/视觉效果 | debug 面板 + 人工观察 | 主观验证 |
| 动态增删重排 | debug 面板按钮触发 | 交互验证 |

先写 headless 验证脚本覆盖可自动化部分，再用 debug 面板补充交互/视觉验证。
