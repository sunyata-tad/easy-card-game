---
id: 2026-10-10-signal-chain-temporary-ui-multi-guard-cleanup
title: 信号链交互中临时 UI 元素多重清理保险：每节点 hide 防箭头/高亮残留
category: architecture
nature: methodology
created_at: 2026-10-10T22:51:00
updated_at: 2026-10-10T22:51:00
tags: [signal chain cleanup, multi-guard, UI state leak, drag arrow, defensive cleanup, temporary visual element]
keywords: signal chain, multi-guard cleanup, drag arrow, hide arrow, target highlight, UI state residue, defensive programming, card play, target mode, interaction exit path, show arrow, hide arrow, clear target highlights
problem_patterns: [临时UI元素在交互退出后残留, 单一清理点遗漏导致箭头不消失, 信号链多节点各自退出时状态未清理]
source_sessions: [ses_ed9bc9f59ffeukidO6pcTd2NHp]
project: card
severity: medium
quality_score: 76
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-08-godot-arrow-rendering-glow-effect, 2026-10-08-card-unified-drag-target-spring-threshold, 2026-10-07-godot-play-card-animation-timeline-hand-relayout]
---

# 信号链交互中临时 UI 元素多重清理保险：每节点 hide 防箭头/高亮残留

## Scenario

卡牌游戏中存在临时视觉元素（拖拽箭头、目标高亮、选中标记），它们在交互开始时显示、在交互结束时必须消失。当交互流程跨越多个信号节点（card_ui → ui_controller → battle_controller），且每个节点有多个退出分支（命中目标 / 取消 / 拖回手牌 / 切换模式）时，单一清理点几乎必然遗漏某个退出路径，导致箭头或高亮残留在屏幕上。

需要决定的是：在信号链的每个节点都重复调用 `hide()` / `clear()`（多重保险），还是只在一个"最终出口"清理（单点清理）。

## Key Signals

- 箭头在卡牌打出后仍然显示在屏幕上（视觉残留 bug）
- 目标高亮在取消选择后不消失
- 新增一个打出路径后，箭头偶尔不清理
- `show_arrow()` 调用点远少于 `hide_arrow()` 调用点（显示 2 处，隐藏 11 处）——这是多重保险的典型信号

## Essence

核心张力：**单点清理代码更优雅但脆弱，多重清理代码冗余但健壮**。

在信号链交互中，信号发射顺序和节点退出分支的组合数随链长度指数增长。单点清理假设所有路径最终都会汇聚到一个出口，但实际中：
1. 信号链中任一节点可能提前 `return`（如 `card == null` 守卫）跳过后续清理。
2. 信号发射顺序影响清理时机——如果 `drag_ended` 先发射、`target_mode_ended` 后发射，两个接收者都有机会清理，但若前者已 `return` 则后者不会触发。
3. 新增交互路径时，开发者容易只连接新信号而忘记在新路径上加清理。

因此，**在信号链的每个节点都调用清理**是防御性设计的正确选择，即使看起来冗余。关键原则：`hide()` 是幂等的（多次调用无副作用），所以多重清理的代价仅为一次空重绘，而遗漏清理的代价是可见的 UI bug。

## Approach

1. **绘制 show/hide 调用点地图**：`grep -rn "show_arrow\|hide_arrow" scripts/`，确认 `show` 调用点数量远少于 `hide` 调用点。若两者数量接近，说明清理可能不足。

2. **沿信号链标注清理点**：对每个信号（如 `drag_ended`、`target_mode_ended`、`card_played`），追踪其所有接收者，确认每个接收者在所有退出分支（命中 / 取消 / 异常守卫）都调用了清理。

3. **在跨层边界加额外保险**：除了信号链内的清理，在跨层调用点（如 `battle_controller._on_ui_card_dropped`）再加一次清理，作为"最后一道防线"——即使信号链内某个节点未来被修改跳过了清理，这层仍能兜底。

4. **风险路径分析**：对每条不经过 `show` 的路径，确认它不会导致残留。典型安全路径：不需要目标的卡牌从不进入 `target_mode_started`，箭头从未显示，因此无需清理。将此分析记录为注释，防止未来误判。

5. **确保 hide 幂等**：`hide()` 实现应仅设 `is_visible = false` 并 `queue_redraw()`，不依赖任何前置状态，使多重调用无副作用。

## Faster Next Time

- 定位箭头残留 bug 时，第一步 `grep -rn "show_arrow" scripts/` 找到所有显示入口，再对每个入口追踪其所有可能退出路径，逐一检查是否有对应 `hide_arrow()`。
- 新增卡牌打出路径时，在 PR 检查清单中加入："是否在新路径的所有退出分支调用了 `drag_arrow.hide_arrow()` 和 `clear_target_highlights()`？"
- 若 `show` 调用点与 `hide` 调用点数量比接近 1:1，触发审查——可能存在未覆盖的退出路径。
- 信号发射处加注释标明发射顺序（如 `# 先发射 drag_ended，再发射 target_mode_ended 清理箭头`），帮助后续开发者理解清理时序。

## Applicability Boundaries

- **适用**：信号链交互（多个信号接收者）、有多个退出分支的临时 UI 元素（箭头、高亮、浮层标记）、`hide` 操作幂等无副作用的场景。
- **不适用**：单节点单出口的简单 UI 元素（直接在 `_on_released` 中 `hide()` 即可，多重清理是过度设计）；`hide` 有副作用（如触发动画、释放资源）的场景——此时多重调用会导致动画重复或资源二次释放，需改为"先检查状态再清理"。
- **过期风险**：具体清理点行号随代码变动会失效，但"信号链每节点清理"的模式本身不过期。使用时应以 `grep` 重新定位，而非依赖文档中的行号。

## Evidence or Examples

- 项目 `card` 中 `drag_arrow.hide_arrow()` 共 11 个调用点，`show_arrow()` 仅 2 个调用点，比值 11:2，符合多重保险特征。
- 打出需要目标的卡牌时，4 重清理保险路径：
  1. `card_ui._handle_mouse_release()` 发射 `drag_ended` → `ui_controller._on_card_drag_ended()` 命中目标分支 `hide_arrow()`
  2. `card_ui._handle_mouse_release()` 随后发射 `target_mode_ended` → `ui_controller._on_target_mode_ended()` 再次 `hide_arrow()`
  3. `battle_controller._on_ui_card_dropped()` 作为跨层兜底第三次 `hide_arrow()`
  4. `_on_card_drag_ended()` 内部未命中目标的各分支也各自调用 `hide_arrow()`
- 信号发射顺序（`card_ui.gd` 行 361-364）：先 `drag_ended.emit()`，再 `target_mode_ended.emit()`，注释明确标注"先发射 drag_ended 让 ui_controller 检查目标并决定打出/取消，然后发射 target_mode_ended 清理箭头与高亮"。
- 风险路径分析结论：不需要目标的卡牌通过 `card_played` 信号打出，走 `_on_card_drag_ended` 的 `not needs_target` 分支，该分支也调用了 `hide_arrow()`；但因此类卡牌从不进入 `target_mode_started`，箭头从未显示，所以该 `hide_arrow()` 是冗余保险而非必要清理——这正是防御性设计的体现。
- `target_button`（普通攻击按钮）采用运行时动态创建模式（不在 `.tscn` 中静态定义），位置依赖 `EndTurnButton.position` 运行时计算（`button_pos.y - 50`）。此模式与已有经验 `2026-10-08-card-select-dual-system-stiffness-audit` 中的 `dynamic-ui-no-tscn` 一致，不在此重复展开。