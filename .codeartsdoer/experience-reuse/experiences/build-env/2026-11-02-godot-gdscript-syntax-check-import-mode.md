---
id: 2026-11-02-godot-gdscript-syntax-check-import-mode
title: GDScript 语法检查须用 `--headless --import`——`--quit-after` 依赖类缓存会漏报，删缓存+headless 会产生假阳性
category: build-env
nature: pitfall
created_at: 2026-11-02T01:49:53
updated_at: 2026-11-02T02:39:53
tags: [Godot 4, GDScript, 语法检查, CLI, class_name, global_script_class_cache, --import]
keywords: [Godot 4, GDScript, syntax check, --headless, --import, --quit-after, global_script_class_cache.cfg, class_name, Could not find type, Parse Error, 假阳性, 漏报, 级联错误, 全局类注册]
problem_patterns: [--quit-after 漏报修改后的脚本错误, 删除类缓存后 headless 报 Could not find type 假阳性, 编辑器 quit-after 中止扫描线程缓存未重建]
source_sessions: [ses_e67d18210ffeZKs64S6VcMre6f]
project: card
severity: medium
quality_score: 92
utility_score: 91
hit_count: 2
last_hit_at: 2026-11-02T20:16:19
low_quality_hit_count: 0
tier: S
related_experiences:
  - 2026-10-30-godot-quit-after-frame-count-not-seconds
  - 2026-10-07-gdscript-type-inference-failure-explicit-type
  - 2026-11-01-godot-autoload-parse-error-socket-refused
---

# GDScript 语法检查须用 `--headless --import`——`--quit-after` 依赖类缓存会漏报，删缓存+headless 会产生假阳性

## Scenario

修改了若干 `.gd` 文件后，想用 Godot CLI 快速检查是否有语法/编译错误（不打开编辑器）。直觉做法是 `--headless --quit-after N` 启动游戏几秒后退出，看 stderr 有无脚本加载错误。但这在 Godot 4.x 下**不可靠**：可能漏报刚修改的错误，也可能在删缓存后报出一堆假阳性级联错误，两种情况都会误导判断。需要一个稳定、能暴露真实错误的 CLI 检查模式。

## Key Signals

1. **`--headless --quit-after 3` 输出只有 2-3 行启动 banner，无任何脚本错误**——但刚修改的文件确实有语法错误。这是因为引擎复用了 `.godot/global_script_class_cache.cfg` 缓存的旧编译结果，未重新编译修改过的脚本。
2. **删除 `.godot/global_script_class_cache.cfg` 后再跑 `--headless --quit-after N`**——爆出大量 `SCRIPT ERROR: Parse Error: Could not find type "CardDatabase" in the current scope.`、`Identifier "CardDatabase" not declared` 等错误，集中在 `game_data.gd`、`game_manager.gd` 等依赖全局类的文件。但这些类型**确实有 `class_name` 声明**，错误是 class_name 注册顺序的瞬态，**并非真实语法错误**（假阳性）。
3. **`--editor --quit-after 30` 试图让编辑器重建缓存**——日志出现 `WARNING: Scan thread aborted...`，扫描线程被 `--quit-after` 提前中止，缓存仍未重建。
4. **`--headless --import`**——日志依次打印 `first_scan_filesystem` → `update_scripts_classes`（逐个列出 `BattleController`、`UIController`、`ClashArrow` 等类名注册成功）→ 随后触发真实编译，此时输出的 `Parse Error` 才是**真实错误**。

## Essence

Godot 4 的全局类（`class_name X`）注册结果缓存在 `.godot/global_script_class_cache.cfg`。脚本编译依赖这个注册表来解析跨文件的类型引用。三种 CLI 模式的行为差异：

| 模式 | 类缓存状态 | 行为 | 可靠性 |
|------|-----------|------|--------|
| `--headless --quit-after N`（缓存存在） | 复用旧缓存 | 跳过未修改脚本的重新编译 | **漏报**修改后的错误 |
| `--headless --quit-after N`（缓存已删） | 无缓存，headless 不主动重建 | class_name 按文件扫描顺序注册，依赖排序错乱 | **假阳性**级联错误 |
| `--editor --quit-after N` | 试图重建 | 扫描线程被 quit-after 中止 | 缓存未重建 |
| `--headless --import` | 强制重建 | 先 `update_scripts_classes` 正确注册全部全局类，再编译 | **暴露真实错误** |

`--import` 是 Godot 4 专用的"导入资源 + 注册全局类后自动退出"模式，它完整执行 `first_scan_filesystem` 和 `update_scripts_classes` 两个阶段，不依赖 `--quit-after` 的帧数退出，因此扫描线程不会被提前中止，类注册顺序正确，后续编译报错即为真实错误。

## Approach

1. **检查 GDScript 语法错误的可靠命令**：
   ```bash
   "Godot_console.exe" --path "<project>" --headless --import 2>&1 | tee check.log
   ```
   - `--headless`：无窗口运行
   - `--import`：强制扫描文件系统 + 注册全局类 + 编译，完成后自动退出
   - 不加 `--quit-after`：让 `--import` 自行完成退出，避免中止扫描线程

2. **判读日志**：
   - `update_scripts_classes` 阶段列出的类名 = 注册成功的全局类
   - 该阶段**之后**出现的 `SCRIPT ERROR: Parse Error` = 真实错误，按 `at: GDScript::reload (res://path/file.gd:LINE)` 定位
   - `Failed to compile depended scripts` = 被依赖脚本本身有错，根因在依赖文件而非当前文件

3. **不要用以下方式做语法检查**：
   - ❌ `--headless --quit-after 3`（缓存存在时漏报，缓存删除后假阳性）
   - ❌ 删除 `.godot/global_script_class_cache.cfg` 后跑 `--headless --quit-after N`（class_name 扫描顺序错乱，报一堆 `Could not find type` 假阳性）
   - ❌ `--editor --quit-after N`（扫描线程被中止，缓存未重建）

4. **若需同时检查场景加载错误**：`--import` 主要触发脚本编译；场景相关错误可在 `--import` 完成后，再用正常 `--headless --quit-after <足够帧数>` 跑一次（此时缓存已正确重建），检查场景实例化错误。

5. **区分假阳性与真实错误**：
   - 假阳性特征：`Could not find type "X"` / `Identifier "X" not declared`，但 `X` 在某 `.gd` 文件中有 `class_name X` 声明 → 检查方式：`grep -r "class_name X"` 能找到 → 是扫描顺序问题，换用 `--import`
   - 真实错误特征：`Parse Error` 指向具体行的具体语法/类型问题，且该行代码确实有问题

## Faster Next Time

- **第一反应**：检查 GDScript 语法用 `--headless --import`，不要用 `--headless --quit-after N`。
- **看到 `Could not find type "X"` 但 `X` 有 `class_name` 声明**：立刻判定为类缓存/扫描顺序问题，换 `--import`，不要去"修复"这些假阳性。
- **`--headless --quit-after N` 报无错但改动确实可能有问题**：不要相信"无错"，缓存可能未失效，换 `--import` 复查。
- **`--import` 日志里 `update_scripts_classes` 阶段没列出某个类**：说明该类的 `class_name` 声明文件本身有语法错误导致注册失败，先查该文件。
- **`Failed to compile depended scripts`**：根因在依赖文件，顺着依赖链找第一个报 `Parse Error` 的文件。
- **`--import` 完成后缓存已重建**，后续正常 `--headless` 运行不再需要删缓存。

## Applicability Boundaries

- **适用**：Godot 4.x CLI 检查 GDScript 脚本语法/编译错误（含 `class_name` 跨文件引用、类型推断、信号声明等）。
- **适用**：项目使用 `class_name` 全局类且存在跨文件类型依赖（无 `class_name` 的纯局部脚本项目，`--quit-after` 漏报风险较低，但仍推荐 `--import`）。
- **不适用**：需要真实渲染驱动的 UI 布局验证（`--import` 不运行场景，需用非 headless 或 `--headless` + 脚本入口运行场景，见 `2026-10-28-godot-scenetree-screenshot-correct-pattern`）。
- **不适用**：运行时逻辑错误（`--import` 只做编译期检查，不执行 `_ready`/`_process`）。
- **Godot 版本**：`--import` 是 Godot 4.x 参数；Godot 3.x 用 `--import` 语义不同，需另查。
- **边界**：`--import` 仍可能因某些资源导入失败而中断后续编译检查，若日志出现资源导入错误，需先解决资源问题再复查脚本错误。

## Evidence or Examples

本项目（Godot 4.7.1 卡牌游戏 `card`）检查三个目标文件的语法错误：

**错误方式 1——`--headless --quit-after 3`（缓存存在）**：
```
Godot Engine v4.7.1.stable.mono.official.a13da4feb
[TestDriver] Failed to listen on port 9876: error 22
```
仅 3 行，无脚本错误 → **漏报**。实际 `ui_controller.gd` 第 1912 行有类型推断错误。

**错误方式 2——删除 `global_script_class_cache.cfg` 后 `--headless --quit-after N`**：
```
SCRIPT ERROR: Parse Error: Could not find type "CardDatabase" in the current scope.
   at: GDScript::reload (res://scripts/game_data.gd:21)
SCRIPT ERROR: Parse Error: Could not find type "EnemyDatabase" in the current scope.
   at: GDScript::reload (res://scripts/game_data.gd:22)
...（数十条级联错误）
```
`CardDatabase`/`EnemyDatabase` 等均有 `class_name` 声明（`scripts/card_database.gd:7`、`scripts/enemy_database.gd:3`），错误是扫描顺序瞬态 → **假阳性**。

**错误方式 3——`--editor --quit-after 30`**：
```
WARNING: Scan thread aborted...
   at: _notification (editor/file_system/editor_file_system.cpp:1757)
```
扫描线程被 `--quit-after` 中止，缓存未重建。

**正确方式——`--headless --import`**：
```
[  50% ] first_scan_filesystem | 正在创建自动加载脚本……
[ DONE ] first_scan_filesystem
[  0% ] update_scripts_classes | Started 正在注册全局类……
[  0% ] update_scripts_classes | BattleController
[ 14% ] update_scripts_classes | UIController
[ 42% ] update_scripts_classes | CardUI
[ 57% ] update_scripts_classes | ClashArrow
[ DONE ] update_scripts_classes
...（随后输出真实 Parse Error）
```
全局类正确注册后，暴露 `ui_controller.gd:1912` 的真实类型推断错误（`var total_w := card_size_a.x + gap + card_size_b.x` 推断失败，根因是 `card_size_a`/`card_size_b` 缺显式类型注解，属 `2026-10-07-gdscript-type-inference-failure-explicit-type` 模式的新实例）。