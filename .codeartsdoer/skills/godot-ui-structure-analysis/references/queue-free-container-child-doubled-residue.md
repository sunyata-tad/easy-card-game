# Container 内 queue_free 旧子节点 + 同帧 add 新子节点导致翻倍残影

## 问题

Container（HBox/VBox/GridContainer）内"先删旧子节点再添新子节点"的重建模式：

```gdscript
for child in container.get_children():
    child.queue_free()       # 延迟到帧末释放
for i in n:
    container.add_child(_create_new())  # 同帧立即 add
```

`queue_free()` 延迟到帧末才真正销毁。同帧内旧子节点仍可见且占布局位置，新子节点 add 后 Container 内子节点数量**暂时翻倍**，布局重叠/挤位，产生一帧视觉残影。若每回合/每次更新都触发，则每次都闪一下残影。

## 实例：能量圆点翻倍残影

`update_energy` 用 `queue_free` 释放旧圆点 + `add_child` 新圆点。敌人每回合 `energy_changed` emit 触发更新，每回合有一帧圆点翻倍残影。玩家路径更新时机不同（非每回合信号驱动）所以不明显——同一 bug 在不同触发频率下表现不同，容易误判为"敌人特有"。

## 修复

用 `free()`（立即释放）替代 `queue_free()`：

```gdscript
for child in container.get_children():
    child.free()    # 立即释放，同帧 add 新子节点时旧子节点已不存在
```

Container 内无退出动画的简单子节点（Panel/Label/ColorRect 圆点、buff 标签、列表项）用 `free()` 安全。`get_children()` 返回 Array 快照，遍历时调 `free()` 修改树但不修改 Array，安全。

## 适用范围

任何 Container 内动态重建子节点的"先删旧再添新"模式：能量圆点、buff 标签栏、手牌列表、选项列表。只要子节点无退出动画且需要同帧内立即消失，用 `free()`。

## 不适用

子节点有退出动画（滑出/淡出）时不能用 `free()`（会跳过动画），须用 `queue_free` + 动画完成回调释放，见 `panel-multi-instance-cleanup.md`。

## 区别

- `queue-free-deferred-check.md` — queue_free 同帧 `is_instance_valid` 仍 true 的**检查**陷阱
- 本文档 — queue_free 同帧 add 新子节点导致 Container **视觉翻倍残影**的修复
- `panel-multi-instance-cleanup.md` — 面板多实例并存的 immediate free vs 滑出动画选择
