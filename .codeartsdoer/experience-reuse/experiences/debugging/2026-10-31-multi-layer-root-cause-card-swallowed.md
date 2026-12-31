---
id: 2026-10-31-multi-layer-root-cause-card-swallowed
title: 多层根因叠加的卡牌回收Bug定位方法
category: debugging
nature: methodology
created_at: 2026-10-31T17:27:28
updated_at: 2026-10-31T17:27:28
tags: [root-cause-analysis, multi-layer-bug, card-recycle, state-staleness, cross-module]
keywords: [多层根因, 卡牌回收, 状态过期, 守卫条件, continue跳过回收, is_dragging, last_hand同步, 跨模块协调]
problem_patterns: [多层根因叠加, 状态过期触发回收, 守卫条件阻断新流程]
source_sessions: [unknown]
project: card
severity: high
quality_score: 88
hit_count: 1
last_hit_at: 2026-11-05T00:58:12
low_quality_hit_count: 0
tier: S
related_experiences: []
---

# 多层根因叠加的卡牌回收Bug定位方法

## Scenario

卡牌游戏中，玩家打出的卡牌在结算后从手牌消失（被"吞掉"），而非回到手牌。该bug涉及多个系统协作：卡牌系统、战斗控制器、UI控制器、骰子装载逻辑。症状表现为：打出攻击卡→进入瞄准模式→释放→结算后卡牌节点不复存在。

此类bug的特征：单一修复只能解决一层，其他层仍会触发；需要系统性排查所有回收路径。

## Key Signals

1. **误导信号**：最初怀疑是动画结束后的 `queue_free` 误删，但检查发现动画路径并未释放卡牌。
2. **关键日志**：在 `update_hand_display` 中打印 `last_hand`，发现结算时 `last_hand` 不含刚打出的卡，而实际手牌应包含。
3. **反直觉现象**：防御卡能正常回收，攻击卡被吞——两者走不同代码路径。
4. **二次误导**：以为是 `play_card` 的 `hand.has(card)` 守卫问题，修复后攻击卡仍被吞。

## Essence

四个根因叠加，任一未修都会触发吞牌：

- **根因A（守卫阻断）**：`card_system.play_card` 开头有 `if not hand.has(card): return` 守卫。新流程下卡牌已从 hand 移除再调用 play_card，守卫直接返回，后续回收逻辑不执行。
- **根因B（跳过回收）**：`_resolve_all_plays` 中用 `continue`/`break` 跳过某些牌的处理，被跳过的牌既不打出也不回收，滞留中间状态。
- **根因C（装载守卫）**：攻击卡走"选中→瞄准→释放"路径，释放时 `is_dragging=false`，而 `_on_card_drag_ended` 开头 `if not is_dragging: return`，导致卡牌不装载到骰子。
- **根因D（状态过期）**：`load_card_to_dice` 后未同步 `last_hand`，结算时 `_on_target_mode_ended` → `ensure_cards_layout_state` → `update_hand_display(last_hand)` 用过期数据，触发 `_reclaim_card_node_from_dice` 把骰子上的卡牌当孤儿回收。

根因链：A/B 导致回收路径缺失 → C 导致装载路径缺失 → D 导致过期状态触发误回收。多层互为前提。

## Approach

按"回收路径完整性"维度排查，决策树如下：

1. **列出所有卡牌状态转移点**：打出、回收、装载到骰子、从骰子回收、动画暂存。每个转移点都应有明确的来源和去向。
2. **对每个转移点检查守卫条件**：守卫是否阻断新流程？新流程下守卫条件是否仍成立？
3. **检查跳过分支的回收**：所有 `continue`/`break`/`return` 分支，被跳过的资源是否被显式回收或保留？
4. **检查状态同步**：任何修改实际状态的操作后，缓存镜像（如 `last_hand`）是否同步更新？未同步的缓存会在下次刷新时触发误判。
5. **按卡牌类型分别验证**：不同类型卡牌走不同代码路径，需分别测试。

修复策略（本项目）：
- 新增 `recycle_played_card` 方法统一回收入口
- 重构 `_resolve_all_plays` 确保所有分支回收
- 修复 `_on_card_drag_ended` 处理非拖拽释放
- `load_card_to_dice` 后同步 `last_hand`

## Faster Next Time

- **最先检查状态镜像同步**：`last_hand`/`last_xxx` 这类缓存变量是误回收的高发点，grep 所有写入实际状态的位置，检查是否同步缓存。
- **按卡牌类型分路径测试**：防御卡/攻击卡/法术卡走不同路径，单一类型通过不代表全部通过。
- **画状态转移图**：卡牌在"手牌→打出→骰子→结算→手牌"的循环中，每个箭头都要有代码实现，缺失的箭头就是bug。
- **守卫条件审计**：对每个 `if not X: return` 审计"新流程下 X 是否仍成立"，这是旧守卫阻断新流程的高发模式。

## Applicability Boundaries

- 适用：多系统协作的资源生命周期管理、有缓存镜像的状态系统、多种类型走不同代码路径的逻辑
- 不适用：单模块单路径的简单bug、无缓存镜像的系统、一次性资源（无需回收）

## Evidence or Examples

- 项目文件：`scripts/systems/card_system.gd`（play_card 守卫、recycle_played_card）、`scripts/battle/battle_controller.gd`（_resolve_all_plays）、`scripts/battle/ui_controller.gd`（load_card_to_dice、last_hand）
- 根因D最隐蔽：`last_hand` 在 `load_card_to_dice` 后未更新，导致结算时 `update_hand_display(last_hand)` 用旧数据，`_reclaim_card_node_from_dice` 把骰子卡牌当孤儿回收。修复：`load_card_to_dice` 末尾 `last_hand = hand.duplicate()`
- 验证：修复后攻击卡/防御卡/法术卡结算后均回到手牌，连续多次战斗无吞牌