---
id: 2026-11-02-godot-autoload-stale-reference-socket-hang
title: Godot project.godot autoload 引用已删除文件导致启动报错与 socket 卡住
category: debugging
nature: pitfall
created_at: 2026-11-02T22:09:57
updated_at: 2026-11-02T22:22:02
tags: [godot, autoload, project-godot, socket, startup-error, stale-reference, construct-failure-no-exit]
keywords: [autoload, project.godot, test_driver.gd, socket-hang, GDScriptInstance, 失效引用, 启动报错, TestDriver, autoload 段, stale-reference, 构造失败不退出, Error constructing GDScriptInstance, 删除文件未同步配置]
problem_patterns: [stale-autoload-after-file-delete, socket-listen-fail-silently, construct-fail-but-process-continues]
source_sessions: [ses_e63709ebdffestLsKLkQfokU5B]
project: card
severity: medium
quality_score: 82
utility_score: 80
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-11-01-godot-autoload-parse-error-socket-refused
  - 2026-11-02-autoload-missing-silent-callback-dump-tree-diagnosis
---

# Godot project.godot autoload 引用已删除文件导致启动报错与 socket 卡住

## Scenario

在 Godot 项目中删除了某个 autoload 脚本文件（如 `scripts/test/test_driver.gd`），但没有同步移除 `project.godot` 里 `[autoload]` 段的引用行。之后启动游戏或测试场景时出现报错，且如果该 autoload 原本会监听 socket 端口，可能导致 socket 监听卡住、测试脚本超时。

## Key Signals

- **启动时报错**：`ERROR: Error constructing a GDScriptInstance: 'RefCounted(xxx.gd)::_init': Method expected 1 argument(s), but called with 0` + `SCRIPT ERROR: Invalid call to function 'new' in base 'GDScript'. Expected 1 argument(s).`
- **socket 监听异常**：`[TestDriver] Socket server listening on port 9876` 出现在不该出现的场景（autoload 已删除但 project.godot 仍引用），或测试脚本连接 socket 超时
- **误导信号**：报错指向某个业务类的 `_init` 参数不匹配，容易误以为是测试代码构造方式错误，实际根因是 autoload 引用了已删除的文件，Godot 尝试构造实例时失败
- **隐蔽性**：Godot 不会因为 autoload 构造失败而直接退出，而是报错后继续运行，导致问题表现为后续的 socket 卡住或超时，而非启动失败

## Essence

`project.godot` 的 `[autoload]` 段是 Godot 启动时自动加载的全局脚本列表。当引用的文件被删除后：

1. Godot 启动时尝试加载并实例化该 autoload，文件不存在 → 构造失败 → 报 `Error constructing GDScriptInstance`
2. Godot **不会**因此终止启动，而是继续运行（这是隐蔽性的来源）
3. 若该 autoload 原本在 `_init`/`_ready` 中启动 socket server，构造失败意味着 socket 逻辑未执行，但端口可能被之前残留的进程占用，或后续测试脚本预期该 socket 存在而无限等待

**根因链**：删除文件 → 未同步 project.godot → autoload 构造失败 → 报错但不退出 → socket 未启动/卡住 → 测试超时

## Approach

1. **确认症状**：启动时看到 `Error constructing GDScriptInstance` + 测试脚本 socket 连接超时
2. **检查 project.godot**：打开 `project.godot`，查看 `[autoload]` 段，逐一确认每个引用的文件路径是否存在
3. **修复**：移除引用已删除文件的 autoload 行（如 `TestDriver="*res://scripts/test/test_driver.gd"`）
4. **验证**：重新启动确认无 `Error constructing GDScriptInstance` 报错，且 socket 行为正常
5. **预防**：删除 autoload 脚本文件时，同步检查并移除 `project.godot` 的 `[autoload]` 引用

## Faster Next Time

- **删除任何 `scripts/` 下的文件前**：先 grep `project.godot` 确认它是否被 `[autoload]` 引用，若是则同步移除
- **测试脚本超时排查顺序**：先看启动日志有无 `Error constructing GDScriptInstance` → 再查 socket 端口占用 → 再查脚本本身逻辑
- **识别隐蔽性**：Godot autoload 构造失败不退出是已知行为，看到相关报错不要假设"既然启动了就没问题"

## Applicability Boundaries

- **适用**：Godot 4.x 项目，删除了 autoload 脚本后出现启动报错或测试超时
- **不适用**：autoload 文件存在但 `_init` 逻辑错误（那是代码 bug 非失效引用）；非 Godot 项目
- **边界**：Godot 的"构造失败不退出"行为在不同版本可能不同，4.7.1 实测为报错后继续运行

## Evidence or Examples

- **项目实例**：删除了 `scripts/test/test_driver.gd`（TestDriver autoload），但 `project.godot` 第 28 行仍为 `TestDriver="*res://scripts/test/test_driver.gd"`
- **症状**：运行测试场景时输出：
  ```
  ERROR: Error constructing a GDScriptInstance: 'RefCounted(ui_controller.gd)::_init': Method expected 1 argument(s), but called with 0
  SCRIPT ERROR: Invalid call to function 'new' in base 'GDScript'. Expected 1 argument(s).
  ```
  随后测试脚本 60 秒超时
- **修复**：移除 `project.godot` 里的 `TestDriver="*res://scripts/test/test_driver.gd"` 行
- **注意**：报错信息指向 `ui_controller.gd::_init` 而非 `test_driver.gd`，是因为测试代码尝试 `UIController.new()` 时参数不匹配，这是另一个问题；autoload 失效引用是独立的启动期问题，两者同时出现时容易混淆