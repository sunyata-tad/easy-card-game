# 框架缺口台账（framework gaps）

> **来源**：代笔（2026-12-04）。只记"通道通了、内容还没做"这类缺口；不记 bug、不记设计讨论（那在 `battle-rules.md` / `open-questions.md` / `items-and-progression.md`）。
> 用法：谁做内容阶段，先在这里看"哪些已经能填了"。
> 2026-12-31 源码对账：下表涉及的旧门禁与迁移实测记录均为历史；编码时没有重跑引擎，晚间已由本机 Godot 4.7.1 复跑门禁与一致性（见 [current-state.md](../.dsh/shared/current-state.md) §2.13 末条）。实际调用和预演边界见 [architecture.md](architecture.md)。

## 已打通、等内容的

| 缺口 | 现状（通道已通） | 内容阶段要做的 |
|---|---|---|
| **敌人专属卡组** | `data/enemies/*.json` 的 `deck` 经 `BattleController._get_enemy_deck()` → `CardDatabase.create_deck()` 构造；缺省或空数组回退默认 9 张。`DataValidator` 校验 ID 和张数。**腐化法师（2026-12-31）**：必然杀×2 / 批命×2 / 重斩×1 / 铁壁×1 / 格挡×1 / 斩击×2。敌人选牌边界见 [战斗规则 §9](battle-rules.md)。 | 默认卡组只是占位，不要求每个小怪都有专属卡组。要填的是哪些敌人有专属卡组、是否调整属性，以及卡组与掉落/难度的关系 |
| **角色被动通道** | 数据管线已打通（2026-12-04）：`data/passives/*.json` + `PassiveDatabase`（构造常驻 `BuffData`：`permanent` / `duration=-1` / `stacks=1`）+ `GameData.player_passives`（默认空；存档读写，旧档无键 = 空数组）+ `BattleController._load_player_passives()`（`setup_battle()` 里挂到玩家 `BuffManager`）+ `DataValidator` 校验 `hooks[].effect` / `hook`。样板 P-1 `guard_plus` 跑通：护甲 +1、连续 3 回合不消失；门禁 `pass=21 fail=0`、黄金基线零变化。属性界面也已接上（2026-12-04）：角色悬浮窗属性页新增「被动」栏（空态「无」，每条显示名字 + 描述，来源 `GameData.player_passives` → `PassiveDatabase`）。终末轮回已迁移成被动（`data/passives/terminal_cycle.json`，迁移前后 6 项行为对比一致，见 `passives.md` §8.7）。 | 被动池与获取流程（升级 / 探索 / 剧情，见 `progression.md`）；敌人被动数据（`EnemyData` → 敌人 `BuffManager` 的加载口）；现有 6 个 buff 迁到 hooks 声明（`passives.md` §8.3 第 2 步） |
| **奖励分发表** | 胜利有 `GameData.grant_victory_rewards()` 占位奖励和 `battle.gd` 的无尽层额外经验两处；不是统一发放器 | 掉落、成长与是否合并待策划确定，不按现有占位数定规格 |
| **攻击上下文与扣血回调** | `EffectResolver.compute_attack_damage` / `apply_attack_damage` 已传 `source`、`target`。后者在 `take_damage()` 返回正值时触发来源链 `HOOK_ON_DAMAGE_DEALT`，不是新增 `timing`，也不是所有直接受伤都广播 | [被动 §7.2](passives.md) 是内容例子；要补具体效果与组合用例，不要再造钩子 |
| **时点与嵌套护栏** | `HookRegistry` 集中声明，`DataValidator` 校验；`TimingBus` 抑制同键重入；`EffectResolver._execute_effect` 已在同步嵌套计数达 99 时警告并截断 | 不覆盖任意信号递归或异步等待。内容须有自身终止条件；空时点见 [战斗规则 §6.5、§6.8](battle-rules.md) |

> 说明：默认卡组仍然是 `battle_controller._get_enemy_deck()` 里那 9 张（斩击×2 / 格挡×2 / 重斩 / 铁壁 / 攻守兼备×2 / 烈斩），没写 `deck` 的敌人全用它；但**它只是占位，不是"每个小怪都必须有卡组"的要求**。
