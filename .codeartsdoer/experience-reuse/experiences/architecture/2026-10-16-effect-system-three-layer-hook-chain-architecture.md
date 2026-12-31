---
id: 2026-10-16-effect-system-three-layer-hook-chain-architecture
title: 可扩展效果系统的三层架构：数据定义 → 字典注册解析器 → 责任链钩子
category: architecture
nature: decision
created_at: 2026-10-16T19:33:55
updated_at: 2026-10-16T19:33:55
tags: [effect-system, hook-chain, registry-pattern, responsibility-chain, extensibility]
keywords: [effect-system, hook-chain, hook-registry, dictionary-registration, responsibility-chain, single-source-of-truth, magic-string, effect-resolver, buff, priority-ordering]
problem_patterns: [hardcoded-effect-dispatch, magic-string-hook-name, effect-extension-requires-modifying-core]
source_sessions: [ses_ebc03132affekHMxszTKqHEhgh]
project: card-godot
severity: medium
quality_score: 82
hit_count: 2
last_hit_at: 2026-10-19T02:33:17
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-06-godot-battle-script-init-and-play-card-flow, 2026-10-16-buff-hook-registration-and-on-hit-trigger-gap]
---

# 可扩展效果系统的三层架构：数据定义 → 字典注册解析器 → 责任链钩子

## Scenario

游戏卡牌/敌人效果系统需要支持大量可扩展效果类型（伤害、格挡、治疗、抽牌、施加 buff 等），且效果的数值修正需要能被多个 buff/遗物叠加修改（如力量加算、虚弱倍率、易伤受击倍率）。如果用硬编码 `match` 分发效果类型、用魔法字符串引用钩子名，会面临两个痛点：

1. 新增效果必须修改核心分发函数，违反开闭原则。
2. 钩子名拼错只在运行时静默失败，伤害计算静默出错，极难排查。

## Key Signals

- 效果类型持续增长，每次新增都要改 `match` 分发逻辑 → 扩展成本线性增长。
- 钩子名以魔法字符串散落在多个文件中，无统一清单 → 复用时不知道有哪些钩子、各做什么。
- 伤害计算偶尔静默出错，但无编译期校验能捕获钩子名拼写错误。
- 多个 buff 需要在同一计算阶段叠加修改（如力量 +N、蓄力 +N 都在加算阶段），需要确定的执行顺序。

## Essence

核心张力是**可扩展性 vs 可校验性**：既要让新效果不改核心代码就能加入，又要让钩子引用有编译期/加载期校验。解法是三层职责分离 + 钩子名集中定义。

**三层架构**：

| 层 | 职责 | 模式 | 扩展方式 |
|----|------|------|----------|
| 第 1 层：效果定义 | 声明"效果要做什么" | 数据（JSON/字典 → 数据类） | 加一条 JSON |
| 第 2 层：效果解析 | 执行具体效果（伤害/格挡/治疗/抽牌/buff） | **字典注册模式**（effect_type → handler 函数） | `register_effect_handler("新类型", handler)` |
| 第 3 层：钩子链 | 在计算流程中插入可叠加的数值修正 | **责任链模式**（回调按 priority 依次执行，前一个返回值传入下一个） | `hook_chain.register(钩子常量, 回调, priority, id)` |

**关键设计决策**：

1. **第 2 层用字典注册而非 match 硬编码**：新增效果只需注册 handler，无需修改 `resolve_effect()`。处理器可通过注册表互相调用，实现复合效果。
2. **第 3 层用责任链而非简单事件**：多个修正需叠加且顺序确定，责任链让每个回调接收上一个的返回值，priority 控制执行顺序（数值越小越先执行）。
3. **钩子名集中定义为常量（Single Source of Truth）**：所有钩子名在 `HookRegistry` 中定义为 `const`，编辑器可补全、可跳转、可查错。`HookChain` 调用时自动校验钩子名，未文档化立即 `push_warning`。

## Approach

1. **定义效果数据层**：效果以 JSON 字典声明（如 `{"effect_type": "damage", "value": 8}`），由数据类 `_init(dict)` 逐字段 `.get(key, default)` 读取。
2. **实现字典注册解析器**：
   - 维护 `_handlers: Dictionary = {}`（effect_type → Callable）。
   - 内置效果在 `_init()` 中通过 `_register_default_handlers()` 注册。
   - `resolve_effect()` 查表分发：`_handlers[effect_type].call(effect, source, target)`。
   - 新增效果：写一个 `func(effect, source, target) -> Dictionary` 的 handler，调用 `register_effect_handler("新类型", handler)`。
3. **实现钩子链**：
   - `register(hook_name, callback, priority, id)`：存入 `{callback, priority, id}`，按 priority 升序排列。
   - `trigger(hook_name, value, context)`：依次执行，`current_value = callback.call(current_value, context)`，返回最终值。
   - `unregister(hook_name, id)`：按 id 过滤移除。
4. **集中定义钩子常量**：在 `HookRegistry` 中为每个钩子定义 `const HOOK_XXX: String = "xxx"`，并维护 `_HOOK_DOCS` 列表（名字 + 阶段 + 用途注释）。
5. **每单位独立持有钩子链**：每个战斗单位（玩家/敌人）在 `_init` 中创建独立的 `HookChain` 和 `BuffManager`，buff 的修正逻辑注册到所属单位的钩子链上。

## Faster Next Time

- 识别此架构的信号：项目中有 `HookRegistry` / `HookChain` / `EffectResolver` 命名的类 → 已采用三层架构，新增效果走注册而非改分发。
- 新增效果前先查 `_handlers` 注册表和 `_HOOK_DOCS`，能复用就不新建。
- 钩子名必须引用 `HookRegistry` 常量，不要手写字符串——`HookChain` 会校验并告警。
- 需要叠加修正时用 `register` + `priority`，需要一次性触发时直接 `trigger`。

## Applicability Boundaries

- **适用**：效果类型持续增长、数值修正需多源叠加且顺序敏感的系统（卡牌、RPG 战斗、事件修正）。
- **不适用**：效果类型固定且很少扩展的简单系统（三层架构引入过度复杂）；纯事件通知场景（用信号/事件即可，不需要责任链的值传递）。
- **重新评估条件**：如果钩子数量超过 20 且多数只有单个回调，责任链的排序开销可能不值得，可考虑退化为直接调用。

## Evidence or Examples

项目 `card-godot`（Godot 4 / GDScript）的完整实现：

- **第 1 层**：`data/cards/*.json` 的 `effect` 字段 → `CardData.effects`
- **第 2 层**：`scripts/battle/effect_resolver.gd` — `_handlers` 字典 + `_register_default_handlers()` + `register_effect_handler()` 公开 API
- **第 3 层**：
  - `scripts/effects/hook_chain.gd` — `register()` / `trigger()` / `unregister()`，回调签名 `func(current_value: Variant, context: Dictionary) -> Variant`
  - `scripts/effects/hook_registry.gd` — 11 个钩子常量 + `_HOOK_DOCS`，覆盖攻击链（`on_attack_start` → `calc_attack_base` → `calc_attack_mult` → `calc_attack_damage` → `calc_attack_final` → `on_attack_hit` → `on_attack_end`）、受击链（`calc_attack_block` / `on_damage_taken` / `before_death`）、规则门（`check_discard` / `check_battle_end`）
- **规范文档**：`EFFECT_HOOKS.md`（项目根目录）固化"调用钩子 → 实现效果"的标准流程
- **每单位独立持有**：`EnemyUnit._init()` 和 `PlayerManager._init()` 各自创建 `HookChain.new()` + `BuffManager.new(hook_chain)`
- **替代方案（已否决）**：旧版用 `match` 硬编码分发效果类型，改为查表分发后向后兼容所有现有卡牌