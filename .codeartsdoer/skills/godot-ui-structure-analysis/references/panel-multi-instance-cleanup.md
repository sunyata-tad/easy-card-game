# UI 面板多实例并存 Bug 修复模式

## 问题模式

点击角色打开详情面板时，旧面板用滑出动画（0.3s tween + queue_free callback）关闭，
`_detail_panels[side]` 立即置 null。快速连续点击时：

1. **重复点击同一角色**：旧面板滑出动画未完成（还在场景树），新面板已创建 → 两个面板同时可见
2. **同侧多角色连续切换**：滑出动画的面板不在 `_detail_panels` 中（已置 null），后续 `_close` 抓不到 → 孤儿面板积累

## 修复方案

### 1. immediate 参数区分关闭方式

```gdscript
func _close_detail_panel(side: String = "", immediate: bool = false) -> void:
    # immediate=true: 立即 queue_free（点击角色替换旧窗口）
    # immediate=false: 滑出动画（点击空白关闭）
    if immediate:
        panel.queue_free()
    else:
        # 创建滑出 tween + queue_free callback
```

调用处：
- `_open_actor_detail` → `_close_detail_panel(side, true)` 立即关旧
- 点击空白 → `_close_detail_panel()` 滑出动画

### 2. meta 标记 + 孤儿面板扫描

给每个面板打 meta 标记 side，关闭时遍历 root_node 清理该 side 所有孤儿面板：

```gdscript
# 创建时
panel.set_meta("detail_side", side)

# 关闭时（无论 immediate 与否）
for child in root_node.get_children():
    if child is PanelContainer and child.has_meta("detail_side") \
       and child.get_meta("detail_side") == s:
        if not child.is_queued_for_deletion():
            child.queue_free()
```

## 验证方法

Headless 测试中连续点击 A→B→A→B→A→B，每次检查未标记删除的 PanelContainer 数量 == 1：
```gdscript
var alive_count := 0
for child in ui.root_node.get_children():
    if child is PanelContainer and not child.is_queued_for_deletion():
        alive_count += 1
assert alive_count == 1
```

注意：`queue_free()` 后同帧内 `is_instance_valid()` 仍返回 true，须用 `is_queued_for_deletion()` 检查。
