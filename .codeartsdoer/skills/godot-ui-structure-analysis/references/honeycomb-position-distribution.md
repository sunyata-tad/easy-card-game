# 蜂窝式角色位置分布算法

## 场景

战斗场景中敌人（或玩家）角色需要根据数量 N（1-8+，含召唤）自动排列位置，
采用蜂窝式（honeycomb）错位排列：相邻列垂直错开半个角色身位。

## 算法

### 1. 列数 = ceil(√N)

```
N=1→1列, N=2→2列, N=3→2列, N=4→2列,
N=5→3列, N=6→3列, N=7→3列, N=8→3列, N=9→3列, N=10→4列
```

### 2. 每列角色数 = 均匀分配 + 对称分布

- `base = N // cols`, `extra = N % cols`
- 每列初始 base 个
- extra 个额外角色对称分配：两端优先，奇数余数给偏左中间列 `(cols-1)//2`

```
N=3: [2,1], N=5: [2,1,2], N=7: [2,3,2], N=8: [3,2,3]
```

### 3. 蜂窝错位：偶数列加 spacer

0-indexed 偶数列（1,3,5...）顶部加 spacer Control，高度 = (角色高 + separation) / 2。
Container 用 ALIGNMENT_CENTER，spacer 把整列下推半个身位。

## GDScript 实现

```gdscript
func _distribute_to_columns(n: int) -> Array:
    var cols := ceili(sqrt(float(n)))
    var base := n / cols
    var extra := n % cols
    var counts: Array = []
    for i in cols: counts.append(base)
    var remaining := extra
    var left := 0
    var right := cols - 1
    while remaining > 0:
        if remaining >= 2 and left < right:
            counts[left] += 1; counts[right] += 1
            remaining -= 2; left += 1; right -= 1
        elif remaining == 1:
            counts[(cols - 1) / 2] += 1; remaining -= 1
        else:
            counts[0] += 1; remaining -= 1
    return counts
```

## Container + 偏移补偿实现

不用直接坐标定位，仍用 HBoxContainer(列) + VBoxContainer(每列)：
- 偶数列 VBoxContainer 顶部加 `Control` spacer（custom_minimum_size.y = 54）
- 角色按列角色数依次填入对应列

## 每回合重新排列

在 enemy_select 阶段检查敌人数量变化（召唤新增）时自动调用 update_enemy_display 重新排列：
```gdscript
if ui_controller.current_enemy_nodes.size() != alive_enemies.size():
    ui_controller.update_enemy_display(alive_enemies)
```

## 验证

用 Python 快速验证算法分布结果（1-12），再用 headless GDScript 测试验证实际布局：
- 列数正确
- 偶数列有 spacer
- 骰子栏矩形不重叠
