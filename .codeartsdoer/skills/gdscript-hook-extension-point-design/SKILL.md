---
name: gdscript-hook-extension-point-design
description: 在 GDScript 通用流程中预留 override + modify-weight 双类钩子扩展点的设计模式，用于"默认行为 + 可被效果/buff/遗物修改"的决策流程（敌人 AI、目标选择、结算修正等）。含基类+静态工厂可扩展结构、加权抽样退化实现、跨回合 ai_memory 记忆字段。
---

# GDScript 钩子扩展点设计

## 何时应用

当通用流程需要支持"默认行为 + 可被效果/buff/遗物/特殊子类修改"的决策点时，在每个决策步骤预留钩子扩展点。典型场景：敌人 AI 出牌决策、目标选择、结算流程修正、规则参数调整。

不适用于：一次性硬编码逻辑、无扩展需求的内部实现细节。

## 核心模式：override + modify-weight 双类钩子

每个决策步骤预留**两类**钩子，挂在执行方的 `hook_chain` 上：

### override 类（强制覆盖）
- 钩子返回非 null → 采用其结果，**跳过通用逻辑**
- 钩子返回 null → 交还通用逻辑
- 用途："必须出 X""必须打 Y""禁止出牌"等强制行为
- 优先级：override 在通用逻辑**之前**查询

### modify-weight 类（加权调整）
- 钩子返回权重修正值（float），通用逻辑做**加权抽样**
- 无权重钩子时退化为默认分布（均匀/随机/取模）
- 用途："更容易打 Y""偏向出 X"等倾向性调整
- 优先级：weight 在通用逻辑**内部**查询

### 退化原则（关键）
无任何钩子时，通用逻辑必须能独立运转并退化为合理的默认行为：
- 选牌：退化为均匀随机
- 选目标：退化为全局取模均匀分布
- 能否执行：退化为 true

这保证"无扩展 = 行为正确"，扩展只是调整而非必需。

## 钩子注册流程（本项目）

1. 在 `scripts/effects/hook_registry.gd` 定义常量 + 在 `_HOOK_DOCS` 补文档条目（name/stage/value/desc/ctx）
2. 在流程控制处 `trigger` 触发（值由前一个回调返回值传入下一个）
3. 在效果实现处 `register` 回调（生效时机由 priority 决定，数值越小越先执行）
4. 钩子名必须用 HookRegistry 常量，未文档化会 push_warning

## 加权抽样实现

权重抽样须处理"权重全 0"退化为均匀随机的边界：

```gdscript
static func _weighted_pick(items: Array, weights: Array) -> Variant:
    if items.is_empty(): return null
    if items.size() == 1: return items[0]
    var total: float = 0.0
    for w in weights: total += w
    if total <= 0.0: return items.pick_random()  # 退化
    var roll = randf() * total
    var cum: float = 0.0
    for i in items.size():
        cum += weights[i]
        if roll < cum: return items[i]
    return items.back()
```

## 可扩展结构：基类 + 静态工厂

需要"整体行为不同"的特殊实例（如 Boss 多阶段 AI）时，用基类 + 静态工厂：

```gdscript
class_name EnemyAI extends RefCounted
# 实例方法（非 static），可被子类重写
func decide_plays(...): ...
static func create_for(data) -> EnemyAI:
    if data.ai_class == "": return EnemyAI.new()       # 通用
    var script = load(data.ai_class)
    if script == null: return EnemyAI.new()             # 回退通用
    return script.new()
```

数据字段指向子类脚本路径（空=通用基类）。特性尽量由数据（牌组/配置）决定，`ai_class` 只在需要**超出数据能表达的行为**时才用。

## 两层扩展机制并存

| 粒度 | 机制 | 适用 |
|------|------|------|
| 粗粒度（整流程不同） | 基类子类重写 `decide_plays` | 完全不同的决策范式 |
| 细粒度（单步调整） | HookChain 钩子 | 嘲讽、强制出牌、条件触发 |

绝大多数情况用钩子就够，子类重写是最后手段。两者可混用：子类也可只挂更多钩子而不重写流程。

## 跨回合状态：ai_memory 字段

支持"满足条件后下回合用特定牌"等跨回合策略时，执行方需要记忆字段（如 `ai_memory: Dictionary`）：
- 通用逻辑在决策开始时读记忆、结束时清过期项
- 钩子（由卡牌效果/buff 触发）写入记忆
- 条件判断在效果引擎里，通过钩子写记忆；通用逻辑只"查记忆→有计划则执行→无则默认"

## 示例：敌人 AI 的 6 个钩子点

见 `scripts/battle/enemy_ai.gd`（2026-11-02 实现）：

| 步骤 | 钩子 | 类型 | 用途 |
|------|------|------|------|
| 能否出牌 | `HOOK_AI_CAN_PLAY` | override | 眩晕/沉默拦截 |
| 选牌 | `HOOK_AI_PICK_CARD_OVERRIDE` | override | 下回合必出 X 计划 |
| 选牌 | `HOOK_AI_CARD_WEIGHT` | modify | 牌组优先级/倾向 |
| 选目标骰子 | `HOOK_AI_TARGET_DICE_OVERRIDE` | override | 集火 |
| 选目标骰子 | `HOOK_AI_TARGET_DICE_WEIGHT` | modify | 嘲讽吸引 |
| 出牌后 | `HOOK_AI_ON_PLAYED` | event | 条件触发器记录 |

无钩子时：随机选牌 + 全局取模均匀分布选目标骰子。

## 设计约束（本项目特定）

- 敌人先决定意图、玩家再决策 → 敌人选目标时**看不到玩家信息**，目标选择只做"分布约束"（不撞同一颗、不越界），不做"博弈最优"
- 敌人特性由牌组决定，AI 不引入策略标签（如 aggressive/defensive）——牌组构成比例自然反映在随机出牌的期望上
- 敌人与玩家系统对称：手牌跨回合保留 + 每回合抽 turn_draw_count，"没牌/没能量=不出牌"对双方都成立
