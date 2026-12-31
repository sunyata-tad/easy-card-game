---
id: 2026-10-07-autonomous-gameplay-feel-test-limitation
title: 用 SceneTree 脚本模拟完整战斗流程可验证反馈链路，但主观手感仍需人工确认
category: testing
nature: technique
created_at: 2026-10-07T02:59:35
updated_at: 2026-10-07T03:18:54
tags: [godot, game-feel, autonomous-test, gameplay-simulation, scenetree]
keywords: [godot, game feel, gameplay playthrough, SceneTree, --script, initialize_new_run, play_card, end_player_turn, autonomous test, feedback chain, subjective feel, script limitation, 战斗流程模拟, 手感测试, 自主游玩]
problem_patterns: [需要体验游戏手感但无法要求用户手动游玩, 截图测试只能验证静态画面无法验证交互流畅度, 脚本可验证逻辑链路但无法判断主观感受]
source_sessions: [ses_eeda300c6ffe9dIMe1ToePoqmf]
project: card
severity: low
quality_score: 85
hit_count: 1
last_hit_at: 2026-10-23T16:45:51
low_quality_hit_count: 0
tier: S
related_experiences: [2026-10-06-godot-scenetree-script-autonomous-screenshot-test, 2026-10-07-game-feel-diagnosis-from-code-audit, 2026-10-06-godot-battle-script-init-and-play-card-flow]
---

# 用 SceneTree 脚本模拟完整战斗流程可验证反馈链路，但主观手感仍需人工确认

## Scenario

实现游戏手感优化后需要验证交互体验是否"舒服"。截图测试只能验证静态画面（UI 布局、单帧特效），无法验证交互流畅度（出牌→反馈→回合切换的连贯感）。用户不在场或不愿手动游玩 3+ 回合战斗来体验手感。

## Key Signals

- 用户说"你按'游玩'试着玩一玩，不只是测试是否生效，用以体验交互感受"
- 截图测试已验证单个特效（闪红、飘字、震动）存在，但无法判断"连贯不连贯""节奏对不对"
- 需要模拟多回合完整战斗（出牌→敌人响应→回合切换→击杀结算）才能体验整体手感
- 已有 `SceneTree + --script` 自主运行能力（见关联经验），但之前仅用于截图

## Essence

**自主游玩脚本可验证客观反馈链路的完整性，但无法替代主观手感判断**。

脚本能做的：调用游戏 API 模拟完整战斗流程（初始化牌组 → 出牌 → 结束回合 → 敌人 AI → 击杀结算），观察每一步的反馈是否触发（飘字、血量变化、状态更新、回合横幅），验证**因果链路连贯性**和**分档差异**。

脚本不能做的：判断"舒服不舒服""弹性够不够""节奏感对不对"等主观物理感受。手感是人对鼠标阻力、动画弹性、响应延迟的综合主观体验，脚本只能验证"动画是否播放"而非"动画是否舒服"。

**正确用法：脚本验证客观链路 + 人工确认主观感受**。脚本负责"有没有触发、分档对不对、链路连不连"，人工负责"舒不舒服、要不要调"。

## Approach

1. **编写游玩脚本**（extends SceneTree + `godot --script`）：
   ```gdscript
   extends SceneTree
   func _init():
       var game_data = root.get_node("/root/GameData")
       game_data.initialize_new_run()       # 初始化牌组（非空）
       var battle = root.get_node("/root/BattleController")
       battle.start_battle(game_data)
       # 模拟多回合出牌
       for turn in range(3):
           var hand = battle.get_hand()
           for card in hand:
               var target = battle.get_enemies()[0]
               battle.play_card(card, target)  # 出牌→观察反馈
               await wait(0.3)                  # 留时间观察动画
           battle.end_player_turn()             # 结束回合→敌人行动
           await wait(1.0)
   ```
2. **观察反馈链路**：每张牌打出后确认：卡牌消失 → 飘字出现 → 血条变化 → 状态更新 → 手牌重排，因果链路连贯
3. **验证分档差异**：不同伤害值触发不同强度反馈（飘字大小、闪红范围、震动幅度），脚本可客观对比
4. **明确告知用户主观部分需人工确认**：脚本验证后明确说"脚本无法完全模拟'舒服'的感觉，建议你自己运行游戏体验"
5. **不替代人工**：手感优化的最终确认权在用户，脚本仅提供"客观部分已通过"的信心基础

## Faster Next Time

- 截图测试验证"有没有"，游玩脚本验证"连不连"，人工游玩验证"舒不舒服"——三层递进，不要混淆
- 写游玩脚本前先确认游戏 API：`initialize_new_run()` 让牌组非空，`play_card(card, target)` 出牌，`end_player_turn()` 结束回合，`get_hand()`/`get_enemies()` 获取状态
- 游玩脚本中用 `await wait(seconds)` 在每步之间留时间，否则动画来不及播放就进入下一步
- 脚本结论中明确区分"客观验证通过"和"主观感受待确认"，不要让用户误以为脚本通过了就一定舒服

## Applicability Boundaries

- 适用于回合制/半即时制游戏的手感验证（卡牌、SRPG、回合制 RPG），有明确的"出牌→反馈→回合切换"流程可模拟
- 不适用于实时动作游戏（ARPG/FPS），实时操作无法用 API 调用模拟
- 适用于验证客观反馈链路（动画触发、数值变化、状态更新），不适用于主观感受（舒适度、弹性、节奏感）
- 依赖游戏暴露可调用的 API（如 `play_card`、`end_player_turn`），纯 UI 驱动无 API 的游戏无法使用
- 需要已有的 `SceneTree + --script` 自主运行能力（见关联经验 `2026-10-06-godot-scenetree-script-autonomous-screenshot-test`）

## Evidence or Examples

- 项目 `card` 中用 SceneTree 脚本模拟 3 回合完整战斗（暗影刺客 15HP），调用 `GameData.initialize_new_run()` 初始化 10 张起始牌，`battle.play_card(card, target)` 出牌，`battle.end_player_turn()` 结束回合
- 脚本观察到：压制→飘出 -4→血条 15→11；裂击→飘出 -7→挂"弱(2)"debuff；回合切换→金色"敌人回合"横幅；第 3 回合击杀→绿色"战斗胜利!"结算
- 脚本结论："手牌管理流畅，伤害反馈按强度分档差异明显，回合节奏张力足"——但这是 AI 观察推断，非真实主观体验
- 同会话中卡牌缩放优化后，脚本验证 scale=1.12/1.15 客观通过，但 agent 明确说"鼠标手感是主观物理感受，脚本无法完全模拟'舒服'的感觉，建议你自己运行游戏拖几张牌体验"
- 关联经验 `2026-10-06-godot-scenetree-script-autonomous-screenshot-test` 覆盖 SceneTree 截图测试**技术**，本经验聚焦于**游玩流程模拟的策略与主观性边界**