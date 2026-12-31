---
id: 2026-10-31-godot-inspect-property-chain-traversal
title: Godot 节点路径遍历需支持属性链与数组索引
category: testing
nature: pitfall
created_at: 2026-10-31T04:41:08
updated_at: 2026-10-31T04:45:38
tags: [godot, node-path, inspect, property-chain, test-driver]
keywords: [get_node_or_null, property chain, array index, _resolve_path, node traversal, attribute access, battle_controller, ui_controller, inspect command]
problem_patterns: [node-path-only-child-traversal, property-not-child-node, array-index-in-path]
source_sessions: [ses_e71841063ffehPqnn5MSw9WXEW]
project: card
severity: medium
quality_score: 85
utility_score: 86
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences: [2026-10-31-file-communication-test-driver-replace-image-recognition]
---

# Godot 节点路径遍历需支持属性链与数组索引

## Scenario

在 Godot 测试驱动中实现 `inspect(node_path, props)` 命令时，需要访问如 `battle_controller/ui_controller/_dice_nodes/0` 这样的路径。但 `Node.get_node_or_null(path)` 只能遍历**子节点**，而 `battle_controller` 是场景的**属性**（非子节点），`_dice_nodes/0` 是**数组的元素**（非子节点）。纯子节点遍历会返回 "node not found"。

## Key Signals

1. **错误信号**：`inspect` 返回 `{"error": "node not found: battle_controller/ui_controller"}`。
2. **原因**：`battle_controller` 是 BattleScene 脚本的属性变量，不是场景树的子节点。
3. **验证**：`s.get_node_or_null("battle_controller")` 返回 null，但 `s.get("battle_controller")` 返回有效对象。

## Essence

**根因**：Godot 的 `get_node_or_null` 严格限定于场景树子节点遍历。脚本属性、数组元素、Dictionary 值都需要用不同的访问方式（`Object.get(prop)`、`Array[idx]`、`Dict[key]`）。一个通用路径解析函数必须按路径分段，逐段尝试多种访问方式。

**本质**：节点路径（NodePath）和属性链是两个不同的概念。NodePath 只走场景树，属性链可以走 `属性 → 子节点 → 数组元素 → 属性` 的混合路径。

## Approach

实现通用 `_resolve_path(start, path)` 方法，按 `/` 分段逐段解析：

```gdscript
func _resolve_path(start: Node, path: String) -> Variant:
    if path.is_empty():
        return start
    var current: Variant = start
    for part in path.split("/"):
        if part.is_empty():
            continue
        if current == null:
            return null
        # 1. 尝试作为子节点
        if current is Node:
            var child = current.get_node_or_null(part)
            if child:
                current = child
                continue
        # 2. 尝试作为属性
        if current is Object:
            if part in current:
                current = current.get(part)
                continue
        # 3. 尝试作为数组索引
        if current is Array:
            var idx = part.to_int()
            if idx >= 0 and idx < current.size():
                current = current[idx]
                continue
        return null
    return current
```

**解析顺序**：子节点 → 属性 → 数组索引。这个顺序覆盖绝大多数场景，因为子节点最常见，属性次之，数组索引最后。

## Faster Next Time

- **检查清单**：实现 inspect/路径遍历命令时，确认是否需要访问非子节点（属性、数组元素、Dictionary 值）。
- **早期信号**：`node not found: <path>` 但路径看起来合理时，检查路径中是否有非子节点段。
- **调试技巧**：先用 `s.get("property_name")` 验证属性是否存在，再决定是否需要属性链遍历。
- **通用模式**：`_resolve_path` 方法可复用于任何 Godot 项目的测试驱动，无需修改。

## Applicability Boundaries

- **适用**：Godot 4 测试驱动/调试工具中需要访问混合路径（子节点 + 属性 + 数组）。
- **适用**：inspect 命令、自动化测试、运行时调试。
- **不适用**：纯场景树子节点遍历（直接用 `get_node_or_null` 即可）。
- **注意**：Dictionary 键如果是非字符串类型，需要额外处理（本方案未覆盖）。

## Evidence or Examples

- **项目实例**：`scripts/test/test_driver.gd` 的 `_resolve_path` 方法。
- **失败路径**：`battle_controller/ui_controller` 用 `get_node_or_null` 返回 null。
- **成功路径**：`battle_controller/ui_controller/_dice_nodes/0` 用 `_resolve_path` 返回有效节点。
- **inspect 实测**：修复后 `inspect("battle_controller/ui_controller/_dice_nodes/0", ["size", "global_position", "rotation_degrees"])` 返回正确数据。