---
id: 2026-11-02-enemy-ai-extensibility-override-modify-weight-hook
title: 敌人 AI 扩展性设计：override + modify-weight 双类钩子 + 基类继承 + ai_memory 记忆
category: architecture
nature: decision
created_at: 2026-11-02T18:29:57
updated_at: 2026-11-02T18:29:57
tags: [敌人AI, 扩展性, 钩子设计, 加权抽样, 跨回合记忆, 可扩展架构]
keywords: [enemy_ai, override-hook, modify-weight-hook, weighted-sampling, ai_memory, base-class, taunt, force-card, condition-trigger, extensibility, hook-chain]
problem_patterns: [AI扩展靠子类硬编码, 运行时状态无处挂载, 跨回合条件触发无记忆载体, 单一扩展机制粒度不匹配]
source_sessions: [ses_e64679e9fffeDN34ZYl42qH053]
project: card
severity: medium
quality_score: 84
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences: [2026-11-02-enemy-ai-design-direction-deck-driven-symmetric, 2026-10-16-effect-system-three-layer-hook-chain-architecture, 2026-11-02-emergent-hook-refactor-five-patterns-hardcode-to-hook]
---

# 敌人 AI 扩展性设计：override + modify-weight 双类钩子 + 基类继承 + ai_memory 记忆

## Scenario

卡牌游戏的敌人 AI 通用流程确定后（选牌 + 选目标 + 续航检查），需要预留扩展点以支持两类未来需求：

1. **运行时玩家效果影响敌人决策**：如嘲讽（某骰子更容易被攻击）、恐惧驱散（某骰子更难被选）——这是玩家施加的状态，不是敌人特性，不应写进敌人 AI 代码。
2. **敌人自身跨回合条件触发**：如"满足特定条件后，下一回合使用特定卡牌"——需要敌人有记忆载体，且条件判断与 AI 决策职责分离。

如果扩展只靠子类继承重写，每个小调整都要新建子类，粒度太粗；如果只靠钩子没有基类，完全不同的决策范式（如 Boss 多阶段 AI）难以表达。需要两层机制并存。

## Key Signals

出现以下任一信号，说明敌人 AI 扩展性设计需要 override + modify-weight 双类钩子：

1. **运行时状态想影响敌人决策，但无处挂载**——嘲讽是玩家施加的 buff，不该写进敌人 AI，但敌人选目标时要"更容易"选到嘲讽骰子。
2. **跨回合条件触发需要"记忆"**——"下回合必出 X"需要在本回合结算时记录、下回合选牌时读取，敌人没有记忆字段就无法实现。
3. **通用流程的某一步需要"倾向性调整"而非"完全覆盖"**——如"偏向出防御牌"是权重调整，不是"必须出防御牌"的强制覆盖。
4. **特殊敌人需要完全不同的决策流程**——如 Boss 多阶段 AI，不是某一步调整而是整体范式不同，钩子不够，需要基类重写。

## Essence

核心张力是**扩展粒度 vs 扩展机制**：不同扩展需求粒度不同（单步调整 vs 整流程替换），单一机制无法覆盖。解法是两层并存：

| 粒度 | 机制 | 适用场景 |
|------|------|----------|
| 粗粒度（整流程不同） | `EnemyAI` 基类 + 子类重写 `decide_plays` | Boss 多阶段 AI、完全不同的决策范式 |
| 细粒度（单步调整） | HookChain 钩子（override + modify-weight 两类） | 嘲讽、强制出牌、条件触发、倾向性调整 |

**双类钩子是关键设计**——通用流程每一步都留两个钩子点：

- **override 类**（强制覆盖）：钩子返回非 null 则采用其结果，跳过通用逻辑。用于"必须出 X""必须打 Y"。
- **modify-weight 类**（加权调整）：钩子返回权重修正，通用逻辑做加权抽样。用于"更容易打 Y""偏向出 X"。

无钩子时通用逻辑退化（均匀分布/随机选牌），有钩子时按权重调整。这和现有 HookChain 机制统一，不引入新机制。

## Approach

### 通用出牌流程的扩展点

| 步骤 | 钩子 | 类型 | 用途 |
|------|------|------|------|
| 续航检查（能否出牌） | `modify_can_play` | override | 眩晕/沉默/冻结等禁出牌效果 |
| 选牌 | `override_pick_card` | override | "下回合必出 X"计划、Boss 阶段强制牌 |
| 选牌 | `modify_card_weight` | modify | 牌组优先级、低血优先防御倾向 |
| 选目标骰子 | `override_target_dice` | override | 强制集火某骰子 |
| 选目标骰子 | `modify_target_dice_weight` | modify | 嘲讽吸引、恐惧驱散 |
| 出牌后 | `on_enemy_played` | 事件 | 记录"已出某牌"供条件触发、触发玩家反应 |

### 预留字段

**敌人记忆字段**（跨回合持久，回合内有效）：
```
ai_memory: Dictionary   # 通用 AI 记忆，钩子可读写
  # 例：{"force_card_next_turn": "烈斩", "aggression_boost_turns": 2}
```
- 通用 AI 在 `decide_plays` 开始时读，结束时清过期项
- 钩子（卡牌效果/buff 触发）写入
- 通用 AI 只负责"查记忆→有计划则执行→无则随机"，**不负责判断条件**

**敌人数据（JSON）扩展**：
```
ai_class: ""    # 空=通用 EnemyAI；填路径=特殊敌人子类
# 不再有 ai_type（aggressive/defensive/balanced 全删除）
```

### 两个例子的挂法

**例子 1：嘲讽（某骰子更容易受攻击）**

嘲讽是玩家施加的运行时状态（buff 在玩家骰子上），作为 `modify_target_dice_weight` 钩子：
```
玩家骰子槽位上有嘲讽 buff → 钩子提高该槽位权重（如 ×3）
通用 AI _pick_target_dice 走加权抽样：
  无嘲讽 → 退化为全局取模均匀分布
  有嘲讽 → 嘲讽骰子被选中概率显著提高，但仍非100%（保留"绕过嘲讽"的小概率，避免绝对化）
```
关键：嘲讽作为规则修改层的钩子注册，敌人 AI 代码不需要知道"嘲讽"概念。新挂嘲讽只需写钩子注册代码，不改 AI。

**例子 2：满足条件后下回合用特定牌**

两步，AI 和效果引擎职责分离：
1. **条件触发**（本回合结算时）：某卡牌效果/buff 检查条件，满足则向敌人 `ai_memory` 写入 `{"force_card_next_turn": card_id}`。这是 `on_condition_met` 钩子，由效果引擎在结算时触发。
2. **下回合选牌**：通用 AI `_pick_card` 开始时先查 `override_pick_card` 钩子（读 `ai_memory.force_card_next_turn`），有则返回该牌并清记忆，无则走通用随机。

关键：条件判断在效果引擎里，通过钩子写记忆；AI 只读记忆执行。职责分离。

### 备选方案对比

| 方案 | 扩展粒度 | 职责分离 | 否决/采纳理由 |
|------|----------|----------|--------------|
| override + modify-weight 双类钩子 + 基类继承 + ai_memory | 两层并存（粗+细） | 好 | **采纳**：覆盖所有粒度，复用现有 HookChain |
| 纯子类继承重写 | 仅粗粒度 | 差 | 否决：每个小调整都要新建子类，嘲讽类运行时效果无法表达 |
| 纯钩子无基类 | 仅细粒度 | 好 | 否决：Boss 多阶段等完全不同范式难以表达 |
| 硬编码特殊敌人分支 | 无扩展性 | 差 | 否决：违反开闭原则，每加一个特殊敌人改一次核心 |

## Faster Next Time

- 设计 AI 扩展点时，对每一步问两个问题："这个调整是强制的还是倾向性的？"——强制用 override 钩子，倾向性用 modify-weight 钩子。两类都留。
- 运行时效果（嘲讽/恐惧）作为钩子注册到规则修改层，**不写进 AI 代码**——AI 不需要知道这些概念，新效果只需写钩子注册代码。
- 跨回合条件触发的实现模式：效果引擎判断条件 + 写 `ai_memory` → 下回合 AI 读 `ai_memory` + 执行 + 清记忆。条件判断和决策执行职责分离。
- 加权抽样退化设计：无钩子时退化为均匀分布/随机，有钩子时按权重——这保证通用逻辑在有/无扩展时都正确。
- 识别"需要基类重写"的信号：特殊敌人的决策流程整体不同（如多阶段），而非某一步调整——此时钩子不够，用子类重写 `decide_plays`。

## Applicability Boundaries

- **适用**：敌人 AI 有明确通用流程且需支持多种扩展（运行时效果 + 跨回合条件 + 特殊敌人范式）；项目已有 HookChain 机制可复用。
- **不适用**：敌人 AI 极简单且无扩展需求（双类钩子引入过度复杂）；无 HookChain 基础设施的项目（需先建钩子链机制）。
- **重新评估触发条件**：
  - 钩子数量超过 20 且多数只有单个回调 → 责任链排序开销可能不值得，可考虑退化为直接调用。
  - 特殊敌人子类数量超过通用敌人 → 说明通用流程抽象不当，应重新提炼通用流程。
  - 嘲讽等运行时效果需要"绝对吸引"（100% 命中）而非"加权倾向" → modify-weight 退化为 override，须重新设计钩子语义。

## Evidence or Examples

本项目（card，Godot/GDScript 卡牌游戏）的设计讨论证据：

- **现有 HookChain 基础设施**（可复用，不引入新机制）：
  - `scripts/effects/hook_chain.gd` — `register()` / `trigger()` / `unregister()`
  - `scripts/effects/hook_registry.gd` — 钩子常量 + `_HOOK_DOCS`
  - 相关经验：`2026-10-16-effect-system-three-layer-hook-chain-architecture`（三层架构：数据定义 → 字典注册解析器 → 责任链钩子）
- **现有 EnemyAI 全是 static func**（`scripts/battle/enemy_ai.gd`），无法继承重写——需改成实例方法 + 继承才能支持子类扩展。
- **现有 EnemyUnit 可能无 ai_memory 字段**——需确认并添加，作为钩子读写的跨回合记忆载体。
- **用户提出的扩展场景**："某一个角色具有嘲讽（该某一个骰子更容易受到攻击）""满足特定条件后，下一回合使用特定卡牌"——分别对应 modify-weight 钩子和 override 钩子 + ai_memory。
- **对称性注意**：嘲讽在敌人侧是"加权选目标"，在玩家侧应是"选目标时的约束/提示"（玩家手动选，嘲讽体现为高亮或限制）。钩子机制统一注册，但两侧消费方式不同——敌人侧先留好 `modify_target_dice_weight` 钩子点，玩家侧待做时再展开。