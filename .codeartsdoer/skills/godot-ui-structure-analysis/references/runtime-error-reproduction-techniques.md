# 运行时错误复现技术

## Godot file logging 作为错误捕获后备

`test_driver.gd` 的 `get_errors` 命令可能始终返回空数组（`_error_log` 只有 clear 和 duplicate 操作，从未 append）。当 `get_errors` 不可靠时，从 Godot 的 file logging 读取运行时错误：

**路径**：`%APPDATA%\Godot\app_userdata\<项目名>\logs\godot.log`

在 Windows 上展开为：`C:\Users\<用户名>\Applicable\Roaming\Godot\app_userdata\<项目名>\logs\godot.log`

该文件包含完整的错误堆栈（`SCRIPT ERROR`、`Invalid operands` 等），是 `get_errors` 的可靠替代。

**使用方式**：
1. 触发可能产生错误的操作序列
2. 用 Read 工具读取 godot.log 的末尾（错误通常在文件尾部）
3. 搜索目标错误字符串（如 `Invalid operands`）

## play_to_target vs play_card + select_enemy_dice：拖拽逻辑覆盖差异

| 命令组合 | 触发的代码路径 | 覆盖的逻辑 |
|---------|-------------|-----------|
| `play_card` + `select_enemy_dice` | `card_clicked` 信号 → `load_card_to_dice` 直接调用 | 非拖拽出牌 |
| `play_to_target` | 设置 `is_dragging=true` → `_on_card_drag_updated` → `_on_card_drag_ended` | 拖拽出牌（含 hover highlight） |

**关键区别**：`play_card` + `select_enemy_dice` 不经过拖拽逻辑链，因此不会触发 `_update_hover_highlight` 等拖拽相关函数。若要测试拖拽相关的代码路径（如 hover 高亮、拖拽目标检测），必须使用 `play_to_target` 命令。

**适用场景**：当 bug 位于拖拽/hover 逻辑中（如 `_update_hover_highlight`、`_on_card_drag_updated`、`_on_card_drag_ended`），用 `play_card` + `select_enemy_dice` 无法复现，须改用 `play_to_target`。

## 函数返回混合类型 + == 比较 → 运行时错误模式

GDScript 中 `==` 运算符对不兼容类型会抛出 `Invalid operands 'Object' and 'Dictionary' in operator '=='` 运行时错误。

**典型模式**：一个函数根据不同分支返回不同类型（如 Object 或 Dictionary），调用方用 `==` 比较返回值与另一个值时，若类型不匹配则触发错误。

**实例**：`_get_target_at_position` 根据命中区域返回 Dictionary（`{"type": "enemy_dice", ...}`）或 Object（enemy/player_manager 节点）。`_update_hover_highlight` 中 `enemy == hover_target`（Object == Dictionary）或 `hover_target == player_manager`（Dictionary == Object）可触发错误。

**审计要点**：
1. 检查函数是否有多个 return 语句返回不同类型
2. 检查这些返回值的消费方是否用 `==` 比较
3. 若类型可能不匹配，改用 `typeof()` 先判类型，或用 `is` 关键字检查类型后再比较
