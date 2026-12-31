---
id: 2026-10-30-queue-free-deferred-is-instance-valid
title: queue_free() 延迟释放与 is_instance_valid() 同帧误判——用 is_queued_for_deletion() 检查
category: debugging
nature: pitfall
created_at: 2026-10-30T23:42:26
updated_at: 2026-10-30T23:42:26
tags: [godot, queue-free, deferred-deletion, is-instance-valid, is-queued-for-deletion, same-frame]
keywords: queue_free, is_instance_valid, is_queued_for_deletion, 延迟释放, 同帧检查, 帧末执行, 生命周期检查, 节点释放, 误判存活
problem_patterns: queue_free后同帧is_instance_valid仍返回true, 已标记释放的节点被重复操作或重复创建
source_sessions: [ses_e728fbf8dffel3XR0PEobTSiRr]
project: card
severity: medium
quality_score: 88
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences:
  - 2026-10-30-ui-panel-multi-instance-slide-out-async
---

# queue_free() 延迟释放与 is_instance_valid() 同帧误判——用 is_queued_for_deletion() 检查

## Scenario

在 Godot 4 中对节点调用 `queue_free()` 后，需要在同一帧内判断该节点是否已被释放。常见做法是调用 `is_instance_valid(node)` 检查，但 `queue_free()` 是**延迟操作**——它将节点标记为待删除，实际释放在当前帧的空闲阶段（idle time）执行。因此在调用 `queue_free()` 的同一帧内，`is_instance_valid(node)` 仍返回 `true`，导致误判节点仍然存活，进而对已标记释放的节点进行重复操作（重复 `add_child`、重复创建面板、重复连接信号等）。

## Key Signals

- **症状**：调用 `node.queue_free()` 后，同帧内 `is_instance_valid(node)` 返回 `true`，代码误判节点存活继续操作。
- **后果**：重复创建 UI 面板（旧面板未释放新面板已创建 → 多实例并存）、重复 `add_child` 报错、对已释放节点访问属性。
- **误导线索**：初看像是 `queue_free()` 没有执行，实际是执行被延迟到帧末。
- **关键判据**：在 `queue_free()` 后立即打印 `is_instance_valid(node)` 和 `is_queued_for_deletion(node)`，前者 `true` 后者 `true` → 确认是延迟释放问题。

## Essence

`queue_free()` 的语义是"标记为待删除，在当前帧的空闲阶段执行实际删除"。在调用 `queue_free()` 到实际删除之间（同帧内），节点处于"已标记待删除但仍有效"的中间状态：

| 检查方法 | queue_free() 前 | queue_free() 后同帧 | 实际删除后（下一帧） |
|----------|:---:|:---:|:---:|
| `is_instance_valid(node)` | `true` | **`true`（误判）** | `false` |
| `is_queued_for_deletion()` | `false` | **`true`（正确）** | N/A |
| `node == null` | `false` | `false` | `true`（弱引用时） |

根因链：`queue_free()` → 标记 `delete_queued = true` → 同帧内 `is_instance_valid()` 仍返回 `true`（节点对象尚未销毁）→ 代码误判存活继续操作 → 帧末实际执行删除。

## Approach

1. **确认根因**：在 `queue_free()` 后打印 `is_instance_valid(node)` 和 `is_queued_for_deletion(node)`，若前者 `true` 后者 `true`，确认是延迟释放问题。
2. **用 `is_queued_for_deletion()` 替代 `is_instance_valid()` 做释放前检查**：
   ```gdscript
   # 错误：queue_free 后同帧仍返回 true
   if is_instance_valid(panel):
       panel.queue_free()

   # 正确：检查是否已标记待删除
   if is_instance_valid(panel) and not panel.is_queued_for_deletion():
       panel.queue_free()
   ```
3. **清理列表时跳过已标记释放的节点**：
   ```gdscript
   for child in container.get_children():
       if child.is_queued_for_deletion():
           continue  # 跳过已标记释放的节点
       # 对存活节点操作
   ```
4. **避免同帧内对同一节点重复 `queue_free()`**：`is_queued_for_deletion()` 检查可防止重复标记。
5. **若需立即释放**：用 `free()` 替代 `queue_free()`（立即销毁，但需确保没有其他引用指向该节点，否则崩溃风险高）。

## Faster Next Time

- **`queue_free()` 后需要同帧检查存活状态 → 用 `is_queued_for_deletion()`**：不要用 `is_instance_valid()`，它在同帧内仍返回 `true`。
- **清理子节点列表时加 `is_queued_for_deletion()` 过滤**：`get_children()` 包含已标记释放但尚未实际删除的节点，遍历时需跳过。
- **重复创建/释放面板前先检查 `is_queued_for_deletion()`**：防止旧面板未释放就创建新面板导致多实例并存。
- **`free()` 是立即释放，`queue_free()` 是延迟释放**：需要同帧内节点已销毁时用 `free()`，但确保无悬空引用。

## Applicability Boundaries

- **适用**：Godot 4 中调用 `queue_free()` 后需要在同一帧内判断节点是否已释放。
- **适用**：遍历 `get_children()` 时需要跳过已标记释放的节点。
- **适用**：防止同帧内对同一节点重复 `queue_free()` 或重复创建替代节点。
- **不适用**：跨帧检查（下一帧及之后 `is_instance_valid()` 已返回 `false`，无需 `is_queued_for_deletion()`）。
- **不适用**：使用 `free()`（立即释放）而非 `queue_free()`（延迟释放）——`free()` 后 `is_instance_valid()` 立即返回 `false`。
- **版本**：Godot 4.x。Godot 3.x 的 `queue_free()` 行为类似，但 `is_queued_for_deletion()` API 可能不同。

## Evidence or Examples

- 项目 `card`（Godot 4 卡牌战斗游戏）UI 面板多实例 bug：
  - `_close_detail_panel()` 调用 `panel.queue_free()` 后，同帧内 `is_instance_valid(panel)` 返回 `true`，新面板创建逻辑误判旧面板存活，导致重复点击同一角色时新旧面板并存。
  - 修复：在面板存在性检查中增加 `not panel.is_queued_for_deletion()` 条件，跳过已标记释放的旧面板。
  - 验证：连续快速点击同一角色，不再出现多面板并存。