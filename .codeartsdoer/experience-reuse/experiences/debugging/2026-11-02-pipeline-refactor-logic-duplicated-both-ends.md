---
id: 2026-11-02-pipeline-refactor-logic-duplicated-both-ends
title: 管线重构后逻辑重复应用——把修正从调用方移入管线方法时两端都保留导致执行两次
category: debugging
nature: pitfall
created_at: 2026-11-02T21:24:59
updated_at: 2026-11-02T21:24:59
tags: [pipeline-refactor, logic-duplication, runtime-bug, emergent-refactor, silent-numerical-error]
keywords: [管线重构, 逻辑重复应用, 两端都保留, 倍率平方化, 加算双倍, 调用方移入管线方法, heal_mult, 隐蔽运行时bug, 数值凭空变大, 逻辑迁移非复制]
problem_patterns: [把修正逻辑从调用方移入管线方法后忘记删除调用方原逻辑导致修正被执行两次, 管线重构后数值凭空变大因倍率被平方化或加算被双倍]
source_sessions: [ses_e63da862cffeO8ep2k92g22kIO]
project: card-godot
severity: high
quality_score: 85
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences:
  - 2026-11-02-emergent-hook-refactor-five-patterns-hardcode-to-hook
  - 2026-11-02-emergent-refactor-trigger-scope-shift-pitfall
  - 2026-11-02-hook-chain-emergent-implementation-audit-methodology
  - 2026-10-30-stale-state-dependency-after-refactor
---

# 管线重构后逻辑重复应用——把修正从调用方移入管线方法时两端都保留导致执行两次

## Scenario

在涌现式重构中，为了让管线方法（如 `heal()`/`take_damage()`/`gain_block()`）走完整钩子链，需要把原本在**调用方**（如 effect resolver handler）里做的修正逻辑（如倍率修正、加算修正）**移入管线方法内部**，使管线方法成为修正的唯一入口。但"移入"操作容易写成"复制"——在管线方法内新增了修正逻辑，却忘记从调用方删除原逻辑。结果是同一修正被执行两次：调用方修一次，管线方法内又修一次。

这个 bug 极其隐蔽：不产生任何编译错误，两端代码各自看都"正确"（调用方乘倍率合理，管线方法乘倍率也合理），只在运行时表现为数值错误。且恰好发生在按 `2026-11-02-emergent-hook-refactor-five-patterns-hardcode-to-hook` 的模式 C/E 重构的过程中——把逻辑移入管线方法是这些模式的标准操作，但"移入后删除调用方原逻辑"这一步容易被遗漏。

## Key Signals

- **重构后数值凭空变大**：倍率类修正重复应用 → 平方化（×1.5 变 ×2.25）；加算类修正重复应用 → 双倍（+5 变 +10）。若重构后某数值比预期显著偏大，优先怀疑逻辑被重复应用。
- **两端代码各自看都"正确"**：调用方的修正逻辑（如 `final_heal = int(base_heal * heal_mult)`）和管线方法内的修正逻辑（如 `actual_heal = int(amount * heal_mult)`）单独看都是合理的倍率修正——这正是 bug 隐蔽的原因。
- **编译通过、无 SCRIPT ERROR**：逻辑重复应用是语义错误不是语法错误，Godot headless 检查无法发现。
- **重构类型信号**：本次重构是"把逻辑从调用方移入管线方法"（让管线走完整钩子链）→ 属于逻辑迁移，迁移后必须确认原位置已删除。

## Essence

**逻辑迁移是"移动"而非"复制"**。把修正逻辑从调用方移入管线方法时，操作语义是：管线方法成为该修正的唯一执行点，调用方只传基础值（未修正的原始值）。若两端都保留同一逻辑，修正被执行两次。

根因链：
1. 重构目标：让管线方法走完整钩子链（如 `heal()` 内部触发 `HOOK_ON_HEAL` 钩子，倍率修正作为钩子或管线内部步骤）。
2. 操作：在管线方法内新增修正逻辑（如 `heal()` 内部 `actual_heal = int(amount * heal_mult)`）。
3. 遗漏：未从调用方（如 `_resolve_heal`）删除原修正逻辑（`final_heal = int(base_heal * heal_mult)` 仍在）。
4. 结果：调用方修一次 → 传入已修正值 → 管线方法内又修一次 → 修正被应用两次。
5. 数值表现：倍率 `m` 重复应用 → 实际 = `base * m * m` = `base * m²`；加算 `a` 重复应用 → 实际 = `base + a + a` = `base + 2a`。

**关键判别**：重构后 grep 调用方，确认同一修正逻辑不再出现。若仍出现 → 重复应用。

## Approach

### 重构时：移入后立即删除调用方原逻辑

把修正逻辑从调用方移入管线方法时，严格按"移动"语义操作：

1. 在管线方法内新增修正逻辑。
2. **立即**从调用方删除同一修正逻辑，调用方改为只传基础值（未修正的原始值）。
3. grep 确认该修正逻辑在全项目只剩管线方法内一处。

### 重构后：数值验证

对倍率/加算类修正，做数值验证确认未被重复应用：

1. 构造一个修正系数 ≠ 1 的场景（如 `heal_mult = 1.5`）。
2. 执行一次修正，记录实际值。
3. 对比预期值（`base * 1.5`）与实际值。若实际值 = `base * 2.25` → 倍率被平方化，重复应用确认。

### 排障决策树

重构后数值异常时按此顺序排查：

1. **先怀疑逻辑重复应用**（而非 buff 叠加/钩子顺序）：若重构涉及"把逻辑移入管线方法"，重复应用是最高频原因。
2. grep 该修正逻辑（如 `heal_mult`）全项目出现次数：>1 处 → 重复应用确认。
3. 若仅 1 处 → 排查其他原因（触发域偏移见 `2026-11-02-emergent-refactor-trigger-scope-shift-pitfall`、钩子 priority 冲突等）。

## Faster Next Time

- **逻辑迁移后立即 grep 确认单点**：把修正逻辑移入管线方法后，`grep "该修正变量名"` 确认全项目只剩管线方法内一处。这一步 10 秒，能避免一个隐蔽的运行时 bug。
- **倍率/加算类修正必做数值验证**：这类修正重复应用有明确的数值表现（平方化/双倍），构造一个系数 ≠ 1 的场景跑一次即可发现。不要只靠编译通过判断。
- **"两端各自正确"是危险信号**：code review 时若发现调用方和管线方法内有"相同形态"的修正逻辑（如都乘了同一个 mult），这几乎一定是重复应用——停下来确认哪个是"移入后忘记删除"的残留。
- **重构类型自检**：动手前明确本次重构是"逻辑迁移"（移动，原位置必须删除）还是"逻辑新增"（新增，原位置保留）。迁移类重构的遗漏率最高。

## Applicability Boundaries

- **适用**：任何"把修正逻辑从调用方移入管线方法/被调用方"的重构——典型场景是让管线方法走完整钩子链、让被调用方成为修正的唯一入口。
- **适用**：修正逻辑是倍率（×m）或加算（+a）类——重复应用有明确的数值表现（平方化/双倍），可数值验证。
- **不适用**：逻辑是"新增"而非"迁移"（原位置本无此逻辑，只在管线方法内新增）——不存在重复应用。
- **不适用**：修正逻辑是幂等的（如 `flag = true`、`value = clamp(value, 0, max)`）——重复应用不改变结果。但倍率/加算类**不是**幂等的。
- **局限**：若修正逻辑分散在多处调用方（不止一个调用方有原逻辑），grep 单点确认不够，需逐个调用方检查。若修正逻辑通过间接机制（如钩子回调）执行，grep 可能漏列，需运行时断点确认执行次数。
- **与相关经验的关系**：本陷阱是 `2026-11-02-emergent-hook-refactor-five-patterns-hardcode-to-hook`（五种重构路径）模式 C/E 的**重构后注意事项**——五种路径回答"如何改"，本陷阱回答"改完要检查什么"。与 `2026-11-02-emergent-refactor-trigger-scope-shift-pitfall`（触发域偏移）互补——那个是"触发范围变了"，本陷阱是"同一逻辑执行次数变了"，两者都是"编译通过 ≠ 语义等价"的具体表现。

## Evidence or Examples

项目 `card-godot`（Godot 4 / GDScript 卡牌游戏）涌现式重构二次审计中发现的 heal_mult 重复倍率 bug（session `ses_e63da862cffeO8ep2k92g22kIO`，commit `3e959dde`）：

### Bug 实例

- **重构目标**：让 `heal()` 走完整治疗管线（内部触发 `HOOK_ON_HEAL` 钩子 + 倍率修正），使治疗效果可被反应（如"治疗时获得格挡"）。
- **重构操作**：在 `player_manager.heal()` 内部新增 `heal_mult = buff_manager.get_mult("heal")` + `actual_heal = int(amount * heal_mult)`。
- **遗漏**：`effect_resolver._resolve_heal()` 原有的 `heal_mult = target.buff_manager.get_mult("heal")` + `final_heal = int(base_heal * heal_mult)` 未删除。
- **结果**：`_resolve_heal` 乘一次 `heal_mult` → 传入 `heal()` → `heal()` 内部又乘一次 `heal_mult` → 倍率被乘了两次。若 `heal_mult = 1.5`，实际治疗量 = `base * 1.5 * 1.5 = base * 2.25` 而非 `base * 1.5`。
- **修复**：简化 `_resolve_heal` 为只传基础值 `target.heal(base_heal)`，倍率修正完全由 `heal()` 内部管线处理。同时新增 `HOOK_ON_HEAL` 钩子让治疗可被反应效果注入。

### 隐蔽性佐证

- 该 bug 在第一次涌现式审计（10 步重构）中未发现，在二次审计中因审查治疗效果钩子链时才暴露。
- 编译通过（Godot headless `--import` 无错误），两端代码各自看都"正确"。
- 若非二次审计逐行审查 `_resolve_heal` 和 `heal()` 的调用关系，该 bug 可能持续到运行时数值异常才被发现。

### 技能同步

该 bug 模式已同步更新到 `godot-gdscript-code-audit` 技能的"常见 Bug 模式"章节（由 background-evolve-skills 子代理完成），本经验文档与技能互补——技能供主动加载，经验供自动检索注入。