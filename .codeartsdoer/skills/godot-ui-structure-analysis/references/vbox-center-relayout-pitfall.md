# VBoxContainer(CENTER) 追加子节点导致重新布局陷阱

## 问题

`VBoxContainer` 设置 `alignment = BoxContainer.ALIGNMENT_CENTER` 时，追加新子节点会导致容器重新计算居中布局，**所有已有子节点的位置都会移动**。

这在"前N个位置固定，追加更多子节点"的场景下是致命的：例如蜂窝布局中 N>8 时要求前8个角色位置与 N=8 时完全一致，但追加第9个角色到 VBoxContainer(CENTER) 底部后，前8个角色全部重新居中，位置改变。

## 根因

VBoxContainer 的布局算法在每次子节点变化时重新计算：
- 内容总高 = sum(子节点高) + separation × (子节点数-1)
- 居中偏移 = (容器高 - 内容总高) / 2
- 每个子节点 position.y = 居中偏移 + 累积高度

追加子节点 → 内容总高增加 → 居中偏移减小 → 所有子节点上移。

## 解决方案：Control + 手动 position

当需要"追加子节点不影响已有子节点位置"时，用 `Control` 容器代替 `VBoxContainer`，手动设置每个子节点的 `position.y`：

```gdscript
# 预计算固定位置（模拟 N=8 时 CENTER 布局的 y 坐标）
func _calc_col_y_positions(col_counts: Array, col_sep: int) -> Array:
    const SLOT_H := 72
    const AREA_H := 350
    var result: Array = []
    for c in col_counts.size():
        var cnt: int = col_counts[c]  # 显式类型！Array元素推断为Variant
        var content_h: float = cnt * SLOT_H + max(0, cnt - 1) * col_sep
        var top_offset: float = max(0.0, (AREA_H - content_h) / 2.0)
        var ys: Array = []
        var y: float = top_offset
        for _i in cnt:
            ys.append(y)
            y += SLOT_H + col_sep
        result.append(ys)
    return result

# N>8 时用 Control 列 + 手动 position
var col := Control.new()
col.custom_minimum_size = Vector2(60, 0)  # 需设置宽度，Control不自动管理
enemy_container.add_child(col)

# 前8个用固定 y 坐标
enemy_node.position = Vector2(0, y_positions[c][i])
col.add_child(enemy_node)

# 第9+个追加到底部，y 递增，不影响前8个
enemy_node.position = Vector2(0, col_bottom[c])
col.add_child(enemy_node)
col_bottom[c] += SLOT_H + col_sep
```

## 验证方法

打印 N=8 和 N>8 时每个角色的 `position.y`，对比前8个是否完全一致：
```
列0: y=[31.0, 139.0, 247.0]  # N=8
列0: y=[31.0, 139.0, 247.0, 355.0]  # N=10，前3个不变，第9个追加到355
```

## 适用场景

- 蜂窝/网格布局中"前N个固定，追加更多"的需求
- 任何需要追加子节点但不改变已有子节点位置的容器布局
- N≤8 时仍可用 VBoxContainer(CENTER) 自动布局（美观），N>8 时切换到 Control+手动position（位置固定）
