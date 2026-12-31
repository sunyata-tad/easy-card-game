---
id: 2026-10-30-old-fix-superseded-by-new-mechanism
title: 旧修复被新机制取代的陷阱——引入新抽象后未回溯删除旧补丁，旧补丁反而阻止新机制工作
category: coding-pattern
nature: pitfall
created_at: 2026-10-30T12:52:28
updated_at: 2026-10-30T13:10:30
tags: [重构陷阱, 旧补丁, 新机制, 回溯审查, 生命周期]
keywords: [old fix superseded, new mechanism, stale patch, queue_free blocks reclaim, double fix conflict, refactor regression, backtrack review, git history repeat fix, 旧修复冲突, 新机制取代, 回溯删除, 重构回退]
problem_patterns: [引入新抽象(如对象池/回收机制)后未回溯删除旧补丁(如强制释放), 旧补丁与新机制语义冲突导致新机制失效]
source_sessions: [ses_e77b42147ffef6DCw11pbdkrpr]
project: card
severity: high
quality_score: 83
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-30-ui-node-pool-reclaim-reparent-reuse
  - 2026-10-26-gdscript-dead-code-three-patterns
  - 2026-09-21-rollback-dead-code-on-solution-change-with-incremental-commit
---

# 旧修复被新机制取代的陷阱——引入新抽象后未回溯删除旧补丁，旧补丁反而阻止新机制工作

## Scenario

重构中常见模式：先为某个 bug 打补丁 A（如"转移时 queue_free 避免双节点"），后来引入更彻底的新机制 B（如"节点池回收复用"）。若引入 B 后**未回溯删除 A**，A 的语义可能与 B 冲突——A 仍然执行旧操作（释放节点），导致 B 的回收逻辑永远拿不到节点，只能退化为新建。结果是：新机制 B 代码存在但形同虚设，旧补丁 A 静默地使其失效。

典型触发条件：
- 同一区域在 git 历史中被多次修复（泄漏→释放→双节点→回收），说明问题未形成统一模式。
- 引入新机制时只"添加"代码，未"回溯"检查已有代码是否与新机制冲突。
- 旧补丁 A 的操作（如 queue_free）在引入 B 之前是正确的，引入 B 后才变为错误——但 A 的代码看起来仍"合理"，不易察觉。

## Key Signals

1. **新机制代码存在但总走 fallback 分支**：回收方法 `reclaim()` 总返回 null，调用方退化为 `create_new()`——因为旧补丁已释放了本应回收的节点。
2. **git 历史同一区域反复修复**：`git log -- <file>` 显示同一函数被改 4+ 次，提交消息呈"修复泄漏→修复双节点→加回收→修复回收不生效"链条。
3. **旧补丁的释放操作在新机制下语义反转**：旧补丁 `queue_free(node)` 原意"避免双节点"，新机制下变为"阻止回收"——同一行代码，语义从"修复"变为"破坏"。
4. **节点实例数不降反增**：引入回收机制后，节点创建次数未减少（日志统计），说明回收从未命中。

## Essence

旧补丁 A 和新机制 B 解决的是**同一问题的不同阶段**：
- A 解决"转移后旧节点残留"（方案：释放旧节点）
- B 解决"转移后旧节点应复用"（方案：不释放，存入池，回收时 reparent）

A 和 B 的**节点处置语义直接冲突**：A 说"释放"，B 说"保留"。引入 B 后必须删除 A，否则 A 先执行释放，B 的回收池中已无节点。

```
时序冲突：
转移触发 → 旧补丁 A: queue_free(node)  [节点已释放]
         → 新机制 B: reclaim(node)     [池中节点已无效，返回 null]
         → 调用方: create_new()        [退化为新建，复用失效]
```

**根因**：引入新机制时只关注"添加新代码"，未回溯"已有代码是否与新机制语义冲突"。这是"加法式重构"的盲区——重构不仅是添加更好的方案，还要移除被取代的旧方案。

## Approach

1. **识别"多次修复"区域**：`git log --oneline -- <file>` 找出同一函数/区域被修改 3+ 次的提交链，这些是"未形成统一模式"的高风险区。
2. **引入新机制时回溯旧补丁**：在添加新机制 B 前，`git log -p -- <function>` 查看该函数的完整变更历史，找出之前为解决相关问题加的补丁 A。
3. **检查语义冲突**：问"旧补丁 A 的操作（释放/删除/重置）在新机制 B 下是否仍正确？"——若 B 要求"保留/不释放"，A 的释放操作即为冲突。
4. **删除旧补丁或调整条件**：若 A 与 B 冲突，删除 A；若 A 在某些路径仍需要，加条件守卫使 A 仅在不触发 B 的路径执行。
5. **验证新机制实际生效**：在新机制的关键路径加日志（如 `print("reclaim hit: %s" % node.get_instance_id())`），确认回收命中而非总走 fallback。
6. **节点同一性验证**：转移→回收前后 `print(node.get_instance_id())`，确认是同一对象而非新建。

## Faster Next Time

- **引入新机制时必做回溯**：`git log -p -- <file>` 查看变更历史，找出可能被取代的旧补丁——这是最快速的预防。
- **"多次修复"是预警信号**：同一区域 3+ 次修复说明未形成统一模式，引入新机制时必须回溯清理旧补丁。
- **验证新机制非形同虚设**：加日志确认新机制的回收/复用分支实际命中，而非总走 fallback——"代码存在"不等于"代码生效"。
- **重构是加减法而非纯加法**：引入更好的方案时，主动移除被取代的旧方案，否则旧方案会静默地使新方案失效。

## Applicability Boundaries

- **适用**：任何重构场景中引入新抽象（对象池、回收机制、缓存、延迟加载）替代旧方案（直接释放、立即创建）——旧方案的"释放/重建"操作与新方案的"保留/复用"语义冲突。
- **不适用**：新机制与旧补丁处理不同对象/不同路径（无冲突）；旧补丁在新机制下仍正确（如真正的销毁场景仍需释放）。
- **关键判断**：旧补丁的**操作语义**（释放 vs 保留、删除 vs 缓存、立即 vs 延迟）在新机制下是否反转——若反转，必须删除或加条件守卫。

## Evidence or Examples

本项目（Godot 4.7.1 卡牌游戏 `card`）的卡牌节点生命周期管理踩中此陷阱：

- **旧补丁 A**（提交 `dc19b6f7`）：`_unload_dice_card` 中加 `queue_free(old_node)` 避免卸载骰子卡牌时双节点残留——在当时（无回收机制）是正确修复。
- **新机制 B**（提交 `4ea926c2`）：加 `_reclaim_card_node_from_dice(card)` 从骰子节点池回收，`update_hand_display` 优先回收而非新建。
- **冲突**：引入 B 后未删除 A 中的 `queue_free`——卸载时 A 先释放节点，B 的 `reclaim` 找不到节点（已释放+引用清除），退化为新建。复用机制形同虚设。
- **发现方式**：Git 提交回溯审查时读取 `_unload_dice_card` 当前代码，发现仍有 `queue_free`——与 `_reclaim_card_node_from_dice` 的"保留复用"语义冲突。
- **修复**（提交 `1f47a994`）：删除 `_unload_dice_card` 中的 `queue_free`，让 `add_to_hand` 触发 `hand_changed` → `update_hand_display` → `_reclaim_card_node_from_dice` 回收 reparent 回手牌区。
- **验证**：`test_dice_fill` 测试通过，卸载后手牌数恢复为 5，`get_loaded_plays` 正常。
- **git 提交链**：`dc19b6f7`(加释放) → `4ea926c2`(加回收) → `1f47a994`(删释放让回收生效)——第三步才消除冲突。