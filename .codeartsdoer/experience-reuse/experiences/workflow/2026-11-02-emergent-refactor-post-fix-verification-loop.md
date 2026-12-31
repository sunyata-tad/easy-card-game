---
id: 2026-11-02-emergent-refactor-post-fix-verification-loop
title: 涌现式重构后的三层验证——grep 残留硬编码 + 编译验证 + 设计语义确认
category: workflow
nature: methodology
created_at: 2026-11-02T19:39:56
updated_at: 2026-11-02T19:39:56
tags: [emergent-refactor, post-fix-verification, grep-residual-hardcode, design-semantics-confirm, behavior-scope-change, verification-loop]
keywords: [涌现式重构, 修复后验证, 残留硬编码, grep验证, 编译验证, 设计语义, 行为范围扩大, 偷懒红旗修复, 硬编码清除, 语义变化确认, 代码改对不等于问题解决, dexterity, counter_stance, 向用户确认]
problem_patterns: [涌现式重构后只验证编译通过就宣布完成, 修复硬编码无意扩大效果生效范围未察觉, 修复后未grep确认同类硬编码全清除, 代码改对了但设计语义变了未向用户确认]
source_sessions: [ses_e63f8e54cffenX2InS6E9IbpBk]
project: card-godot
severity: high
quality_score: 82
hit_count: 1
last_hit_at: 2026-11-03T19:56:15
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-11-02-emergent-hook-refactor-five-patterns-hardcode-to-hook
  - 2026-11-02-project-level-agents-md-enforce-design-principle
  - 2026-11-02-temporary-autoload-for-script-mode-load-verification
---

# 涌现式重构后的三层验证——grep 残留硬编码 + 编译验证 + 设计语义确认

## Scenario

用 `2026-11-02-emergent-hook-refactor-five-patterns-hardcode-to-hook` 的五种模式将偷懒硬编码改为涌现式钩子注册后，修复涉及多个文件、多种修复路径（新增钩子、新增 Manager 方法、移除 if 分支、补 trigger 点）。修复完成后不能只验证"编译通过"就宣布完成——涌现式重构的特殊性在于：修复硬编码可能**无意中扩大了效果的生效范围**（原来因 bug 不生效的效果，修复后真正生效了），这种扩大可能是 bug 修复（符合意图）也可能是改变了设计意图（需用户确认）。需要一套针对涌现式重构的验证闭环。

## Key Signals

- 修复涉及多个文件、多种模式（模式 A-E 混合），改完后不确定是否所有同类硬编码都已清除。
- 编译通过但无法确认运行时行为是否正确——新增钩子的 trigger 时机、ctx 传递、回调注册是否正确，编译期查不出。
- 修复某个 buff/遗物效果时，发现它**原来注册的钩子是错的**（注册到 A 但实际应在 B）——修复后效果真正生效，但生效行为可能与原设计不同。
- 修复某个属性修改（如 dexterity）时，发现它**原来靠硬编码路径只在一处生效**——修复后走通用钩子在所有相关处生效，生效范围扩大。
- 用户要求"继续检验和修改"，修复完成后需向用户报告并确认关键设计决策。

## Essence

涌现式重构的修复不是"把错代码改对"，而是"把绕过管线的代码接回管线"。接回管线后，效果会经过之前被绕过的所有钩子/修正/连锁——这意味着**生效路径和生效范围可能变化**。三层验证分别覆盖：

| 层 | 验证什么 | 怎么验 | 抓什么问题 |
|----|---------|--------|-----------|
| 1. grep 残留硬编码 | 同类偷懒是否全清除 | `grep -rn "<原硬编码模式>" scripts/` | 漏改的同类硬编码（审查报告列了 10 处，只改了 8 处） |
| 2. 编译验证 | 新增钩子/方法/trigger 语法正确 | 临时 autoload 编译验证（见 `2026-11-02-temporary-autoload-for-script-mode-load-verification`） | 新代码的语法/类型错误 |
| 3. 设计语义确认 | 修复后行为变化是否符合意图 | 识别"原 bug 不生效 → 修复后生效"的效果，向用户确认 | 行为范围扩大超出设计意图 |

**第三层是涌现式重构特有的**：普通 bug 修复后行为"变对"就是完成；涌现式重构后行为"变广"可能是对的（原来因 bug 范围太窄）也可能是错的（设计上就该窄）。必须让用户判断。

## Approach

### 第一层：grep 残留硬编码

修复完审查报告列出的所有偷懒红旗后，对每类硬编码模式 grep 确认零残留：

```bash
# 检查遗物 is_awakened 硬编码是否全清除（应只剩 relic_manager 内部的合法用法）
grep -rn "is_awakened" scripts/battle/
# 检查直接改 max_hp 是否全改为 increase_max_hp 调用
grep -rn "\.max_hp *+=" scripts/
# 检查已废弃的硬编码路径函数是否无调用
grep -rn "get_total_block" scripts/ --include="*.gd" | grep -v "func get_total_block"
```

若 grep 有残留 → 回去补改。若 grep 干净 → 进入第二层。

### 第二层：编译验证

用临时 autoload 编译验证（见相关经验）确认所有修改脚本编译通过。这一步排除新增钩子常量、方法签名、trigger 调用的语法错误。

### 第三层：设计语义确认

逐个审查修复的效果，识别**"原 bug 不生效 → 修复后生效"**的情况，向用户确认行为变化是否符合设计意图。判别信号：

1. **原注册钩子错误**：buff/遗物原来注册到钩子 A，但实际应在钩子 B（A 的回调从不执行）。修复后改注册到 B，效果真正生效——但生效行为可能与原设计不同。
   - 例：`counter_stance` 原注册到 `HOOK_ON_ATTACK_HIT`（攻击命中），但反击应在格挡时触发（`HOOK_ON_BLOCKED`）。原注册是无效的（反击靠硬编码 if），修复后改注册到正确钩子——反击现在通过钩子触发，但反击伤害是否走完整攻击管线（可被 buff 修正）需确认。

2. **原靠硬编码路径窄生效**：效果原来只在某处硬编码 if 分支生效，修复后走通用钩子在所有相关处生效——生效范围扩大。
   - 例：`dexterity` 原来只通过 `get_total_block()` 在回合结束自动护甲处生效，且 buff stacks 不生效（bug）。修复后注册到 `HOOK_CALC_BLOCK`，在 `gain_block` 内触发——现在**卡牌的格挡效果也叠加 dexterity**。这可能是对的（Slay the Spire 如此）也可能不是（设计上敏捷只影响自动护甲）。

3. **向用户确认的格式**：先解释"看到的现象"（原来怎样、修复后怎样）+ "猜测"（可能是设计意图/可能是 bug），再询问。不要只问"对不对"，要让用户能判断。

### 验证闭环

```
修复完成
  → grep 残留硬编码（第一层）
    → 有残留 → 补改 → 回到 grep
    → 干净 → 编译验证（第二层）
      → 编译失败 → 修语法 → 回到编译
      → 编译通过 → 设计语义确认（第三层）
        → 用户确认符合意图 → 完成
        → 用户指出不符意图 → 调整修复 → 回到 grep
```

## Faster Next Time

- **修复完偷懒红旗后，不要直接宣布完成**：先 grep 同类硬编码模式确认零残留（第一层），再编译验证（第二层），最后设计语义确认（第三层）。三层缺一不可。
- **识别"行为范围扩大"的快捷信号**：修复前效果只在 1 处生效（硬编码 if 分支内），修复后在 N 处生效（走通用钩子）→ 必定有行为范围变化，需第三层确认。
- **识别"原注册错误"的快捷信号**：grep `trigger.*<原注册的钩子>` 零命中 → 原注册的钩子全项目无人触发 → 原注册无效，修复后改到正确钩子会使效果真正生效 → 需确认生效行为。
- **向用户确认时先解释再询问**：用户可能不记得原始设计意图，需先说清"原来怎样（因 bug/硬编码不生效）→ 修复后怎样（走钩子真正生效）→ 我猜是 X 但可能是 Y → 你确认哪个"，让用户能判断而非被突兀地问"对不对"。
- **grep 残留硬编码的搜索词**：直接复用 AGENTS.md 的偷懒红旗清单（见 `2026-11-02-project-level-agents-md-enforce-design-principle`）——红旗清单即 grep 搜索词表，修复后照着跑即可。
- **不要把第三层省略为"代码改对了就行"**：涌现式重构的核心是效果间组合，修复后效果真正生效会与其他效果产生新的组合行为，这些组合是否符合设计意图只有用户能判断。

## Applicability Boundaries

- **适用**：采用钩子链/事件总线架构的效果系统，刚完成涌现式重构（将硬编码改为钩子注册）。
- **适用**：修复涉及多种模式（模式 A-E 混合）、多个文件，且部分修复可能改变效果生效范围或生效路径。
- **不适用**：纯语法修复（改错别名、补类型注解）——不改变行为，编译通过即可。
- **不适用**：新增效果（而非修复现有硬编码）——新增效果无"原来不生效"的对比，不需第三层确认。
- **第三层的前提**：用户能判断设计意图。若用户也不确定（如设计文档未明确），需先查设计文档或让用户决定后补文档。
- **与相关经验的关系**：本经验是 `2026-11-02-emergent-hook-refactor-five-patterns-hardcode-to-hook`（五种修复模式）的**下游验证闭环**——五种模式回答"怎么改"，本经验回答"改完怎么确认改对了"。第三层体现了 `feedback_no_hallucination_verification_discipline`（防止幻觉的验证纪律）在涌现式重构中的具体化：代码改对 ≠ 设计意图被满足。

## Evidence or Examples

项目 `card-godot`（Godot 4 / GDScript 卡牌游戏）涌现式重构 10 处偷懒红旗后的三层验证（session `ses_e63f8e54cffenX2InS6E9IbpBk`）：

**第一层——grep 残留硬编码**：
```bash
grep -rn "is_awakened" scripts/battle/   # battle_controller 中的三处硬编码已全清除
grep -rn "get_total_block" scripts/      # 仅剩定义，无调用（已改走 HOOK_CALC_BLOCK 钩子）
```
结果：残留硬编码全部清除。

**第二层——编译验证**：
用临时 autoload 技术验证 8 个修改脚本（hook_registry / hook_chain / buff_manager / player_manager / enemy_unit / relic_manager / effect_resolver / battle_controller）全部编译通过。

**第三层——设计语义确认（两个关键决策）**：

1. **dexterity 生效范围扩大**：
   - 原现象：dexterity buff 的 stacks 只显示不生效（`get_total_block()` 只返回 `base_dexterity`，不读 buff stacks）。只有 `base_dexterity` 在回合结束自动护甲处生效。
   - 修复后：dexterity 注册到 `HOOK_CALC_BLOCK`，在 `gain_block` 内触发——现在**卡牌的格挡效果也叠加 dexterity buff stacks**。
   - 向用户确认：敏捷 buff 应影响所有格挡（含卡牌格挡），还是只影响回合结束自动护甲？（Slay the Spire 里敏捷影响所有格挡，但本项目可能有意只影响自动护甲）

2. **counter_stance 触发时机**：
   - 原现象：counter_stance 注册到 `HOOK_ON_ATTACK_HIT`（攻击命中），但反击实际靠 `player_manager.take_damage` 格挡分支里的硬编码 if 触发。原注册是**无效的**。
   - 修复后：改注册到 `HOOK_ON_BLOCKED`（格挡抵消时），移除硬编码 if。反击现在通过钩子触发。
   - 向用户确认：反击伤害目前直接发射 `counter_damage` 信号（值=被格挡的伤害），未走完整攻击管线——不会被 weak/vulnerable 修正，不触发连锁。这是有意设计（固定反击）还是应走完整管线（可被修正和连锁）？

- **结果**：用户尚未回答两个确认问题（会话在此处中止），但 AI 主动识别并询问了行为变化——第三层验证流程被执行，未跳过。
- **教训**：若跳过第三层直接宣布"10 处偷懒全修复，编译通过"，dexterity 行为范围变化会被遗漏——直到玩家测试时发现"卡牌格挡怎么多了敏捷加成"才察觉，此时已引入未确认的行为变化。