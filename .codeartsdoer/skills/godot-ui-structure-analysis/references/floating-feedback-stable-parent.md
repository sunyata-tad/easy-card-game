# 浮动反馈必须挂稳定层而非目标节点

## 问题

飘字（伤害数字）、冲击波、粒子等浮动反馈若 `add_child` 到目标节点（如敌人 ActorSlot），当目标节点在反馈动画播完前被 `free()` / `queue_free()`，反馈子节点一同销毁，玩家完全看不到反馈。

## 实例：击杀飘字消失

击杀敌人时伤害飘字挂敌人 ActorSlot。信号时序：`enemy_damaged` emit（飘字 add_child）→ 紧接 `enemy_died` emit → `update_enemy_display` 用 `child.free()`（立即释放，非 queue_free）销毁敌人节点，飘字一帧都没播出来。

注意：即便反馈信号在销毁信号**之前** emit，同步执行下销毁仍会追上——同帧内先 add_child 后 free，反馈节点从未渲染。`queue_free`（延迟到帧末）也只多活一帧，Tween 1.8s 仍远未播完。

## 修复模式

浮动反馈挂**稳定层**（root_node 或专用反馈层），用目标的全局位置定位：

```gdscript
var target_node := _resolve_target(target)  # 找 ActorSlot
var center := target_node.get_global_rect().get_center()
var label = Label.new()
root_node.add_child(label)                    # 挂稳定层，不挂 target_node
var sz := label.get_combined_minimum_size()
label.global_position = center - sz * 0.5
var start_y: float = label.position.y
var tween = root_node.create_tween()
tween.tween_property(label, "position:y", start_y - 24, 1.8)
tween.parallel().tween_property(label, "modulate:a", 0.0, 0.3).set_delay(1.5)
tween.tween_callback(label.queue_free)
```

关键点：
- `add_child` 到 `root_node`（不被目标销毁波及），不挂 target_node
- 用 `target_node.get_global_rect().get_center()` 取屏幕坐标定位
- Tween 用相对稳定层的 `position`，`start_y` 先快照再动画（避免 global_position setter 后 position 变化）
- `var start_y: float = ...` 显式类型，`:=` 推断 `label.position.y` 会失败（见 gdscript-syntax-check-mode 的类型推断链断裂）

## 适用范围

所有浮动反馈：伤害数字、治疗数字、格挡数字、冲击波环、粒子特效、状态文字。只要目标节点可能在特效时长内被销毁（击杀、移除、场景切换），就挂稳定层。目标存活时间长于特效时长的场景挂目标节点也能工作，但统一挂稳定层更健壮、无需逐案判断。

## 相关

- `queue-free-deferred-check.md` — queue_free 同帧 is_instance_valid 仍 true 的检查陷阱
- `panel-multi-instance-cleanup.md` — 面板 immediate free vs 滑出动画的清理模式
