# 框架缺口台账（framework gaps）

> **来源**：代笔（2026-12-04）。只记"通道通了、内容还没做"这类缺口；不记 bug、不记设计讨论（那在 `battle-rules.md` / `open-questions.md` / `items-and-progression.md`）。
> 用法：谁做内容阶段，先在这里看"哪些已经能填了"。

## 已打通、等内容的

| 缺口 | 现状（通道已通） | 内容阶段要做的 |
|---|---|---|
| **敌人专属卡组** | 2026-12-04 通道打通：`data/enemies/*.json` 的 `deck` 支持数组 `[{"card_id": "斩击", "count": 2}, ...]`，`battle_controller._get_enemy_deck()` 优先用它、经 `CardDatabase.create_deck()` 构造；缺省或空数组回退默认 9 张（行为不变）。`DataValidator` 会校验 `card_id` 存在、`count >= 1`。**样板：腐化法师**（必然杀×2 / 批命×2 / 寒芒出鞘×2 / 格挡×1 / 斩击×2）。 | **不再要求每个小怪都有卡组**：默认卡组只是"没设计时的占位"，可以完全不用它。反过来也成立——可以**先有一张卡，再照着它设计一个怪物和它的卡组**。要填的是：哪些敌人真有专属卡组、要不要按卡组调 `energy` / `slots` / 速度、卡组与掉落/难度怎么挂钩 |
| **角色被动通道** | 数据管线已打通（2026-12-04）：`data/passives/*.json` + `PassiveDatabase`（构造常驻 `BuffData`：`permanent` / `duration=-1` / `stacks=1`）+ `GameData.player_passives`（默认空；存档读写，旧档无键 = 空数组）+ `BattleController._load_player_passives()`（`setup_battle()` 里挂到玩家 `BuffManager`）+ `DataValidator` 校验 `hooks[].effect` / `hook`。样板 P-1 `guard_plus` 跑通：护甲 +1、连续 3 回合不消失；门禁 `pass=21 fail=0`、黄金基线零变化。属性界面也已接上（2026-12-04）：角色悬浮窗属性页新增「被动」栏（空态「无」，每条显示名字 + 描述，来源 `GameData.player_passives` → `PassiveDatabase`）。终末轮回已迁移成被动（`data/passives/terminal_cycle.json`，迁移前后 6 项行为对比一致，见 `passives.md` §8.7）。 | 被动池与获取流程（升级 / 探索 / 剧情，见 `progression.md`）；敌人被动数据（`EnemyData` → 敌人 `BuffManager` 的加载口）；现有 6 个 buff 迁到 hooks 声明（`passives.md` §8.3 第 2 步） |
| **奖励分发表** | 现在只有**战斗胜利一条写死路径**：`battle_controller._on_victory()` → `GameData.grant_victory_rewards()`（固定 +10 经验 +10 金币 + 按 `drops.json` 掉落）。 | 改成表驱动：`来源（战斗胜利 / 事件 / 关卡首通 …）→ [{奖励类型, 参数}]`，一个发放器按类型执行（经验/金币/物品/被动）。这样新来源只加数据，不加代码 |
| **钩子 ctx 补 target/source** | 未通 | 攻击链的 `calc_*` / `on_attack_hit` 的 ctx 现在没有 target；`on_damage_dealt` 这个"实际造成伤害之后"的时点也不存在（见 `passives.md` §7.2/§7.3） |
| **时点变化护栏 + 递归深度上限** | 部分通 | 字符串键 + 集中常量 + 载入校验已有；缺「同步嵌套深度计数（上限 99，只为防卡死）」（见 battle-rules.md §6.8） |

> 说明：默认卡组仍然是 `battle_controller._get_enemy_deck()` 里那 9 张（斩击×2 / 格挡×2 / 重斩 / 铁壁 / 攻守兼备×2 / 烈斩），没写 `deck` 的敌人全用它；但**它只是占位，不是"每个小怪都必须有卡组"的要求**。
