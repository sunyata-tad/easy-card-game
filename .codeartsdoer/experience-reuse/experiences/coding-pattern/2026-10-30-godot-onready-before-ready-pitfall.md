---
id: 2026-10-30-godot-onready-before-ready-pitfall
title: Godot @onready 在外部 setup() 早于 _ready() 调用时未赋值——节点引用为 null 的时序陷阱
category: coding-pattern
nature: pitfall
created_at: 2026-10-30T00:23:45
updated_at: 2026-10-30T00:23:45
tags: [Godot, @onready, lifecycle, node-reference, timing]
keywords: [Godot 4, @onready, _ready, setup, get_node_or_null, node reference null, lifecycle timing, instantiate, add_child, before ready, onready var, 节点引用为空, 时序陷阱]
problem_patterns: [@onready 变量在外部 setup 调用时尚未赋值导致节点引用为 null, 实例化后立即调用 setup 但 _ready 未触发]
source_sessions: [ses_e77b42147ffef6DCw11pbdkrpr]
project: card
severity: medium
quality_score: 82
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-29-godot-layout-size-zero-call-deferred-read
  - 2026-10-28-godot-container-type-switch-size-flags-direction
---

# Godot @onready 在外部 setup() 早于 _ready() 调用时未赋值——节点引用为 null 的时序陷阱

## Scenario

Godot 4 中用 `@onready var x = $Path` 绑定子节点引用是惯用写法。但当组件被 `instantiate()` 后**立即**由外部代码调用 `setup(...)` 注入数据时，`setup` 的执行先于节点自身的 `_ready()`——此时所有 `@onready` 变量尚未赋值，仍为 `null`。在 `setup` 中访问这些变量会静默失败（属性为 null，`if x:` 守卫跳过赋值），导致 UI 元素（如能量圆点、buff 栏）不显示，且无任何错误日志。

典型触发条件：
- 组件用 `@onready` 绑定子节点，且有一个外部调用的 `setup(data)` 方法用于注入数据并刷新 UI。
- 实例化方在 `instantiate()` 后**同帧**调用 `setup`，未 `await` 一帧或未 `add_child` 后等待。
- `setup` 内部用 `if some_onready_var:` 守卫才赋值——守卫为 false 时静默跳过，问题不可见。

## Key Signals

1. **UI 元素静默缺失**：组件实例化后部分子元素（能量圆点、buff 栏、标签）不显示，但无 SCRIPT ERROR、无运行时异常。
2. **截图验证才发现**：功能性测试（日志断言）可能通过（因为数据层正确），只有截图 + 视觉分析才能发现 UI 缺失。
3. **`@onready` 变量在 `setup` 中为 null**：在 `setup` 内 `print(var)` 显示 null，而 `_ready` 内同样 print 显示有效节点——证明 `setup` 先于 `_ready` 执行。
4. **`if x:` 守卫掩盖问题**：`setup` 中写 `if hp_label: hp_label.text = ...`，`hp_label` 为 null 时整个赋值被跳过，无报错。

## Essence

Godot 的 `@onready` 是语法糖，等价于在 `_ready()` 中执行 `var = $Path`。`_ready()` 在节点**进入场景树且所有子节点就绪后**才被引擎调用。而外部代码在 `instantiate()` 后立即调用 `setup()` 时，节点尚未进入场景树（或刚 `add_child` 但同帧内 `_ready` 未触发），`@onready` 赋值尚未发生。

```
时序：
instantiate() → [节点对象存在，@onready 未赋值]
            → add_child(node) → [同帧内 _ready 可能未触发]
            → node.setup(data) → [@onready 仍为 null！]
            ... 下一帧 ...
            → _ready() 触发 → [@onready 赋值，但 setup 已执行完]
```

**正确做法**：不依赖 `@onready`，在 `setup` 中用 `get_node_or_null("Path")` **手动**获取节点引用。`get_node_or_null` 在节点对象存在时即可工作（不依赖 `_ready`），只要子节点在 `instantiate()` 时已作为 PackedScene 的一部分创建。

## Approach

1. **识别风险写法**：grep 组件脚本中同时存在 `@onready var` 和 `func setup(` 的情况——若 `setup` 内访问 `@onready` 变量，即有此风险。
2. **改为手动获取**：在 `setup`（或一个 `_resolve_nodes()` 辅助方法）中用 `get_node_or_null` 获取所有需要的子节点引用，存入普通成员变量（非 `@onready`）：
   ```gdscript
   # 错误（setup 早于 _ready 时 hp_label 为 null）
   @onready var hp_label: Label = $HPLabel
   func setup(enemy):
       if hp_label: hp_label.text = "..."  # 静默跳过

   # 正确（get_node_or_null 不依赖 _ready）
   var hp_label: Label = null
   func setup(enemy):
       _resolve_nodes()
       if hp_label: hp_label.text = "..."
   func _resolve_nodes():
       hp_label = get_node_or_null("HPLabel")
   ```
3. **保留 `@onready` 仅用于 `_ready` 内部逻辑**：若变量只在 `_ready` 及之后使用（不在外部 `setup` 中），`@onready` 仍安全。
4. **截图验证**：对此类 UI 组件，仅日志断言不够，必须截图 + 视觉分析确认所有子元素正确显示。

## Faster Next Time

- **grep `@onready` + `func setup` 共存即警惕**：两者在同一脚本出现时，检查 `setup` 是否访问 `@onready` 变量——这是最快速的静态识别。
- **统一用 `get_node_or_null` 在 setup 中获取节点**：对任何有外部 `setup` 注入数据的组件，一律不用 `@onready` 绑定需要在 `setup` 中访问的节点。
- **截图验证 UI 组件**：`@onready` 陷阱是静默失败，只有截图能发现；对实例化 + 立即 setup 的组件，截图是必要验证。
- **`_resolve_nodes()` 模式**：将节点获取集中到一个方法，`setup` 首行调用，避免散落多处的 `get_node_or_null`。

## Applicability Boundaries

- **适用**：Godot 4 中任何 `instantiate()` 后立即调用 `setup` 的组件；PackedScene 实例化 + 外部数据注入的模式；`@onready` 绑定子节点且需在 `setup` 中访问的场景。
- **不适用**：节点仅在 `_ready` 及之后访问 `@onready` 变量（不通过外部 `setup` 注入）；节点用纯代码构建（无 PackedScene，`add_child` 后手动创建子节点——此时 `get_node_or_null` 也找不到，需先 `add_child`）。
- **Godot 版本**：Godot 4.x。Godot 3.x 的 `onready` 关键字有相同时序行为。

## Evidence or Examples

本项目（Godot 4.7.1 卡牌游戏 `card`）的 `ActorSlot` 统一组件踩中此陷阱：

- `scripts/ui/actor_slot.gd` 原用 `@onready var energy_dots: HBoxContainer = $EnergyDots` 等绑定子节点。
- `ui_controller.gd` 在 `_create_enemy_node` 中 `instantiate()` 后立即 `enemy_node.setup(enemy, player_manager)`——`setup` 先于 `_ready`。
- **症状**：敌人区无能量圆点、无 buff 栏（`@onready` 变量为 null，`if energy_dots:` 守卫跳过）。
- **发现方式**：截图 + analyzeImage 视觉分析发现"敌人区无能量圆点和 buff 栏"，日志测试无异常。
- **修复**：改为 `var energy_dots: HBoxContainer = null` + `_resolve_nodes()` 方法用 `get_node_or_null` 手动获取，`setup` 首行调用 `_resolve_nodes()`。
- **验证**：修复后截图确认敌人区出现 3 个能量圆点 + buff 栏容器。