# 数据坐标驱动布局（替代算法排列）

## 背景

蜂窝式分布算法（`_distribute_to_columns` + `_calc_col_y_positions`）在尝试满足"前8位不变 + 超过8个插空添加"需求时遇到根本性困难：VBoxContainer(CENTER)追加子节点会重新居中所有子节点，导致前8个位置移动。用Control+手动position可以解决前8个不变，但"插空添加"难以在不溢出区域内实现。

用户决定改变方向：**不再用算法排列，改为数据坐标驱动**。每个战斗配置JSON定义敌人列表+各自坐标，位置完全由数据决定。

## 数据结构

```
data/enemies/*.json  — 保留，敌人自身属性（max_hp/deck/ai_type等）
data/battles/*.json  — 新增，战斗配置（敌人组合+坐标）
```

战斗配置JSON格式：
```json
{
  "id": "elite_double_guard",
  "name": "双守卫",
  "type": "elite",
  "enemies": [
    {"id": "守卫", "x": 75, "y": 139},
    {"id": "守卫", "x": 185, "y": 139}
  ]
}
```

坐标是相对于EnemyArea/PlayerArea的局部坐标。

## 代码结构

- `BattleConfig`类（`scripts/battle_config.gd`）：加载`data/battles/`配置，提供`get_random_elite_config()`、`get_configs_by_type()`
- `EnemyUnit`新增`position_x`/`position_y`属性
- `update_enemy_display`：用Control容器+手动`position`，从`EnemyUnit.position_x/y`读取坐标
- `setup_battle`支持两种格式：`EnemyData`（无坐标默认居中）和`Dictionary`（带id+x+y坐标）
- EnemyArea/PlayerArea从HBoxContainer改为Control（坐标驱动不需要自动布局）

## 各战型处理

| 战型 | 数据格式 | 坐标来源 |
|------|----------|----------|
| 普通战 | EnemyData | 代码默认居中(130,139) |
| 精英战 | Dictionary | data/battles/*.JSON |
| Boss战 | Dictionary | 后续单独定坐标 |
| 召唤角色 | 代码设置 | 召唤效果代码中写position_x/y |

## setup_battle 双格式处理

```gdscript
for enemy_entry in enemies:
    if enemy_entry is EnemyData:
        var unit = enemy_system.add_enemy(enemy_entry)
        unit.position_x = CENTER_X  # 居中
        unit.position_y = CENTER_Y
    elif enemy_entry is Dictionary:
        var ed = enemy_database.get_enemy(enemy_entry.get("id", ""))
        if ed:
            var unit = enemy_system.add_enemy(ed)
            unit.position_x = float(enemy_entry.get("x", CENTER_X))
            unit.position_y = float(enemy_entry.get("y", CENTER_Y))
```

## 精英战生成流程变更

旧流程：`_select_elite_enemies` → 返回enemy_id数组 → 逐个`enemy_db.get_enemy(eid)` → 算法排列
新流程：`_select_elite_enemies` → `BattleConfig.get_random_elite_config()` → 返回enemies列表(Dictionary数组) → 直接传入battle

`_start_group_battle`也需支持双格式：String（普通战）和Dictionary（精英战）。

## 交互物创建适配

`_select_elite_enemies`返回值从String数组变为Dictionary数组后，交互物创建代码需适配：
```gdscript
var eid = enemy_ids[i].get("id", "")  # 原来是 enemy_ids[i]
```

## 设计坐标参考

N=2时蜂窝排列[1,1]的坐标（作为精英战2个敌人的参考）：
- EnemyArea宽320，高350，ActorSlot宽60高72
- 2列居中：总宽=60+50+60=170，偏移=(320-170)/2=75
- 敌人0：x=75, y=(350-72)/2=139
- 敌人1：x=185, y=139

## 已删除的代码

- `_distribute_to_columns()` — 蜂窝式分布算法
- `_calc_col_y_positions()` — N=8固定位置计算
- `_setup_debug_panel()` 及所有`_debug_*`方法 — debug面板不应在正常游戏中存在
- `battle_controller._debug_add_enemy/remove_enemy/add_friend/remove_friend` — debug工具方法

## 教训

1. **算法排列的局限性**：当需求从"美观排列"变为"前N位不变+后续插空"时，自动布局容器（VBoxContainer/HBoxContainer）难以满足，数据坐标驱动更直接可控
2. **debug面板不应在正常游戏中存在**：测试工具应放在独立测试场景中，通过主界面测试按钮进入
3. **重构时数据格式变更需全链路适配**：enemy_ids从String变Dictionary，影响map_controller交互物创建、map_screen的_start_group_battle、battle的setup_battle等多处
