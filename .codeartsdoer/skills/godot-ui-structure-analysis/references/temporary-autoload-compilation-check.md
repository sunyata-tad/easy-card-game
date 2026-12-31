# 临时 Autoload 编译验证技术

## 问题

需要验证非 autoload 的 GDScript 脚本能正确编译，但这些脚本引用了 autoload 标识符（如 `GameData`、`GameManager`）。

## 现有方案的局限

| 方案 | 问题 |
|------|------|
| `--headless --quit-after N` | 不自动加载非 autoload 脚本，只检查 autoload 链路 |
| `--headless --script check.gd` | `-s` 模式下 autoload **不加载**，引用 autoload 标识符的脚本报 `Identifier not found: GameData` 编译失败 |
| `--headless --import` | 可靠但可能因 class_name 扫描顺序产生假阳性（见 gdscript-syntax-check-mode.md） |

## 解决方案：临时 autoload 检查脚本

写一个 `extends Node` 的检查脚本，在 `_ready()` 中 `load()` 所有目标脚本，临时加到 `project.godot` 的 autoload 列表，用 `--headless` 运行后恢复。

### 步骤

1. **写检查脚本**（`extends Node` + `_ready()`，不是 `extends SceneTree` + `_init()`）：

```gdscript
extends Node

func _ready():
    var scripts = [
        "res://scripts/effects/hook_registry.gd",
        "res://scripts/systems/player_manager.gd",
        "res://scripts/battle/effect_resolver.gd",
        # ... 所有需验证的脚本
    ]
    var has_error = false
    for path in scripts:
        var script = load(path)
        if script == null:
            print("FAIL: ", path)
            has_error = true
        else:
            print("OK: ", path)
    if has_error:
        print("=== HAS ERRORSFALLBACK ===")
    else:
        print("=== ALL SCRIPTS OK ===")
    get_tree().quit()
```

2. **备份 project.godot**：`cp project.godot project.godot.bak`

3. **临时加 autoload 行**：在 `[autoload]` 段末尾加 `CheckScripts="*res://check_scripts_temp.gd"`

4. **运行 headless**：
```bash
timeout 30 godot_console.exe --headless --quit-after 60 2>&1 | grep -E "OK:|FAIL:|ERROR|ALL SCRIPTS|HAS ERRORS"
```

5. **恢复并清理**：
```bash
mv project.godot.bak project.godot
rm check_scripts_temp.gd
```

## 为什么用 `extends Node` + `_ready()` 而非 `extends SceneTree` + `_init()`

- `extends SceneTree` + `--script` 模式：autoload 不加载，引用 autoload 标识符的脚本编译失败
- `extends Node` + autoload 模式：autoload 全部加载，`_ready()` 在所有 autoload 初始化后执行，`load()` 能正确编译引用 autoload 的脚本

## 适用场景

- 批量修改了多个非 autoload 脚本后验证编译
- 脚本引用了 autoload 标识符（GameData、GameManager 等）
- `--headless --import` 产生假阳性需要交叉验证
- 只需验证特定脚本子集而非全项目

## 注意

- 检查脚本必须放到项目根目录（res:// 可达）
- 运行后必须恢复 project.godot 和删除临时脚本
- `--quit-after` 帧数要足够大让 `_ready()` 执行完（60 帧通常够）
- 如果脚本有 `class_name`，load() 成功不代表无编译错误，需检查 stdout 的 SCRIPT ERROR 行
