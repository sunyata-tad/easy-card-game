---
id: 2026-11-03-symmetric-hook-trigger-asymmetry-on-blocked
title: 对称战斗单位的钩子触发不对称——玩家侧触发 HOOK_ON_BLOCKED 而敌人侧缺 trigger 是涌现式隐患
category: coding-pattern
nature: pitfall
created_at: 2026-11-03T16:15:12
updated_at: 2026-11-03T16:59:53
tags: [godot, hook-chain, emergent, symmetry, player-enemy-asymmetry, block-hook, take-damage]
keywords: [godot, hook-chain, HOOK_ON_BLOCKED, trigger-asymmetry, player-enemy-symmetric, take-damage, block-resolve, emergent-implementation, 钩子未触发, 不对称, 玩家敌人对称, 涌现式隐患, 格挡钩子, 补齐触发]
problem_patterns: [symmetric-unit-hook-trigger-only-one-side, player-has-hook-trigger-enemy-missing, emergent-break-when-new-effect-expects-symmetric-trigger]
source_sessions: [ses_e602ca596ffe2yZTyVLSBNrlEg, ses_e602c5f0affe0vKrasIiDbQ2dx]
project: card
severity: medium
quality_score: 84
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-16-buff-hook-registration-and-on-hit-trigger-gap
  - 2026-10-30-hook-registered-but-never-triggered-dead-code
  - 2026-10-16-effect-system-three-layer-hook-chain-architecture
  - 2026-11-03-guard-return-before-emit-silent-signal
  - 2026-11-02-emergent-hook-refactor-five-patterns-hardcode-to-hook
---

# 对称战斗单位的钩子触发不对称——玩家侧触发 HOOK_ON_BLOCKED 而敌人侧缺 trigger 是涌现式隐患

## Scenario

回合制/卡牌战斗游戏中，玩家和敌人通常有对称的战斗行为：都会 `take_damage`、都会格挡、都会受击。钩子链路（hook chain）设计上应为这些对称行为提供扩展点，如 `HOOK_ON_BLOCKED`（格挡反应注入点）。实现时容易在玩家侧 `take_damage` 的格挡分支补了 `hook_chain.trigger(HOOK_ON_BLOCKED, ...)`，但**敌人侧 `take_damage` 的同构格挡分支遗漏了 trigger**——形成不对称。

这种不对称在当前没有格挡反应效果时**完全无表现**（钩子注册了但无回调，trigger 与不 trigger 都没区别）。但一旦未来新增格挡反应效果（如"格挡时反击""格挡时获得能量"），效果注册到 `HOOK_ON_BLOCKED` 后只在玩家侧触发，敌人侧静默——涌现式连锁在敌人侧断裂，且很难排查（效果代码正确、注册正确，只是敌人侧缺 trigger）。

典型触发条件：审计或新增格挡反应效果时，发现玩家侧和敌人侧的 `take_damage` 格挡分支钩子触发不对称；或新增效果后测试发现"玩家格挡触发但敌人格挡不触发"。

## Key Signals

1. **grep 钩子 trigger 只在一侧**：`grep "HOOK_ON_BLOCKED"` 的 trigger 调用只在 `player_manager.gd` 不在 `enemy_unit.gd`（或反之）。
2. **玩家与敌人 take_damage 同构但钩子触发不一致**：两侧都有 `if block >= actual_damage: ... return 0` 分支，但只有一侧分支内有 `hook_chain.trigger(...)`。
3. **新增格挡反应效果后单侧静默**：效果注册到 `HOOK_ON_BLOCKED`，玩家格挡时触发，敌人格挡时不触发——且效果代码/注册都正确。
4. **钩子已定义且有注释说明用途**：`HOOK_ON_BLOCKED` 在 hook_registry 中定义，注释"供格挡反应效果注入"，但触发点不对称。
5. **当前无回调注册所以无表现**：`grep "register.*HOOK_ON_BLOCKED"` 无结果——当前没有格挡反应效果，所以不对称不暴露。

**误导线索**：会以为"敌人不需要格挡反应"或"敌人侧格挡逻辑不同"——实际敌人侧 `take_damage` 与玩家侧同构，只是漏了 trigger 一行。

## Essence

**涌现式实现的核心要求**：对称的战斗单位（玩家/敌人/友方）共用同类行为（take_damage/gain_block/heal）时，钩子触发点必须对称。遗漏一侧的 trigger 是**涌现式隐患**——今天没有注册回调所以看不出，明天新增效果时效果只在有 trigger 的一侧生效，另一侧静默。

这与 AGENTS.md 涌现式实现原则直接相关："效果必须走完整钩子链路"、"新增效果时必须检查它与所有现存效果能否正确连锁"。不对称的 trigger 就是链路在一侧断裂。

**为什么容易遗漏**：
- 玩家侧和敌人侧是不同类（`PlayerManager` vs `EnemyUnit`），代码不共享，trigger 需各写一遍。
- 格挡逻辑先在玩家侧实现（玩家是主角，先做玩家手感），做好后复制到敌人侧时漏了 trigger 行。
- 当前无回调注册，`hook_chain.trigger` 调了也是 no-op，不报错不警告，静默遗漏。

**解决方法**：审计对称行为的钩子触发对称性；补齐遗漏侧的 trigger；未来新增对称行为时同步加 trigger。

## Approach

### 1. 审计对称钩子触发

```
1. 列出所有战斗钩子（HOOK_ON_BLOCKED, HOOK_ON_DAMAGE_TAKEN, HOOK_ON_BEFORE_DEATH, ...）
2. 对每个钩子，grep trigger 调用位置
3. 确认每个对称战斗单位类（PlayerManager, EnemyUnit, 友方类）的同类方法内是否都有 trigger
4. 若某类缺失 → 不对称 → 补齐
```

### 2. 补齐遗漏的 trigger

```gdscript
# ❌ 敌人侧 take_damage 格挡分支缺 HOOK_ON_BLOCKED trigger
# scripts/systems/enemy_unit.gd
func take_damage(amount):
    # ...
    if not ignore_target_block and block > 0:
        if block >= actual_damage:
            block -= actual_damage
            block_changed.emit(block)
            return 0                    # ← 缺 hook_chain.trigger(HOOK_ON_BLOCKED, ...)
        else:
            actual_damage -= block
            block = 0
            block_changed.emit(block)   # ← 部分破盾也缺 trigger

# ✅ 补齐 trigger，与玩家侧对称
func take_damage(amount):
    # ...
    if not ignore_target_block and block > 0:
        if block >= actual_damage:
            var blocked = actual_damage
            block -= actual_damage
            block_changed.emit(block)
            hook_chain.trigger(HookRegistry.HOOK_ON_BLOCKED, blocked, {})  # 补齐
            return 0
        else:
            var blocked = block
            actual_damage -= block
            block = 0
            block_changed.emit(block)
            hook_chain.trigger(HookRegistry.HOOK_ON_BLOCKED, blocked, {})  # 部分破盾也触发
```

### 3. 全格挡与部分破盾的 trigger 语义

- **全格挡**（`block >= actual_damage`）：盾完全抵消伤害，trigger 传入被格挡值。
- **部分破盾**（`block < actual_damage`）：盾抵消部分伤害后破碎，trigger 传入盾抵消的部分（`blocked = block` 原值）。
- 两种情况都应 trigger——未来"格挡反击""格挡获能"等效果在部分破盾时也应触发。

### 4. 静态检查清单

```
对每个战斗钩子 HOOK_X：
1. grep "trigger.*HOOK_X" → 列出所有触发点
2. 确认每个对称战斗单位类的同类方法内都有触发
3. 若某类缺失 → 标记为不对称风险
4. 确认 trigger 的参数语义一致（传入值/上下文字典结构）
```

### 5. 预留钩子的两侧触发验证

对"已定义但无 register"的预留钩子：

```
1. 确认钩子注释声明的触发条件（如"全格挡时"）
2. 在两侧对称方法中找到该条件分支（如 if block >= actual_damage）
3. 确认两侧该分支内都有 trigger 调用
4. 若仅一侧有 → 标记为不对称缺口，未来加 register 时一侧会静默不生效
```

### 6. 新增反应效果时的两侧验证

新增依赖某钩子的效果后：

```
1. 在一侧施加触发条件（如玩家全格挡）→ 确认效果生效
2. 在另一侧施加触发条件（如敌人全格挡）→ 确认效果生效
3. 若一侧生效另一侧不生效 → 检查 trigger 是否两侧都有
```

## Faster Next Time

- **实现对称行为时同步加 trigger**：玩家侧 take_damage 加了 HOOK_ON_BLOCKED trigger，敌人侧 take_damage 同构分支也必须加——不要"先做玩家侧，敌人侧以后再说"。
- **grep 钩子 trigger 检查对称性**：`grep "trigger.*HOOK_" scripts/systems/` 列出所有触发点，确认玩家/敌人/友方对称。
- **当前无回调 ≠ 不需要 trigger**：钩子无回调注册时 trigger 是 no-op，但不代表可以省略——trigger 是为未来效果预留的注入点，省了就是涌现式断裂。
- **复制格挡逻辑时连 trigger 一起复制**：从玩家侧复制 take_damage 到敌人侧时，逐行对照，确保 trigger 行也复制了。
- **审计时按"钩子 × 单位类"矩阵检查**：行是钩子，列是战斗单位类，每个格子确认是否有 trigger——空格就是不对称点。
- **与 `2026-10-30-hook-registered-but-never-triggered-dead-code` 的区别**：那条讲"钩子注册了回调但无触发点"（死代码），本条讲"触发点只在一侧对称单位上"（不对称）——两者都是钩子链路断裂，但断裂位置不同。
- **对称类优先共享基类或提取公共方法**：若 `PlayerManager.take_damage` 与 `EnemyUnit.take_damage` 能共享格挡结算逻辑（提取到公共函数或基类），trigger 不对称问题从结构上消除——优于在各侧分别补 trigger。

## Applicability Boundaries

**适用**：
- 战斗系统有对称单位（玩家/敌人/友方）共用同类行为（take_damage/gain_block/heal）。
- 行为内有钩子扩展点（HOOK_ON_X），需确认触发对称性。
- 新增格挡反应/受击反应/死亡反应等效果时，需确认效果在所有对称单位上都触发。

**不适用**：
- 玩家与敌人行为本质不同（如玩家有卡牌系统敌人没有）——非对称行为无需对称 trigger。
- 钩子设计上只属于一侧（如 HOOK_ON_PLAYER_TURN_START 只在玩家回合触发）——本就不应对称。
- 单一战斗单位类（无玩家/敌人区分）——无对称性问题。

**重新评估条件**：

- 若对称类重构为共享基类/公共方法 → 不对称问题消除，此经验转为"已修复"记录。
- 若确认某钩子语义仅一侧适用 → 不对称是设计意图，应补注释说明而非补 trigger。

**边界**：
- 补齐 trigger 后，若当前无回调注册则行为不变（trigger 是 no-op）——补齐是为未来效果预留，不改变当前行为。
- trigger 的参数语义必须对称：玩家侧 `trigger(HOOK_ON_BLOCKED, blocked, {})` 和敌人侧应传同结构参数，否则未来回调在不同侧拿到不同数据。
- 部分破盾的 trigger 传入"盾抵消的部分"而非"溢出伤害"——语义是"格挡了多少"不是"扣了多少血"，回调方按此语义处理。

## Evidence or Examples

项目 `card`（Godot 4 卡牌战斗游戏）格挡钩子不对称（2026-11-03）：

- **钩子定义**：`scripts/systems/hook_registry.gd:53` 定义 `HOOK_ON_BLOCKED`，注释"供格挡反应效果注入"。
- **玩家侧有 trigger**：`scripts/systems/player_manager.gd:72` 全格挡分支内 `hook_chain.trigger(HookRegistry.HOOK_ON_BLOCKED, blocked, {})`。
- **敌人侧缺 trigger**：`scripts/systems/enemy_unit.gd:68-76` 全格挡分支 `if block >= actual_damage: block -= actual_damage; block_changed.emit(block); return 0`——**无 `hook_chain.trigger(HOOK_ON_BLOCKED, ...)`**。部分破盾分支（第 73-76 行）也缺。
- **当前无表现**：`grep "register.*HOOK_ON_BLOCKED"` 无结果——当前无格挡反应效果注册，所以玩家侧 trigger 是 no-op，不对称不暴露。
- **修复**：敌人侧 `take_damage` 全格挡和部分破盾分支都补 `hook_chain.trigger(HookRegistry.HOOK_ON_BLOCKED, blocked, {})`，与玩家侧对称。补齐后当前行为不变（无回调），但未来加"格挡反击""格挡获能"等效果时敌人侧也能正确触发。
- **涌现式原则**：AGENTS.md 要求"效果必须走完整钩子链路""新增效果时必须检查它与所有现存效果能否正确连锁"。不对称 trigger 就是链路在敌人侧断裂——今天无效果所以看不出，明天加效果时敌人侧连锁失败。
- **关联经验**：`2026-11-03-guard-return-before-emit-silent-signal` 讲的是全格挡时 `damaged` 信号不 emit（设计静默），本条讲的是 `HOOK_ON_BLOCKED` 钩子 trigger 不对称（涌现式隐患）——两者都涉及格挡分支的信号/钩子 emit，但性质不同。