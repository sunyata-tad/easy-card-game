---
id: 2026-11-02-battle-resolve-flow-no-independent-enemy-turn
title: 同时出牌制下"敌人回合"函数仅占位，双方出牌统一进 pending 列表后排序结算
category: coding-pattern
nature: pitfall
created_at: 2026-11-02T18:06:34
updated_at: 2026-11-02T19:46:04
tags: [战斗流程, 状态机, 同时出牌, 命名误导, 速度排序]
keywords: [_resolve_all_plays, _execute_enemy_turns, _on_enemy_select_phase, confirm_player_plays, _pending_plays, ENEMY_SELECT, RESOLVING, enemy_turn, 同时结算, 状态机阶段, 命名职责错位]
problem_patterns: [函数名暗示独立敌人回合但实际为空占位, 敌人出牌与结算分散在不同阶段, 命名与实际职责错位导致定位找错地方]
source_sessions: [ses_e6458817fffesx1vBWGN75p8eZ]
project: card
severity: medium
quality_score: 83
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-11-01-clash-pairing-by-connection-not-damage
  - 2026-10-22-battle-system-redesign-small-deck-energy-speed
  - 2026-11-02-enemy-ai-target-selection-strategy-gap
---

# 同时出牌制下"敌人回合"函数仅占位，双方出牌统一进 pending 列表后排序结算

## Scenario

回合制对抗游戏采用"双方同时选牌 + 速度排序统一结算"的设计（而非传统的"玩家回合→敌人回合"依次出牌）。代码中存在一个名为 `_execute_enemy_turns` / `_on_enemy_turn_phase` 的函数，命名强烈暗示"敌人回合的执行逻辑在此"。

当需要调试或修改以下内容时，会本能地到该函数中寻找，从而**定位到错误的位置**：

1. 敌人出牌时机或选牌逻辑
2. 敌人伤害结算顺序
3. 敌人 buff/效果触发时点
4. 敌人与玩家出牌的交互（对拼/拦截）

实际上该函数几乎为空（仅一个定时器延迟），敌人出牌和结算都分散在其他阶段。这是一个**命名与实际职责错位**的陷阱：函数名描述的是"逻辑上的敌人回合"，但实现上敌人回合的职责已被拆解到选牌阶段和统一结算入口。

## Key Signals

出现以下任一信号，说明"敌人回合"函数是空占位、真实逻辑在别处：

1. **函数体只有 `await timer` + 状态切换**，没有任何出牌、结算、伤害、效果相关调用——典型的"占位过渡"。
2. **存在一个统一的 pending 列表**（如 `_pending_plays`），玩家和敌人的出牌都被 `append` 进同一个列表——说明结算不分阵营统一处理。
3. **状态机有 `ENEMY_SELECT` / `ENEMY_TURN` 两个独立阶段**，但出牌收集发生在 `ENEMY_SELECT`，而 `ENEMY_TURN` 阶段什么都不做——选牌与"回合"被拆成两个阶段。
4. **结算入口函数**（如 `_resolve_all_plays`）同时遍历玩家和敌人的 play——没有按阵营分两个独立结算循环。
5. **grep 敌人出牌/结算关键词**（如 `enemy_attack`、`enemy_resolve`、`deal_damage`）命中的行不在"敌人回合"函数内，而在选牌阶段或统一结算函数内。

## Essence

核心张力是**"敌人回合"作为逻辑概念存在，但作为代码实体不存在**：

- 设计层面：回合制对抗有"玩家回合"和"敌人回合"的概念区分。
- 实现层面：同时出牌制把双方出牌合并到同一个结算管道，"敌人回合"被拆成"敌人选牌"（进 pending）+ "统一结算"（从 pending 取出），中间的 `ENEMY_TURN` 状态只是一个视觉过渡（显示"敌人回合"横幅 + 0.3s 延迟）。

**完整的回合状态机流程**（以本项目为例）：

```
TURN_PREPARE  → 玩家按"回合准备"触发投骰揭示速度
ENEMY_SELECT  → AI 决定出牌，加入 _pending_plays（敌人出牌在此！）
PLAYER_SELECT → 玩家装载卡牌+选目标，加入 _pending_plays
RESOLVING     → confirm_player_plays() → _resolve_all_plays() 统一结算（双方都在这结算！）
ENEMY_TURN    → _execute_enemy_turns() 仅 await 0.3s + 切 TURN_END（占位！）
TURN_END → DRAW_PHASE
```

**速度在结算中的三个作用点**（统一结算内部）：

1. **拦截判定**：`a.speed > b.speed` 才能单向拦截低速方（高速方指向低速方时强制对拼）。
2. **执行排序**：`sort_speed` 降序；对拼对 `sort_speed = max(双方速度)`；**无伤害的 unlinked 卡 `sort_speed=999` 优先执行**（防御先于伤害结算）。
3. **对拼内部结算顺序**：双方都有伤害时按速度排序，快的先结算；一方无伤害则先结算无伤害方效果再结算有伤害方伤害。

## Approach

### 定位：确认"敌人回合"函数是否为空占位

1. grep 状态机阶段枚举（如 `BattleState.ENEMY_TURN`），找到进入该阶段的入口和对应的处理函数。
2. 读取该处理函数体，若只有 `await timer` + `change_state` 而无业务逻辑，标记为**占位过渡**。
3. grep `_pending_plays`（或类似的统一出牌列表）的 `append` 调用点，确认玩家和敌人的出牌是否都进入同一列表。
4. grep 结算入口（如 `_resolve_all_plays`），确认它遍历的是统一列表而非分阵营处理。

### 修改：在正确位置改敌人相关逻辑

| 需求 | 正确位置 | 错误位置 |
|------|----------|----------|
| 敌人选牌策略/目标 | `ENEMY_SELECT` 阶段的 AI 决策函数 | `_execute_enemy_turns` |
| 敌人出牌时机 | `ENEMY_SELECT` 阶段触发条件 | `_execute_enemy_turns` |
| 敌人伤害结算顺序 | `_resolve_all_plays` 的排序逻辑 | `_execute_enemy_turns` |
| 敌人 buff/效果触发 | `_resolve_all_plays` 内的 effect_resolver 调用 | `_execute_enemy_turns` |
| 敌人对拼/拦截行为 | `_resolve_all_plays` 的 clash/intercept 检测 | `_execute_enemy_turns` |

### 验证：确认双方出牌确实统一结算

1. 在 `_pending_plays.append` 处对玩家和敌人出牌分别加日志，确认两者都进入同一列表。
2. 在结算入口遍历 `_pending_plays` 处打印每个 play 的 `is_player` 字段，确认混合遍历。
3. 确认不存在"先遍历玩家 play 再遍历敌人 play"的两个独立循环。

## Faster Next Time

- **看到 `_execute_*` / `_on_*_phase` 函数体只有 timer + 状态切换时，立即判定为占位过渡**，不要在其内部找业务逻辑，去 grep `_pending_plays` 或结算入口。
- **同时出牌制的标志**：存在一个双方共用的 pending 列表 + 一个统一结算函数。看到这个结构就知道"回合"概念被拆解，不要按"玩家回合/敌人回合"的思路定位。
- **修改敌人行为时先问"改哪个维度"**：选牌→去选牌阶段；结算→去统一结算函数；时机→去状态机触发条件。三个维度分散在三处，不要在一处找全部。
- **速度影响结算的三个点要分开记**：拦截判定（速度比较）、执行排序（sort_speed 降序，防御 999 优先）、对拼内部顺序（快先结算）——改速度行为时确认改的是哪个点。
- **`sort_speed=999` 防御优先**是一个容易遗漏的细节：无伤害卡（格挡/抽牌/buff）在对拼结算中比有伤害卡先执行——调试"防御没生效就被打死了"时检查这个排序值。

## Applicability Boundaries

- **适用**：双方同时选牌 + 统一结算的回合制对抗游戏；存在"逻辑回合"与"代码阶段"拆分的系统；函数命名暗示独立阶段但实际为占位的情况。
- **不适用**：传统"玩家回合→敌人回合"依次出牌的系统（敌人回合函数确实包含完整敌人逻辑）；纯 PVE 无对抗的系统（无"双方"概念）；实时/半实时系统（无明确回合状态机）。
- **重新评估触发条件**：若游戏改回依次出牌制，`_execute_enemy_turns` 将承载真实敌人逻辑，本经验失效；若统一结算被拆回分阵营结算，pending 列表结构变化，定位方式需调整。
- **命名重构可消除此陷阱**：若将 `_execute_enemy_turns` 重命名为 `_show_enemy_turn_banner_and_advance` 或类似名称，命名误导问题即消失——但需同步更新所有调用方和文档。

## Evidence or Examples

本项目（card，Godot/GDScript 卡牌游戏）的证据：

- **占位函数** `scripts/battle/battle_controller.gd:465-467`：
  ```gdscript
  func _execute_enemy_turns() -> void:
      await get_tree().create_timer(0.3).timeout
      state_machine.change_state(StateMachine.BattleState.TURN_END)
  ```
  仅 0.3s 延迟 + 状态切换，无任何出牌/结算逻辑。

- **敌人出牌真实位置** `battle_controller.gd:251` `_on_enemy_select_phase()`：在 `ENEMY_SELECT` 阶段调用 `enemy_ai.decide_plays()` 决定敌人出牌，并通过 `_add_pending_play`（L705）加入 `_pending_plays`。

- **统一结算入口** `battle_controller.gd:718` `_resolve_all_plays()`：遍历 `_pending_plays`（含玩家+敌人双方出牌）做对拼检测→拦截检测→速度排序→依次执行，不区分阵营分循环。

- **玩家出牌入口** `battle_controller.gd:323` `confirm_player_plays()`：收集玩家装载出牌加入 `_pending_plays`，然后调 `_resolve_all_plays()`——玩家和敌人在同一个列表里被统一结算。

- **状态机阶段**（`scripts/battle/state_machine.gd` 的 `BattleState` 枚举）：`TURN_PREPARE → ENEMY_SELECT → PLAYER_SELECT → RESOLVING → ENEMY_TURN → TURN_END → DRAW_PHASE`，其中 `ENEMY_TURN` 仅由 `_on_enemy_turn_phase`（L223）显示横幅后调 `_execute_enemy_turns` 占位。

- **速度三作用点**：
  - 拦截判定：`_is_intercept_pair`（L853）读 `a.speed > b.speed`。
  - 执行排序：`_resolve_all_plays` L796-805 构建 `exec_list`，`sort_speed` 降序；无伤害 unlinked 卡 `sort_speed=999`（L803）。
  - 对拼内部顺序：`_resolve_clash_pair`（L905）双方都有伤害时按速度排序快的先结算（L935）。

- **速度掷骰规则** `scripts/systems/battle_rules.gd:47-53` `roll_speed(speed_attr)`：掷 `speed_attr` 个 d6 取最高，`speed_attr<=0` 返回 1。