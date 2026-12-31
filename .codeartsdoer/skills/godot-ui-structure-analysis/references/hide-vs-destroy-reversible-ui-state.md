# 隐藏 vs 销毁：可逆 UI 状态替换模式

## 问题

当需要临时用一个复合视觉元素替换已有的 UI 元素时（如对拼时用一整条 ClashArrow 替换两个 DragArrow），如果 `queue_free()` 销毁原元素，状态回退时无法恢复——原元素已不存在，重建需要原始数据（位置、meta、颜色等），可能已丢失。

## 典型场景

对拼连线：玩家骰子↔敌方骰子双向指向时，用一整条 ClashArrow（双色抛物线+中间对指箭头）替换两个独立 DragArrow。当玩家卸载骰子（对拼结束）时，需要恢复敌方单向 DragArrow。

## 错误做法

```gdscript
# 对拼时销毁敌方箭头
ea.queue_free()
# 卸载时清除ClashArrow → 敌方箭头已不存在，连线丢失 ❌
```

## 正确做法

隐藏而非销毁，用 meta 标记被隐藏的元素，清除复合元素时恢复显示：

```gdscript
# 对拼时：隐藏原元素 + 标记
ea.visible = false
ea.set_meta("hidden_by_clash", true)

# 回退时：扫描被标记的元素恢复显示
func _clear_clash_arrow(player_slot: int) -> void:
    var clash = _clash_arrows.get(player_slot)
    if clash and is_instance_valid(clash):
        clash.queue_free()
    _clash_arrows.erase(player_slot)
    # 恢复被此对拼隐藏的DragArrow
    for ea in _enemy_intent_arrows.get(enemy_idx, []):
        if ea and is_instance_valid(ea) and ea.get_meta("hidden_by_clash", false) \
                and ea.get_meta("player_slot", -1) == player_slot:
            ea.visible = true
            ea.set_meta("hidden_by_clash", false)
```

## 关键要点

1. **隐藏用 `visible = false`**，不用 `queue_free()`——保留节点实例和所有属性/meta
2. **用 `set_meta("hidden_by_<reason>", true)` 标记**——回退时按 meta 筛选要恢复的元素
3. **回退函数遍历容器恢复显示**——按 meta 标记 + 关联键（如 player_slot）精确匹配
4. **复合元素（ClashArrow）才用 `queue_free()`**——它是临时创建的，回退时销毁

## 与 panel-multi-instance-cleanup 的区别

| 模式 | 场景 | 原元素处理 |
|------|------|------------|
| panel-multi-instance-cleanup | 面板滑出动画后清理孤儿 | 扫描 meta 标记 queue_free |
| hide-vs-destroy（本模式） | 临时替换后需恢复原元素 | 隐藏 + meta 标记，回退时恢复 visible |

## 适用条件

- 临时替换 UI 元素，且替换结束后需要恢复原元素
- 原元素携带难以重建的状态（位置、meta、颜色、关联引用等）
- 替换是可逆的（有明确的"进入替换状态"和"退出替换状态"时机）
