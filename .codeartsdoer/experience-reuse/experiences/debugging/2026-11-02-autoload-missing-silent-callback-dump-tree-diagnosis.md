---
id: 2026-11-02-autoload-missing-silent-callback-dump-tree-diagnosis
title: TestDriver 通信正常但按钮回调静默失败——dump_tree 检查 autoload 齆全性定位 class 缓存缺失
category: debugging
nature: pitfall
created_at: 2026-11-02T02:24:54
updated_at: 2026-11-02T22:22:02
tags: [godot, autoload, dump_tree, TestDriver, silent-failure, class-cache, game_errors]
keywords: [autoload missing, dump_tree, TestDriver, ping pong, click success no effect, game_errors empty, global_script_class_cache, ConfirmationDialog not appear, button callback silent fail, root children inspect]
problem_patterns: [autoload-silent-load-failure-with-testdriver-alive, game-errors-empty-masks-runtime-error, click-emit-success-but-callback-crash]
source_sessions: [ses_e67c4063dffeU5Ys6mojQxwZyc]
project: card
severity: high
quality_score: 90
utility_score: 88
hit_count: 1
last_hit_at: 2026-11-02T14:54:59
low_quality_hit_count: 0
tier: S
related_experiences:
  - 2026-11-01-godot-autoload-parse-error-socket-refused
  - 2026-11-02-godot-autoload-stale-reference-socket-hang
  - 2026-11-02-godot-gdscript-syntax-check-import-mode
  - 2026-10-28-godot-temporary-autoload-verify-global-class-dependent-scene
---

# TestDriver 通信正常但按钮回调静默失败——dump_tree 检查 autoload 齆全性定位 class 缓存缺失

## Scenario

通过 socket TestDriver 驱动游戏做 UI 自动化验证。游戏窗口正常启动、`ping` 返回 `pong`、`click "开始游戏"` 返回 `success: true`，但场景始终不变（仍停在主菜单）、`get_state` 显示 scene 无变化、`game_errors` 为空。反复点击、重启游戏、关闭编辑器均无效。表面一切正常，但按钮回调似乎从未生效。

这是 Godot autoload **部分加载失败**的隐蔽症状：TestDriver 本身加载成功（socket 通），但 GameManager/SaveManager/GameData/CardPoolManager 等业务 autoload 因 `global_script_class_cache` 缺失而静默加载失败，按钮回调内部引用 null autoload 时静默崩溃，既不弹窗也不进入 TestDriver 的 `_error_log`。

## Key Signals

按可信度排序的早期信号：

1. **`click` 返回 `success: true` 但场景不变**：TestDriver 的 `_cmd_click` 只 emit `pressed` 信号就返回成功，不感知回调内部是否崩溃。这是最早的可疑信号，但容易被误读为"按钮逻辑未实现"或"有弹窗遮挡"。
2. **`list_buttons` 无 ConfirmationDialog 但有存档**：已知有存档时点击"开始游戏"应弹出 ConfirmationDialog（`start.gd` 的 `_on_start_pressed` 检查 `SaveManager.has_save()`）。若既无弹窗也无场景切换，说明 `_on_start_pressed` 回调根本没执行到弹窗那一步——回调在入口处就崩溃了（`SaveManager` 为 null）。
3. **`game_errors: []` 不代表游戏无错误**：TestDriver 的 `get_errors` 只返回 TestDriver 内部 `_error_log`（由 TestDriver 自己 `push_error` 填充），**不捕获 GDScript 运行时错误**（null 引用、autoload 缺失、方法调用失败等由引擎抛出的错误）。这是最易误判的信号——空数组给人"游戏正常"的错觉。
4. **`dump_tree` 从 root 遍历是决定性证据**：`dump_tree` 命令以 `get_tree().root` 为起点递归输出节点树。正常情况 root 下应包含 project.godot 中所有 `[autoload]` 节点。本次输出缺失 GameManager、GameData、SaveManager、CardPoolManager 四个节点，一眼即可定位"autoload 未加载"。

误导线索：游戏窗口正常显示主菜单、进程内存正常（332MB）、ping=pong、project.godot autoload 配置完整、按钮 emit 成功——五者都暗示"游戏正常"，掩盖了业务 autoload 静默失败的事实。

## Essence

跨层因果链（症状层 → 根因层）：

```
click "开始游戏" success=true 但场景不变
  └─ Button.pressed 信号 emit 成功，但回调 _on_start_pressed 内部崩溃
      └─ _on_start_pressed 调用 SaveManager.has_save()，SaveManager 为 null
          └─ SaveManager autoload 未实例化（root 下无该节点）
              └─ save_manager.gd 依赖的 class_name（CardData 等）未注册
                  └─ global_script_class_cache 缺失/过期，class_name 跨文件引用解析失败
                      └─ game_data.gd / game_manager.gd / save_manager.gd 编译报 "Could not find type"
```

两个关键认知：

1. **autoload 加载失败是静默的，且是"部分失败"**：非 headless 模式下，某个 autoload 脚本解析错误不会弹窗、不会阻止游戏启动、不会阻止其他 autoload 加载。TestDriver（不依赖业务 class_name）能正常加载并监听 socket，而依赖 CardData/CardDatabase 的业务 autoload 静默失败。这与 `2026-11-01-godot-autoload-parse-error-socket-refused` 的"TestDriver 自身失败致 socket 拒绝"是**互补场景**。
2. **TestDriver 的 `get_errors`/`game_errors` 有作用域限制**：`_error_log` 只在 TestDriver 代码内部显式 `push_error` 时填充。GDScript 运行时错误（引擎层面抛出）不进入该数组。因此 `game_errors: []` 只能说明"TestDriver 没遇到它自己认识的错误"，不能说明"游戏运行时无错误"。

## Approach

"TestDriver 通信正常但按钮回调无效果"的诊断决策树（按优先级执行）：

1. **确认回调是否真的执行**：`click` 后 `get_state` 检查场景/状态是否变化。无变化 → 回调可能静默崩溃，进入步骤 2。
2. **`dump_tree` 检查 autoload 齆全性**（**最关键一步**）：
   ```json
   {"cmd": "dump_tree", "args": {"root": "root", "max_depth": 1}}
   ```
   输出 root 下的一级子节点列表，与 `project.godot` 的 `[autoload]` 段逐一比对。缺失任何 autoload → 该 autoload 加载失败，进入步骤 3。
3. **`--headless --import` 暴露编译错误**（定位根因）：
   ```bash
   "Godot_console.exe" --path "<project>" --headless --import 2>&1
   ```
   在输出中搜索 `SCRIPT ERROR: Parse Error: Could not find type "X"` 和 `Failed to instantiate an autoload`。若出现 `Could not find type` 但 `X` 有 `class_name` 声明 → 是 class 缓存问题（非真实语法错误），`--import` 会自动重建缓存。详见 `2026-11-02-godot-gdscript-syntax-check-import-mode`。
4. **重建缓存后重启验证**：`--headless --import` 完成后，`.godot/global_script_class_cache.cfg` 已重建。正常启动游戏 → `dump_tree` 确认所有 autoload 节点齐全 → `click` 验证回调生效。

## Faster Next Time

- **`click` success=true 但场景不变时，第一反应跑 `dump_tree` 检查 autoload 齆全性**，而不是反复点击、重启、截图。`dump_tree` 一眼就能看出 root 下缺哪些 autoload 节点。
- **不要相信 `game_errors: []`**：它只反映 TestDriver 内部错误，不反映 GDScript 运行时错误。按钮回调静默崩溃时 `game_errors` 照样为空。
- **`ping=pong` 只证明 TestDriver autoload 活着**，不证明其他 autoload 活着。TestDriver 若不依赖业务 class_name，能在业务 autoload 全部失败时独自存活。
- **有存档时点击"开始游戏"应弹 ConfirmationDialog**：若既无弹窗（`list_buttons` 无 type=dialog 项）也无场景切换，几乎可断定 `_on_start_pressed` 回调在入口崩溃（SaveManager 为 null）。
- **autoload 齆全性检查命令**：`dump_tree` max_depth=1 即可，无需深遍历。比对清单直接读 `project.godot` 的 `[autoload]` 段。
- **根因修复**：class 缓存缺失用 `--headless --import` 重建（不要删缓存后跑 `--quit-after`，会报假阳性，见 `2026-11-02-godot-gdscript-syntax-check-import-mode`）。

## Applicability Boundaries

- **适用**：Godot 项目用 TestDriver/socket 做自动化测试，`ping` 通、`click` 返回 success 但游戏状态不变，且 `game_errors` 为空。
- **适用**：怀疑 autoload 部分加载失败但游戏窗口正常显示的场景。
- **不适用**：`ping` 都不通——此时 TestDriver autoload 自身失败，走 `2026-11-01-godot-autoload-parse-error-socket-refused` 的诊断路径（headless 查 TestDriver 脚本错误）。
- **不适用**：`click` 返回 `success: false`（button not found）——这是按钮查找问题，非回调崩溃。
- **不适用**：`game_errors` 非空——已有明确错误，直接按错误信息定位。
- **边界**：`dump_tree` 只能发现"autoload 节点不存在"，不能发现"autoload 节点存在但内部状态错误"。后者需用 `inspect` 命令检查具体属性。
- **边界**：本经验假设 TestDriver 不依赖业务 class_name。若 TestDriver 自身也依赖业务 class（如引用 CardData），则业务 autoload 失败会连带 TestDriver 失败，症状退化为 socket 拒绝。

## Evidence or Examples

本项目（card，Godot 4.7.1）的实际诊断过程：

**症状**——点击"开始游戏"两次，均返回 success=true 但场景不变：
```json
{"cmd":"click","args":{"target":"开始游戏"}} → {"success":true,"data":"clicked: 开始游戏"}
{"cmd":"get_state"} → {"scene":"Control","scene_children":["Background","Overlay","MenuCenter"]}
```
`game_errors: []`，截图确认仍在主菜单，无弹窗。

**决定性证据**——`dump_tree` 从 root 遍历：
```
root [Window]
  UIStyle [Node]
  TransitionManager [Node]
    ... (1 children)
  SettingsManager [Node]
  MCPRuntimeProbe [Node]
  TestDriver [Node]
  Control [Control ...]
    ... (3 children)
```
对比 `project.godot` 的 `[autoload]` 段（应有 GameManager、GameData、SaveManager、CardPoolManager、UIStyle、TransitionManager、SettingsManager、MCPRuntimeProbe、TestDriver 共 9 个），实际 root 下只有 5 个——**缺失 GameManager、GameData、SaveManager、CardPoolManager 四个业务 autoload**。

**根因**——`--headless --import` 输出：
```
SCRIPT ERROR: Parse Error: Could not resolve external class member "card_database".
   at: GDScript::reload (res://scripts/game_manager.gd:131)
ERROR: Failed to instantiate an autoload, script 'res://scripts/game_manager.gd' does not inherit from 'Node'.
SCRIPT ERROR: Parse Error: Could not find type "CardDatabase" in the current scope.
   at: GDScript::reload (res://scripts/game_data.gd:21)
...（game_data.gd、save_manager.gd、card_pool_manager.gd 均报 Could not find type）
```
`CardDatabase`、`CardData`、`EnemyData` 等均有 `class_name` 声明（`scripts/card_database.gd:7`、`scripts/card_data.gd:5`、`scripts/enemy_data.gd:2`），错误是 `global_script_class_cache` 缺失导致的注册失败，非真实语法错误。

**修复**——`--headless --import` 自动重建类缓存后，重启游戏：
```
root [Window]
  GameManager [Node]
  GameData [Node]
  SaveManager [Node]
  CardPoolManager [Node]
  UIStyle [Node]
  TransitionManager [Node]
  SettingsManager [Node]
  MCPRuntimeProbe [Node]
  TestDriver [Node]
  Control [Control ...]
```
9 个 autoload 齐全，点击"开始游戏"正常弹出 ConfirmationDialog，点击"确认"成功进入 MapScreen。

**TestDriver get_errors 限制的证据**——整个诊断过程中 `get_errors` 始终返回 `[]`，尽管游戏内部有 4 个 autoload 加载失败 + 按钮回调 null 引用崩溃。`_cmd_get_errors` 实现（`test_driver.gd:849`）只返回 `_error_log.duplicate()`，而 `_error_log` 仅在 TestDriver 代码内部 `push_error` 时填充。