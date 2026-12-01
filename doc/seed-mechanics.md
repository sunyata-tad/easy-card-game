# 随机种子机制（看懂每一步）

> 2026-11-25。只读调查 + 临时 headless 探针实测；探针已删，没改产品代码。
> 先给结论，再给步骤和真实数字。

---

## 0. 一句话结论

- **现在不是树，是一条线性主流 + 两个旁根。** 战斗/洗牌/骰子/AI 共用一条 `BattleRules.rng`；地图是"抽一个种子再哈希"的小树；精英、宝箱金币、遗物三选一跑在 Godot **全局**随机上，和主线不同步。
- **种子只在测试里设。** 正常游玩每次启动随机一次（`randomize()`），不存档、玩家看不到；同一进程里开新局也**不会**重新随机。
- **同 seed 能重放"战斗内"**，但**读档会多抽一次**、精英/金币/遗物会漂——所以完整一局还做不到严格重放。

---

## 1. 种子从哪来、什么时候生成、存不存、看不看得到

| 问题 | 答案 | 证据 |
|---|---|---|
| 谁生成 | `BattleRules` 类的静态随机流自己生成 | `scripts/systems/battle_rules.gd:26`（`static var rng`） |
| 什么时候 | 类第一次被加载时执行一次 `randomize()` | `battle_rules.gd:28-29`（`_static_init()`） |
| 每次开新局会重随机吗 | **不会**。只有进程重启才换种子 | 全项目只有测试调 `seed_rng()`：`scripts/test/gate_battle.gd:73`、`scripts/test/action_consistency.gd:61` |
| 测试怎么固定 | `seed_rng(s)` 直接设 `rng.seed` | `battle_rules.gd:32-33` |
| 存进存档吗 | **没有**。存档只有进度/卡组/遗物/地图状态，没有随机种子或流位置 | `scripts/save_manager.gd:24-34` |
| 地图种子存吗 | **存**。`_endless_seed` 在地图状态里 | `map_controller.gd:747`（存）、`:763`（读） |
| 玩家看得到吗 | **看不到**。没有任何界面显示种子 | 全项目搜索 `种子/seed`，只有注释和测试 |

**这意味着**：重启游戏 = 新随机；同一进程里"回主菜单开新局" = 接着用旧流，不是新种子。`--seed=...` 目前只对测试入口有效。

---

## 2. 抽一张牌：seed 怎么变成"这张牌"

### 2.1 关键认知：抽牌不掷随机数，洗牌才掷

`draw_cards()` 只是从牌堆**头部取**（`pop_front`），没有任何随机；随机全部发生在洗牌。所以"seed 决定抽到什么"= "seed 决定洗牌后的顺序"。

### 2.2 洗牌算法（Fisher-Yates，从后往前）

```gdscript
for i in range(draw_pile.size() - 1, 0, -1):
    var j: int = BattleRules.rng.randi_range(0, i)
    # 交换 draw_pile[i] 和 draw_pile[j]
```

- N 张牌要取 **N−1** 次随机数（6 张取 5 次）。
- 第 1 次：i=5，取 `j ∈ [0,5]`，交换第 6 张和第 j 张。
- 每次取到的数怎么变下标：`randi_range(0, i)` = `randi() % (i+1)`（本机 Godot 4.7.1 实测吻合，见 §2.4）。

### 2.3 真实例子：seed=20261124，6 张牌

用 6 张标签牌 `C1…C6`（标签只是方便看顺序，走的是同一段真实代码）。初始顺序 `C1,C2,C3,C4,C5,C6`：

| 步 | i | 原始 `randi()` | `raw % (i+1)` = j | 交换 | 交换后的顺序 |
|---|---|---|---|---|---|
| 1 | 5 | 1175088775 | 1 | 5↔1 | `C1,C6,C3,C4,C5,C2` |
| 2 | 4 | 1714780444 | 4 | 4↔4（不动） | `C1,C6,C3,C4,C5,C2` |
| 3 | 3 | 1116191957 | 1 | 3↔1 | `C1,C4,C3,C6,C5,C2` |
| 4 | 2 | 3235352723 | 2 | 2↔2（不动） | `C1,C4,C3,C6,C5,C2` |
| 5 | 1 | 3322190518 | 0 | 1↔0 | `C4,C1,C3,C6,C5,C2` |

最终洗牌结果：**`C4,C1,C3,C6,C5,C2`**（探针打印 `ACTUAL=`，同 seed 重放 `REPLAY_MATCH=true`）。

然后抽 5 张：手牌 **`C4,C1,C3,C6,C5`**，牌堆剩 `C2`。所以 **seed=20261124 下第一张抽到的是 `C4`**（探针 `HAND5=` 实测）。

### 2.4 原始数与下标对得上

同 seed 再跑一遍，只取原始 `randi()`：

`RAW_VALUES = [1175088775, 1714780444, 1116191957, 3235352723, 3322190518]`

`raw % (i+1) = [1, 4, 1, 2, 0]`，和实际 `j` 完全一致（`MOD_MATCH_J=true`）。

**注意**：这是"设完 seed 立刻洗牌"的理想例子。真实战斗前可能已经抽过数（地图种子、敌人选择等），所以同一个 seed 在真实开局里不一定得到这个顺序——要复现，必须连"抽了几次"一起固定。

---

## 3. 每一步各用哪个流、取几个、什么顺序

### 3.1 表

| 用途 | 从哪取 | 取几个 | 证据 |
|---|---|---|---|
| 玩家/敌人洗牌 | `BattleRules.rng` | 每个牌堆 N−1 次（6 张=5 次） | `card_system.gd:52-57` |
| 速度骰 | `BattleRules.rng` | 每个槽位掷 `speed` 次 d6，取最高 | `battle_rules.gd:36-42` |
| 敌人 AI | `BattleRules.rng` | 每次加权抽样 1 次（`randf` 或 `randi_range`），次数看出牌数 | `enemy_ai.gd:125-141` |
| 新开无尽局地图种子 | `BattleRules.rng` | 1 次 `randi()` | `map_controller.gd:199` |
| 楼层类型 | **不取数**，用种子+层数算哈希 | 0 | `map_controller.gd:223-240` |
| 普通/ Boss 敌人 | **不取数**，按层数公式选 | 0 | `map_controller.gd:242-246`、`:255-263` |
| 精英敌人 | **全局随机** `randi()` | 1 次 | `battle_config.gd:39-43`（由 `map_controller.gd:248-253` 调） |
| 宝箱金币 | **全局随机** `randi()` | 1 次 | `map_screen.gd:813-819` |
| 遗物三选一 | **全局随机** `Array.shuffle()` | 由池大小决定 | `relic_reward_screen.gd:49-61` |
| 随机敌人兜底 | `BattleRules.rng` | 1 次 `randi_range` | `battle.gd:92-96` → `game_data.gd:169-174` |
| 震屏/特效方向 | 全局 `randf` | 很多次（逐帧/逐特效） | `impact_config.gd:21`、`screen_shake.gd:34` |
| 界面光效 | 自己一条 `rng` | 不定 | `ui_style.gd:411` |

### 3.2 一场战斗内的实际顺序

1. 新开无尽局：先取 1 个 `randi()` 当 `_endless_seed`（`map_controller.gd:199`）。
2. 进入战斗、`setup_battle`：玩家牌组洗牌，取 N−1 次（`card_system.gd:52-57`）。
3. 按下"回合准备"：`_roll_all_speeds()`，玩家槽位 + 敌人槽位各掷速度，取若干次（`battle_rules.gd:36-42`）。
4. 敌人选牌阶段：敌人牌组也洗牌（再取 N−1 次），然后 AI 做若干次加权抽样（次数取决出牌数，**未逐场计数**）。
5. 后续每回合重复 3/4；抽牌本身不再取数。

### 3.3 所以现在是线性还是树？

**线性为主，不是按用途分叉的树。**

- 战斗内所有玩法随机（洗牌/骰子/AI）共用**同一条** `BattleRules.rng`，谁先抽谁影响后面。
- 地图是唯一的小树：只从主线取 1 个数，然后 `hash(种子, 层数)` 派生，不再消耗主线。
- 精英/金币/遗物跑在**全局随机**上，是另一个根；它和主线不同步，还会被逐帧视觉随机干扰。

---

## 4. 第 2 场战斗会接着第 1 场取数吗？

**会。** 游戏代码里没有任何"每场战斗重新 seed"的调用；只有测试会 `seed_rng()`。所以：

- 第 1 场洗牌/骰子/AI 抽掉多少，第 2 场就从后面接着抽。
- 改第 1 场的牌组数量、多打一回合、甚至多触发一次随机效果，都会让第 2 场结果变。
- 实探：同一进程里对同一个 `CardSystem` 再洗一次（不重新 seed），结果从 `C4,C1,C3,C6,C5,C2` 变成 `C1,C6,C2,C4,C3,C5`——证明是接着取，不是重置。

**另外**：`load` 存档时会先调 `_init_endless()`，它取 1 个 `randi()` 当地图种子，紧接着又被存档里的 `_endless_seed` 覆盖（`map_controller.gd:762-763`）。也就是说**读一次档，主线随机白白前进 1 步**（代码推断，未单独实跑计数器）。

---

## 5. 建议的生成树（方案）

```
run_seed（存档、可在调试界面显示）
├─ map        楼层类型 / 事件 / 精英
├─ reward     宝箱金币 / 遗物三选一
├─ battle:n
│   ├─ shuffle   玩家 + 敌人共用一条（牌库机制必须一致）
│   ├─ dice_p    玩家骰子
│   ├─ dice_e    敌人骰子
│   └─ spawn     效果生成卡牌（独立，不许从 shuffle 偷数）
└─ visual     纯表现，不进断言
```

`H` 可以简单写成 `hash(run_seed, 用途字符串, 层, 序号)`，每个叶子一条独立 `RandomNumberGenerator`。

**为什么树比线性好（对测试）**：

- 改地图/改 UI 不会移动战斗的随机序列；战斗断言稳定。
- 想测第 10 层，直接算 `battle:10` 的种子，不用真打前 9 层。
- 多局/多层可并行跑，互不抢随机数。
- 失败能定位到"哪一片叶子"；只重放那一段。

---

## 6. 边界情况

| 情况 | 现在会怎样 | 证据/说明 |
|---|---|---|
| 读档后继续 | 主线多走 1 步（`_init_endless` 取数后被覆盖）；流位置没存档 | `map_controller.gd:762-763`；存档无 rng 字段 `save_manager.gd:24-34` |
| 同一进程开新局 | 不重新随机，继续用旧流 | 无 `seed_rng` 调用（除测试） |
| 重启游戏 | 新种子（`randomize()`） | `battle_rules.gd:28-29` |
| 半途加入（驱动连正在跑的游戏） | 能连上，但拿不到种子/流位置，无法从中间复现 | `get_state` 目前不暴露 seed/counter |
| UI 随机 | 全局 `randf` 逐帧消耗；而精英/金币/遗物也用全局随机 → **帧率/画面变化可能改变玩法结果** | `impact_config.gd:21`、`screen_shake.gd:34` 与 `battle_config.gd:43`、`map_screen.gd:817`、`relic_reward_screen.gd:60` 共用全局 RNG |
| 浮点 | 敌人 AI 用 `randf() * 总权重` 累加比较，边界值有极小概率翻转 | `enemy_ai.gd:130-141`；**未实测**极端值 |
| Dictionary 遍历顺序 | 精英列表来自 `_configs.values()`、遗物来自 `get_all_relic_ids()`；换机器/换加载顺序可能不同，同一个随机下标可能选到不同项 | `battle_config.gd:34-43`、`relic_reward_screen.gd:53-60`；**未实测跨机器** |
| `RandomNumberGenerator.state` | 可存/可恢复，恢复后序列完全接上（实测 `v1=93, v2=93`） | 探针 `STATE_RESTORE same=true`；Godot 内置属性 |
| seed 与 state | `rng.seed = s` 是重置；`rng.state = x` 是接着跑。存档要存 `state`，`seed` 只作溯源 | `battle_rules.gd:33`；探针 |

---

## 7. 现状判定表

| 项 | 状态 | 证据 |
|---|---|---|
| 战斗洗牌 | **确定**（同 seed 同操作可重放），但和骰子/AI 共用流 | `card_system.gd:52-57` + 探针 |
| 速度骰 | **确定**，同上 | `battle_rules.gd:36-42` |
| 敌人 AI | **确定**（同 seed），但取数次数随出牌数变 | `enemy_ai.gd:125-141` |
| 敌人 AI（D-012 决策） | 已定为**确定性、不掷随机**（优先级列表 + 条件，平局按槽位从左到右）；**待实现** | `.dsh/shared/decisions.md` D-012 |
| 地图楼层类型 | **确定**（哈希，不取数） | `map_controller.gd:223-240` |
| 普通/ Boss 敌人 | **确定**（按层数公式） | `map_controller.gd:242-246`、`:255-263` |
| 精英敌人 | **隐性全局随机**，seed 管不到 | `battle_config.gd:43` |
| 宝箱金币 | **隐性全局随机** | `map_screen.gd:817` |
| 遗物三选一 | **隐性全局随机** | `relic_reward_screen.gd:60` |
| 战斗流位置 | **不存档**，读档会漂 1 步 | `save_manager.gd:24-34`、`map_controller.gd:762-763` |
| 玩家可见 seed | **不可见** | 全项目无显示 |
| 视觉随机 | 全局 RNG，和精英/金币/遗物共用 → 会破坏重放 | `impact_config.gd:21` 等 |

**结论**：战斗内"同 seed 重放"基本成立；**完整一局严格重放不成立**（精英/金币/遗物 + 读档漂移）。

---

## 8. 要改什么（最小清单）

| 改动 | 在哪 | 谁做 |
|---|---|---|
| 一个 run seed：新局生成、存档、调试可见 | 游戏代码（新局入口 + SaveManager） | 游戏 |
| 命名子流：`map / reward / battle:N / dice / ai / visual` | 游戏代码（`BattleRules` 或新 `RunRng`） | 游戏 |
| 把精英/金币/遗物的全局随机换成命名流 | `battle_config.gd:43`、`map_screen.gd:817`、`relic_reward_screen.gd:60` | 游戏 |
| 存档/读档保存 `state` + `draw_counter` | `save_manager.gd`（存档版本 +1） | 游戏 |
| 读档不要再白抽 1 次 | `map_controller.gd:762-763` | 游戏 |
| `get_state` 暴露 `seed` + 各流 `draw_counter` | `test_driver.gd` / `player_actions.gd` | 游戏（小） |
| 视觉随机独立、不碰玩法流 | `impact_config.gd`、`screen_shake.gd` | 游戏 |
| headless 传 seed + 批量扫荡 + 证据计数 | 测试引擎（`harness run_case`） | 引擎方案 |

优先级：**run seed + 战斗/地图/奖励命名流 + state 保存 + 读档不漂** 是"能重放"的最小集；其余是顺路。

---

## 9. 怎么验证（建议）

1. 同 seed 洗两次牌 → 顺序逐字相同（已用探针验证）。
2. `state` 存 → 抽一次 → 恢复 → 再抽，两次结果相同（已用探针验证）。
3. 存档 → 读档 → 继续抽两次，`draw_counter` 与结果都应相同（**现在会差 1，未修**）。
4. 只改视觉参数（震屏幅度）跑同 seed → 精英/金币/遗物不变（**现在会变，未修**）。
5. seed 扫荡 100 局：0 模型调用，只查不变量（血量/相位/无报错）。

（本文例子由临时 headless 探针跑出：`seed_probe.gd` / `seed_probe2.gd` / `seed_probe3.gd`，跑完已删，未改产品代码。）
