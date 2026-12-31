# Dictionary 作 Dictionary Key 的运行时错误

## 问题

GDScript 中用 Dictionary 作为 Dictionary 的 key 时，查找操作可能触发运行时错误：

```
Invalid operands 'Object' and 'Dictionary' in operator '=='
```

### 触发模式

```gdscript
var play_a: Dictionary = {...}
var play_b: Dictionary = {...}
var overrides = {play_a: actual_dmg_a, play_b: actual_dmg_b}  # Dictionary 作 key

for play in ordered:
    var dmg = overrides[play]  # ← 运行时错误：查找时 GDScript 内部用 == 比较 key
```

### 根因

GDScript 在查找 Dictionary key 时，内部遍历所有 key 用 `==` 比较。当 key 是 Dictionary 时，GDScript 内部可能将其存储为某种 Object wrapper，比较时变成 Object == Dictionary，触发 `Invalid operands` 错误。

这与"函数返回混合类型 + == 比较"不同——后者是代码中显式写 `==` 比较，前者是 Dictionary 查找时隐式触发。

## 解决方案

**用平行 Array 索引替代 Dictionary 作 key**：

```gdscript
# ❌ 错误：Dictionary 作 key
var overrides = {play_a: actual_dmg_a, play_b: actual_dmg_b}
for play in ordered:
    var dmg = overrides[play]  # 运行时错误

# ✅ 正确：平行 Array，索引一一对应
var ordered: Array = [play_a, play_b]
var ordered_dmg: Array = [actual_dmg_a, actual_dmg_b]
# 排序时两个 Array 同步调整
if condition_b_first:
    ordered = [play_b, play_a]
    ordered_dmg = [actual_dmg_b, actual_dmg_a]
for i in range(ordered.size()):
    var play = ordered[i]
    var dmg: int = ordered_dmg[i]  # 直接索引，无 == 比较
```

## 适用场景

- 需要将 Dictionary（如 play 信息）映射到某个值（如伤害量）
- 需要按条件排序后依次处理，每个元素对应不同的值
- 任何想用 `{dict: value}` 结构的场景

## 来源

2026-11-02 对拼结算 `_resolve_clash_pair` 中 `overrides = {play_a: actual_dmg_a, play_b: actual_dmg_b}` 触发 `Invalid operands 'Object' and 'Dictionary' in operator '=='`，改为平行 Array 索引修复。
