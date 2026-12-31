# Headless 布局验证：战斗流程推进时序

## 核心模式

Headless 模式下验证战斗 UI 布局时，需手动推进战斗状态机，因为骰子栏等 UI 元素只在特定阶段才创建。

## 战斗状态推进时序

```
TURN_PREPARE（初始）
  → 调用 bc.on_turn_prepare_clicked()
  → ENEMY_INTENT（创建敌人骰子栏 create_enemy_dice_bar）
  → PLAYER_SELECT（骰子栏已就绪，可验证）
```

## 关键时序点

- **TURN_PREPARE**：战斗启动后默认状态，`_enemy_dice_bars` 为空
- **on_turn_prepare_clicked()**：玩家点击"回合准备"按钮，推进到 enemy_intent → player_select
- **PLAYER_SELECT**：骰子栏已创建，可检查 `_enemy_dice_bars`、骰子节点大小/位置

## 验证脚本模板

```gdscript
extends Control

func _setup():
    # 1. 加载主菜单
    var main_menu = load("res://scenes/start.tscn").instantiate()
    get_tree().root.add_child(main_menu)
    GameManager.current_scene = main_menu
    # 2. 初始化游戏数据
    GameData.initialize_new_run()
    GameData.player_deck = GameData.card_database.create_deck([...])
    # 3. 启动战斗（可传多个敌人）
    var e1 = GameData.enemy_database.get_enemy("腐化法师")
    var e2 = GameData.enemy_database.get_enemy("骷髅战士")
    GameManager.start_battle([e1, e2], true)

func _process(delta):
    # 4. 等待 ~1.5s 后推进战斗
    if _phase == 0 and _elapsed > 1.5:
        var bc = _get_bc()
        bc.on_turn_prepare_clicked()  # 关键：推进到 PLAYER_SELECT
        _phase = 1
    # 5. 再等待 ~3s 后验证（骰子栏已创建）
    if _phase == 1 and _elapsed > 3.0:
        _verify()
```

## 常见验证项

- 容器类型检查：`enemy_area is HBoxContainer`
- 敌人数量：`ui.current_enemy_nodes.size()`
- 骰子栏数量与不重叠：`ui._enemy_dice_bars.keys().size()`，矩形 x/y 分离检查
- 骰子节点大小：`dice.size` == 预期值
- 详情窗口双侧独立：`_detail_panels`/`_detail_tweens` 是 Dictionary 含 player/enemy 键

## 矩形不重叠检查

```gdscript
var x_sep = (gp0.x + s0.x <= gp1.x) or (gp1.x + s1.x <= gp0.x)
var y_sep = (gp0.y + s0.y <= gp1.y) or (gp1.y + s1.y <= gp0.y)
_check(x_sep or y_sep, "矩形不重叠")
```

注意：多列布局下2敌人可能同列垂直排列（x相同y不同），不能只查水平不重叠。

## EnemyUnit 属性访问

EnemyUnit 是 RefCounted，无 `name` 属性，须用 `get_name()` 方法。
