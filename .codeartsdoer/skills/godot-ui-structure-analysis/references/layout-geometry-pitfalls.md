# 布局几何验证与容器类型切换的 Pitfall

## 1. PIL 几何验证的对齐方式必须与 Godot 容器实际 alignment 一致

用 PIL 画示意图 + 数值计算验证布局不溢出/不重叠时，**角色群的对齐方式（底对齐 vs 居中 vs 顶对齐）必须与 Godot 容器的 alignment 和子节点 size_flags 实际行为一致**，否则数值验证通过但运行时溢出。

**案例（2026-10-30）**：三列布局，PIL 验证用"底对齐 y=350"算出最上方角色骰子栏顶=74>45（不碰 ExitButton），判定通过。但 Godot VBoxContainer `alignment=1`（居中）使角色群垂直居中，最上方角色位置更高，实际骰子栏顶=26<45，碰按钮。修复需扩大角色区到 y∈[50,400] 使居中后骰子栏顶=45。

**How to apply**：PIL 验证脚本里模拟 Godot 的对齐逻辑：
- `alignment=1`（BoxContainer.ALIGNMENT_CENTER）→ 群顶 = 区域顶 + (区域高 - 群高)/2
- `size_flags_vertical=SHRINK_END` → 群底 = 区域底
- `size_flags_vertical=SHRINK_BEGIN` → 群顶 = 区域顶
- 不要用与容器 alignment 不一致的假设对齐方式算数值

## 2. 容器类型切换需同步变量声明与函数参数的类型注解

把容器从 HBoxContainer 改为 VBoxContainer（或反之）时，**持有该容器的变量声明和接收它作参数的函数签名也要同步改类型注解**，否则报 `Parser Error: Value of type "VBoxContainer" cannot be assigned to a variable of type "HBoxContainer"`。

**案例（2026-10-30）**：骰子栏从 HBoxContainer 改 VBoxContainer，但 `var _dice_bar: HBoxContainer` 和 `func _position_bar_above(bar: HBoxContainer)` 未同步，报 Parser Error。

**解决方案**：
- 方案A（精确）：变量和参数类型注解同步改为新容器类型
- 方案B（灵活）：改用共同基类 `BoxContainer`（HBox/VBox 的基类，有 alignment/add_theme_constant_override），变量和参数用 `BoxContainer` 类型，后续切换 HBox↔VBox 无需改类型注解

**How to apply**：容器类型切换时 grep 所有引用该容器的变量声明和函数参数，同步类型注解；若该容器可能在 HBox/VBox 间反复切换，直接用 `BoxContainer` 基类类型注解一劳永逸。

## 3. 用户否决擅自布局改动 — 几何方案必须先讨论获认可

布局方向性改动（垂直↔水平排列、骰子横排↔竖排、角色区位置/尺寸变化）属于用户敏感区，**不得在修复其他问题时夹带擅自改动**，必须先用 question 工具提出方案 + 几何参数表，获用户认可后再实现。

**案例（2026-10-30）**：未经讨论把角色从垂直改水平、骰子从横排改竖排，用户否决"该模式没有经过讨论，我也并不认可"，要求回退。回退后用 question 工具逐轮确认：布局方向优先级 → 单边最大角色数 → 骰子栏位置方案 → 最终参数，每轮给出几何矛盾分析和可选方案，用户选定后再实现。

**How to apply**：涉及 PlayerArea/EnemyArea/HandArea 的 type/anchor/offset/separation 改动、骰子排列方向改动、ActorSlot 尺寸改动时，先 question 提方案（含几何数值表和不重叠/不碰按钮的验证结论），不要直接 edit。即使几何上"唯一可行"也要让用户确认，用户可能有未表达的设计偏好（如"预留两列空间""角色可错落不在一直线"）。
