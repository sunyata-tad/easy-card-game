# 容器 separation 与子节点动态附加 UI 的间距推导

## 问题模式

当 VBoxContainer / HBoxContainer 的子节点在自身**固定方向**（上/下/左/右）动态定位一个附加 UI 元素（如骰子栏、buff 栏、伤害数字浮层）时，容器的 `separation` 必须足够大，否则附加元素会侵入相邻子节点造成遮挡。

## 实例（2026-10-30 战斗场景敌人骰子栏遮挡）

- `EnemyArea` 是右侧 VBoxContainer，多个敌人垂直堆叠，`separation=10`。
- 每个敌人的骰子栏通过 `_position_bar_above(bar, target)` 定位在敌人正上方 8px 处，骰子栏高 42px。
- 相邻敌人：下一个敌人的骰子栏顶部 = 当前敌人底部 + (separation - 50)。
- separation=10 时，下一个骰子栏顶部 = 当前敌人底部 - 40，即**覆盖当前敌人下半部分 40px**（HP 条、能量圆点、buff 栏全被遮挡）。

## 不重叠条件推导

附加元素在子节点上方，距子节点顶部偏移 `gap`，附加元素高 `h_extra`：
- 附加元素占据子节点上方 `[top - h_extra - gap, top - gap]`，即子节点上方 `h_extra + gap` 的垂直空间。
- 下一个子节点顶部 = 当前子节点底部 + separation。
- 不重叠条件：`separation >= h_extra + gap`。
- 实例：h_extra=42, gap=8 → separation >= 50，取 52 留 2px 余量。

## 诊断步骤

1. 确认容器类型（VBox/HBox）和当前 `separation` 值（在 .tscn 的 `theme_override_constants/separation` 或脚本中）。
2. 确认附加元素的定位方式（如 `_position_bar_above`）和在该方向的尺寸 + 偏移。
3. 推导不重叠条件：`separation >= 附加元素尺寸 + 偏移`。
4. 调整 separation 满足条件，留 2-4px 安全余量。
5. 同步检查容器 `offset_top` / `offset_bottom` 是否给最边缘子节点的附加元素留出空间（居中 alignment 通常自动处理，但贴边情况需确认）。

## 动态定位函数的视口边界 clamp

根据目标节点动态定位附加 UI 的辅助函数（如 `_position_bar_above`）应加水平/垂直边界 clamp，防止附加元素溢出屏幕：

```gdscript
func _position_bar_above(bar: HBoxContainer, target: Control) -> void:
    if not is_instance_valid(bar) or not is_instance_valid(target):
        return
    var t_rect = target.get_global_rect()
    var bar_w = bar.size.x if bar.size.x > 0 else bar.get_combined_minimum_size().x
    var bar_h = bar.size.y if bar.size.y > 0 else bar.get_combined_minimum_size().y
    var vp_size = root_node.get_viewport_rect().size
    var x: float = t_rect.position.x + t_rect.size.x / 2.0 - bar_w / 2.0
    x = clampf(x, 4.0, maxf(4.0, vp_size.x - bar_w - 4.0))
    bar.global_position = Vector2(x, t_rect.position.y - bar_h - 8)
```

**典型场景**：附加元素宽度大于其锚定子节点宽度（如骰子栏 122px > 角色槽位 60px），向两侧延伸可能溢出屏幕。玩家区在屏幕左边缘时，附加元素向左溢出最严重。

## 预防多同类角色

若容器当前只有一个子节点但未来可能扩展为多个（如 PlayerArea 当前 1 个玩家，未来多友方），应提前设置满足条件的 separation，避免后续出现同样的遮挡问题。单子节点时 separation 无副作用。
