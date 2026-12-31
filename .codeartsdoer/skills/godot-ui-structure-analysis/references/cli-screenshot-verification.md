# Godot 命令行自动截图验证 UI 布局

用 Godot 命令行自动生成战斗场景截图，配合 analyzeImage 工具验证 UI 布局是否溢出/重叠。
适用于需要 GPU 渲染截图的非 headless 验证场景。

## 核心模式

创建一个 Control 入口场景（.tscn），在 `_ready` 中用 `call_deferred` 加载目标场景并注入测试数据，
在 `_process` 中等待若干帧后截图保存并退出。

### 入口场景脚本（render_battle_layout_scene.gd）

```gdscript
extends Control

var _frame_count = 0
var _scene = null
var _started = false

func _ready():
    # 构造测试数据（用 class_name 类直接 new，不依赖 autoload）
    var db = EnemyDatabase.new()
    var enemy_ids = db.get_all_enemy_ids()
    var enemies_data = []
    for i in mini(8, enemy_ids.size()):
        enemies_data.append(db.get_enemy(enemy_ids[i]))
    _scene = load("res://scenes/BattleScene.tscn").instantiate()
    get_tree().root.add_child.call_deferred(_scene)
    _scene.receive_data.call_deferred({"enemies": enemies_data, "test_mode": true})

func _process(_delta):
    if not _started and _scene and _scene.is_inside_tree():
        _started = true
    if _started:
        _frame_count += 1
        if _frame_count == 90:
            var img = get_tree().root.get_texture().get_image()
            img.save_png("res://test_scene/battle_layout_check.png")
            get_tree().quit()
```

### 入口场景文件（render_battle_layout.tscn）

```
[gd_scene load_steps=2 format=3]
[ext_resource type="Script" path="res://test_scene/render_battle_layout_scene.gd" id="1"]
[node name="Root" type="Control"]
anchors_preset = 15
anchor_right = 1.0
anchor_bottom = 1.0
grow_horizontal = 2
grow_vertical = 2
script = ExtResource("1")
```

### 运行命令

```bash
"Godot_console.exe" --path "项目路径" "res://test_scene/render_battle_layout.tscn"
```

## 陷阱与解决方案

### 1. `-s` 模式下 autoload 不加载

用 `-s` 参数运行 `extends SceneTree` 的脚本时，autoload 单例（GameData、UIStyle 等）不会自动加载，
导致编译错误：`Identifier not found: GameData` / `Identifier not found: UIStyle`。

**解决**：改用普通场景（.tscn）作为入口运行，autoload 会正常初始化。

### 2. `_ready` 中 `add_child` 到 root 失败

在 `_ready` 中调用 `get_tree().root.add_child(scene)` 会报：
`Parent node is busy setting up children, add_child() failed.`

**解决**：用 `call_deferred` 延迟添加：
```gdscript
get_tree().root.add_child.call_deferred(_scene)
_scene.receive_data.call_deferred(data)
```

### 3. 截图时机需等待场景完全初始化

战斗场景需要多帧才能完成初始化（receive_data → setup_battle → start_battle → UI 渲染）。
截图过早会得到空白画面。

**解决**：在 `_process` 中先检测 `_scene.is_inside_tree()` 确认场景已入树，
再等待足够帧数（60-90帧）后截图。

### 4. analyzeImage 可能误判角色数量

AI 图像分析可能将部分角色误判为"空槽位"（如敌人 art 资源缺失显示为深灰色，
与空槽位视觉相似）。

**解决**：在截图前用 `print()` 输出调试信息（enemy_system.enemies.size()、
current_enemy_nodes.size()、EnemyArea children 数和每列子节点数），
用调试输出交叉验证图像分析结果。调试输出通过 stdout 在命令行终端可见。

## 验证流程

1. 运行入口场景生成截图（命令行终端可见 print 调试输出）
2. 检查调试输出确认数据正确（敌人数量、列数、每列角色数）
3. 用 analyzeImage 分析截图确认视觉效果（溢出、重叠、错位）
4. 调试输出与图像分析交叉验证，以调试输出为准
