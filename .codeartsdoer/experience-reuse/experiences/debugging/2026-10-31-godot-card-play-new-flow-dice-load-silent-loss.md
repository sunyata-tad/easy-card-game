---
id: 2026-10-31-godot-card-play-new-flow-dice-load-silent-loss
title: 新流程骰子装载下卡牌打出后静默丢失的根因定位
category: debugging
nature: pitfall
created_at: 2026-10-31T01:33:00
updated_at: 2026-10-31T01:33:00
tags: [godot, play-card, dice-load, silent-loss, state-transfer, hand-erase]
keywords: [play-card, load_card_to_dice, card_system.play_card, hand.erase, hand.has, return-false, silent-failure, dice-cards, draw-pile, use_new_flow, 卡牌被吞掉]
problem_patterns: [中间态移除后回收守卫失败, 静默返回false未检查, 跨层数据转移契约不一致]
source_sessions: [ses_e722f41f6ffeX4Fouds0d1A1H4]
project: card-godot
severity: high
quality_score: 87
hit_count: 3
last_hit_at: 2026-11-02T00:12:23
low_quality_hit_count: 0
tier: S
related_experiences: [2026-10-07-godot-play-card-animation-timeline-hand-relayout, 2026-10-06-godot-battle-script-init-and-play-card-flow, 2026-10-31-intermediate-state-remove-vs-reclaim-guard-contract]
---

# 新流程骰子装载下卡牌打出后静默丢失的根因定位

## Scenario

卡牌游戏存在两套并存的出牌流程，由 `use_new_flow`（默认 `true`）切换：
- 旧流程：`play_card_with_animation`，牌打出后经 `card_system.play_card` 正常进入 `draw_pile`。
- 新流程（骰子）：玩家先把牌装载到骰子槽，回合开始后统一速度排序结算。

用户报告：新流程下"打出卡牌会被吞掉"——卡牌打出后消失，既不在手牌中也不在骰子/战场/牌库中。该症状是确定性的，每次打出必现，与并发或时序无关。

## Key Signals

- 症状：打出的牌从 `hand`、`draw_pile`、`discard_pile`、`exhaust_pile`、`_dice_cards` 中全部消失。
- 弃牌堆计数永远为 0，且弃牌堆标签被主动隐藏（这是有意的"无弃牌堆"设计，非 bug，但放大了"被吞"观感）。
- **误导线索**：最初怀疑 detach 模式节点泄漏、`hand_changed` 重排误释放节点、`await` 期间状态被修改。逐一排查后均排除——这些路径在旧流程下正常。
- **真正的信号**：新流程下牌数据在装载阶段就离开了 `hand`，而结算回收方法仍以"牌在 hand 中"为前置守卫。

## Essence

完整根因链（确定性，跨 UI 层 / 数据层 / 控制层三层）：

1. **装载阶段（UI 层）** `UIController.load_card_to_dice` 把牌从 `card_system.hand` 直接 `erase`，但**不加入任何堆**，牌暂存在 UI 的 `_dice_cards[index]` 中。此时牌数据状态：不在 hand / draw_pile / discard_pile / exhaust_pile。
2. **结算阶段（控制层）** `BattleController._resolve_all_plays` 调用 `card_system.play_card(card, target)` 试图把牌回收到 `draw_pile`。
3. **回收失败（数据层）** `CardSystem.play_card` 第一行守卫 `if not hand.has(card): return false`——此时牌已在步骤 1 被 `hand.erase`，守卫检查失败，**静默返回 false**。
4. **返回值未被检查**：`_resolve_all_plays` 调用 `card_system.play_card` 的返回值没有被任何代码检查或日志记录，**静默失败**。
5. **清理阶段（UI 层）** `clear_dice_card_nodes` 执行 `_dice_cards.clear()`，牌数据最后的栖身所被清空。

最终：牌从所有数据结构中彻底丢失。这是一个"中间态暂存 + 回收守卫契约不一致"的跨层 bug。

## Approach

排查决策树（按此顺序可最快定位）：

1. **先确认是哪套流程**：搜索 `use_new_flow` 默认值。若为 true，聚焦新流程（骰子）；旧流程的 `play_card_with_animation` 路径可先排除。
2. **追踪牌数据生命周期**：在 `load_card_to_dice` / `_resolve_all_plays` / `clear_dice_card_nodes` 三处对牌对象加日志，观察牌在 `hand` / `draw_pile` / `_dice_cards` 中的归属变化。关键观测点：装载后牌是否还在 `hand`？结算后牌是否进入 `draw_pile`？
3. **检查回收方法的守卫**：定位结算时调用的回收方法（`card_system.play_card`），阅读其第一行守卫。若守卫要求"牌在 hand 中"，而装载阶段已 `hand.erase`，则守卫必然失败。
4. **检查返回值是否被消费**：搜索回收方法调用点，确认返回值是否被检查/日志记录。若未消费，即为静默失败点。
5. **排除节点层干扰**：确认 `detach_card_node` / `update_hand_display` 的 `queue_free` 不会误释放已 detach 的节点（detach 后节点不在 `current_hand_cards` 映射中，重排不会释放它）。

修复方向（任选其一）：
- **方案 A（推荐）**：在数据层新增不检查 `hand` 的回收方法（如 `recycle_to_draw_pile(card)` 直接 `draw_pile.append(card)`），结算时改调此方法。语义清晰，不污染 `play_card` 的"从手牌打出"契约。
- **方案 B**：装载阶段不 `hand.erase`，让牌留在 hand 中，UI 层用 `_dice_cards` 过滤显示。需排查 `update_hand_display` 是否会把已装载的牌重新显示。
- **方案 C**：装载阶段把牌移到专用中间列表 `_loaded_cards`，结算时遍历该列表 `draw_pile.append`。

## Faster Next Time

- **最早信号**：新流程下任何"从容器 A 移除并暂存到中间态 B，结算时用'从 A 打出'的回收方法"的模式，都要第一时间检查回收方法的入参守卫是否仍假设数据在 A 中。
- **静态检查清单**：
  1. 数据层回收方法的第一行守卫（`if not hand.has(card): return`）是否与上游调用方对牌所在容器的假设一致？
  2. 回收方法的返回值是否被调用方检查或日志记录？未消费的 `return false` 是静默失败的高危信号。
  3. 中间态暂存（`_dice_cards` 等 UI 私有列表）的数据，在结算后是否有明确的"回收到数据层"步骤？
- **调试捷径**：直接在 `card_system.play_card` 守卫失败处加 `push_warning("play_card: card not in hand, silent return")`，若新流程下该 warning 触发，即定位到守卫契约不一致。

## Applicability Boundaries

- **适用**：存在"中间态暂存 + 结算回收"两阶段数据转移的流程；新旧流程并存且默认启用新流程的项目；回收方法带"数据必须在源容器"前置守卫的场景。
- **不适用**：单阶段同步出牌（旧流程，牌始终在 hand 中直到 play_card 内部 erase）；回收方法不检查源容器归属的场景。

## Evidence or Examples

项目本地证据（card-godot，2026-10-31 探索）：

- `scripts/battle/ui_controller.gd:730` — `bc.card_system.hand.erase(card)`（装载阶段移除，不加任何堆）
- `scripts/battle/ui_controller.gd:727` — `_dice_cards[dice_index] = card`（暂存到 UI 私有列表）
- `scripts/systems/card_system.gd:75-76` — `if not hand.has(card): return false`（回收守卫，新流程下必然失败）
- `scripts/battle/battle_controller.gd:824` — `card_system.play_card(card, target)`（结算回收，返回值未消费）
- `scripts/battle/ui_controller.gd:961` — `_dice_cards.clear()`（清理后牌数据彻底消失）
- `scripts/battle.gd:86` — `use_new_flow = true`（默认启用新流程，故 bug 默认触发）
- 次因（设计层，非 bug）：`card_system.gd:173-174` `get_discard_pile_count()` 硬返回 0；`ui_controller.gd:567-569` 主动隐藏弃牌堆标签——有意"无弃牌堆"设计，但放大了"被吞"观感。修复主因后建议把打出动画终点从"弃牌堆图标"改为"牌库图标"。
- 已排除路径：detach 节点泄漏、`_on_card_played` 重复移除、`hand_changed` 重排释放、`await` 期间状态修改——均正常。