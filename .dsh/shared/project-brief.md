# 项目简报（聊天用）

> 最后更新：2026-12-31
> 用途：给 QQ 聊天助理/外部会话快速了解项目状态。项目事实以 `current-state.md` 和代码为准。

## 当前目标

**长期项目**，已定方向：**继续开发（A）+ 渐进重构**（见 `decisions.md` D-008）；2026-12-31 起玩法依据 `doc/battle-rules.md` v0.4 与 `doc/architecture.md`。

## 进行中

- 无。（2026-12-31 晚：重构 + 黄金基线更新已提交并推送；后续 P0：扩门禁覆盖、窗口实机、CI。）

## 最近完成（2026-12-31）

- `84da2909` 卡牌引擎核心重构：battle_controller 拆出 turn_plan / play_order / attack_effects / card_selection；effect_resolver / ui_controller 简化；测试走真实 request_* 玩家路径，新增 battle_request_cases 内存用例。
- `7ba14b30` 黄金基线按新版规则更新为 5 回合；`run_gate.ps1 -Golden compare` = pass=238 fail=0；error_probe 4/4；action_consistency steps=8 PASS；check_data errors=0；check_norms 23/0。
- `78cbf84f` / `9e0261bf`：开发资料（提示词 / 技能 / 经验 / 工具）并入公开仓库（D-014）；12 月功能更新与素材合并收进 git。
- 规则决策：D-015～D-020（准备揭速、整批预留扣费、组牌按卡种、敌人禁用免骰、杀意自伤、击杀认实际命中）。

## 阻塞

- 无。

## 下一步（P0）

1. 扩门禁覆盖：多敌人、DEFEAT、牌组耗尽、被动、同归于尽、存档失败、延迟时点。
2. 用 `card-game-driver` 跑窗口实机主流程并留证。
3. CI / pre-push：串起 run_gate.ps1、action_consistency、check_data、check_norms。
（P1：拆长文件 ui_controller / battle_controller / effect_resolver；P2 只整理待确认清单。）
