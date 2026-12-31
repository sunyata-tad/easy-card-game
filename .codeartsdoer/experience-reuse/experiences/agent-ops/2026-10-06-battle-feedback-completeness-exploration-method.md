---
id: 2026-10-06-battle-feedback-completeness-exploration-method
title: 战斗交互反馈完整性探索方法（关键词定位 + 信号链验证 + 对称性对照）
category: agent-ops
nature: methodology
created_at: 2026-10-06T21:09:34
updated_at: 2026-10-06T21:09:34
tags: [godot, exploration, feedback-audit, signal-trace, symmetry-check]
keywords: [godot, explore, battle-feedback, modulate, tween, signal-connect, call-chain, symmetry, enemy-ui, player-area, grep-strategy, feedback-gap]
problem_patterns: [need-to-audit-battle-feedback-completeness, unknown-which-feedback-exists]
source_sessions: [ses_eeeb3d332ffemxEBX22oNApTkw]
project: card
severity: medium
quality_score: 76
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-06-godot-signal-defined-but-unconnected-feedback-gap, 2026-10-06-godot-impact-feedback-tiered-by-damage-amount]
---

# 战斗交互反馈完整性探索方法（关键词定位 + 信号链验证 + 对称性对照）

## Scenario

接到"审查战斗中某类交互反馈是否齐全"的探索任务（如受击动画、出牌动画、回合切换提示），项目代码量中等、命名不统一、反馈可能散落在数据层/控制层/UI 层多处。需要在一次 medium 级探索内给出：每项反馈的现状（已有/缺失）、文件行号、调用链、可增强缺口——而不是逐文件通读。

本场景：Godot 卡牌游戏，需审查三件事——玩家受击视觉反馈、卡牌打出动画、回合切换提示。项目无 `player_area.gd` 脚本，反馈散落在 `PlayerManager` 信号、`BattleController` 分支、`UIController` 方法、`EnemyUI` 脚本四处。

## Key Signals

- 任务问"是否有 X 反馈"，但项目里 X 的实现可能不叫 X（如"受击动画"实际是 `modulate` tween / `_animate_damage` / `show_damage_number`）。
- 数据层有信号定义但不确定是否连接；反馈可能走信号也可能走分支手动调用。
- 存在天然对称实体（敌人 vs 玩家），一方实现可作另一方参照基线。
- 反馈缺失往往不是"完全没代码"，而是"部分分支有、部分分支漏"。

## Essence

**三步法在 ~10 次工具调用内覆盖完反馈审计**：①关键词 grep 定位反馈实现候选位置；②信号链 grep 验证反馈是否真正接通（定义→connect→emit→回调）；③对称实体对照表暴露缺项。关键是不要通读文件，而是用 grep 把"哪里可能实现"和"哪里断链"先筛出来，再针对性 read。

被否决的替代方案：
1. **逐文件通读 `scripts/battle/` 全目录**：代码量大，上下文消耗高，且容易漏掉跨目录的 `scripts/ui/enemy_ui.gd` 对照。
2. **只看场景树 `.tscn` 找动画节点**：Godot 的 tween 动画是脚本运行时生成的，`.tscn` 里看不到，会误判为"无动画"。

## Approach

1. **关键词定位（反馈实现候选）**：对每类反馈准备 3-5 个同义词关键词，一次 grep 多个。受击反馈：`modulate|tween|flash|hit|damage|_animate`；出牌动画：`fly_to|play_card|card_played|scale|rotation`；回合提示：`turn_changed|turn_start|turn_banner|回合`。命中行号即候选实现点。
2. **信号链验证（反馈是否接通）**：对数据层 `grep "signal "` 列出全部信号定义；对控制层 `grep "<signal>.connect"` 验证连接；对数据层 `grep "<signal>.emit"` 验证触发。三者都有 → 接通；定义+emit 但无 connect → 断链（标记为缺口根因）。
3. **调用链手工串接**：从用户动作入口（点击/拖放）→ UI emit → Controller 回调 → 数据层方法 → 信号 emit → 反馈方法。每跳记文件:行号，画出 ASCII 链。断点即缺口。
4. **对称实体对照表**：列两列（敌人 / 玩家），逐类反馈填"有/无 + 文件:行号"。缺项一目了然。本场景对照 `enemy_ui.gd:183 _animate_damage` vs `player_area` 无脚本 → 玩家受击动画缺失。
5. **缺口分级**：按"是否影响玩家感知"+"修复成本"分级。信号未连接=高（影响所有受击分支+修复成本低）；某分支漏飘字=中；横幅偏朴素=低。
6. **返回结构化报告**：每项现状表（类型/现状/位置）、调用链 ASCII、缺口清单带优先级。避免散文式描述。

## Faster Next Time

- 收到"审查 X 反馈是否齐全"任务，第一步直接 grep 关键词同义词集，不要先 `ls` 全目录再逐文件读。
- 把"信号定义/连接/触发"三连 grep 做成固定套路：`grep "signal " <数据层>` → `grep "<name>.connect" <控制层>` → `grep "<name>.emit" <数据层>`。任意一环空命中即定位断点。
- 对称实体（敌人/玩家、我方/对方、A 角色/B 角色）永远做对照表，缺项比读代码更直观。
- 探索类任务用 ASCII 调用链 + 对照表返回，比纯文字更易被主 Agent 转化为修复任务。
- 反馈缺失的根因优先怀疑"信号未连接"而非"完全没写代码"——前者是静默失败，后者通常会被早期发现。

## Applicability Boundaries

- 适用：信号驱动 + 数据/UI 分层的游戏/应用；反馈散落在多层；存在对称实体可对照；中等代码量（grep 比通读高效）。
- 不适用：单体脚本项目（直接读文件更快）；反馈逻辑集中在单一文件；无对称实体（无法做对照表，退化为纯调用链审计）。
- 重新评估条件：若 grep 关键词命中 > 200 行，说明项目过大或命名太泛，需先按目录/模块缩小范围再 grep。

## Evidence or Examples

- 本会话工具调用序列：`ls` 项目根 → `glob scripts/**/*.gd` → `grep "modulate|tween|flash|hit"` → `grep "turn_changed|turn_start|回合"` → `grep "card_played|play_card"` → `read player_manager.gd` → `grep "player_damaged|player_healed"` → `read ui_controller.gd` 关键段 → `read battle_controller.gd` 关键段 → `read enemy_ui.gd` → `read card_ui.gd fly_to_*` → `read BattleScene.tscn PlayerArea` → `read impact_config.gd`。约 14 次调用完成三项审计。
- 关键发现：`grep "player_damaged"` 命中 `player_manager.gd:24`（定义）`:86`（emit）但 `battle_controller.gd:45-60` `_connect_signals()` 无 `player_damaged.connect` → 断链定位。
- 对称对照表产出：敌人 `_animate_damage`（`enemy_ui.gd:183-186`）✓ / 玩家受击动画 ✗（`PlayerArea` 纯 Control 无脚本）；敌人飘字 ✓ / 玩家飘字 ✓（`ui_controller.gd:858-859`）；卡牌飞出 ✓（`card_ui.gd:534-553`）；回合横幅 ✓（`ui_controller.gd:249-267`）。
- 缺口分级输出：①玩家受击闪红缺失（高）②玩家自我伤害漏飘字（中）③`player_damaged` 信号未连接（高）④回合横幅偏朴素（低）⑤卡牌飞出可加旋转（低）。