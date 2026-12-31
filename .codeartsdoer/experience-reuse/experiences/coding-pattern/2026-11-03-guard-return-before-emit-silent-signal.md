---
id: 2026-11-03-guard-return-before-emit-silent-signal
title: guard return 在信号 emit 之前导致下游静默——全格挡不扣血不飘字的链路断裂
category: coding-pattern
nature: pitfall
created_at: 2026-11-03T13:25:12
updated_at: 2026-11-03T13:31:05
tags: [guard-return, signal-emit-order, silent-no-op, take-damage, full-block, floating-text, debug-misjudgment]
keywords: [guard-return, emit-after-return, silent-signal, take-damage, full-block-no-feedback, damage-number-not-showing, signal-chain-break, early-return-before-emit, block-resolve, debug-misjudgment]
problem_patterns: [early-return-skips-downstream-emit, full-block-silent-no-damage-no-floating-text, debug-misjudgment-why-no-feedback]
source_sessions: [ses_e602c5f0affe0vKrasIiDbQ2dx]
project: card
severity: low
quality_score: 86
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences:
  - 2026-10-06-godot-floating-damage-number-tween-pattern
  - 2026-10-30-state-restore-signal-emit-completeness
  - 2026-10-30-dead-code-unified-entry-bypassed-signal-lost
  - 2026-11-03-symmetric-hook-trigger-asymmetry-on-blocked
---

# guard return 在信号 emit 之前导致下游静默——全格挡不扣血不飘字的链路断裂

## Scenario

战斗系统中 `take_damage(amount)` 方法内部有 guard 分支：当伤害被格挡完全抵消（`block >= amount`）时，扣减 block 后 `return 0` 提前退出。若"受伤通知信号"（如 `enemy_damaged`/`player_damaged`）的 `emit` 写在 return 之后的扣血逻辑中，全格挡时信号**不会触发**——下游的飘字、屏幕震动、受击闪红等反馈全部静默。这是**设计上有意**的（全格挡不该有受伤反馈），但调试时容易误判为"为什么没飘字/没震动"的 bug。

典型触发条件：调试"受击无反馈"问题，或确认全格挡/免疫/miss 等场景的反馈行为时，需要理解 guard return 与信号 emit 的顺序关系。

## Key Signals

出现以下信号说明可能遇到 guard return 静默：

1. 某次受击后无飘字、无屏幕震动、无受击闪红，但 block 值确实扣减了。
2. `take_damage` 方法内有 `if block >= actual_damage: ... return 0` 分支，且 return 在 `damaged.emit()` 之前。
3. 下游反馈（飘字/震动）由 `damaged` 信号驱动（`damaged.connect(_on_damaged)` → `show_damage_number`），而非在 `take_damage` 内直接调用。
4. 调试时怀疑"飘字函数坏了"或"信号没连"，但实际是信号根本没 emit。
5. block 扣减信号（`block_changed`）触发了，但受伤信号（`damaged`）没触发——两个信号 emit 位置不同。

## Essence

**机制**：guard return 提前退出方法时，位于 return 之后的代码（包括信号 emit）不会执行。若"反馈信号"的 emit 在 guard return 之后，guard 命中时反馈链路从源头断裂——这不是 bug 而是控制流的自然结果，但容易与"信号未连接""飘字函数故障"混淆。

**关键区分**：guard return 静默 vs 信号未连接静默——两者现象相同（无反馈），根因不同：

| 根因 | 检测方法 | 修复方向 |
|------|----------|----------|
| guard return 在 emit 之前 | 读 `take_damage` 源码，确认 return 与 emit 的相对位置 | 若需反馈：在 guard 分支内补 emit 或直接调用反馈；若不需反馈：保持现状，记录为设计意图 |
| 信号未连接 | grep `signal.connect`，确认下游已连接 | 补 connect |
| 飘字函数内 guard | 读 `show_damage_number`，确认 `amount <= 0` return | 全格挡时 amount=0，即使信号 emit 了也会被飘字函数 guard 拦截 |

**本项目实际链路**：全格挡时 `take_damage` return 0 在 `damaged.emit` 之前 → 信号不 emit → 下游 `_on_damaged` 不执行 → `show_damage_number` 根本不被调用。即使 `show_damage_number` 内部没有 `amount <= 0` guard，也不会飘字。这是**双重静默**（信号不 emit + 飘字函数 guard），但首要静默源是 guard return。

## Approach

### 1. 确认 guard return 与 emit 的顺序

读 `take_damage` 源码，标注每个 return 与每个 emit 的行号：

```gdscript
func take_damage(amount):
    # ... 钩子链 ...
    if block >= actual_damage:        # 全格挡分支
        block -= actual_damage
        block_changed.emit(block)     # block 信号 emit（在 return 之前）
        return 0                      # ← guard return
    # 破盾溢出分支
    actual_damage -= block
    block = 0
    block_changed.emit(block)
    current_hp = maxi(current_hp - actual_damage, 0)
    damaged.emit(actual_damage)       # ← 受伤信号 emit（在 return 之后）
    return actual_damage
```

若 `damaged.emit` 在全格挡 return 之后 → 全格挡时受伤信号不触发。

### 2. 确认下游反馈由哪个信号驱动

grep 下游反馈函数的触发源：

```
grep "show_damage_number\|flash_player_area\|screen_shake" scripts/battle/
→ 确认它们在 _on_enemy_damaged/_on_player_damaged 回调中
→ grep "enemy_damaged.connect\|player_damaged.connect" 确认信号连接
```

若反馈由 `damaged` 信号驱动，且 `damaged.emit` 在 guard return 之后 → guard 命中时反馈静默。

### 3. 判断是设计意图还是 bug

- **设计意图**（全格挡不该有受伤反馈）：保持现状，在代码注释中说明"全格挡时 intentionally 不 emit damaged"。
- **bug**（全格挡也该有反馈，如"格挡"飘字）：在 guard 分支内补 `damaged.emit(0, "block")` 或直接调用反馈函数。

### 4. 调试"无反馈"问题的排查顺序

```
1. 确认受击是否真的发生（block 是否扣减/hp 是否变化）
2. 读 take_damage，确认走的是哪个分支（全格挡/破盾/无盾）
3. 若全格挡分支 → 确认 damaged.emit 是否在 return 之后 → 是则静默是设计
4. 若破盾分支 → 确认 damaged.emit 是否执行 → grep 信号连接是否正常
5. 若信号 emit 且连接正常 → 检查 show_damage_number 内部 guard（amount <= 0）
```

## Faster Next Time

- **调试"无飘字/无震动"先看 take_damage 分支**：不要先怀疑飘字函数或信号连接，先确认受击走了哪个分支，guard return 是否命中。
- **区分 block_changed 与 damaged 两个信号**：全格挡时 block_changed 会 emit（在 return 之前），damaged 不会（在 return 之后）——若 block 显示更新了但飘字没出，正是此模式。
- **读源码标注 return/emit 行号**：在 take_damage 中标注每个 return 和 emit 的相对位置，一眼看出哪个信号在 guard 之后。
- **若需全格挡也有反馈**：在 guard 分支内补 emit 或直接调用反馈函数，不要把 emit 挪到 return 之前（会破坏"全格挡不扣血"的语义）。
- **代码审查时检查 guard return 后的 emit**：任何 `if condition: ... return` 后面紧跟 `signal.emit` 的结构，都要确认 guard 命中时该信号不触发是否符合设计意图。

## Applicability Boundaries

**适用**：

- 方法内有 guard return 分支，且信号 emit 在 return 之后。
- 下游反馈由信号驱动，guard 命中时反馈静默。
- 调试"无反馈/无飘字/无震动"问题，需区分"设计静默"与"bug 静默"。

**不适用**：

- 信号 emit 在 guard return 之前（guard 命中时信号仍触发，无静默问题）。
- 反馈在 guard 分支内直接调用（不经过信号，无链路断裂）。
- 无 guard return 的方法（不存在此模式）。

**语言/框架无关性**：此模式是控制流通用 pitfall，不限于 GDScript——Python/Java/TS 中 `if x: return` 后的 `event.emit()` 同样会静默。GDScript 的特定之处在于信号 emit 是显式语句（`signal.emit(args)`），容易在代码审查时直接看到位置关系。

## Evidence or Examples

项目 `card`（Godot 4 卡牌战斗游戏）全格挡静默链路（2026-11-03）：

- **敌人侧**：`scripts/systems/enemy_unit.gd:68-76` 全格挡分支 `if block >= actual_damage: block -= actual_damage; block_changed.emit(block); return 0`——`block_changed` emit 在 return 之前（会触发），`enemy_damaged` emit 在 return 之后（第 79 行后，不触发）。
- **玩家侧**：`scripts/systems/player_manager.gd:64-88` 同构，全格挡分支 `return 0`（第 73 行），`player_damaged` emit 在破盾溢出分支（return 之后）。
- **下游反馈由 damaged 信号驱动**：`battle_controller.gd:60` `player_manager.player_damaged.connect(_on_player_damaged)` → `_on_player_damaged`（第 62 行）调 `show_damage_number` + `flash_player_area`；`enemy_system.enemy_damaged.connect(_on_enemy_damaged)`（第 51 行）→ `_on_enemy_damaged`（第 541 行）调 `show_damage_number`。
- **飘字函数双重 guard**：`actor_slot.gd:340` `if amount <= 0: return`——即使 damaged 信号 emit 了 amount=0，飘字函数也会拦截。但首要静默源是 take_damage 的 guard return（信号根本没 emit）。
- **现象**：全格挡时 block 扣减（block_changed 触发，若有 block 显示会更新）但无飘字、无震动、无闪红——设计上有意（全格挡不该有受伤反馈），但调试时易误判。
- **破盾溢出有反馈**：`block < actual_damage` 分支，`actual_damage -= block` 后继续扣血并 `damaged.emit(actual_damage)`（溢出值），飘字显示溢出伤害值。