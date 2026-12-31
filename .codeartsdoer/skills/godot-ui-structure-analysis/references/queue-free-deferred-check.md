# queue_free 延迟释放陷阱

## 问题

`queue_free()` 是延迟执行——标记节点为待删除，但节点要到当前帧结束时才真正释放。在**同一帧内**调用 `queue_free()` 后立即检查 `is_instance_valid(node)` 仍返回 `true`，容易误判节点已释放。

## 典型场景

重复点击同一角色打开详情窗口时，旧窗口 `queue_free()` 后新窗口立即创建。若测试用 `not is_instance_valid(old_panel)` 验证旧窗口已释放，会得到 false（FAIL），因为同帧内节点尚未真正释放。

## 正确检查方式

```gdscript
# ❌ 同帧内 is_instance_valid 仍为 true
_check(not is_instance_valid(panel), "旧panel已释放")

# ✅ 用 is_queued_for_deletion 检查是否已标记待删除
_check(panel.is_queued_for_deletion(), "旧panel已标记free")
```

## 关联

- 多窗口并存 bug 修复：`_close_detail_panel(side, immediate=true)` 时立即 `queue_free` 旧 panel（不做滑出动画），避免动画期间旧窗口未释放导致多窗口并存
- 点击角色打开新窗口用 `immediate=true`（立即 free），点击空白关闭用 `immediate=false`（滑出动画）
