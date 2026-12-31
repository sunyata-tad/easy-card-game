# GDScript 语法检查模式

## 核心规则

GDScript 语法检查须用 `--headless --import` 而非 `--headless --quit-after`。

### 为什么 --quit-after 不可靠

`--headless --quit-after N` 依赖 `.godot/global_script_class_cache.cfg` 缓存。如果缓存缺失或过期（如 git clone 后、手动删除 .godot 后、新增 class_name 脚本后未重新导入），`--quit-after` 可能：
- **漏报修改后的错误** — 缓存中仍有旧的类注册，新错误不暴露
- **假阳性报错** — 删除缓存后 headless 运行因 class_name 扫描顺序产生假阳性

### 为什么 --import 可靠

`--headless --import` 先执行 `update_scripts_classes`（注册全部 class_name 类型）再编译脚本，可靠暴露真实错误。

```bash
# 正确：重新导入并检查错误
godot --headless --import --path /project 2>&1 | head -60

# 错误：可能漏报或假阳性
godot --headless --quit-after 5 --path /project 2>&1
```

## 运行时症状：autoload 加载失败

### 症状

当 `global_script_class_cache` 缺失或过期时，class_name 类型（如 `CardDatabase`、`EnemyData`）未注册，导致依赖这些类型的脚本编译失败（`Could not find type "CardDatabase" in the current scope`），进而导致 **autoload 加载失败**。

游戏仍能启动（部分脚本编译成功的场景可加载），但缺少关键 autoload 单例，表现为：
- **按钮点击无响应** — 按钮信号连接的处理函数所在脚本编译失败，emit_signal("pressed") 触发后函数不存在
- **get_errors 返回空** — TestDriver 不捕获 GDScript 运行时错误，错误只输出到 stdout
- **ConfirmationDialog 不弹出** — 有存档时点击"开始游戏"应弹确认框，但处理函数不存在所以无反应

### 诊断方法：dump_tree 检查 autoload

用 TestDriver 的 `dump_tree` 命令从 root 检查 autoload 节点是否存在：

```bash
python test_scene/game_test_tool.py '{"commands":[{"cmd":"dump_tree","args":{"node_path":"root","max_depth":1}}]}'
```

对比 `project.godot` 中 `[autoload]` 段配置的 autoload 名称。如果 root 子节点缺少某些 autoload（如 GameManager、SaveManager、GameData、CardPoolManager），说明对应脚本编译失败。

### 修复方法

```bash
# 1. 杀掉游戏进程
# 2. 重新导入重建类缓存
godot --headless --import --path /project
# 3. 验证错误是否消失
godot --headless --quit-after 5 --path /project 2>&1
# 4. 重新启动游戏
```

`--import` 会重建 `global_script_class_cache`，注册所有 class_name 类型，后续运行时 autoload 即可正常加载。

### 完整诊断流程

1. 游戏行为异常（按钮点击无响应、场景不切换）
2. `dump_tree` root → 发现 autoload 缺失
3. `--headless --quit-after 5` → 查看具体编译错误（`Could not find type` / `Could not resolve external class member`）
4. `--headless --import` → 重建类缓存
5. 再次 `--headless --quit-after 5` → 确认错误消失
6. 重新启动游戏 → `dump_tree` 确认 autoload 全部加载

## 类型推断链断裂模式

无注解的中间变量断裂 `:=` 推断链，导致后续使用报类型错误。须在中间变量加显式类型声明修复推断链。
