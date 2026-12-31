# 战斗回合阶段操作顺序陷阱

## 问题

在 `TURN_PREPARE` 阶段直接调用 `dice N` 选骰子和 `play "卡名"` 装载卡牌**不会生效**。`state` 命令显示 `battle_state: "TURN_PREPARE"`，但 `dice` 仍为 `[null, null]`，卡牌未装载。

## 根因

`battle_controller.gd` 的 `_on_ui_card_clicked` 检查 `state_machine.is_player_select()`，仅在 `PLAYER_SELECT` 状态下才调用 `load_card_to_dice`。`TURN_PREPARE` 阶段直接 return，卡牌点击被忽略。

## 正确操作顺序

```
TURN_PREPARE
  → click "回合准备"按钮
  → 状态变为 PLAYER_SELECT
  → dice 0（选骰子0）
  → play "斩击"（装载卡牌到骰子0）
  → dice 1（选骰子1）
  → play "攻守兼备"（装载卡牌到骰子1）
  → click "回合开始"按钮（原"回合准备"按钮文字变化）
  → 状态变为 RESOLVING（结算动画播放）
  → 回到 TURN_PREPARE（下一回合）或 MapScreen（战斗结束）
```

## state 命令字段含义

- `battle_state`: `"TURN_PREPARE"` / `"PLAYER_SELECT"` / `"RESOLVING"`
- `dice`: `[null, null]` = 未装载卡牌（**不是**骰子点数）；`[{"name": "斩击"}, null]` = 骰子0已装载斩击
- `active_dice`: `-1` = 无选中骰子；`0` = 骰子0已选中待装载
- 按钮文字变化：`"回合准备"` → 进入 PLAYER_SELECT 后变为 `"回合开始"`

## 验证方法

用 `game_cli.py state` 确认 `battle_state` 为 `PLAYER_SELECT` 后再执行 `dice` + `play` 操作。若在 `TURN_PREPARE` 阶段操作，`state` 的 `dice` 字段不会变化，日志无报错（静默忽略）。
