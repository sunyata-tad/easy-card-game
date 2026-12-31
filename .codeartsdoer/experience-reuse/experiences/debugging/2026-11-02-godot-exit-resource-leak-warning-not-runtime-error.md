---
id: 2026-11-02-godot-exit-resource-leak-warning-not-runtime-error
title: Godot 退出时资源泄漏警告是引擎清理噪声，非运行时错误
category: debugging
nature: pitfall
created_at: 2026-11-02T00:29:52
updated_at: 2026-11-02T00:29:52
tags: [godot, logging, resource-leak, exit-cleanup, false-positive]
keywords: [leaked-at-exit, resources-still-in-use, ObjectDB-instances-leaked, RID-allocations-leaked, Texture-leaked, SCRIPT-ERROR, Parse-Error, quit-after, exit-warning, godot-log-filter]
problem_patterns: [exit-cleanup-warning-mistaken-for-runtime-error, log-noise-burying-real-error]
source_sessions: [ses_e6816181fffeXDZU6u9NwDpQFH]
project: card
severity: low
quality_score: 85
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences: [2026-10-31-godot-non-quit-stdout-capture-console-timeout, 2026-10-30-godot-quit-after-frame-count-not-seconds]
---

# Godot 退出时资源泄漏警告是引擎清理噪声，非运行时错误

## Scenario

在 Godot 4 游戏退出时（无论是 `--quit-after` 自动退出、关闭窗口、还是正常结束），stdout/日志中会出现一批看起来很严重的 `ERROR` 和 `WARNING`：

```
ERROR: 1 RID allocations of type 'N10RendererRD14TextureStorage7TextureE' were leaked at exit.
WARNING: 2 RIDs of type "Texture" were leaked.
   at: finalize (servers/rendering/rendering_device.cpp:8900)
WARNING: 75 ObjectDB instances were leaked at exit (run with `--verbose` for details).
   at: cleanup (core/object/object.cpp:2536)
ERROR: 29 resources still in use at exit (run with --verbose for details).
   at: clear (core/io/resource.cpp:822)
```

调试自动化测试或验证脚本通信时，常需要扫描日志判断"是否有 GDScript 语法错误"。若不过滤这类退出清理警告，会把它们误判为运行时错误，导致误报测试失败、误判通信异常、或浪费时间追查根本不存在的 bug。

## Key Signals

- **退出清理警告的特征**：消息中含 `leaked at exit`、`still in use at exit`、`were leaked`，且 `at:` 堆栈指向引擎内部（`rendering_device.cpp`、`object.cpp`、`resource.cpp`），而非用户脚本。
- **真正的运行时错误特征**：`SCRIPT ERROR`、`Parse Error`、或运行时 `ERROR:` 带用户脚本路径和行号（如 `res://scripts/xxx.gd:42`）。
- **误判信号**：用 `grep -i error` 扫描日志时，退出清理的 `ERROR:` 与运行时 `ERROR:` 无法仅靠关键字区分，必须看消息内容和堆栈位置。
- **时序信号**：退出清理警告总是出现在日志末尾（进程即将退出时），运行时错误出现在游戏运行期间。

## Essence

Godot 4 引擎在进程退出阶段会执行资源清理（finalize/cleanup）。此时场景树已被销毁，但部分资源（纹理 RID、ObjectDB 实例、Resource 引用）的引用计数尚未归零，引擎报告这些"泄漏"。这是引擎退出流程的固有行为，**不代表运行期间存在内存泄漏或功能缺陷**。

这些警告在以下情况尤其常见，且都属于正常现象：
- 用 `--quit-after N` 自动退出（引擎主动终止，来不及完整清理）。
- 测试驱动通过 socket/file 通信触发退出。
- 场景中使用了较多纹理、节点、资源引用。
- 用 `--headless` 运行（渲染设备的清理路径更易触发 RID 警告）。

关键区分：**运行时功能是否正常，取决于运行期间的 `SCRIPT ERROR`/`Parse Error` 和游戏行为，而非退出时的泄漏警告。**

## Approach

日志错误检查的正确流程：

1. **分离退出段**：退出清理警告位于日志末尾。检查错误时，先定位引擎退出标志（如 `--quit-after` 触发后的清理输出），将其后的内容视为退出段。
2. **按消息内容过滤**，而非仅按 `ERROR`/`WARNING` 关键字：
   - 忽略：`leaked at exit`、`still in use at exit`、`were leaked`、`ObjectDB instances were leaked at exit`。
   - 保留：`SCRIPT ERROR`、`Parse Error`、带 `res://` 用户脚本路径的 `ERROR:`。
3. **用 Python 脚本过滤**（避免 shell 管道变量问题）：
   ```python
   import re
   with open(log_path, encoding='utf-8', errors='replace') as f:
       lines = f.readlines()
   exit_noise = re.compile(r'leaked at exit|still in use at exit|were leaked|ObjectDB instances were leaked')
   real_error = re.compile(r'SCRIPT ERROR|Parse Error|ERROR:.*res://')
   for line in lines:
       if exit_noise.search(line):
           continue  # 退出清理噪声，跳过
       if real_error.search(line):
           print('REAL ERROR:', line.strip())
   ```
4. **验证运行时行为**：退出警告不影响功能。若 ping 返回 pong、命令执行成功、截图正常保存，则通信和功能正常，退出警告可忽略。

## Faster Next Time

- **先看运行时输出，再看退出段**：游戏运行期间的 `SCRIPT ERROR`/`Parse Error` 才是真正需要处理的；退出段的 `leaked at exit` 直接跳过。
- **不要用 `grep -i error` 笼统扫描**：这会把退出清理的 `ERROR:` 和运行时 `ERROR:` 混在一起。用消息内容（`leaked at exit` vs `SCRIPT ERROR`）区分。
- **退出警告数量与场景复杂度正相关**：场景中纹理/节点越多，退出时报告的泄漏数量越大，这是正常的，不需要追查。
- **若退出警告伴随运行时 SCRIPT ERROR**：先修运行时错误，退出警告通常会随之消失（因为运行时错误可能导致资源未正确释放）。

## Applicability Boundaries

- **适用**：Godot 4（含 mono 版）退出时的 `leaked at exit` / `still in use at exit` / `ObjectDB instances were leaked` / `RID allocations ... were leaked` 警告。
- **适用**：自动化测试、通信验证、`--quit-after` 场景下扫描日志判断"是否有错误"。
- **不适用**：运行期间（非退出时）出现的资源泄漏警告 —— 那可能是真正的泄漏，需要排查。
- **不适用**：Godot 3 —— 退出清理行为和日志格式不同。
- **不适用**：`SCRIPT ERROR` / `Parse Error` —— 这些是真正的运行时/编译时错误，必须处理。

## Evidence or Examples

本项目（card）socket 通信验证时的实际日志：

```
ERROR: 1 RID allocations of type 'N10RendererRD14TextureStorage7TextureE' were leaked at exit.
WARNING: 2 RIDs of type "Texture" were leaked.
   at: finalize (servers/rendering/rendering_device.cpp:8900)
WARNING: 75 ObjectDB instances were leaked at exit (run with `--verbose` for details).
   at: cleanup (core/object/object.cpp:2536)
ERROR: 29 resources still in use at exit (run with --verbose for details).
   at: clear (core/io/resource.cpp:822)
```

同时运行时输出完全正常：`ping` 返回 `pong`，`get_state` 返回场景结构，`list_buttons` 返回 5 个按钮，截图保存 246KB/240KB，`game_errors: []`。结论：退出警告不影响功能，通信验证通过。

**反例**：若日志中同时出现 `SCRIPT ERROR: ... res://scripts/test/test_driver.gd:123`，则该错误是运行时错误，必须修复；修复后退出警告通常也会减少。