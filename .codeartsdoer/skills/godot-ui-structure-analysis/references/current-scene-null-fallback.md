# get_tree().current_scene 为 null 的 fallback

## 问题

TransitionManager 手动实例化场景节点并添加到 root，而非使用 `get_tree().change_scene_to_file()`。这导致 `get_tree().current_scene` 返回 null，从而使 test_driver 的 `_get_current_scene()`、`state`、`scene`、`buttons` 等命令无法获取当前场景信息。

## 症状

- `state` 命令返回 `{"scene": "null"}` 但无 hand/enemies/player 等战斗数据
- `scene` 命令返回 `{"scene": "null", "in_battle": false}` 即使已在战斗中
- `buttons` 命令可能从 root 搜索到其他实例的按钮（如 editor-subscene）
- `dump_tree` 从 null 场景开始无法遍历

## 根因

`get_tree().current_scene` 仅在通过 `change_scene_to_file()` / `change_scene_to_packed()` 切换场景时更新。TransitionManager 的自定义场景切换逻辑（`add_child` 到 root + `queue_free` 旧场景）不会更新 `current_scene`。

## 修复方案

在 `_get_current_scene()` 中添加多级 fallback：

```gdscript
func _get_current_scene() -> Node:
    var s := get_tree().current_scene
    if s and is_instance_valid(s):
        return s
    # fallback 1: GameManager.current_scene
    if GameManager and GameManager.get("current_scene") and is_instance_valid(GameManager.current_scene):
        return GameManager.current_scene
    # fallback 2: 遍历root子节点找非autoload的Control/Node2D场景
    var autoload_names := {"GameManager":true, "GameData":true, "SaveManager":true, ...}
    for c in get_tree().root.get_children():
        if is_instance_valid(c) and not autoload_names.has(c.name) and (c is Control or c is Node2D):
            return c
    return null
```

### fallback 层级

1. **`get_tree().current_scene`** — 标准方式，`change_scene_to_file` 会设置
2. **`GameManager.current_scene`** — 项目自定义的场景管理器追踪的当前场景
3. **遍历 root 子节点** — 排除已知 autoload 节点，找第一个 Control/Node2D 类型的场景节点

### autoload 排除列表

必须排除所有 autoload 节点（GameManager、GameData、SaveManager、CardPoolManager、UIStyle、TransitionManager、SettingsManager、TestDriver 等），否则会错误返回 autoload 节点而非场景节点。

## 配套增强

`get_state` 命令也应在非战斗场景返回 current_scene 的基本信息（name、class、children 名称列表），而非只返回 `{"scene": "null"}`，方便调试场景切换问题。

## 适用场景

任何使用自定义场景切换逻辑（非 `change_scene_to_file`）的 Godot 项目，test_driver 都需要此 fallback 才能正确获取当前场景。
