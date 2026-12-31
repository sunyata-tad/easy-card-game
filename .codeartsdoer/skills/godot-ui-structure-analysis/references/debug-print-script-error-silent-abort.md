# GDScript 调试陷阱：print SCRIPT ERROR 静默中断函数

## 陷阱

在 GDScript 函数中添加 `print()` 调试语句时，如果 print 的参数包含无效属性访问，会触发 SCRIPT ERROR 并**立即中断整个函数**的执行。函数中 print 之后的所有代码都不会执行，但调用者不会收到异常——函数只是静默返回。

## 典型案例

```gdscript
func show_resolve_animation(card: CardData, ...):
    # 调试 print 中用了错误属性名 card_name（实际是 name）
    print("card=%s" % card.card_name)  # SCRIPT ERROR! 函数在此中断
    # 以下所有动画代码都不会执行
    var card_node = _dice_card_nodes[slot_index]
    # ... 动画逻辑 ...
```

日志输出：
```
SCRIPT ERROR: Invalid access to property or key 'card_name' on a base object of type 'RefCounted (CardData)'.
   at: UIController.show_resolve_animation (res://scripts/battle/ui_controller.gd:1688)
```

## 症状特征

- 函数似乎完全不执行（动画不播放、无输出）
- 但函数前的代码已执行（调用日志可见）
- 错误只在游戏 stdout 日志中可见，不在 Python 测试端
- is_instance_valid 检查通过、节点存在，但函数逻辑不执行

## 排查方法

1. **当函数似乎不执行时，首先检查游戏日志**（game_stdout.log）中的 SCRIPT ERROR
2. 错误回溯显示确切行号和属性名
3. 验证 print 中引用的属性名是否正确（如 CardData 是 `name` 不是 `card_name`）
4. 修复后移除调试 print 或改用安全访问 `card.get("name", "unknown")`

## 教训

- 调试 print 本身可能引入 bug，导致要调试的问题更难排查
- 添加 print 后如果问题"恶化"或"变化"，先检查 print 是否有错误
- 始终捕获游戏 stdout/stderr 到日志文件，随时可查看 SCRIPT ERROR
