---
id: 2026-10-30-state-restore-default-value-mismatch-init
title: 状态恢复的默认值必须与初始化默认值一致——两处独立维护必漂移
category: coding-pattern
nature: pitfall
created_at: 2026-10-30T17:32:24
updated_at: 2026-10-30T18:07:26
tags: [default-value, state-restore, dry-violation, initialization, gdscript]
keywords: [apply_game_data, initialize_new_run, default-value-drift, max_hp, fallback-mismatch, restore-default, init-default, two-source-of-truth, deserialization, save-load, gdscript]
problem_patterns: [restore-fallback-default-differs-from-init-default, default-value-duplicated-across-init-and-restore]
source_sessions: [ses_e74337a64fferR1xOP1dyFyBps]
project: card
severity: medium
quality_score: 82
hit_count: 1
last_hit_at: 2026-11-02T19:55:22
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-30-state-restore-signal-emit-completeness
  - 2026-10-30-database-autoload-singleton-reuse
---

# 状态恢复的默认值必须与初始化默认值一致——两处独立维护必漂移

## Scenario

游戏通常有两套"默认值来源"：
1. **初始化默认值**：`initialize_new_run()` 中 `player_max_hp = 50`（新建存档的起始值）。
2. **恢复默认值**：`apply_game_data()` 中 `player_max_hp = saved.get("max_hp", 80)`（读档失败/字段缺失时的回退值）。

这两处默认值由不同时间、不同人、不同理由各自维护，极易漂移。漂移后果：读档失败回退到的状态与新建 run 的起始状态矛盾——玩家"读档失败"后获得 80 HP，而"新建游戏"只有 50 HP，回退反而比新开局更强，破坏游戏平衡与用户预期。

典型触发条件：
- 有存档/读档功能，恢复代码对每个字段用 `dict.get(key, fallback)` 提供默认值。
- 初始化代码独立硬编码同一字段的起始值。
- 两处默认值未通过共享常量或统一函数关联。

## Key Signals

1. **同字段两处不同默认值**：`initialize_new_run()` 写 `player_max_hp = 50`，`apply_game_data()` 写 `saved.get("max_hp", 80)`——同一字段两个魔法数字。
2. **读档失败后状态异常**：存档损坏/字段缺失时，回退状态与新建 run 不一致（HP/金币/属性等偏高或偏低）。
3. **grep 同字段多处赋值**：`grep "player_max_hp =" scripts/` 命中初始化和恢复两处，数值不同。
4. **无共享常量**：默认值以字面量散布，而非 `const DEFAULT_MAX_HP := 50` 被两处引用。

## Essence

**DRY 违反**：同一"默认值"概念有两个 source of truth（初始化 + 恢复），无机制保证一致。GDScript 无编译期常量折叠检查，两处写不同数字不报错。漂移是必然的——因为维护者改初始化默认值时不会想到去检查恢复默认值，反之亦然。

**语言机制**：GDScript `Dictionary.get(key, default)` 的 `default` 参数是调用点字面量，与类常量/其他方法的赋值无任何关联约束。两处写 `50` 和 `80` 完全合法，编译通过，运行时静默产生不一致行为。

**反例 vs 正例**：
```gdscript
# 反例：两处独立硬编码默认值，必然漂移
func initialize_new_run():
    player_max_hp = 50          # 初始化默认值

func apply_game_data(saved: Dictionary):
    player_max_hp = saved.get("max_hp", 80)  # 恢复默认值，与上面不一致

# 正例：共享常量作为唯一 source of truth
const DEFAULT_MAX_HP := 50

func initialize_new_run():
    player_max_hp = DEFAULT_MAX_HP

func apply_game_data(saved: Dictionary):
    player_max_hp = saved.get("max_hp", DEFAULT_MAX_HP)
```

## Approach

1. **审计默认值散布**：`grep "player_max_hp\|player_strength\|gold =" scripts/` 找出同一字段在初始化和恢复两处的赋值。
2. **提取共享常量**：将每个字段的默认值提取为 `const DEFAULT_<FIELD> := <value>`，放在数据层类顶部。
3. **两处引用常量**：`initialize_new_run()` 和 `apply_game_data()` 都引用 `DEFAULT_<FIELD>`，消除字面量。
4. **验证**：确认两处赋值引用同一常量；临时让恢复走"字段缺失"分支，确认回退值与新建 run 一致。
5. **代码审查清单**：新增规则"任何字段默认值不得以字面量出现在两处以上，必须提取为常量"。

## Faster Next Time

- **grep 魔法数字对**：`grep -n "player_max_hp =" scripts/` 若命中多处且数值不同，即为漂移——30 秒定位。
- **审查恢复方法时必查默认值**：任何 `dict.get(key, <literal>)` 中的字面量，都应追问"这个默认值和初始化默认值一致吗"。
- **常量提取信号**：同一数值在 2+ 处以字面量出现，即应提取为常量——不限于默认值场景。
- **读档失败测试**：构造一个字段缺失/损坏的存档，读档后与 `initialize_new_run()` 的状态逐一比对，任何不一致即漂移。

## Applicability Boundaries

- **适用**：同一字段在初始化和恢复两处有默认值，且语义上应一致（"读档失败回退"应等价于"新建开局"）。
- **不适用**：恢复默认值**有意**不同于初始化默认值（如读档失败时给玩家补偿性更高 HP 作为"抱歉礼物"——罕见但存在）；字段在两处本就应有不同值（如初始化等级=1，但读档失败回退等级=存档上次等级）。
- **重新评估条件**：若产品需求明确"读档失败回退 ≠ 新建开局"（如回退到某个检查点状态），则两处默认值有意不同，应加注释说明理由而非强行统一。

## Evidence or Examples

本项目（Godot 卡牌游戏 `card`）的审查实例（本次会话 `ses_e74337a64fferR1xOP1dyFyBps`，未修复，仅定位）：

- **初始化默认值**：`scripts/game_data.gd` 的 `initialize_new_run()` 中 `player_max_hp = 50`。
- **恢复默认值**：`scripts/save_manager.gd` 的 `apply_game_data()` 中 `player_max_hp = saved.get("max_hp", 80)`（约 L167）。
- **漂移**：新建 run 起始 50 HP，读档失败回退 80 HP——回退比新开局多 30 HP。
- **根因**：两处默认值以字面量独立维护，无共享常量约束一致。