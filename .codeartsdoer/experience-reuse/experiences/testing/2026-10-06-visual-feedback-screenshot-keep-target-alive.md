---
id: 2026-10-06-visual-feedback-screenshot-keep-target-alive
title: 视觉反馈截图测试时触发伤害必须低于目标血量（否则对象销毁、动画中断）
category: testing
nature: pitfall
created_at: 2026-10-06T21:23:47
updated_at: 2026-10-06T21:52:48
tags: [godot, screenshot-test, visual-feedback, damage-number, test-design, pitfall]
keywords: [godot, screenshot test, visual feedback, damage value, lethal damage, target death, object destroyed, animation interrupted, analyzeImage, impact feedback, test trigger value]
problem_patterns: [screenshot-shows-object-disappeared-instead-of-feedback, visual-effect-not-captured-in-screenshot]
source_sessions: [ses_f3d554e82ffeeYrSTF0axxkSN8]
project: card
severity: medium
quality_score: 85
utility_score: 90
hit_count: 2
last_hit_at: 2026-11-01T15:35:00
low_quality_hit_count: 0
tier: S
related_experiences: [2026-10-06-godot-scenetree-script-autonomous-screenshot-test, 2026-10-06-godot-impact-feedback-tiered-by-damage-amount]
---

# 视觉反馈截图测试时触发伤害必须低于目标血量（否则对象销毁、动画中断）

## Scenario

用 SceneTree 脚本自主运行游戏并截图验证受击视觉反馈（闪红、飘字、屏幕震动、缩放扭曲等）时，需要在截图前通过 API 触发伤害（如 `target.take_damage(amount)`），等几帧让动画播放后再截图。典型场景：验证打击感分档效果，对同一目标分别触发轻/中/重三档伤害，截图对比反馈强度差异。

## Key Signals

- 截图中受击目标"消失"或区域空白，而非预期的闪红/飘字/震动
- `analyzeImage` 分析结果报告"敌人完全消失，无闪红、无飘字、无震动"、"画面表现更像是敌人被瞬间移除/销毁，而非受到重击后的伤害反馈动画"
- 截图后游戏日志出现"获得 N 经验值"或场景切换（目标死亡触发结束流程）
- 测试脚本中触发的伤害值 ≥ 目标当前血量

## Essence

视觉反馈动画（闪红 modulate、飘字 tween、屏幕震动、scale 脉冲）是**受击瞬间**的时序效果，只在目标存活时播放。若触发伤害 ≥ 目标血量，目标会被立即销毁（`queue_free`）或触发死亡流程（场景切换/战斗结束），受击动画要么不触发、要么随节点销毁被中断。截图时只能捕捉到"对象已消失"的终态，而非"受击反馈"的中间态。

核心约束：**测试触发值必须满足 `0 < trigger_value < target.current_hp`**，确保目标受击后存活，动画完整播放。

## Approach

1. **测试前查询目标当前血量**：`var hp = target.current_hp`（或 `target.get_hp()` 等访问器），不要假设满血值。
2. **按比例设置触发伤害**：`var test_damage = int(hp * 0.3)`（30% 血量，安全存活且能触发中档反馈），或按分档需求选 `hp * 0.1`（轻）/ `hp * 0.3`（中）/ `hp * 0.6`（重）。
3. **多档对比测试时分别选不同目标或回血**：若需对同一目标测多档，每档测试后 `target.heal(test_damage)` 回血，或对多个目标分别测不同档位。
4. **截图前等足够帧数**：受击动画通常 0.05-0.3s，60fps 下等 5-20 帧再截图（`_frames == N` 判断），太早截图动画未触发，太晚截图动画已结束。
5. **验证截图含反馈元素**：用 `analyzeImage` 检查截图是否含飘字（如 "-18"）、颜色偏移（红色调）、布局偏移（震动），若均缺失则可能目标已死亡。

## Faster Next Time

- **写测试脚本前先 `print(target.current_hp)` 确认血量**：避免假设"敌人 100 血"而实际是 15 血（本项目敌人血量由数据库随机分配，非固定值）。
- **触发伤害固定取 `min(测试档位期望值, target.current_hp - 1)`**：上限钳制到"致死线以下 1 点"，既保证分档强度又绝不击杀。
- **截图后检查目标是否仍存活**：`if target.is_dead: push_warning("目标已死亡，截图可能无反馈")`，及早发现而非等 analyzeImage 报告"对象消失"。
- **死亡反馈是另一类测试**：若要测死亡动画，单独写测试（触发致死伤害→截图死亡淡出），与受击反馈测试分开，不要混用同一触发值。

## Applicability Boundaries

- **适用**：截图/录像验证受击视觉反馈（闪红、飘字、震动、缩放、扭曲）的任何游戏项目；目标有"存活/死亡"状态切换且死亡会销毁节点或切换场景。
- **不适用**：纯逻辑测试（只验证伤害数值计算，不看画面）；目标不可死亡（训练假人/无敌测试目标）；死亡反馈测试（需触发致死伤害验证死亡动画）。
- **通用化**：本规则不限于伤害，任何"触发条件导致对象销毁/状态终止"的视觉反馈测试都适用（如：测受击硬直时不要把硬直时间设到超过目标存活时间、测 buff 触发时不要用致死副作用触发 buff）。

## Evidence or Examples

- 本会话踩坑：测试脚本对敌人触发 `take_damage(25)`，敌人"暗影刺客"实际 15 血 → 被击杀 → `analyzeImage` 分析 `shot_enemy_heavy.png` 报告"敌人完全消失，仅剩🗡️图标，无闪红/飘字/震动/缩放特效"。
- 修正：调整为玩家受击（50 血，触发 18/28 不会死）+ 敌人受 10 点（15-10=5 存活），4 阶段全部成功截图，`analyzeImage` 确认"玩家区域明显红色调偏移、左侧红色 -15 飘字、血量 35/50"。
- 教训：敌人血量由 `GameData.get_random_enemy_for_battle()` 随机分配，非固定 100，假设血量是错误来源。