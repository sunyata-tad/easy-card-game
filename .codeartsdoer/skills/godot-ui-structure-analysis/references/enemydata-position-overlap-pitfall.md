# EnemyData 分支坐标重叠陷阱

## 陷阱

`BattleController.setup_battle`（`scripts/battle/battle_controller.gd`）支持两种敌人传入格式：

- **EnemyData 对象**：走 `if enemy_entry is EnemyData:` 分支，**所有敌人硬编码为同一坐标 `(CENTER_X=130.0, CENTER_Y=139.0)`**，多敌人 UI 完全重叠
- **Dictionary（带 `id`/`x`/`y` 键）**：走 `elif enemy_entry is Dictionary:` 分支，从字典读取坐标，每个敌人不同位置，正常

```gdscript
# battle_controller.gd setup_battle 中（bug 代码）
const CENTER_X := 130.0
const CENTER_Y := 139.0
for enemy_entry in enemies:
    if enemy_entry is EnemyData:
        var unit = enemy_system.add_enemy(enemy_entry)
        unit.position_x = CENTER_X   # ← 所有敌人同一坐标！
        unit.position_y = CENTER_Y
    elif enemy_entry is Dictionary:
        var ed = enemy_database.get_enemy(enemy_entry.get("id", ""))
        if ed:
            var unit = enemy_system.add_enemy(ed)
            unit.position_x = float(enemy_entry.get("x", CENTER_X))
            unit.position_y = float(enemy_entry.get("y", CENTER_Y))
```

`UIController.update_enemy_display`（`ui_controller.gd`）按 `enemy.position_x/position_y` 摆放节点，`EnemyArea` 是普通 `Control`（非容器），无自动布局。所有敌人坐标相同 → 节点完全重叠 → 视觉上"少显示"敌人。

## 触发路径（Boss 战必现）

1. `map_controller.gd:_select_boss_enemies` 返回**纯字符串数组**（如 `["石甲卫兵", "腐化法师"]`），无坐标
2. `map_screen.gd:_start_group_battle` 将 String 转为 `EnemyData` 对象后 append（丢失坐标信息）
3. `battle.gd:_initialize_battle` 传给 `setup_battle`
4. 走 `if enemy_entry is EnemyData:` 分支 → 所有敌人设为 (130, 139) → UI 重叠

## 对比：精英战为何正常

精英战走 `BattleConfig`（`scripts/battle_config.gd`）从 `data/battles/*.json` 加载配置，**带坐标**：

```json
// data/battles/elite_stone_corrupt.json
"enemies": [
    {"id": "石甲卫兵", "x": 75, "y": 139},
    {"id": "腐化法师", "x": 185, "y": 166}
]
```

这些是 Dictionary，走 `elif enemy_entry is Dictionary:` 分支，每个敌人有不同坐标，正常。

## 次要问题：召唤物位置为 (0,0)

`EnemyUnit.position_x/position_y` 默认 `0.0`（`enemy_unit.gd:21-22`）。`_on_enemy_select_phase`（`battle_controller.gd:263-268`）检测到敌人数量变化时调用 `update_enemy_display`，但新召唤的敌人 position 仍是默认 (0, 0)，落在 EnemyArea 左上角，可能重叠或位置错误。

## 调试方法：UI 显示问题追数据流到赋值源头

当"UI 少显示元素"时，不要停在 UI 渲染层（`update_enemy_display` 遍历所有敌人看起来是对的），继续追数据流：

1. 看 UI 渲染靠什么定位 → `enemy.position_x/position_y`
2. 看这些字段在哪赋值 → `setup_battle` 有两个分支
3. 对比两个分支的差异 → EnemyData 分支硬编码同一坐标，Dictionary 分支读 x/y
4. 追调用链确认走哪个分支 → Boss 战经 `_start_group_battle` 转 EnemyData → 走重叠分支
5. 对比正常路径 → 精英战传 Dictionary → 走正确分支

关键：UI 渲染逻辑正确 ≠ 显示正确，数据层的坐标赋值才是根因。

## 预防

新增多敌人战斗入口时：
- **必须传 Dictionary 带坐标**（如 `{"id": "xxx", "x": 75, "y": 139}`），不能传裸 EnemyData
- 或在 `setup_battle` 的 EnemyData 分支中，当 enemies 数量 > 1 时自动计算分散坐标（蜂窝/等距排列）
- 或在 `_start_group_battle` 中将 String 转为带坐标的 Dictionary（按数量自动均布），统一走 Dictionary 分支

## 相关

- `references/data-driven-position-layout.md` — 数据坐标驱动布局整体设计
- `references/honeycomb-position-distribution.md` — 蜂窝位置分布算法（可用于自动排列）
