---
id: 2026-10-30-hook-registered-but-never-triggered-dead-code
title: 钩子已注册但从未触发——注册存活而执行死亡的隐蔽死代码模式
category: coding-pattern
nature: pitfall
created_at: 2026-10-30T12:57:58
updated_at: 2026-10-30T13:10:30
tags: [死代码, 钩子注册, 未触发, HookChain, GDScript]
keywords: [hook registered but never triggered, dead code, HookChain, register without trigger, HOOK_CALC_BLOCK, dexterity, grep trigger, registration alive execution dead, inverse of signal unconnected, custom hook system, callback never executes]
problem_patterns: [注册了钩子回调但无trigger调用点导致回调永不执行, grep注册点无法发现因注册代码确实存在需grep触发点]
source_sessions: [ses_e781640d3ffek5vRYUnOCuRQ0u]
project: card
severity: medium
quality_score: 80
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-26-gdscript-dead-code-three-patterns
  - 2026-10-16-effect-system-three-layer-hook-chain-architecture
  - 2026-10-06-godot-signal-defined-but-unconnected-feedback-gap
  - 2026-10-30-dead-code-removal-hidden-side-effects
---

# 钩子已注册但从未触发——注册存活而执行死亡的隐蔽死代码模式

## Scenario

在使用自定义钩子链（`HookChain`）的系统中，buff/效果通过 `hook_chain.register(hook_name, callback, priority, id)` 注册回调，系统在计算流程中通过 `hook_chain.trigger(hook_name, value, context)` 触发钩子链。当某个钩子**被注册但从未被触发**时，注册的回调代码在注册时执行（将回调加入链表），但回调本身**永远不会被调用**——这是"注册存活、执行死亡"的死代码。

本场景：`HOOK_CALC_BLOCK` 钩子。dexterity（敏捷）buff 在 `_init` 中通过 `hook_chain.register(HOOK_CALC_BLOCK, _dexterity_block_cb, ...)` 注册了格挡计算回调，但全项目没有任何代码调用 `hook_chain.trigger(HOOK_CALC_BLOCK, ...)`。dexterity 实际通过 `get_dexterity()` → `get_total_block()` 直接影响格挡值，而非通过钩子链。注册的回调 `_dexterity_block_cb` 是死代码——它存在于内存中的钩子链表里，但永远不会被执行。

## Key Signals

1. **grep 注册点有命中，grep 触发点零命中**：`grep "HOOK_CALC_BLOCK"` 找到 `register(HOOK_CALC_BLOCK, ...)`，但 `grep "trigger.*HOOK_CALC_BLOCK"` 零结果——钩子被注册但从未触发。
2. **功能正常但注册回调内有未执行逻辑**：dexterity 的格挡功能正常工作（通过 `get_dexterity()` 路径），但 `_dexterity_block_cb` 内的逻辑从未执行——若在回调内加 `print()` 调试，永远不会输出。
3. **两套机制做同一件事**：dexterity 同时有"钩子注册路径"（`register(HOOK_CALC_BLOCK, ...)`）和"直接调用路径"（`get_dexterity()` → `get_total_block()`），后者实际生效，前者是遗留——这是"旧实现被新实现取代但旧注册未清理"的信号。
4. **回调内引用的变量/方法在回调外无其他引用**：`_dexterity_block_cb` 内调用的辅助方法仅被该回调引用——回调不执行则辅助方法也是死代码，形成死代码链。

## Essence

这是与"信号已定义并 emit 但未 connect"**互逆**的死代码模式：

| 模式 | 注册端 | 触发端 | 结果 |
|------|--------|--------|------|
| 信号已 emit 未 connect（已有经验） | 信号被 emit（触发端存在） | 无 connect（监听端缺失） | 事件发出但无人响应 |
| **钩子已 register 未 trigger（本经验）** | 有 register（监听端存在） | 无 trigger（触发端缺失） | 监听就绪但事件永不发出 |

也与"删除定义但调用点残留"**反向**：

| 模式 | 定义/注册 | 调用/触发 | 检测方式 |
|------|-----------|-----------|----------|
| 删除定义留调用点（已有经验） | 定义已删 | 调用点残留 → 运行时崩溃 | grep 调用点发现残留 |
| **注册留存但无触发（本经验）** | 注册存在且执行 | 触发点缺失 → 回调永不执行 | grep 触发点发现零命中 |

**关键区别**：grep 注册点（`register(HOOK_NAME`）**无法发现此问题**——注册代码确实存在且合法。必须 grep **触发点**（`trigger(HOOK_NAME`）并确认非零——这是检测此模式的唯一可靠手段。

**根因**：功能从"钩子链机制"迁移到"直接调用机制"（或从一开始就用了直接调用，钩子注册是冗余的），但旧的钩子注册代码未清理。GDScript 无编译期检查能发现"注册的回调未被触发"——`register()` 调用本身合法，回调签名合法，只是触发点不存在。

## Approach

1. **审计每个钩子常量的 register-trigger 对**：对 `HookRegistry` 中每个 `const HOOK_XXX`：
   - `grep "register.*HOOK_XXX"` 确认有注册点（监听端存在）。
   - `grep "trigger.*HOOK_XXX"` 确认有触发点（触发端存在）。
   - 若注册点非零但触发点为零 → **钩子已注册但从未触发，注册回调是死代码**。
2. **确认功能的实际生效路径**：钩子未触发但功能正常 → 功能走了另一条路径（如直接调用 `get_dexterity()`）。确认实际路径后，删除冗余的钩子注册代码。
3. **删除注册回调及其专属辅助方法**：删除 `register(HOOK_CALC_BLOCK, _cb, ...)` 注册行 → 检查 `_cb` 是否还有其他引用 → 若无则删除 `_cb` 定义 → 检查 `_cb` 内调用的辅助方法是否还有其他引用 → 递归清理。
4. **删除后 grep 闭环**：删除注册后 `grep "HOOK_CALC_BLOCK"` 应仅剩 `HookRegistry` 中的常量定义（若常量本身也无其他引用，可一并删除）。

```gdscript
# 错误：钩子注册了但从未触发，_dexterity_block_cb 是死代码
func _init(hook_chain):
    hook_chain.register(HOOK_CALC_BLOCK, _dexterity_block_cb, 50, "dexterity_block")
    # ↑ 注册执行了，但全项目无 trigger(HOOK_CALC_BLOCK, ...) 调用

func _dexterity_block_cb(value, context):
    return value + _stacks  # ← 永不执行

# 正确：删除冗余注册，dexterity 通过 get_dexterity() 直接生效
func _init(hook_chain):
    pass  # 不注册 HOOK_CALC_BLOCK，格挡通过 get_dexterity() → get_total_block() 计算
```

## Faster Next Time

- **审计清单**：对钩子链系统，定期运行 `for hook in HOOK_CONSTS: grep "trigger.*$hook"` ——任何零命中的钩子都有"注册但未触发"的死代码风险。
- **grep 触发点而非注册点**：发现"功能正常但某钩子注册回调内有复杂逻辑"时，第一步 `grep "trigger.*HOOK_NAME"` 而非 `grep "register.*HOOK_NAME"`——注册存在不代表触发存在。
- **两套机制做同一件事 = 代码异味**：同一功能既有钩子注册路径又有直接调用路径，其中一条必然是死代码——确认实际生效路径后删除另一条。
- **代码审查重点**：审查新增 buff 时，检查它注册的每个钩子是否在计算流程中有对应 `trigger`——若注册的钩子无触发点，注册代码就是死代码。

## Applicability Boundaries

- **适用**：自定义钩子链/事件总线/回调注册表系统（`HookChain`、`EventBus`、`CallbackRegistry`）；GDScript/Python/JS 等动态语言（无编译期检查）；功能从一种机制迁移到另一种机制后旧注册未清理的场景。
- **不适用**：Godot 内置信号系统（信号未 connect 时 `emit` 有运行时开销但无功能影响，且 Godot 4 在 `emit` 未连接信号时无警告——这属于"信号已 emit 未 connect"的已有经验范畴，检测方式相同但机制不同）；静态语言中编译器可检测未使用的注册（取决于框架设计）。
- **与"信号已 emit 未 connect"的区别**：方向相反——前者是"触发端存在、监听端缺失"（信号发出无人听），本经验是"监听端存在、触发端缺失"（监听就绪但事件不发）。检测方式都是 grep 两端对比，但 grep 的目标不同（前者 grep `connect`，后者 grep `trigger`）。
- **与"删除定义留调用点"的区别**：后者是"定义已删、调用残留"导致运行时崩溃（显性），本经验是"注册存在、触发缺失"导致回调永不执行（隐性，无崩溃无报错）。

## Evidence or Examples

项目 `card`（Godot 4 / GDScript 卡牌游戏）的实例：

- **死代码钩子**：`HOOK_CALC_BLOCK` 在 `HookRegistry` 中定义为常量，dexterity buff 在 `_init` 中注册：
  ```gdscript
  hook_chain.register(HOOK_CALC_BLOCK, _dexterity_block_cb, 50, "dexterity_block")
  ```
- **触发点缺失**：`grep -rn "trigger.*HOOK_CALC_BLOCK" scripts/` → 零命中。全项目无任何 `hook_chain.trigger(HOOK_CALC_BLOCK, ...)` 调用。
- **实际生效路径**：dexterity 通过 `player_manager.get_dexterity()` 返回敏捷层数 → `get_total_block()` 将敏捷计入格挡值 → 格挡正常工作。钩子注册路径是冗余的。
- **清理**：删除 dexterity 的 `HOOK_CALC_BLOCK` 注册行 + `_dexterity_block_cb` 方法定义（提交 `6c4a47b0`）。删除后 `grep "HOOK_CALC_BLOCK"` 仅剩 `HookRegistry` 常量定义。
- **发现方式**：在实现来源标注功能（见相关经验 `2026-10-30-source-annotation-callback-separated-from-numeric-hook`）时，审查所有已注册钩子的触发情况，发现 `HOOK_CALC_BLOCK` 注册但未触发。