# 节点跨上下文回收的变换重置

节点从一个 UI 上下文（如骰子槽位）回收到另一个上下文（如手牌区）时，reparent 参数选择与变换重置方法的关键决策。

## reparent keep_global_transform 参数

`Node.reparent(new_parent, keep_global_transform)` 的第二个参数：

- **`false`（默认）**：保持 **local position** 不变。但 local position 是相对于**旧 parent** 的坐标值，reparent 到新 parent 后这个值被当作新 parent 的 local 坐标使用。如果两个 parent 的 global_position 不同，节点实际全局位置会偏移。
- **`true`**：保持 **global position** 不变。自动调整 local position 使全局位置不变。后续 tween 动画从正确位置（如骰子位置）平滑过渡到目标位置（如手牌 layout 位置）。

### 陷阱场景

卡牌装载到骰子时 `_fly_card_to_dice` 将节点 reparent 到 root_node（`false` + 手动设 global_position）。动画结束后节点在骰子中心（global）。

取消装载时回收节点 reparent 回 hand_container：
- `reparent(hand_container, false)` → local position 保持（相对于 root_node 的值），在 hand_container 坐标系中是错误位置，tween 从错误位置动画到 layout 位置，0.18s 内截图会看到偏移。
- `reparent(hand_container, true)` → global position 保持（骰子中心），tween 从骰子位置平滑飞回手牌位置，视觉合理。

**结论**：跨 parent 回收节点时用 `keep_global_transform=true`，除非有特殊理由需要保持 local 坐标。

## reset_state_only vs reset_position

节点回收时需要重置交互状态（is_dragging/is_pressed/is_selected 等）和变换属性（scale/rotation），但 **position 的处理需要区分场景**：

- **`reset_position()`**：重置 position/scale/rotation 全部到 original_* 值。适用于节点在**同一上下文**中复位（如拖拽取消回到原位）。
- **`reset_state_only()`**：只重置状态 + scale + rotation，**不重置 position**。适用于节点**跨上下文回收**——original_position 是旧上下文（如手牌扇形位置）中设置的值，回收后新上下文的布局系统（如 update_hand_display 的 tween）会接管 position，不应被旧值覆盖。

### 实现模式

```gdscript
## 仅重置交互状态和缩放/旋转，不重置position（reparent后由布局系统处理位置）
func reset_state_only():
    _hide_buff_tooltip()
    scale = original_scale
    rotation_degrees = original_rotation
    is_dragging = false
    is_pressed = false
    is_awaiting_target = false
    is_playing_animation = false
    is_selected = false
    _clear_interacting()
    if press_tween and press_tween.is_valid():
        press_tween.kill()
    modulate = Color.WHITE
    z_index = 0
```

## AI analyzeImage 误判 y 坐标系

AI 图像分析工具（analyzeImage）在判断卡牌排列形状时会误判 Godot/屏幕坐标系：

- **屏幕坐标系 y 向下为正**：y 值小 = 位置高，y 值大 = 位置低。
- 正常扇形排列：中间卡牌 y 最小（最高），两侧 y 最大（最低）。
- AI 误判：把"中间 y 小两侧 y 大"的正常扇形说成"中间低两侧高的倒V字形"，因为它不理解 y 坐标方向。

**应对**：排列形状验证不能只依赖 analyzeImage，必须用 `dump_tree` 或 `inspect` 提取实际 position 数据交叉验证。检查 x 间距是否均匀、y 是否对称（中间最小两侧最大即为正常扇形）。

## 孤儿节点一致性检查

节点回收后可能出现孤儿节点（在 hand_container 中但不在 current_hand_cards 中）。诊断方法：添加 hand_info 命令检查三方一致性：

- `hand_size`（card_system.get_hand() 数组大小）
- `current_hand_cards_size`（ui_controller.current_hand_cards 字典大小）
- `hand_container_card_nodes`（遍历 hand_container 子节点中含 card_data 的 Control 数量）

三者应一致。不一致则有孤儿节点（可能是之前测试遗留的，或回收/创建逻辑有重复节点 bug）。
