---
id: 2026-10-30-godot-headless-regression-test-timeout
title: Godot headless 回归测试帧数估算与编写模式
category: testing
nature: methodology
created_at: 2026-10-30T16:47:20
updated_at: 2026-10-30T16:47:20
tags: [Godot, headless, regression-test, timeout, frame-budget]
keywords: [Godot headless, --quit-after, frame budget, regression test, timeout, animation await, test ordering, signal counter, Dictionary wrapper]
problem_patterns: [insufficient-frame-budget-for-async-test, test-ordering-without-timeout-guard]
source_sessions: [ses_e74db77ecffeNxQ4H3bGBzbWFf]
project: card
severity: medium
quality_score: 85
hit_count: 3
last_hit_at: 2026-11-02T14:02:31
low_quality_hit_count: 0
tier: S
related_experiences: []
---

# Godot headless 回归测试帧数估算与编写模式

## Scenario
用 Godot headless 模式（`godot --headless --quit-after <N>`）运行回归测试。测试中包含完整战斗结算流程（含动画 `await`、多回合、信号驱动的异步流程）。帧数 N 不足时测试未执行完就被强制退出，表现为测试"超时"或静默未跑完。

## Key Signals
- `--quit-after 1500`（≈25秒）时部分测试未完成，结算类测试超时。
- 测试报告中结算相关用例缺失或断言未触发（静默跳过）。
- 增加到 `--quit-after 3000` 后全部通过。

## Essence
Godot headless 模式下 `--quit-after N` 在 N 帧后强制退出进程。涉及动画 `await`、多回合结算的测试需要足够的帧预算。帧数估算易被低估，因为：
1. 动画 `await` 在 headless 下仍消耗帧（非零耗时）。
2. 信号驱动的异步流程每步等待都消耗帧。
3. 多个测试串行执行，帧数是累加的。

估算思路：单测试帧预算 ≈ (动画/await 步数 × 每步帧数) + 安全余量；总帧数 = Σ单测试 + 全局余量。

## Approach
1. **测试独立性**：每个测试函数独立验证一个修复，不依赖其他测试的执行顺序或状态。
2. **结算测试放后面**：涉及完整结算流程的耗时测试排在快速测试之后，便于早期发现简单回归。
3. **帧数估算**：
   - 先用较大帧数（如 5000）跑通，记录实际消耗。
   - 再收紧到实际消耗 × 1.5 作为安全帧数。
4. **闭包计数器用字典包装**：统计信号发射次数时用 `{"count": 0}` 而非 `var count = 0`（GDScript 值类型闭包捕获是副本，详见相关经验）。
5. **超时保护**：每个异步测试设内部超时计时器，超时主动 fail 而非静默挂起。

## Faster Next Time
- 帧数估算公式：(动画步数 × 60帧/步) × 测试数 × 1.5 安全系数。
- 结算类测试默认帧预算 ≥ 300 帧/测试；全 suite 起步 3000 帧。
- 测试静默未跑完时，第一步检查 `--quit-after` 帧数是否足够，而非怀疑测试逻辑。

## Applicability Boundaries
- **适用**：Godot 4 headless 模式回归测试，含动画/异步结算流程。
- **不适用**：纯单元测试（无动画、无 await，帧消耗极低）；非 Godot 测试框架。
- **注意**：headless 下动画帧消耗可能与编辑器/真机不同，估算后需实测验证。

## Evidence or Examples
- 项目 `card` 的 `test_regression.gd` 17 项测试，`--quit-after 1500` 不足，`3000` 全通过。结算测试（含多回合动画 await）排在快速测试之后。
- 信号计数器用 `{"count": 0}` 字典包装，避免 GDScript 值类型闭包捕获副本陷阱。