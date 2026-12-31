---
id: 2026-11-02-hook-chain-emergent-implementation-audit-methodology
title: 钩子链效果系统的涌现式实现审计——四类 grep + 三维度交叉引用 + 风险预警推演
category: architecture
nature: methodology
created_at: 2026-11-02T15:14:55
updated_at: 2026-11-02T15:14:55
tags: [emergent-implementation, hook-chain-audit, hardcode-detection, cross-reference, effect-engine, surface-simulation]
keywords: [涌现式实现, 表面模拟, 钩子链审计, 硬编码检测, 直接数值修改, has_buff硬编码, is_awakened硬编码, 管线函数, 交叉引用, 风险预警, effect-resolver, hook-registry, buff-manager, relic-manager, 偷懒红旗]
problem_patterns: [效果直接改数值绕过钩子链导致未来组合失败, buff靠硬编码if分支特化而非钩子注册, 钩子定义了但从未触发使修正钩子形同虚设, 遗物效果硬编码is_awakened分支绕过钩子分发]
source_sessions: [ses_e64ed1a47ffeEJh2mqbAlvhacj]
project: card-godot
severity: high
quality_score: 86
hit_count: 1
last_hit_at: 2026-11-02T19:55:22
low_quality_hit_count: 0
tier: S
related_experiences:
  - 2026-10-16-effect-system-three-layer-hook-chain-architecture
  - 2026-10-16-buff-hook-registration-and-on-hit-trigger-gap
  - 2026-10-30-hook-registered-but-never-triggered-dead-code
  - 2026-10-30-data-driven-field-chain-audit-no-hardcode
  - 2026-10-06-godot-signal-defined-but-unconnected-feedback-gap
  - 2026-10-26-gdscript-dead-code-three-patterns
---

# 钩子链效果系统的涌现式实现审计——四类 grep + 三维度交叉引用 + 风险预警推演

## Scenario

在采用"三层效果架构 + 钩子链"的系统（数据定义 → 字典注册解析器 → 责任链钩子）中，卡牌/buff/遗物效果的乐趣来自效果间**真实**的组合与连锁反应（涌现）。但实现时容易写出"表面模拟"——数值算对但绕过钩子链直接改数值、或用硬编码 `if has_buff()/is_awakened()` 特化分支代替通用钩子注册。这类代码当前无 bug，但**未来新增任何与之组合的效果时涌现会静默失败**。需要一套系统性审计流程，定位"哪些效果是真实涌现式实现，哪些是表面模拟"，并推演未来风险。

本审计适用于：项目有 `HookRegistry`/`HookChain`/`EffectResolver` 命名的类，且存在明确的"触发→预处理→执行→后处理→结算"链路设计意图，需验证实现是否完整走链路。

## Key Signals

- 项目有钩子链架构但部分效果直接修改目标数值（`target.hp -= x`、`target.block += x`、`source.max_hp += x`）。
- buff/遗物效果里出现 `if buff_manager.has_buff("xxx")` 或 `if relic_manager.is_awakened("xxx")` 硬编码分支，而非通过钩子注册生效。
- 某个钩子常量在 `HookRegistry` 中定义、有 `register` 调用，但全项目无 `trigger` 调用（钩子形同虚设）。
- 效果 handler 内无 `emit_signal` / 无钩子 trigger 调用（跳过事件分发）。
- 代码注释出现"暂时先这样实现""硬编码"等偷懒标记。

## Essence

涌现式实现的核心判别：**效果是否走完整钩子链路（触发→预处理→执行→后处理→结算），而非直接写最终结果**。审计分三个维度交叉验证：

| 维度 | 检查内容 | 偷懒信号 |
|------|----------|----------|
| 钩子完整性 | 每个钩子常量：定义（HookRegistry）↔ 触发（trigger）↔ 注册（register）三者齐全 | 有注册无触发=死代码；有触发无注册=钩子空转 |
| buff 实现方式 | 每个 buff：钩子注册（`_register_buff_hook`）vs 硬编码 if 分支（`has_buff` 特化） | 注册了钩子但效果靠硬编码 if 触发=部分偷懒；未注册任何钩子仅靠 if=完全偷懒 |
| 遗物/buff 效果分发 | 每个遗物效果：钩子注册（`_register_hooks`）vs 硬编码 `is_awakened` 分支 | 走钩子=良好；硬编码 if 分支=偷懒，未来组合失败 |

**关键原则**：今天没有反应 ≠ 明天加的新卡不会反应。省掉中间环节就是未来涌现失败的地方。宁可代码量大也要机制完整。

## Approach

### 第一步：四类 grep 扫描（定位所有候选点）

1. **直接数值修改**（找偷懒红旗）：
   ```
   grep -rn "\.hp -=\|\.hp +=\|\.block +=\|\.block -=\|\.max_hp +=\|\.max_hp -=\|\.hp =\|\.base_strength +="
   ```
   逐条判断：在效果 handler 里=偷懒；在 `take_damage`/`heal` 管线底层=合理。

2. **硬编码 if 分支特化**（找绕过钩子的 buff/遗物）：
   ```
   grep -rn "has_buff(\|has_relic(\|is_awakened("
   ```
   排除 buff 注册函数内部的 id 匹配，保留在效果逻辑/受击逻辑里的特化分支。

3. **管线函数调用**（确认哪些效果走了管线）：
   ```
   grep -rn "take_damage\|gain_block\|\.heal\|apply_buff\|pay_life"
   ```
   区分：在 effect_resolver handler 里调管线=良好；直接改数值=偷懒。

4. **偷懒标记注释**：
   ```
   grep -rn "暂时\|TODO\|hack\|硬编码\|先这样"
   ```

### 第二步：三维度交叉引用

1. **钩子维度**——对 `HookRegistry` 中每个 `const HOOK_XXX`：
   - `grep "register.*HOOK_XXX"` 确认注册端存在。
   - `grep "trigger.*HOOK_XXX"` 确认触发端存在。
   - 注册有、触发无 → 钩子形同虚设（如 `HOOK_CALC_BLOCK` 定义且注册但 `gain_block` 内直接 `block += amount` 未 trigger）。

2. **buff 维度**——对每个 buff id：
   - 查 `_register_buff_hook` 的 `match buff.id:` 是否有对应分支（钩子注册路径）。
   - `grep "has_buff(\"该buff\")"` 看是否有硬编码 if 分支（特化路径）。
   - 两者都有 → 部分偷懒（钩子注册了但实际靠 if 触发）；仅有 if → 完全偷懒；仅有钩子注册 → 良好。

3. **遗物维度**——对每个遗物效果条款：
   - 查 `_register_hooks` 是否注册了对应钩子。
   - `grep "is_awakened(\"该遗物\")"` 看是否有硬编码分支。
   - 走钩子=良好；硬编码 if=偷懒。

### 第三步：逐效果审查（卡牌效果是否调管线）

对 `EffectResolver._register_default_handlers` 注册的每个 handler，检查其内部：
- 调 `target.take_damage()` / `target.gain_block()` / `target.heal()` → 走管线 ✅
- 直接 `source.base_strength += value` / `source.max_hp += x` → 偷懒 ❌
- 自伤 `source.take_damage(10)` 跳过攻击侧钩子链（`HOOK_ON_ATTACK_START` 等）→ 偷懒 ❌

### 第四步：涌现式风险预警推演

对每个偷懒红旗，推演"未来新增什么效果会与此组合失败"：
- 直接改 `base_strength` 的效果 → 未来"攻击力提升被遗物翻倍"遗物对此无效（不走钩子）。
- 硬编码改 `max_hp` 的 buff → 未来"受到 max_hp 降低时触发"反应对此无效（不发事件）。
- `gain_block` 未触发 `HOOK_CALC_BLOCK` → 未来"格挡值被遗物修正"遗物对此无效（钩子从不触发）。

### 第五步：分类报告

按以下结构输出，每条带文件:行号和判断：
1. **管线架构**：核心组件表 + 完整链路 + 架构红旗（代码重复/钩子缺失）。
2. **卡牌效果**：逐效果审查表（handler / 行号 / 是否走管线 / 评价）。
3. **buff/遗物**：buff 钩子注册表 + 遗物效果表。
4. **偷懒红旗清单**：
   - A 类：直接修改数值（在效果逻辑里，偷懒）。
   - B 类：管线底层修改数值（合理）。
   - C 类：跳过钩子/事件分发。

## Faster Next Time

- **收到"审查涌现式实现"类任务，第一步直接跑四类 grep**：数值修改 + has_buff/is_awakened + 管线函数 + 偷懒注释，10 分钟内拿到全部候选点。
- **判断"偷懒 vs 合理"的快捷规则**：直接改数值的代码若在 `take_damage`/`heal`/`gain_block` 方法**内部**=管线底层合理；若在 effect handler / buff 检测分支 / 遗物 is_awakened 分支里=偷懒。
- **钩子形同虚设的快速检测**：`for hook in HOOK_CONSTS: grep "trigger.*$hook"`——任何零命中的钩子都有死代码风险（与 `2026-10-30-hook-registered-but-never-triggered-dead-code` 互参）。
- **buff 双路径信号**：同一 buff 既有 `_register_buff_hook` 注册又有 `has_buff` 硬编码 if → 部分偷懒，钩子注册可能是摆设。
- **遗物硬编码信号**：`is_awakened(` 出现在 battle_controller 的流程方法里（非 relic_manager 内部）→ 绕过钩子分发，应改为注册新钩子。
- **风险预警模板**：对每个偷懒红旗套用"未来新增『X』效果 → 对此无效，因为 Y 不走钩子/不发事件"。

## Applicability Boundaries

- **适用**：采用钩子链/事件总线/回调注册表架构的效果系统（卡牌、RPG 战斗、buff/遗物系统）；需验证"涌现式实现 vs 表面模拟"；需为未来效果组合做风险预警。
- **适用**：项目有明确的"触发→预处理→执行→后处理→结算"设计意图（如 EFFECT_HOOKS.md 规范文档），需对照设计审计实现完整性。
- **不适用**：无钩子链架构的简单系统（效果直接执行无中间环节设计）；纯数据 CRUD 无效果组合需求。
- **不适用**：审计目标是"找 bug"而非"审计涌现式完整性"——本流程找的是"当前无 bug 但未来组合会失败"的隐患，不是现行 bug。
- **局限**：本审计是静态 grep + 交叉引用，不验证运行时钩子链执行顺序是否正确（如 priority 冲突导致顺序错误需运行时测试）；不覆盖"钩子注册了且触发了但 context 传参缺失"类问题（见 `2026-10-16-buff-hook-registration-and-on-hit-trigger-gap` 的 context 缺 source 缺口）。
- **与相关经验的关系**：本方法是 `hook-registered-but-never-triggered-dead-code`（单种死代码）和 `buff-hook-registration-and-on-hit-trigger-gap`（单 buff 注册流程）的**上层整合**——它把单点检测手段组装成系统性审计流程，并新增了"风险预警推演"维度。

## Evidence or Examples

项目 `card-godot`（Godot 4 / GDScript 卡牌游戏）的完整审计实例（session `ses_e64ed1a47ffeEJh2mqbAlvhacj`）：

- **四类 grep 命中**：
  - 直接数值修改 23 处，其中 7 处在效果逻辑里判为偷懒（A 类），16 处在管线底层判为合理（B 类）。
  - 硬编码 `has_buff`/`is_awakened` 5 处：`counter_stance`（player_manager:78）、`after_image`（enemy_unit:54）、`thin_burial`（effect_resolver:123）、`immortal_cycle` 三处（battle_controller:187/385/565）。
  - 管线函数调用 30 处，多数在 effect_resolver handler 内调 `take_damage`/`heal`/`gain_block`（良好）。

- **三维度交叉引用发现**：
  - 钩子维度：`HOOK_CALC_BLOCK` 定义且 dexterity 注册但全项目无 trigger → 钩子形同虚设（与 `2026-10-30-hook-registered-but-never-triggered-dead-code` 一致）。
  - buff 维度：`after_image`/`thin_burial` 未注册任何钩子，仅靠硬编码 if 分支 → 完全偷懒；`counter_stance` 注册了 `HOOK_ON_ATTACK_HIT` 但反击实际靠 `player_manager:78` 硬编码 if → 部分偷懒。
  - 遗物维度：`immortal_cycle` 的死亡锁血/伤害转移走钩子（良好），但抽卡/卡组空死亡/胜利生命50% 三个效果硬编码 `is_awakened` 分支 → 偷懒。

- **偷懒红旗清单（A 类摘录）**：
  - `effect_resolver.gd:190` `source.base_strength += value`（damage_boost 效果直接改基础力量，不走钩子）。
  - `effect_resolver.gd:458-459` `source.max_hp += gain; source.current_hp += gain`（damage_if_kill_max_hp 击杀后直接改 max_hp）。
  - `enemy_unit.gd:56-58` `after_image` 硬编码改 max_hp。
  - `battle_controller.gd:386` `player_manager.current_hp = int(round(max_hp * 0.5))`（终末轮回胜利生命50% 硬编码 + 直接改 current_hp）。

- **涌现式风险预警推演实例**：
  - 新增"攻击力提升被遗物翻倍"遗物 → 对 `damage_boost`(A1) 无效，因为它直接改 `base_strength` 不走钩子。
  - 新增"受到 max_hp 降低时触发"反应 → 对 `after_image`(A6) 无效，因为它直接改 `max_hp` 不发事件。
  - 新增"格挡值被遗物修正"遗物 → 对 `gain_block` 无效，因为 `HOOK_CALC_BLOCK` 从未触发。

- **审计产出**：结构化报告按"管线架构 / 卡牌效果 / buff遗物 / 偷懒红旗清单（A/B/C 三类）"分类，每条带文件:行号和判断，附"做得好的部分"与"按优先级修复建议"。