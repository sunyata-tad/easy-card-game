---
id: 2026-10-29-flag-gated-dead-code-identification
title: 布尔标志门控的死代码识别——use_new_flow=true 时 if not use_new_flow 包裹的旧流程分支永不执行
category: coding-pattern
nature: methodology
created_at: 2026-10-29T18:28:48
updated_at: 2026-10-29T18:47:11
tags: [dead-code, feature-flag, cleanup, refactor, GDScript]
keywords: 死代码, feature flag, use_new_flow, 布尔标志, 门控, 旧流程, if not, 代码清理, 重构, GDScript, 不可达分支, 标志迁移
problem_patterns: 布尔标志切换后旧流程代码永不执行但未清理, if not use_new_flow 包裹的代码块在标志为true时是死代码
source_sessions: ses_e78d4b5a9ffeymjD5UB9VfXpSK
project: card
severity: low
quality_score: 80
hit_count: 1
last_hit_at: 2026-11-01T19:29:49
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-26-gdscript-dead-code-three-patterns, 2026-09-09-dead-code-removal-systematic-flow]
---

# 布尔标志门控的死代码识别——use_new_flow=true 时 if not use_new_flow 包裹的旧流程分支永不执行

## Scenario
项目重构时引入布尔标志（如 `use_new_flow = true`）渐进迁移到新流程。标志设为 `true` 后，所有 `if not use_new_flow:` 包裹的旧流程代码变为死代码——永不执行但仍占据文件空间、增加阅读负担、可能被误修改。这类死代码不会产生编译错误或警告（GDScript 无未使用检测），需人工识别清理。与 `has_method` 守卫的不可达 fallback 不同，标志门控是显式布尔条件，更容易识别但也更容易被忽视——因为它看起来像正常的条件逻辑而非死代码。

## Key Signals
- 代码中有 `if not <flag>:` 或 `if <flag> == false:` 包裹的代码块。
- 该标志在项目中被硬编码为 `true`（或运行时始终为 `true`，无动态切换逻辑）。
- 新流程已稳定运行、旧流程不再需要回退。
- grep 标志名只出现在：① 声明处（`var use_new_flow = true`）、② `if use_new_flow:` 正向分支、③ `if not use_new_flow:` 旧分支——没有动态赋值。

## Essence
布尔标志门控的死代码是一种**隐蔽但易识别**的死代码模式：

```
# 标志硬编码为 true
var use_new_flow = true

func play_card():
    if use_new_flow:
        _new_play_card_flow()  # ← 永远执行
    if not use_new_flow:
        _old_play_card_flow()  # ← 永不执行，死代码
```

与已有死代码模式（孤立信号链、has_method 不可达 fallback、孤立子系统）的区别：
- **标志门控**是显式布尔条件，grep 标志名即可定位所有引用。
- **has_method fallback** 是鸭子类型守卫，需确认 `.tscn` 是否提供方法才能判断可达性。
- 标志门控的清理更安全：确认标志不再动态切换后，直接删除旧分支即可。

## Approach
1. **grep 标志变量名**，找到所有引用点：
   ```bash
   grep -rn "use_new_flow" scripts/
   ```

2. **确认标志值**：
   - 若硬编码为 `true`（`var use_new_flow = true`），则 `if not use_new_flow:` 分支是死代码。
   - 若有动态赋值（`use_new_flow = some_condition`），需确认运行时是否始终为 `true`。
   - 若仅在配置/设置中切换，确认当前配置下是否恒为 `true`。

3. **删除死代码分支**：
   - 删除 `if not use_new_flow:` 及其内部所有代码。
   - 若 `if use_new_flow:` 条件也不再需要（标志恒为 true），删除条件包装，保留内部代码：
     ```gdscript
     # 删除前
     if use_new_flow:
         _new_play_card_flow()
     # 删除后
     _new_play_card_flow()
     ```

4. **删除标志声明**（若不再有任何引用）。

5. **验证**：编译通过 + 运行新流程测试确认功能不受影响。

## Faster Next Time
- **迁移完成后立即清理**：不要把标志门控死代码留到下次重构——它会持续增加阅读负担和误修改风险。
- **grep 标志名快速定位**：`grep -rn "use_new_flow" scripts/` 一步找到所有引用，无需逐文件目检。
- **确认无动态切换**：grep 标志名时检查是否有赋值操作（`use_new_flow =`），若无则标志是常量，清理安全。
- **用增量提交**：先删旧分支提交，再删条件包装提交，出问题可定位是哪步。

## Applicability Boundaries
- **适用**：任何语言中使用布尔标志渐进迁移的项目；标志已确定为最终值（恒 true/false）、旧流程不再需要回退；GDScript/Python/JS 等无编译期未使用检测的语言。
- **不适用**：标志仍需动态切换（如运行时配置、A/B 测试、平台差异）；迁移尚未完成（旧流程仍需保留作为 fallback）；标志有副作用（删除前确认旧流程无注册/连接/资源加载等副作用需一并清理）。
- **与已有经验的关系**：本经验是 `2026-10-26-gdscript-dead-code-three-patterns` 的补充——该经验覆盖孤立信号链、has_method 不可达 fallback、孤立子系统三种模式，本经验补充第四种：标志门控死代码。

## Evidence or Examples
- 项目 `card`（Godot 4 卡牌游戏）中 `use_new_flow = true` 硬编码为 true。`if not use_new_flow:` 包裹的旧出牌流程（`_old_play_card_flow`、旧 UI 更新逻辑、旧信号连接）在新流程稳定后仍保留在 `battle_controller.gd` / `ui_controller.gd` 中。通过 `grep -rn "use_new_flow" scripts/` 定位所有引用，确认无动态赋值后，删除旧分支和标志声明，编译通过、新流程测试不受影响。