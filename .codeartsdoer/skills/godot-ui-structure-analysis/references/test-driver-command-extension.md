# 测试驱动命令扩展模式

当为游戏添加新机制（如对拼指向、拦截等）需要新的测试交互时，按以下模式扩展文件通信测试驱动。

## 扩展步骤

1. **test_driver.gd `_execute()` 加 match 分支**：新增命令名→调用 `_cmd_xxx(args)`
2. **实现 `_cmd_xxx` 函数**：获取场景→获取控制器→获取内部数据结构→emit信号或调用方法→返回结果
3. **game_cli.py `main()` 加 CLI 命令**：新增 `elif cmd == "xxx":` 分支调用 `send()`

## 信号模拟点击模式

对需要模拟鼠标点击的UI节点（如骰子），用 `InputEventMouseButton` emit `gui_input` 信号：

```gdscript
var ev := InputEventMouseButton.new()
ev.pressed = true
ev.button_index = MOUSE_BUTTON_LEFT
node.emit_signal("gui_input", ev)
```

## 从内部数据结构获取节点

敌方骰子节点存储在 `_enemy_dice_bars[enemy_idx]["nodes"][slot_idx]`，不像玩家骰子在 `_dice_nodes[index]` 中直接索引。新增命令时须确认目标节点在哪个内部数据结构中。

## state 命令同步增强

新增机制涉及内部状态时，在 `_cmd_get_state()` 中同步返回相关变量（如 `_dice_targets`、`_awaiting_dice_target`），便于测试时通过 `state` 命令一次性获取全部上下文。

## 典型示例

`select_enemy_dice` 命令：从 `_enemy_dice_bars` 获取敌方骰子节点→emit gui_input→触发 `_on_dice_input` 中的选目标逻辑。对应 CLI：`python game_cli.py enemy_dice <enemy_index> <slot_index>`。
