# Headless 运行时布局验证

用 Godot `--headless` 模式运行测试场景，通过检查节点属性（类型、global_position、size）验证 UI 布局正确性，无需截图渲染或弹窗。

## 适用场景

- 改动 UI 布局后需验证节点位置/大小/不重叠，但不想弹窗影响前台
- 截图工具不可用或截图分辨率不可靠（gdmcp 截图固定为视口尺寸）
- 需要验证多个布局约束（矩形不重叠、容器类型、子节点数量等）

## 脚本结构

### 1. GDScript 测试脚本（extends Control）

```gdscript
extends Control

var _pass_count := 0
var _fail_count := 0
var _phase := 0
var _elapsed := 0.0

func _ready() -> void:
    call_deferred("_setup")

func _check(cond: bool, desc: String) -> void:
    if cond:
        _pass_count += 1
        print("PASS: %s" % desc)
    else:
        _fail_count += 1
        print("FAIL: %s" % desc)

func _setup() -> void:
    # 初始化游戏数据、启动战斗等
    var main_menu = load("res://scenes/start.tscn").instantiate()
    get_tree().root.add_child(main_menu)
    GameManager.current_scene = main_menu
    # ... GameData 初始化、start_battle 调用

func _process(delta: float) -> void:
    _elapsed += delta
    match _phase:
        0:
            if _elapsed > 1.5:
                # 推进战斗流程（如需）
                var bc = _get_bc()
                if bc:
                    bc.on_turn_prepare_clicked()
                _phase = 1
                _elapsed = 0.0
        1:
            if _elapsed > 3.0:
                _verify()
                _phase = 2
                _elapsed = 0.0
        2:
            if _elapsed > 1.0:
                print("通过: %d, 失败: %d" % [_pass_count, _fail_count])
                get_tree().quit()

func _verify() -> void:
    var bc = _get_bc()
    var ui = bc.ui_controller
    # 检查节点类型、位置、大小、不重叠等
    _check(enemy_area is HBoxContainer, "EnemyArea 是 HBoxContainer")
    # ...

func _get_bc():
    return GameManager.current_scene.get("battle_controller")
```

### 2. 对应 .tscn 场景文件

```
[gd_scene load_steps=2 format=3 uid="uid://b8xxx"]

[ext_resource type="Script" path="res://test_scene/xxx.gd" id="1"]

[node name="TestXxx" type="Control"]
script = ExtResource("1")
```

### 3. 运行命令

```bash
godot --headless --path <project_dir> res://test_scene/xxx.tscn 2>&1 | tail -50
```

## 矩形不重叠检查

两个 UI 矩形不重叠 = x 方向分离 OR y 方向分离：

```gdscript
var x_sep = (gp0.x + s0.x <= gp1.x) or (gp1.x + s1.x <= gp0.x)
var y_sep = (gp0.y + s0.y <= gp1.y) or (gp1.y + s1.y <= gp0.y)
_check(x_sep or y_sep, "两矩形不重叠")
```

注意：多列布局下同列内节点垂直排列（x 相同、y 不同），仅检查水平不重叠会误判失败。

## 本项目战斗流程推进时序

- `start_battle()` 后战斗处于 `TURN_PREPARE` 状态，敌人骰子栏尚未创建
- 需手动调用 `bc.on_turn_prepare_clicked()` 推进到 `enemy_intent` → `PLAYER_SELECT`
- 骰子栏在 `enemy_intent` 阶段由 `create_enemy_dice_bar()` 创建
- 验证脚本需在 `_process` 中分阶段等待，先推进再验证

## 已知坑

- `EnemyUnit` 是 RefCounted，无 `name` 属性，需用 `get_name()`
- headless 模式下 Container 布局仍会计算（节点 size/global_position 有效）
- `--headless --quit` 只输出版本号不加载脚本，需用 `--headless <scene_path>` 运行实际场景
