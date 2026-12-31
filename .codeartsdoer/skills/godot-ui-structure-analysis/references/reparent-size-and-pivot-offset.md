# Reparent 后 size 不可靠与 pivot_offset 对位置的影响

## Reparent 后 size 不可靠

Container 移到非 Container 父节点时 size 可能为 0，需 `get_combined_minimum_size()` 或固定值兜底。

## pivot_offset 对缩放位置的影响

Control 有 `pivot_offset` 属性（旋转/缩放中心点）。当 `pivot_offset != (0,0)` 时：
- 缩放后左上角 = `global_position + (1 - scale) * pivot_offset`
- 居中计算须补偿偏移

### pivot_offset 未恢复导致跨上下文位置偏移（关键陷阱）

**场景**：卡牌从一个 UI 上下文移到另一个时，某函数临时修改 `pivot_offset`（如设为 `Vector2.ZERO` 方便计算 global_position），但回收/重置函数没有恢复它。

**实例**：`_show_dice_card_preview()` 把 `pivot_offset` 设为 `Vector2.ZERO`（注释："pivot_offset=ZERO: global_position 即渲染左上角，不受 scale 影响"），卡牌从骰子卸载回手牌时 `_reclaim_card_node_from_dice()` 调用 `reset_state_only()`，但 `reset_state_only()` 只恢复 scale/rotation，**不恢复 pivot_offset**。

**症状**：卸载回手牌的卡牌 `pivot_offset=(0,0)` 而其他卡牌 `pivot_offset=(80,210)`（底边中点）。即使 position/rotation/scale 完全相同，`global_position` 不同——因为 Godot 4 Control 的 transform 计算：

```
transform.origin = position + pivot_offset - R(rotation) * S(scale) * pivot_offset
```

当 `pivot_offset=(0,0)` 时偏移项为零；当 `pivot_offset=(80,210)` 且 rotation=9° scale=0.72 时偏移 = (46.76, 51.65)。

**诊断方法**：
1. 用 `dump_tree` 查看所有手牌卡牌的 `pos` 和 `gpos`
2. 计算每张卡的偏移量 `gpos - parent.gpos - pos`，发现某张卡偏移为 (0,0) 而其他卡有非零偏移
3. 用 `inspect` 命令（参数 `node_path` + `props` 列表）检查每张卡的 `pivot_offset`，发现异常卡的 `pivot_offset=(0,0)`

**修复原则**：`reset_state_only()` 必须恢复**所有**被临时修改的变换属性，包括 `pivot_offset`：
```gdscript
func reset_state_only():
    pivot_offset = Vector2(size.x / 2.0, size.y)  # 恢复底边中点
    scale = original_scale
    rotation_degrees = original_rotation
    # ... 其他状态
```

**通用教训**：任何函数临时修改 `pivot_offset`、`position`、`rotation`、`scale` 等变换属性后，对应的"重置/回收"函数必须恢复**全部**变换属性。遗漏任何一个都会导致跨上下文复用时位置异常。grep 所有 `pivot_offset =` 赋值点，确认每个临时修改都有对应的恢复路径。

## 反复猜测位置公式打补丁的反模式

不要反复猜测位置公式打补丁。应先 print 诊断实际值（position/rotation/scale/pivot_offset/global_position），理解 transform 数学关系后再修复。
