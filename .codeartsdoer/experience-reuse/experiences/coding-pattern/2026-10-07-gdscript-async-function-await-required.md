---
id: 2026-10-07-gdscript-async-function-await-required
title: GDScript 4 async function 必须用 await 调用否则报错
category: coding-pattern
nature: pitfall
created_at: 2026-10-07T03:29:35
updated_at: 2026-10-08T00:00:57
tags: [gdscript, godot, async, await, coroutine]
keywords: [gdscript, godot, async, await, coroutine, "Trying to call an async function without await", play_card, SceneTree]
problem_patterns: ["Trying to call an async function without \"await\"", "GDScript backtrace showing _run caller"]
source_sessions: [ses_eedc76bc9ffew0KYelUlNlq27X]
project: card
severity: high
quality_score: 85
hit_count: 3
last_hit_at: 2026-11-02T20:16:19
low_quality_hit_count: 0
tier: S
related_experiences: []
---

# GDScript 4 async function 必须用 await 调用否则报错

## Scenario

在 Godot 4 GDScript 中调用一个内部使用了 `await` 的函数（即协程/async function）时，调用方必须也用 `await` 关键字。常见触发场景：

1. 在 SceneTree 测试脚本中调用游戏内 async 方法（如 `battle_controller.play_card(...)`）。
2. 在同步回调里调用一个含 `await tween.finished` 的方法。
3. 把 async 方法作为 Callable 传给信号连接（`.connect`）或 `call_deferred`。

## Key Signals

运行时立即报错，错误消息非常明确：

```
SCRIPT ERROR: Trying to call an async function without "await".
   at: _run (res://scripts/_tmp_play.gd:42)
   GDScript backtrace (most recent call first):
       [0] _run (res://scripts/_tmp_play.gd:42)
       [1] _wait_frames (res://scripts/_tmp_play.gd:72)
```

特征：
- 错误类型是 `SCRIPT ERROR`，不是编译错误（编译能过，运行时才报）。
- 消息固定为 `Trying to call an async function without "await"`。
- backtrace 指向调用方那一行，不指向被调用的 async 函数内部。

## Essence

GDScript 4 的协程语义：**一个函数体里只要出现 `await`，它就变成 async function；调用 async function 必须用 `await`，否则引擎拒绝执行**。这是语言规范的强制约束，不是警告，不是可选。

与 Python 不同：Python 的 `async def` 函数不用 `await` 调用会返回一个 coroutine 对象（不报错，只是不执行）；GDScript 4 直接报错阻止。

与 GDScript 3 不同：GDScript 3 用 `yield` 且语义更宽松；GDScript 4 改用 `await` 并收紧为强制。

## Approach

**错误用法**（报错）：
```gdscript
func _run():
    battle_controller.play_card(card, target)  # ❌ play_card 内部有 await，报错
```

**正确用法**：
```gdscript
func _run():
    await battle_controller.play_card(card, target)  # ✅
```

**判断一个函数是否需要 await 调用**：
1. 读函数体，看是否含 `await` 关键字。
2. 若含 `await`，调用方必须 `await`。
3. 若函数链中某层调用 await 了但本层不 await，本层也会变成 async，调用本层的地方也要 await（传染性）。

**信号连接场景**：信号回调若是 async，不能直接 `.connect(async_func)`，需包装：
```gdscript
some_signal.connect(func(): await async_func())  # lambda 包装
```

## Faster Next Time

- 看到错误消息 `Trying to call an async function without "await"` → 立即在调用点加 `await`，不要怀疑其他原因。
- 写测试脚本调用游戏内方法前，先 grep 该方法体是否含 `await`：`grep -n "await" scripts/xxx.gd`。
- IDE/godot LSP 不会静态报这个错，只能在运行时发现；所以测试脚本要尽早跑一次触达该调用。
- 把"被调方法是否 async"作为代码审查 checklist 的一项，尤其跨模块调用。

## Applicability Boundaries

- **适用**：Godot 4.x GDScript；任何含 `await` 的函数被调用时。
- **不适用**：GDScript 3.x（用 `yield`，语义不同）；C# 绑定（C# 用标准 async/await，由 .NET 处理）；纯同步函数（无 `await` 体）。
- **边界**：`await` 一个非 async 函数是合法的（只是没效果），不会报错；只有反过来才报错。

## Evidence or Examples

本项目 trace 中的真实触发：

```
=== 游玩测试开始 ===
牌组: 10 张
玩家回合
战斗已加载
敌人: 暗影刺客 15/15
手牌: 5 张
--- 第1回合 ---
SCRIPT ERROR: Trying to call an async function without "await".
   at: _run (res://scripts/_tmp_play.gd:42)
```

`scripts/battle/battle_controller.gd` 的 `play_card` 内部 `await` 了卡牌飞向中央的 tween，因此是 async。测试脚本 `_tmp_play.gd:42` 直接 `battle_controller.play_card(card, target)` 触发报错。修复为 `await battle_controller.play_card(card, target)` 后通过。

同 trace 中还出现两个相关属性访问错误（非 async 问题，但同属"调用游戏内方法时踩坑"）：
- `Invalid access to property or key 'enemy_name' on a base object of type 'RefCounted (EnemyUnit)'` → EnemyUnit 包装了 EnemyData，正确路径是 `enemy.data.name`。
- `Invalid access to property or key 'card_name' on a base object of type 'RefCounted (CardData)'` → CardData 用 `name` 不是 `card_name`。
这两条是项目特定的包装模式，不单独建经验，但提示：写测试脚本调用游戏内对象前，先确认属性路径。