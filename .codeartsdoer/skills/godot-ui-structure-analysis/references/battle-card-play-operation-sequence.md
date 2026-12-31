# 战斗出牌操作序列与结算行为

## 出牌完整操作序列（PLAYER_SELECT 状态下）

每张攻击卡的完整打出流程：

1. `dice <slot_index>` — 选择玩家骰子槽位（active_dice 设为该槽）
2. `play "<卡牌名>"` — 将卡牌装载到 active_dice 槽位（dice[slot] 填入卡牌名）
3. 攻击卡/skill伤害卡需选目标：`enemy_dice <enemy_index> <slot_index>` — 将该槽位指向敌人骰子槽
4. 重复以上步骤装载更多卡牌
5. `click "回合开始"` — 结算所有已装载卡牌

**关键点**：
- `dice N` 是选槽位，不是掷骰子。dice 数组中 null 表示空槽，装载后显示卡牌名
- `play` 会将卡牌装载到当前 active_dice 槽位，装载后 active_dice 变为 -1，需再次 `dice N` 选下一个槽
- skill 类型卡牌如果有伤害（如攻守兼备 10伤害+10护甲），play 后 awaiting_dice_target 会设为该槽位，也需要选目标
- 纯防御 skill（如铁壁、格挡）不需要选目标

## enemy_dice slot_index 范围

`enemy_dice <enemy_index> <slot_index>` 中 slot_index 是敌人的骰子槽位索引，从 0 开始。

- 当前敌人 slots=1（临时调试值），所以 slot_index 只能是 0
- slot_index=1 会报错 "slot_index 1 out of range"
- 未来敌人 slots 可能按类型差异化（见 memory: slots字段设计意图）

## 多张攻击卡指向同一敌人同一 slot 的结算行为

**观察到的行为**：两张攻击卡（重斩14 + 斩击5 = 19）都指向 enemy 0 slot 0，结算后敌人 HP 15→1，只扣了 14（重斩伤害），斩击 5 伤害未生效。

**可能原因**：
- 同一敌人 slot 只结算一次伤害（设计或 bug）
- 后装载的卡覆盖了先装载的卡的目标引用，但伤害只结算了先装载的卡
- dice_targets 两个槽位都显示 `{enemy_index: 0, slot_index: 0}`，但实际只结算了一张

**测试影响**：
- 不要将多张攻击卡指向同一敌人同一 slot，会浪费卡牌
- 每张攻击卡应指向不同 slot（但当前 slots=1 只有一个 slot，所以每回合只能对同一敌人造成一次攻击伤害）
- 如需多张攻击卡都生效，可能需要敌人有多个 slots（未来设计）

## 卡牌 cost 与骰子槽关系

- 卡牌 cost = 需要的骰子槽位数
- 烈斩 cost=3 需要 3 个骰子槽，当前只有 2 个槽位无法打出
- 攻守兼备 cost=2 需要 2 个骰子槽，正好可以打出
- 重斩 cost=1 需要 1 个骰子槽
- 斩击/格挡 cost=0 不需要骰子槽（但实测仍需 dice+play 装载流程）

## 完整回合操作流程示例

```
# TURN_PREPARE 阶段
click "回合准备"        # 进入 PLAYER_SELECT
wait 1.0

# PLAYER_SELECT 阶段 - 装载卡牌
dice 0                  # 选槽位 0
play "重斩"             # 装载重斩到槽 0
enemy_dice 0 0          # 选敌人 0 的 slot 0 作为目标

dice 1                  # 选槽位 1
play "斩击"             # 装载斩击到槽 1
enemy_dice 0 0          # 选敌人 0 的 slot 0（注意：可能只结算一次！）

# 结算
click "回合开始"
wait 3.0
state                   # 查看结算结果
```

## state 命令关键字段

- `dice`: 数组，每个槽位装载的卡牌（null=空槽，{name: "卡名"}=已装载）
- `dice_targets`: 数组，每个槽位的目标（null=未选，{enemy_index, is_player, slot_index}=已选）
- `active_dice`: 当前激活的槽位 index（-1=无激活）
- `awaiting_dice_target`: 等待选目标的槽位 index（-1=无需选目标）
- `battle_state`: TURN_PREPARE / PLAYER_SELECT
- `hand`: 当前手牌列表
- `enemies`: 敌人列表（含 hp/hp_max/is_dead/buffs）
- `player`: 玩家状态（含 hp/energy/buffs）
