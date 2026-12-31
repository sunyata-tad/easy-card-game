# GDScript 枚举常量与 Object.get() API 陷阱

两个导致脚本解析失败/运行时错误的 GDScript API 陷阱，表面症状与根因完全无关，须查 godot_stdout.log 才能发现。

## 1. 枚举常量不存在 → 整个脚本 Parse Error → 依赖功能全失效

### 症状

某个 UI 组件功能完全失效（如 ActorSlot 的 speed label 不显示），但代码逻辑看起来正确。godot_stdout.log 中有：

```
SCRIPT ERROR: Parse Error: Cannot find member "GROW_DIRECTION_LEFT" in base "Control".
   at: GDScript::reload (res://scripts/ui/actor_slot.gd:351)
ERROR: Failed to load script "res://scripts/ui/actor_slot.gd" with error "Parse error".
SCRIPT ERROR: Invalid call. Nonexistent function 'setup' in base 'Control'.
```

### 根因

`Control.GROW_DIRECTION_LEFT` 在 Godot 4 中不存在。正确的枚举值是：
- `Control.GROW_DIRECTION_BEGIN`
- `Control.GROW_DIRECTION_END`
- `Control.GROW_DIRECTION_BOTH`

### 级联效应

1. 脚本解析失败 → `actor_slot.gd` 无法加载
2. `actor_slot_scene.instantiate()` 返回裸 Control（无脚本）
3. `node.setup()` 报 "Nonexistent function 'setup'"
4. 所有 ActorSlot 功能失效（sprite/hp_bar/buff_bar/speed_label 全不显示）

### 调试方法

- 检查 `godot_stdout.log` 中的 SCRIPT ERROR
- Parse Error 会导致整个脚本加载失败，不是单行跳过
- 表面症状（某 UI 元素不显示）与根因（枚举常量错误）可能完全无关
- 加 print 调试时，如果 print 没输出，说明脚本根本没加载成功

### 修复

```gdscript
# 错误
label.grow_horizontal = Control.GROW_DIRECTION_LEFT
# 正确
label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
```

## 2. Object.get() 只接受 1 个参数（Dictionary.get() 接受 2 个）

### 症状

godot_stdout.log 中有：

```
SCRIPT ERROR: Invalid call to function 'get' in base 'RefCounted (EnemyUnit)'. Expected 1 argument(s).
   at: ActorSlot.setup (res://scripts/ui/actor_slot.gd:46)
```

### 根因

- `Dictionary.get(key, default)` — 接受 2 个参数（键 + 默认值）
- `Object.get(property)` — 只接受 1 个参数（属性名），无默认值参数

EnemyUnit 是 RefCounted（无 extends 关键字），继承 Object，其 get() 方法只接受 1 个参数。

### 修复

```gdscript
# 错误：对 RefCounted/Object 用 2 参数 get
if actor.has_method("get") and actor.get("speed", 0) > 0:

# 正确：用 in 操作符检查属性存在 + 直接访问
if "speed" in actor and actor.speed > 0:
```

### 通用规则

- 对 Dictionary：`dict.get("key", default)` ✓
- 对 Object/RefCounted：`obj.get("property")` ✓，`obj.get("property", default)` ✗
- 安全访问模式：`"property" in obj and obj.property > 0`

## 共同教训

- **查日志优先于改逻辑**：当某功能不工作时，先查 godot_stdout.log 的 SCRIPT ERROR，可能是 API 用法错误导致脚本加载失败
- **Parse Error 不是单行跳过**：GDScript 的 Parse Error 会导致整个脚本无法加载，所有方法/信号/属性都不存在
- **表面症状与根因可能无关**：speed label 不显示的根因是 GROW_DIRECTION 枚举错误，不在 label 相关代码行
