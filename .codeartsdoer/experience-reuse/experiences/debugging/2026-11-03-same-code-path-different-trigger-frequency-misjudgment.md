---
id: 2026-11-03-same-code-path-different-trigger-frequency-misjudgment
title: 同一代码路径下 bug 仅在一方表现时勿假设实现不同——先排查触发频率/时机差异导致的可见性差异
category: debugging
nature: methodology
created_at: 2026-11-03T20:14:31
updated_at: 2026-11-05T01:03:05
tags: [misjudgment, trigger-frequency, same-code-path, asymmetric-symptom, diagnosis-heuristic]
keywords: [误判, 触发频率, 同一代码路径, 非对称症状, 诊断启发法, 敌人vs玩家, 同一类, 拥影, queue_free, energy_changed, 可见性差异]
problem_patterns: [bug-only-in-one-side-assume-different-implementation, same-component-different-trigger-frequency-causes-visibility-gap, asymmetric-symptom-misleads-to-wrong-hypothesis]
source_sessions: [ses_e5eb64421ffe0bONHS9agD8V7P]
project: card
severity: medium
quality_score: 86
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences: [2026-10-23-godot-container-rebuild-free-vs-queue-free, 2026-11-03-headless-attribute-test-visual-blindspot]
---

# 同一代码路径下 bug 仅在一方表现时勿假设实现不同——先排查触发频率/时机差异导致的可见性差异

## Scenario

某个 UI 组件被两类使用方（如敌人与玩家）共用同一类、同一场景实例化路径。出现一个间歇性视觉 bug（如子节点残影、一帧闪烁），只在其中一方稳定复现，另一方几乎看不到。排查者第一反应往往是怀疑"两方实现不同/不是同一个类/有一方走了特化路径"。

本场景来源：战斗中敌人能量点更新时有残影（旧圆点未消失与新圆点重叠），玩家能量点更新无残影。用户据此怀疑"敌人和玩家的战斗 UI 似乎不是同一个类"。

## Key Signals

- 用户/排查者提出"是不是两方用了不同的类/组件/实现"——这是典型的误判入口信号。
- bug 在一方**稳定复现**（如每回合一次），另一方**偶发或不可见**。
- grep 确认两方实例化代码指向**同一场景/同一类**（如 `actor_slot_scene.instantiate()` + `setup()`），排除"实现不同"假设。
- 真正根因是**同帧释放与重建**类 bug（如 `queue_free` 延迟释放导致同帧子节点翻倍），其可见性取决于"刷新被触发的频率"。

## Essence

**同一代码路径下的 bug，表现差异来自触发频率/时机差异，而非实现差异。** 误判根因：排查者把"可见性差异"直接归因到"实现差异"，跳过了"同一实现下触发条件差异"这一中间层。

完整因果链：
1. 两方共用同一组件类、同一刷新方法（如 `update_energy`）。
2. 刷新方法内含同帧释放+重建 bug（如 `queue_free` 旧子节点后同帧 `add_child` 新子节点，旧节点帧末前仍可见，子节点数短暂翻倍）。
3. 该 bug 的**可见窗口只有一帧**（下一帧旧节点释放，恢复正常）。
4. 一方每回合通过信号（如 `energy_changed`）触发刷新 → 每回合产生一个一帧残影窗口 → 稳定可见。
5. 另一方刷新时机不同（如不在每回合固定触发，或触发后紧接其他重绘覆盖）→ 残影窗口被掩盖或极少出现 → 几乎不可见。
6. 排查者看到"一方有、一方无" → 误判为"实现不同"。

关键区分点：**先确认是否同一代码路径，再解释表现差异**；而不是反过来用表现差异反推实现差异。

## Approach

1. **第一步：grep 实例化/构造路径**，确认两方是否指向同一类/同一场景。若同一 → "实现不同"假设立即排除，转入触发频率分析。若不同 → 才值得对比两份实现。
   ```bash
   grep -rn "actor_slot_scene.instantiate\|setup(" scripts/battle/ui_controller.gd
   ```
2. **第二步：定位刷新方法的释放/重建时机**。找同帧 `queue_free` + `add_child` 模式（见 `2026-10-23-godot-container-rebuild-free-vs-queue-free`）。
3. **第三步：对比两方的触发链路**。问"哪一方通过什么信号、在什么时机调用这个刷新方法？频率分别是多少？"——找到频率差异即找到表现差异的来源。
4. **第四步：修复 bug 本身**（如 `queue_free` → `free()`），而非给"表现的一方"打补丁。修完后两方都不再出现，验证了"同一代码路径"判断正确。

## Faster Next Time

- **听到"是不是两方实现不同"先 grep 实例化路径**：一句话 grep 就能排除/确认实现差异假设，避免深入对比两份无关代码浪费时间。
- **记住启发法**：bug 只在一方表现 + 两方共用同一组件 → 优先排查触发频率/时机差异，而非实现差异。
- **同帧释放+重建类 bug 的可见性天然依赖触发频率**：这类 bug 可见窗口只有一帧，触发越频繁越容易被看到，触发稀疏的一方几乎不会暴露——这是"非对称症状"的常见来源。
- **不要给"表现的一方"打特化补丁**：若 bug 在同一代码路径，给一方打补丁会留下另一方的隐患，且掩盖真正的释放时机问题。修根因，两方一起好。

## Applicability Boundaries

- **适用**：两方/多方共用同一组件类、同一刷新方法；症状只在其中一方稳定表现；症状具有"短窗口/间歇性"特征（一帧、一次性、偶发）。
- **不适用**：两方确实用了不同类/不同实现（grep 确认实例化路径不同）——此时应直接对比两份实现。也不适用于"两方都稳定表现但表现不同"的情况——那更可能是数据/配置差异而非触发频率差异。
- **前提**：能通过 grep 快速确认实例化路径是否同一。若组件经多层工厂/动态加载构造，确认成本高时此启发法的"第一步"优势减弱。

## Evidence or Examples

- 源码证据：`scripts/battle/ui_controller.gd:494`（玩家）与 `:521`（敌人）均调用 `actor_slot_scene.instantiate() as Control` 后 `setup(...)`，确认同一 `ActorSlot` 类。
- 残影根因：`scripts/ui/actor_slot.gd` 的 `update_energy()` 用 `for child in energy_dots.get_children(): child.queue_free()` 释放旧圆点后同帧 `add_child(_create_energy_dot(...))`，旧圆点帧末前仍占位 → HBoxContainer 子节点短暂翻倍。
- 触发频率差异：敌人每回合 `enemy_unit.gd:141` `energy_changed.emit` 触发 `_update_energy_display` → 每回合一帧残影窗口；玩家能量更新路径时机不同（`battle_controller.gd:249/312/333` 在出牌/回合切换时更新，非每回合固定触发）→ 残影窗口极少出现。
- 修复：`update_energy` 和 `_update_buff_bar` 的 `queue_free()` → `free()`（立即释放），两方残影同时消除。
- 用户原话："敌人和玩家的战斗中 ui 似乎还是不是同一个类？因为敌人存在能量点的特效的残影 bug，而玩家没有"——典型的误判入口信号。