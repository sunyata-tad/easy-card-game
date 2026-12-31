---
id: 2026-10-30-dead-code-unified-entry-bypassed-signal-lost
title: 死代码若是"统一入口"被绕过——其信号副作用永不触发，比可删除的死代码更危险
category: architecture
nature: pitfall
created_at: 2026-10-30T17:32:24
updated_at: 2026-10-30T17:32:24
tags: [死代码, 统一入口, 信号副作用, 入口绕过, godot]
keywords: [end_battle, dead-code, unified-entry, bypassed, battle_ended, signal-side-effect, never-emitted, entry-point-bypass, dead-code-audit, design-intent, control-flow, godot-signal]
problem_patterns: [unified-entry-method-uncalled-by-design-bypass, signal-only-emitted-in-dead-entry-never-fires, callers-bypass-entry-directly-call-downstream]
source_sessions: [ses_e74337a64fferR1xOP1dyFyBps]
project: card
severity: high
quality_score: 85
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences:
  - 2026-10-30-dead-code-propagation-chain-semantic-failure
  - 2026-10-30-dead-code-removal-hidden-side-effects
  - 2026-10-06-godot-signal-defined-but-unconnected-feedback-gap
  - 2026-10-29-flag-gated-dead-code-identification
---

# 死代码若是"统一入口"被绕过——其信号副作用永不触发，比可删除的死代码更危险

## Scenario

死代码审查通常关注"这个方法没人调用，能否安全删除"。但有一类死代码性质不同：它是**设计上的统一入口**（如 `end_battle(victory)`），本应被所有结束路径调用，在内部发射统一信号（如 `battle_ended.emit(victory)`）再分发到下游（`go_to_reward` / `go_to_game_over`）。若实际代码中各结束路径**绕过该入口**直接调下游方法，则：
1. 入口方法 grep 无调用点，被标记为死代码。
2. 但入口内的 `battle_ended.emit()` 是该信号的**唯一发射点**——入口被绕过 = 信号永不发射。
3. 任何监听 `battle_ended` 的子系统（成就解锁、战斗统计、音频切换、存档触发）全部失效，且无报错。

这比普通死代码更危险：普通死代码不执行、无副作用、可安全删除；而"统一入口被绕过"的死代码**本应执行却未执行**，其副作用（信号发射）的缺失是**静默的**——编译通过、运行不报错，只有对照设计文档或测试子系统才能发现。

与现有死代码经验的区别：
- `2026-10-30-dead-code-propagation-chain-semantic-failure`：标志门控死代码沿**数据字段**传播使字段永远为默认值（数据维度）。
- 本经验：死代码作为**控制流入口**被绕过，使**信号副作用**永不触发（控制流维度）。

典型触发条件：
- 有一个"统一入口"方法（命名如 `end_battle` / `finish_xxx` / `complete_xxx`），内部 emit 信号后调下游。
- grep 该入口方法无调用点（被标记 `[未调用]`）。
- grep 下游方法（`go_to_reward` / `go_to_game_over`）有多个调用点，且调用方未 emit 该信号。

## Key Signals

1. **入口方法标记 `[未调用]` 但内部 emit 了信号**：`end_battle()` 被标死代码，但其函数体首行是 `battle_ended.emit(victory)`——死代码里有信号发射，是危险信号。
2. **下游方法有多个调用点但都不 emit 该信号**：`go_to_reward()` / `go_to_game_over()` 被多处调用，但调用方直接调、未先 emit `battle_ended`。
3. **信号有定义、有 connect、但 grep emit 仅在死代码内**：`grep "battle_ended.emit"` 只命中 `end_battle()` 内一处，而 `end_battle()` 本身无调用点——信号定义了、连了、但永不发射。
4. **监听该信号的子系统静默失效**：成就/统计/音频等监听 `battle_ended` 的模块不报错但不触发——"战斗结束后成就没解锁"类 bug。

## Essence

**核心张力**：死代码有两种——"冗余可删除"与"本应被调用却未被调用"。前者安全，后者危险。区分关键是：**该方法是否承载了别处无法获得的副作用**（如唯一信号发射点、唯一日志记录、唯一统计埋点）。若死代码是某副作用的唯一来源，则它不是"可删除的冗余"，而是"被绕过的契约"——绕过它等于丢失副作用。

**判断规则**：审查死代码时，若该方法满足以下任一条件，**不得直接删除**，必须先恢复调用或迁移副作用：
1. 方法内 emit 了某信号，且该信号无其他 emit 点。
2. 方法内执行了全局副作用（日志、统计、存档、事件通知），且该副作用无其他执行点。
3. 方法命名暗示"统一入口/收口"（`end_*` / `complete_*` / `finish_*` / `finalize_*`），且下游有多个调用路径。

被否决的替代方案：
1. **直接删除死代码入口**：会连同唯一信号发射点一起删除，副作用永久丢失——错误。
2. **在各下游调用点补 emit 信号**：可行但 emit 散布到多处，违背"统一入口"初衷，新增下游路径时又会漏 emit。
3. **恢复入口为唯一调用路径**：所有结束路径改为调 `end_battle()`，由它内部统一 emit + 分发——最佳，恢复设计意图。

## Approach

1. **识别"死代码 + 内部 emit 信号"组合**：`grep "未调用\|unused"` 找死代码标记，逐一检查函数体是否含 `.emit(`。
2. **确认信号唯一性**：对死代码内 emit 的信号，`grep "<signal>.emit"` 全项目——若仅命中该死代码内一处，则该信号唯一发射点在死代码中，危险。
3. **确认下游绕过**：`grep "<下游方法>"` 找实际调用点，确认调用方是否绕过入口直接调下游。
4. **恢复入口调用**：将各下游直接调用改为先调入口方法（`end_battle(victory)`），由入口统一 emit 信号 + 分发到下游。
5. **或迁移副作用**：若入口确应废弃，将其内的信号 emit 迁移到各下游调用点（每处都补 emit），确保副作用不丢。
6. **验证**：`grep "<signal>.emit"` 确认发射点覆盖所有实际执行路径；运行时确认监听子系统能收到信号。
7. **审查清单**：死代码删除前必须检查"是否为某信号/副作用的唯一来源"——是则先迁移副作用再删除。

## Faster Next Time

- **死代码 + emit = 危险**：grep 死代码方法体含 `.emit(` 的，优先审查——这是"统一入口被绕过"的最强信号。
- **信号 emit 唯一性检查**：`grep "<signal>.emit"` 只命中一处且该处在死代码内 = 信号永不发射——30 秒判定。
- **入口命名启发**：`end_*` / `complete_*` / `finish_*` 命名的方法被标死代码，几乎必然是"统一入口被绕过"——这类命名暗示收口职责，不应是死代码。
- **对照设计意图**：若方法名暗示"统一入口"却是死代码，追问"设计上它本应被谁调用"——答案揭示绕过路径。

## Applicability Boundaries

- **适用**：信号驱动架构 + 有"统一入口"设计意图 + 入口被绕过导致信号/副作用丢失。
- **不适用**：死代码内 emit 的信号有其他活跃 emit 点（副作用有备胎，入口废弃无影响）；死代码内无信号/副作用（纯计算返回值无人用，可安全删除）；入口被绕过是**有意重构**且副作用已迁移到新路径（此时入口确为冗余）。
- **重新评估条件**：若重构后新路径已统一 emit 信号（如新流程管理器接管），则旧入口可安全删除——但删除前必须确认新路径 emit 覆盖完整。

## Evidence or Examples

本项目（Godot 卡牌游戏 `card`）的审查实例（本次会话 `ses_e74337a64fferR1xOP1dyFyBps`，未修复，仅定位）：

- **统一入口**：`scripts/game_manager.gd` 的 `end_battle(victory, battle_stats)`（L171），标记 `## [未调用]`，内部应发射 `battle_ended` 信号后分发到 `go_to_reward` / `go_to_game_over`。
- **信号定义**：同文件 `signal battle_ended(victory)`（L44）。
- **绕过证据**：战斗场景结束时直接调 `GameManager.go_to_reward()` / `GameManager.go_to_game_over()`，绕过 `end_battle()`，因此 `battle_ended` 信号永不发射。
- **后果**：任何监听 `battle_ended` 的子系统（成就解锁、战斗统计、音频切换）收不到通知，静默失效。
- **判定依据**：`grep "battle_ended.emit"` 仅命中 `end_battle()` 内（若已实现），而 `end_battle()` 本身 `grep "end_battle("` 无调用点——信号唯一发射点在死代码内。