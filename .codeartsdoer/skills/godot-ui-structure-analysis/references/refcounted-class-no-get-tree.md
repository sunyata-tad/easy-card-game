# RefCounted 类无 get_tree()：parse error 级联编译失败

## 陷阱

GDScript 中用 `class_name X` 声明但不带 `extends` 的类默认继承 `RefCounted`，不是 `Node`。`RefCounted` 没有 `get_tree()` 方法。在函数中直接调用 `get_tree()` 会导致 **Parse Error**，使整个脚本无法编译。

## 典型案例

```gdscript
class_name UIController

var root_node: Control

func show_resolve_animation(...):
    # UIController 是 RefCounted，get_tree() 不存在
    await get_tree().process_frame  # Parse Error!
```

日志输出：
```
SCRIPT ERROR: Parse Error: Function "get_tree()" not found in base self.
   at: GDScript::reload (res://scripts/battle/ui_controller.gd:1781)
SCRIPT ERROR: Compile Error: Failed to compile depended scripts.
   at: GDScript::reload (res://scripts/battle/battle_controller.gd:0)
SCRIPT ERROR: Compile Error: Failed to compile depended scripts.
   at: GDScript::reload (res://scripts/battle.gd:0)
ERROR: Failed to load script "res://scripts/battle.gd" with error "Compilation failed".
```

## 级联影响

Parse Error 在一个脚本中发生会导致：
1. 该脚本无法编译
2. **依赖该脚本的其他脚本也无法编译**（"Failed to compile depended scripts"）
3. 场景无法加载该脚本（"Failed to load script ... with error Compilation failed"）
4. 最终表现为场景切换失败（如点击"出战"后回到地图而非进入战斗）

## 修复

用传入的 Node 引用获取 SceneTree：

```gdscript
func show_resolve_animation(...):
    var _tree = root_node.get_tree()  # root_node 是 Node，有 get_tree()
    await _tree.process_frame
```

## 排查方法

- 场景切换失败（点击按钮后回到上一场景）时，检查日志中的 Parse Error
- Parse Error 的行号指向错误的 get_tree() 调用
- 检查该类的声明是否有 `extends Node` 或 `extends Control`，如果没有则是 RefCounted
- RefCounted 类中所有需要 SceneTree 的操作都应通过持有的 Node 引用间接访问
