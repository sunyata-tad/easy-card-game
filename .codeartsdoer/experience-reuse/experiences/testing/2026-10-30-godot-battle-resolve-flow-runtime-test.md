---
id: 2026-10-30-godot-battle-resolve-flow-runtime-test
title: Godot 战斗结算流程运行时验证测试——状态机推进 + async 等待 + 避免战斗结束场景切换
category: testing
nature: methodology
created_at: 2026-10-30T13:22:25
updated_at: 2026-10-30T14:10:29
tags: [Godot, 战斗测试, 状态机, async-await, 运行时验证, 结算流程]
keywords: [battle resolve test, state machine advance, on_turn_prepare_clicked, PLAYER_SELECT, confirm_player_plays, async await, _process cannot await, battle end scene transition, enemy hp high, energy deduction verify, source annotation verify, draw pile reclaim, CardSystem draw_pile, BuffData new dict, 状态机推进, 异步等待, 战斗结束场景切换]
problem_patterns: [测试中状态机停在TURN_PREPARE无法推进到出牌阶段, 在_process中调用async函数无法等待结算完成导致测试提前退出, 敌人血量过低一回合胜利后场景切换使battle_controller变空]
source_sessions: [ses_e74db77ecffeNxQ4H3bGBzbWFf]
project: card
severity: medium
quality_score: 82
utility_score: 75
hit_count: 2
last_hit_at: 2026-11-02T14:02:31
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-07-gdscript-async-function-await-required
  - 2026-10-28-godot-scenetree-screenshot-correct-pattern
  - 2026-10-06-godot-battle-init-deck-source-constraint
---

# Godot 战斗结算流程运行时验证测试——状态机推进 + async 等待 + 避免战斗结束场景切换

## Scenario

需要编写运行时测试验证战斗结算流程（出牌→能量扣减→效果执行→牌库回收→来源标注显示）时，测试脚本需驱动战斗状态机经过多个阶段、调用含 `await` 的结算方法、并在结算后检查游戏状态。此过程中有三个非显然陷阱会导致测试静默失败或提前退出：

1. **状态机停在 TURN_PREPARE**：战斗初始化后状态为 TURN_PREPARE（等待玩家按"回合准备"），不会自动推进到 PLAYER_SELECT（出牌阶段）。直接在 TURN_PREPARE 调用 `confirm_player_plays` 会触发 `Invalid transition from TURN_PREPARE to RESOLVING` 错误。
2. **`_process` 中调用 async 函数无法等待**：`confirm_player_plays` 内部 `await _resolve_all_plays()`，是 async 函数。在 `_process(delta)` 中调用后，`_process` 无法 `await` 其完成——测试在结算完成前就进入下一帧，结算后的状态检查要么拿不到结果，要么测试已退出。
3. **战斗胜利导致场景切换**：若敌人血量设置过低，一回合出牌即击杀，结算后触发 VICTORY → 场景切换到地图，`battle_controller` 变空（`root.get("battle_controller")` 返回 null），结算后状态检查全部失败。

典型触发条件：
- 需要验证结算后游戏状态（能量、牌库、buff、UI），而非仅"进入某状态"。
- 战斗系统使用状态机管理阶段流转，且出牌/结算方法是 async。
- 测试需跨越"出牌→结算→回合结束→新一轮"多个状态。

## Key Signals

1. **`ERROR: StateMachine: Invalid transition from TURN_PREPARE to RESOLVING`**：在错误的状态下调用 `confirm_player_plays`——需先推进到 PLAYER_SELECT。
2. **测试日志只输出到"确认出牌..."后无后续**：`_process` 中调用 async `confirm_player_plays` 后无法等待，测试在结算完成前退出——日志在 await 点截断。
3. **`FAIL: bc 为空(结算后)` + `MapController: Failed to load map: endless`**：战斗胜利后场景切换到地图，`battle_controller` 已随旧场景销毁——敌人血量过低导致一回合结束战斗。
4. **`SCRIPT ERROR: Invalid call. Nonexistent function 'get_draw_pile'`**：`CardSystem` 用 `draw_pile` 公开属性而非 `get_draw_pile()` 方法——API 名称猜测错误。
5. **`SCRIPT ERROR: Invalid call to function 'new' in base 'GDScript'. Expected 1 argument(s)`**：`BuffData.new()` 必须传入 Dictionary 参数，无参构造报错。

## Essence

战斗结算流程测试的核心难点是**测试脚本需与游戏内的 async 状态机协作**，而非简单调用：

### 陷阱一：状态机需手动推进

战斗状态机有合法转换表（`_valid_transitions`），不合法转换会被拒绝。测试需按合法路径推进：

```
INIT → DRAW_PHASE → TURN_PREPARE → [手动调用 on_turn_prepare_clicked()] → ENEMY_SELECT → PLAYER_SELECT → [confirm_player_plays] → RESOLVING → TURN_END → DRAW_PHASE(新一轮)
```

`on_turn_prepare_clicked()` 执行投骰 + 揭示速度 + 推进到 ENEMY_SELECT，ENEMY_SELECT 自动推进到 PLAYER_SELECT。测试需等待状态变为 PLAYER_SELECT 后才能出牌。

### 陷阱二：async 结算需 await 调用

`confirm_player_plays` 内部 `await _resolve_all_plays()`（结算动画 await tween），是 async 函数。`_process(delta)` 是同步回调，无法 `await`。解决方案：**将测试逻辑从 `_process` 迁移到 async 函数**，用 `await` 调用结算方法，`_process` 仅负责触发一次 async 测试流程。

### 陷阱三：避免战斗结束

结算后若触发 VICTORY/DEFEAT，场景切换会使 `battle_controller` 失效。需设置**足够高的敌人血量**（如 999），确保一回合出牌不会击杀，结算后进入新一轮 DRAW_PHASE，`battle_controller` 仍有效。

## Approach

1. **初始化战斗并等待状态稳定**：`GameManager.start_battle([enemy], true)` 后 `await get_tree().create_timer(2.5).timeout` 等待场景加载和 DRAW_PHASE 完成。
2. **手动推进状态机到 PLAYER_SELECT**：检查 `bc.state_machine.is_player_select()`，若否（通常在 TURN_PREPARE），调用 `bc.on_turn_prepare_clicked()` 推进，再 `await get_tree().process_frame` 等待 ENEMY_SELECT→PLAYER_SELECT 自动流转。
3. **设置高敌人血量避免战斗结束**：`enemy.current_hp = 999; enemy.max_hp = 999`（在 start_battle 前设置或通过 enemy_system 修改），确保结算后不触发 VICTORY。
4. **装载卡牌到骰子**：`ui.load_card_to_dice(card)` 装载，验证 `ui._dice_cards` 和 `bc.card_system.get_hand().size()` 变化。
5. **用 async 函数调用结算并 await**：将测试主体写成 `async func _run_test()`，在其中 `await bc.confirm_player_plays()`——不要在 `_process` 中直接调用。
6. **在 await 前捕获同步执行的状态**：`spend_energy` 在 `await _resolve_all_plays()` 之前同步执行，可在调用 `confirm_player_plays` 后、`await` 完成前捕获能量值（若需精确验证扣减时机）。
7. **结算后验证游戏状态**：
   - 能量：`player_manager.energy`（新一轮 DRAW_PHASE 会恢复能量，需区分"扣减后"和"新一轮恢复后"）。
   - 牌库回收：`bc.card_system.draw_pile.size()`（用属性非方法），打出的牌回 draw_pile。
   - 来源标注：`bc._get_effect_sources(card, source, target)`，需给玩家添加 buff（如 strength）才有标注——基础属性（`GameData.player_strength`）非 buff，不产生标注。
8. **添加 buff 验证来源标注**：`var buff = BuffData.new({"id": "strength", "name": "力量", "stacks": 3, "duration": -1}); player_manager.buff_manager.add_buff(buff)`——`BuffData.new` 必须传 Dictionary。

## Faster Next Time

- **状态机推进检查清单**：写战斗测试第一步，`print(bc.state_machine.get_state_name(bc.state_machine.current_state))` 确认当前状态；若在 TURN_PREPARE，调 `on_turn_prepare_clicked()`；若在 ENEMY_SELECT，等一帧自动到 PLAYER_SELECT。
- **async 测试模板**：不要在 `_process` 中调用 async 游戏方法——用 `call_deferred("_run_test")` 触发 async 测试函数，在其中自由 `await`。
- **敌人血量设 999**：任何结算流程测试，默认设敌人血量为 999，避免一回合战斗结束——这是最省心的预防。
- **API 名称先 grep 确认**：`CardSystem` 用 `draw_pile`/`discard_pile`/`hand` 公开属性，无 `get_draw_pile()` 方法；`BuffData.new(dict)` 必须传 Dictionary——写测试前 grep 确认 API 签名。
- **来源标注需 buff 非基础属性**：`GameData.player_strength = 5` 是基础属性，不产生来源标注；需通过 `buff_manager.add_buff(BuffData.new({...}))` 添加 strength buff 才有 `["力量：伤害+3"]` 标注。
- **能量验证时机**：`spend_energy` 在 `await` 前同步执行，`_resolve_all_plays` 在 `await` 中异步执行——若需验证"扣减后、结算前"能量，在 `confirm_player_plays` 调用后立即读（但此调用本身 async，需 await 后读的是新一轮恢复值）。

## Applicability Boundaries

- **适用**：Godot 4 战斗系统使用状态机 + async 结算方法的运行时验证测试；需验证结算后游戏状态（能量/牌库/buff/标注）；测试需跨越多个战斗阶段。
- **不适用**：仅验证 UI 截图的测试（不需驱动结算）；单元测试（无状态机/场景切换）；战斗系统无状态机或结算非 async 的项目。
- **项目特定部分**：状态机方法名（`on_turn_prepare_clicked`/`is_player_select`）、状态枚举（TURN_PREPARE/PLAYER_SELECT/RESOLVING）、结算方法名（`confirm_player_plays`）因项目而异——但"状态机需手动推进""async 需 await""避免战斗结束"三个模式通用。

## Evidence or Examples

本项目（Godot 4.7.1 卡牌游戏 `card`）的 `test_scene/test_resolve_flow.gd` 编写过程：

**陷阱一实例**：
```
状态: TURN_PREPARE
ERROR: StateMachine: Invalid transition from TURN_PREPARE to RESOLVING
   at: change_state (res://scripts/battle/state_machine.gd:56)
   at: confirm_player_plays (res://scripts/battle/battle_controller.gd:312)
```
修复：在调用 `confirm_player_plays` 前，先 `bc.on_turn_prepare_clicked()` 推进到 PLAYER_SELECT。

**陷阱二实例**：`_process` 中调用 `bc.confirm_player_plays()` 后日志截断在"确认出牌..."，无后续输出——`_process` 无法 await async 函数。修复：重构为 `async func _run_test(): await bc.confirm_player_plays()`，`_ready` 中 `call_deferred("_run_test")` 触发。

**陷阱三实例**：
```
确认出牌...
ERROR: MapController: Failed to load map: endless
FAIL: bc 为空(结算后)
```
战斗胜利后场景切换，`battle_controller` 失效。修复：`enemy.max_hp = 999; enemy.current_hp = 999`。

**最终验证通过**：
```
添加strength buff: stacks=3
状态(准备后): PLAYER_SELECT
玩家力量: 8
能量(初始): 5/5
装载卡牌: 烈斩 (cost=3)
来源标注: ["力量：伤害+3"]
能量(扣减后,结算前): 2/5 (差3, cost=3)
状态(结算后): TURN_PREPARE
牌库数: 3
敌人血量: 970/999
```
能量扣减 5→2（差3=cost）、来源标注 `["力量：伤害+3"]`、牌库回收、结算后进入新一轮——全部验证通过。