---
id: 2026-11-02-temporary-autoload-for-script-mode-load-verification
title: "`--script` 模式 load 引用 autoload 的脚本编译失败——临时将检查脚本加为 autoload 验证"
category: build-env
nature: technique
created_at: 2026-11-02T19:39:56
updated_at: 2026-11-02T19:46:04
tags: [Godot 4, autoload, --script, --headless, compile-verification, project-godot, temporary-autoload]
keywords: [Godot 4, autoload, --script, --headless, load, 编译验证, Identifier not found, GameData, project.godot, 临时autoload, 检查脚本, 编译失败, 恢复配置, SceneTree]
problem_patterns: [--script 模式 load 引用 autoload 标识符的项目脚本编译失败, headless 不自动加载非 autoload 脚本无法验证编译, 批量编译检查时被检查脚本依赖 autoload 单例]
source_sessions: [ses_e63f8e54cffenX2InS6E9IbpBk]
project: card-godot
severity: medium
quality_score: 87
hit_count: 1
last_hit_at: 2026-11-23T22:23:49
low_quality_hit_count: 0
tier: S
related_experiences:
  - 2026-10-06-godot-scenetree-script-autoload-identifier-not-found
  - 2026-11-02-godot-gdscript-syntax-check-import-mode
  - 2026-10-06-godot-scenetree-script-autonomous-screenshot-test
  - 2026-10-28-godot-temporary-autoload-verify-global-class-dependent-scene
---

# `--script` 模式 load 引用 autoload 的脚本编译失败——临时将检查脚本加为 autoload 验证

## Scenario

修改了多个项目脚本后，想用 Godot CLI 批量 `load()` 这些脚本确认编译通过（不打开编辑器、不运行游戏）。写一个 `extends SceneTree` 的检查脚本，在 `_init()` 里 `load()` 各目标脚本并打印 OK/FAIL。但部分目标脚本（如 `effect_resolver.gd`、`battle_controller.gd`）在模块顶层引用了 autoload 单例标识符（如 `GameData`、`CardDatabase`）。`--script` 模式下 autoload 不加载，导致被 `load()` 的脚本编译失败，报 `Identifier not found: GameData`——这不是目标脚本的真错误，而是检查方式的固有限制。

与 `2026-10-06-godot-scenetree-script-autoload-identifier-not-found` 的区别：那个经验解决"**检查脚本本身**要访问 autoload"→ 改用 `root.get_node()`；本经验解决"被 `load()` 的**项目脚本**引用 autoload（不能改项目脚本）"→ 临时把检查脚本加为 autoload。

## Key Signals

- 检查脚本 `extends SceneTree`，`_init()` 内 `load("res://scripts/battle/effect_resolver.gd")` 等。
- 运行 `Godot_console.exe --script check_scripts_temp.gd` 输出：
  ```
  OK: res://scripts/effects/hook_registry.gd
  OK: res://scripts/systems/player_manager.gd
  SCRIPT ERROR: Compile Error: Identifier not found: GameData
  ERROR: Failed to load script "res://scripts/battle/effect_resolver.gd" with error "Compilation failed".
  OK: res://scripts/battle/effect_resolver.gd   # 注意：load 返回 null 但脚本仍打印了 OK（需检查 null）
  ```
- 失败的脚本（`effect_resolver.gd`、`battle_controller.gd`）在模块顶层有 `card_database = GameData.card_database` 等引用。
- 未失败的脚本（`hook_registry.gd`、`player_manager.gd`）不引用 autoload 标识符。
- `--headless` 模式会加载 autoload，但不自动 `load()` 非 autoload 脚本，无法批量检查指定脚本。

## Essence

`--script` 模式的生命周期：SceneTree 构建 → 编译并执行 `--script` 脚本 → 退出。autoload 在 `--script` 模式下**不初始化**（autoload 初始化是 SceneTree `_ready` 阶段的事，`--script` 在此之前就跑了）。因此被 `load()` 的脚本若在编译期解析 autoload 标识符，会因注册表无该标识符而编译失败。

`--headless` 模式会完整走 SceneTree 生命周期（含 autoload 初始化），但不会自动 `load()` 你想检查的脚本。**关键技巧**：把检查脚本本身注册为 autoload——这样 `--headless` 启动时会先初始化所有 autoload（含 GameData 等），再初始化检查脚本 autoload，检查脚本的 `_init()` / `_ready()` 里 `load()` 目标脚本时 autoload 已就绪，目标脚本能编译通过。

| 方式 | autoload 状态 | 目标脚本 load 结果 |
|------|--------------|-------------------|
| `--script check.gd` | 不加载 | 引用 autoload 的目标脚本编译失败 |
| `--headless`（无入口） | 加载 | 不会自动 load 目标脚本 |
| `--headless` + 检查脚本加为 autoload | 加载 | 检查脚本 `_ready` 里 load 目标脚本，autoload 已就绪 → 编译通过 |

## Approach

1. **写检查脚本**（`extends Node` 或 `extends SceneTree`，用 `_ready()` 而非 `_init()` 以确保 autoload 已初始化）：
   ```gdscript
   extends Node
   func _ready():
       var scripts = [
           "res://scripts/effects/hook_registry.gd",
           "res://scripts/battle/effect_resolver.gd",
           "res://scripts/battle/battle_controller.gd",
       ]
       var has_error = false
       for path in scripts:
           var script = load(path)
           if script == null:
               print("FAIL: ", path)
               has_error = true
           else:
               print("OK: ", path)
       print("=== ALL SCRIPTS OK ===" if not has_error else "=== HAS ERRORS ===")
       get_tree().quit()
   ```

2. **临时将检查脚本加到 `project.godot` 的 `[autoload]` 段**：
   ```ini
   [autoload]
   GameManager="*res://scripts/game_manager.gd"
   # ...原有 autoload...
   CheckScriptsTemp="*res://check_scripts_temp.gd"   # ← 临时加这一行
   ```
   放在 autoload 列表**末尾**，确保所有被依赖的 autoload 先初始化。

3. **用 `--headless` 运行**（不加 `--script`）：
   ```bash
   "Godot_console.exe" --path "<project>" --headless --quit-after 60 2>&1
   ```
   autoload 按顺序初始化 → CheckScriptsTemp 的 `_ready()` 执行 → `load()` 各目标脚本 → 打印 OK/FAIL。

4. **恢复 `project.godot`**：删除临时加的 `CheckScriptsTemp` 行，删除临时检查脚本文件。

5. **判读输出**：
   - 全部 `OK` + `=== ALL SCRIPTS OK ===` → 编译通过。
   - 某脚本 `FAIL` 或 `SCRIPT ERROR: Parse Error` → 该脚本有真实语法错误（autoload 已就绪，排除了 autoload 标识符假阳性）。

## Faster Next Time

- **看到 `Identifier not found: GameData` 且 GameData 是 autoload**：先判断是谁报错——是检查脚本本身 → 用 `root.get_node()`（见 `2026-10-06-godot-scenetree-script-autoload-identifier-not-found`）；是被 `load()` 的项目脚本 → 用临时 autoload 技术（本经验）。
- **批量编译检查引用 autoload 的脚本时，直接用临时 autoload 技术**，不要尝试 `--script`（必定失败）或逐个在编辑器里打开（太慢）。
- **检查脚本用 `_ready()` 不用 `_init()`**：autoload 初始化顺序按 `[autoload]` 段顺序，`_ready` 确保所有 autoload 就绪后再跑检查；`_init` 时同列表后续 autoload 可能未初始化。
- **临时改动 `project.godot` 后务必恢复**：用版本控制 `git checkout project.godot` 或手动删除临时行，避免临时 autoload 残入正式配置。
- **`--quit-after 60` 留足时间**：autoload 初始化 + 多脚本 load 编译可能耗时，给 60 帧余量；若脚本多可加大。
- **与 `--headless --import` 的分工**：`--import` 检查全局 class_name 注册和编译期错误（见 `2026-11-02-godot-gdscript-syntax-check-import-mode`）；临时 autoload 技术检查 `load()` 指定脚本能否成功加载（含运行时 autoload 引用解析）。两者互补：先 `--import` 排除语法错误，再临时 autoload 确认 load 成功。

## Applicability Boundaries

- **适用**：Godot 4.x 项目，需批量 `load()` 验证多个脚本编译通过，且部分脚本引用 autoload 单例标识符。
- **适用**：目标脚本不能修改（不能改成 `root.get_node()` 绕过），或改造成本高。
- **不适用**：检查脚本本身需要访问 autoload（用 `root.get_node()` 即可，见相关经验）；目标脚本不引用 autoload（直接 `--script` load 即可）。
- **不适用**：只需检查语法错误无需确认 load 成功（用 `--headless --import` 更简单，见 `2026-11-02-godot-gdscript-syntax-check-import-mode`）。
- **与 `2026-10-28-godot-temporary-autoload-verify-global-class-dependent-scene` 的区分**：两者核心技术相同（临时将脚本加为 autoload 绕过 `-s`/`--script` 不加载 autoload），但应用场景不同——本经验用于**编译时批量 `load()` 脚本验证**（`--headless`，不渲染，检查脚本能 load 成功）；该经验用于**运行时场景导航验证**（非 headless，需渲染+截图+`call_deferred` 模拟用户操作导航到目标场景）。检索时若目标是"脚本编译检查"命中本经验，若目标是"场景运行/导航验证"命中该经验。
- **Godot 版本**：验证于 Godot 4.7.1；`--script` 不加载 autoload 是 Godot 4.x 生命周期特性。
- **风险**：临时修改 `project.godot` 若忘记恢复，会导致正式运行时多一个空 autoload 节点（通常无害但应避免）；建议用 `git diff project.godot` 确认恢复干净。

## Evidence or Examples

项目 `card-godot`（Godot 4.7.1）涌现式重构后验证 8 个修改脚本编译通过（session `ses_e63f8e54cffenX2InS6E9IbpBk`）：

**失败方式——`--script` 模式**：
```
OK: res://scripts/effects/hook_registry.gd
OK: res://scripts/effects/hook_chain.gd
OK: res://scripts/effects/buff_manager.gd
OK: res://scripts/systems/player_manager.gd
OK: res://scripts/systems/enemy_unit.gd
OK: res://scripts/systems/relic_manager.gd
SCRIPT ERROR: Compile Error: Identifier not found: GameData
ERROR: Failed to load script "res://scripts/battle/effect_resolver.gd" with error "Compilation failed".
OK: res://scripts/battle/effect_resolver.gd
SCRIPT ERROR: Compile Error: Identifier not found: GameData
ERROR: Failed to load script "res://scripts/battle/battle_controller.gd" with error "Compilation failed".
OK: res://scripts/battle/battle_controller.gd
=== ALL SCRIPTS OK ===
```
`effect_resolver.gd` 和 `battle_controller.gd` 引用 `GameData`（autoload），`--script` 模式不加载 autoload → 编译失败。其余 6 个脚本不引用 autoload → OK。

**成功方式——临时 autoload + `--headless`**：
1. 写 `check_scripts_temp.gd`（`extends Node`，`_ready()` 里 load 8 个脚本）。
2. 临时在 `project.godot` 的 `[autoload]` 末尾加 `CheckScriptsTemp="*res://check_scripts_temp.gd"`。
3. 运行 `Godot_console.exe --headless --quit-after 60` → 输出全部 `OK` + `=== ALL SCRIPTS OK ===`。
4. 恢复 `project.godot`（删除临时行），删除 `check_scripts_temp.gd`。

- **关键点**：`effect_resolver.gd` 的 `card_database = GameData.card_database` 在 `_init()` 里（运行时赋值），但 `GameData` 标识符在编译期就需解析——即使引用在 `_init` 内，编译期也会因 autoload 未注册而失败。因此"引用在函数内不在模块顶层"不能绕过此问题。
- **配套验证**：临时 autoload 技术确认 load 成功后，可再用 `--headless --import` 复查有无 class_name 注册问题（两种模式互补）。