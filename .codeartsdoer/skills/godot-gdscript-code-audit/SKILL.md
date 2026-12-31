---
name: godot-gdscript-code-audit
description: >-
  对 Godot 4 / GDScript 项目进行系统性代码审计：对照设计意图检查实现、发现
  Bug、清理死代码、优化性能。覆盖数据库单例复用、信号发射完整性、异步效果处理、死代码清理、命名迁移后重复函数清理、信号时序导致缓存过期等常见模式。含涌现式实现审计（钩子链路完整性检查）：grep
  直接数值修改/硬编码 if 分支/管线函数调用，交叉引用钩子定义-触发-注册、buff 注册 vs 硬编码处理、遗物效果 vs
  硬编码分支，输出偷懒红旗清单与涌现式风险预警。
---

# Godot GDScript 代码审计

对 Godot 4 / GDScript 项目进行系统性代码审计：对照设计意图检查实现、发现 Bug、清理死代码、优化性能。

## 触发条件

- 用户要求"回溯检查"、"代码审查"、"验证设计意图"、"清理死代码"
- 需要系统性排查 GDScript 代码质量问题
- 需要确认代码是否符合特定设计约束（如对象生命周期、节点复用）

## 审计流程

### 1. 核心文件完整阅读

逐文件完整阅读核心脚本，不跳读。对每个文件记录：
- 用途和行数
- 是否有 `[未调用]` 标记的方法
- 是否有设计意图问题

### 2. 交叉引用验证

用 grep 验证假设，不靠记忆：
- 验证方法是否被外部调用：`rg -n "method_name" --glob '!定义文件' --glob '!*.md'`
- 验证字段是否被读取：`rg -n "field_name"`
- 验证信号是否被连接：`rg -n "signal_name"`

### 3. 死代码清理流程

1. grep 验证无外部调用（排除定义文件和 .md 文档）
2. 批量删除
3. 语法检查：`godot --headless --path . --quit`
4. 提交

#### 新旧流程并存时的旧流程清理

当项目用开关变量（如 `use_new_flow: bool = true`）切换新旧流程，且新流程已确认稳定时：

1. **grep 调用者**：对每个旧流程专用方法，grep 全项目（含 test_scene/）确认调用者。测试可能直接调用旧方法（如 `await bc.play_card(...)`），这些方法**不能删**，但可标注"仅测试使用"。
2. **删开关变量**：删除 `var use_new_flow`，所有 `if use_new_flow:` 分支简化为无条件执行 true 分支的代码，删除 false 分支。
3. **删旧专用方法**：删除仅旧流程调用的方法（如 `play_card_with_animation`、弃牌阶段方法、旧信号）。
4. **更新过时注释**：注释中引用旧模型概念（如"弃牌堆""墓地"）但实际已改为新模型（如"无弃牌堆，牌直接回牌库"）的，更新为新模型描述。
5. **生成清理清单**：列出每项的位置、内容、删除理由，区分"可安全删除"与"因测试依赖保留"，请用户确认后执行。

#### 命名迁移后重复函数清理

当模型变更导致函数名不副实（如从"弃牌堆模型"改为"无弃牌堆模型"，`search_discard_pile` 实际操作 `draw_pile`），且已存在正确命名的等价函数（`search_draw_pile`）时：

1. **确认功能完全重复**：逐行对比旧命名函数和新命名函数的实现，确认操作的数据结构和逻辑完全相同。
2. **删除旧命名函数**：直接删除重复的旧函数。
3. **调用点改到新函数**：grep 所有调用旧函数的位置，改调新函数。
4. **保留数据驱动接口字符串**：effect_type 字符串（如 `"search_discard"`）是卡牌 JSON 数据的外部接口，改名会破坏数据文件，保留字符串仅改 handler 内部调用。
5. **handler 函数名可保留**：`_resolve_search_discard` 等 handler 函数名对应 effect_type 字符串，改名无实际收益且增加改动面，保留函数名仅更新注释说明等价关系即可。

#### 分散常量定义统一到 autoload 单例

当同一概念的常量（颜色字典、中文名映射、排序权重等）在多个脚本中各自定义且**值互不一致**时（如 `RARITY_COLORS` 在 card_ui.gd / deck_config_scene.gd / pre_battle_card_select.gd 三处定义，uncommon 一处绿一处蓝），按此流程统一：

1. **grep 定位所有定义点**：`rg -n "CONST_NAME" --glob '*.gd'`，列出每处定义及其值，确认不一致程度
2. **选定权威值**：从最符合设计惯例/用户确认的来源选定一组值（如卡牌游戏惯例：common 灰→uncommon 绿→rare 蓝→epic 紫）
3. **在 autoload 单例中集中定义**：在已有的全局样式单例（如 `UIStyle`）中添加 `const` 字典 + `static func` 辅助方法：
   ```gdscript
   const RARITY_COLORS := { "basic": Color(0.6,0.6,0.6), ... }
   const RARITY_CN := { "basic": "基础", ... }
   static func rarity_color(rarity: String) -> Color:
       return RARITY_COLORS.get(rarity, RARITY_COLORS["basic"])
   ```
   - autoload 的 `const` 字典可通过 `UIStyle.RARITY_COLORS` 直接访问
   - `static func` 可通过 `UIStyle.rarity_color()` 调用，无需实例化
4. **删除所有本地定义**：逐文件删除本地 `const RARITY_COLORS` / 本地 `_get_rarity_color()` 方法
5. **替换引用**：`replaceAll` 把裸引用 `RARITY_COLORS.get(` → `UIStyle.RARITY_COLORS.get(`，本地方法调用 `_get_rarity_color(x)` → `UIStyle.rarity_color(x)`
6. **grep 确认零残留**：确认无裸引用、无本地重复定义
7. **语法检查**：`godot --headless --quit-after N`（N 秒足够加载所有脚本）

**关键**：此模式与"命名迁移后重复函数清理"的区别——后者是同一功能的旧/新命名函数完全重复（删旧改调新）；本模式是同一概念的常量在多处**独立定义且值不一致**（选权威值集中到 autoload，删所有本地定义）。不一致的值是核心问题，统一后 UI 表现才一致。

**适用场景**：稀有度配色/中文名、卡牌类型中文名、标签翻译、任何在多处重复定义的配置常量。发现 grep 同名 const 在 2+ 文件出现时即应检查值是否一致。

### 4. 测试验证

- 语法检查：`godot --headless --path . --quit`
- 运行测试场景：`godot --headless --path . test_scene/xxx.tscn --quit-after 400`
- 对比修改前后测试结果：`git stash` → 运行测试 → 确认失败是预先存在的

### 5. 极端边界用例推演 — 验证设计理解

当修复涉及数据流转或状态转移时，**先用边界用例推演最终表现**，确认对设计意图的理解正确，再动手改代码。

**方法**：构造极端场景（资源耗尽、空集合、并发顺序依赖），逐步推演数据在每一步的流转和最终位置，与预期对比。

**典型用例**：
- 资源耗尽：牌库/能量/手牌为空时触发抽取/消耗
- 顺序依赖：多对象同时操作时，操作顺序是否影响结果（如结算排序决定抽牌效果能否抽到先结算回收的牌）
- 跨阶段状态：对象在 A 阶段移除、B 阶段回收，中间暂存结构被清空后是否彻底丢失

**推演要点**：不只看"能不能执行"，还要追踪对象在**所有数据结构**中的存在性，确认数量守恒。若推演结果与设计预期不符，说明理解有误或代码有 bug，先修正理解再修复。

### 6. 回归测试脚本编写

当修复多个 Bug 后需要批量验证，创建 GDScript 回归测试脚本：

**结构**：`test_scene/test_regression.gd` + `.tscn`，脚本继承 Node，`_ready()` 中 `call_deferred("_run_tests")` 启动。

**核心辅助方法**：
```gdscript
func _log(msg: String) -> void:
    print(msg)
    # 可选：同时写入文件

func _check(condition: bool, desc: String) -> void:
    if condition:
        _pass_count += 1
        print("PASS: ", desc)
    else:
        _fail_count += 1
        print("FAIL: ", desc)

func _finish() -> void:
    _log("\n=== 测试结束 ===")
    _log("通过: %d, 失败: %d" % [_pass_count, _fail_count])
    get_tree().quit()
```

**`--quit-after` 帧数陷阱**：

`--quit-after N` 是**帧数**，不是秒数。headless 模式下帧率可能远高于 60fps，多个 `await get_tree().create_timer(x).timeout` 累计等待时间需要换算为足够大的帧数。

- 简单语法检查：`--quit`（无帧数限制）
- 单个快速测试：`--quit-after 400`
- 含多个 await 的回归测试（如 10 个测试累计 10+ 秒等待）：**至少 `--quit-after 3000`**
- 帧数不足时测试**静默不执行**——不会报错，只是后面的测试日志不出现，极易误判为代码 Bug。排查时先尝试加倍帧数。

**GDScript 闭包值类型捕获陷阱**：

GDScript 闭包捕获 `int`/`float` 等值类型时是**值副本**，不是引用。在闭包内修改不会反映到外部变量：

```gdscript
# 错误：闭包内 count++ 不影响外部 count
var count := 0
var handler = func(): count += 1
signal.connect(handler)
# signal 触发后 count 仍为 0

# 正确：用字典包装
var count := {"v": 0}
var handler = func(): count["v"] += 1
signal.connect(handler)
# signal 触发后 count["v"] 正确递增
```

这在回归测试中用信号回调计数时尤其常见。

### 7. 调试日志精确定位法

当 Bug 无法通过代码静态分析定位时，在关键路径的每个函数入口和分支加 `print("[DEBUG] ...")` 日志，运行后从日志中定位问题出在哪个环节，修复后移除日志。

**步骤**：
1. 在信号发出点、handler 入口、各分支判断点、关键条件检查处加 print
2. 运行游戏复现操作，收集控制台日志
3. 从日志中找到最后一个执行的分支，定位问题环节
4. 修复后移除所有调试日志

**注意**：日志要打印关键变量值（如 `card`、`target`、`is_dragging`、`_active_dice_index`），不只是"进入函数"。条件分支处打印条件结果和走了哪个分支。

**反模式：反复猜测公式打补丁**：当位置/布局修复多次失败时，**停止猜测公式**，改为先用 print 输出所有相关变量的实际值（size、scale、pivot_offset、global_position、parent 变换等），确认真实原因后一次性修复。用户批评"考虑你自己为什么一直没有改对"、"识别的原因和偏离都与实际不一样"——位置计算涉及多个变量，猜测任何一个的值都可能导致错误。不要反复微调公式（如 `global_position = desired_pos - (1-scale)*pivot` → 改系数 → 再改公式），这是"垃圾代码"行为。

### 特性删除验证流程

从项目中彻底删除一个特性（如移除 dexterity/counter_stance 占位卡牌）时，按以下迭代流程确保零残留：

1. **删除代码**：从所有 .gd 脚本中移除变量、方法、信号、配置
2. **语法检查**：`godot --headless --import 2>&1 | grep "SCRIPT ERROR\|Parse Error"`
   - 若有解析错误但无行号，用 `godot --headless --script res://path/to/file.gd` 获取精确行号
   - 常见问题：删除代码后 for 循环缩进错位（"Expected statement, found 'Indent' instead"）
3. **全局 grep 残留**：`grep -rn "feature_name|related_var|related_method"` 搜索**所有文件类型**（scripts + data/*.json + *.md 文档），不只是脚本
4. **修复残留**：逐一修复数据文件和文档中的引用
5. **再次 grep 确认零残留**：重复直到 grep 返回空
6. **git 提交**：代码 + 数据 + 文档一次性提交

**关键**：文档（GAME_DESIGN.md、PROJECT_STATE.md 等）中的过时引用不会导致编译错误，但会误导未来开发。特性删除必须 grep 文档文件并同步更新。

## 常见 Bug 模式

### 数据库反复 new() — 性能问题

**模式**：autoload 单例（如 `GameData`）在 `_ready()` 中创建数据库实例（`CardDatabase`、`EnemyDatabase`、`RelicDatabase`），但全项目各处反复 `Database.new()`，每次触发文件 I/O（`DirAccess` + `JSON.parse`）。

**检测**：`rg -n "CardDatabase.new\(\)|EnemyDatabase.new\(\)|RelicDatabase.new\(\)"`

**修复**：所有 `Database.new()` 替换为 `GameData.card_database` / `GameData.enemy_database` / `GameData.relic_database`。GameData 是 autoload，`_ready()` 在所有场景节点之前执行，安全。

**注意**：成员变量初始化 `var _db = Database.new()` 也可直接改为 `var _db = GameData.database`，因为 autoload 在脚本加载前已初始化。

### 信号发射不完整 — UI 不刷新

**模式**：状态恢复方法（如 `apply_game_data`）只 emit 部分信号，遗漏的信号导致对应 UI 不刷新。

**检测**：对比状态字段和信号 emit。每个有对应信号的状态字段在恢复后都应 emit。

**修复**：补齐所有遗漏的 `signal.emit(...)` 调用。

### 异步效果在同步结算循环中 — 架构问题

**模式**：效果处理器注册表是同步调用（`handler.call(effect, source, target) -> Dictionary`），但某些效果需要异步用户交互（如卡牌选择）。结算循环不等待，立即执行下一张卡牌。

**修复**：
1. 效果处理器返回 `{"pending": true}`
2. 添加 `signal pending_effect_completed`
3. 效果在所有异步步骤完成后 `emit` 该信号
4. 结算循环检查返回值，`pending` 时 `await effect_resolver.pending_effect_completed`

```gdscript
# 结算循环中
var results = effect_resolver.resolve_effects(card.effects, source, target)
for r in results:
    if r is Dictionary and r.get("pending", false):
        await effect_resolver.pending_effect_completed
        break
```

### 重复 emit 信号 — 接收方多次触发

**模式**：循环内已 emit 信号，循环外又 emit 一次。未进入循环时 emit 是必要的，进入循环时重复 emit。

**修复**：删除循环外的冗余 emit。未进入循环意味着状态未变，不应 emit。

### 返回内部引用未复制 — 污染风险

**模式**：数据库的 `get_xxx(id)` 方法返回内部字典/数组中的对象引用，不复制。调用方修改会污染数据库。

**修复**：在调用方 `duplicate()`，或在数据库方法内部 `duplicate()` 后返回。优先在调用方 duplicate，避免影响其他调用点。

### 契约破坏导致静默失败 — 数据丢失

**模式**：方法有前置条件守卫（如 `if not collection.has(item): return false`），但外部代码在调用前已将对象从该集合移除（绕过了方法的"移除"步骤），导致守卫失败、方法静默返回 false。返回值未被任何调用方检查或日志记录，对象既不在原集合、也没进入目标集合，暂存在中间结构中。随后中间结构被清空，对象彻底丢失。

**检测信号**：
- 方法返回 bool 但调用方不接收/不检查返回值
- 外部代码直接操作内部集合（`collection.erase(item)`）而非通过方法接口
- 对象经历"移除→暂存→清理"三步，但"回收"步骤因守卫失败而跳过
- 用户报告"对象消失"但无报错日志

**修复方向**：将方法的"移除"和"回收"职责拆分为两个独立方法——原方法复用回收方法，新流程调用方直接调回收方法（不检查前置条件）。这样旧调用路径行为不变，新路径不再被守卫阻挡。

```gdscript
# 修复前：移除+回收绑死，守卫阻止外部已移除的对象
func play_card(card) -> bool:
    if not hand.has(card): return false  # 新流程下牌已 erase，静默失败
    hand.erase(card)
    _recycle(card)

# 修复后：拆分职责
func play_card(card) -> bool:
    if not hand.has(card): return false
    hand.erase(card)
    recycle_played_card(card)  # 复用
    return true

func recycle_played_card(card) -> void:
    # 不检查 hand，直接回收
    draw_pile.append(card)
    card_played.emit(card)
```

**关键**：修复后需确认回收方法 emit 的信号不会在新流程下产生副作用（如触发旧流程专用的 UI 清理回调）。新流程下这些回调应对已不存在的 UI 映射为 no-op。

### 多交互路径事件处理 — 状态标志未设置导致 handler 早退

**模式**：同一动作有多种触发路径（如拖拽释放 vs 选中→瞄准→释放），都 emit 同一信号（如 `drag_ended`），但不同路径设置的状态标志不同。handler 开头检查某标志（如 `if not is_dragging: return`），未设置该标志的路径被早退跳过，payload（如目标对象）虽有效但未被处理，对象停留在中间状态（如卡牌停在瞄准位置），用户感知为"东西飞到不知道什么地方"。

**检测信号**：
- 同一信号被多种交互路径 emit
- handler 开头有 `if not some_flag: return` 式早退
- 某路径 emit 信号但不设置该标志（如选中→瞄准路径不触发 `drag_started`，故 `is_dragging` 保持 false）
- 用户报告"操作无效"或"对象消失/飞到错误位置"但无报错

**修复**：将 payload 检查提到 mode flag 检查之前。先检查是否有有效 payload（如目标对象），有则处理并返回；无 payload 时再检查 mode flag 决定是否恢复状态。

```gdscript
# 修复前：mode flag 早退，非拖拽路径被跳过
func _on_card_drag_ended(card, end_pos):
    if not is_dragging: return  # 选中→瞄准路径被吞
    var target = _get_target_at_position(end_pos)
    if target:
        card_dropped.emit(card, target)
    # ...

# 修复后：先检查 payload，再检查 mode flag
func _on_card_drag_ended(card, end_pos):
    var target = _get_target_at_position(end_pos)
    if target:
        card_dropped.emit(card, target)
        _clear_drag_state()
        return
    if not is_dragging:
        # 非拖拽且无目标：恢复状态
        _clear_drag_state()
        return
    # 拖拽释放且无目标：处理无目标释放
    # ...
```

### 信号时序导致缓存过期 — 后续信号撤销前一个信号的效果

**模式**：一个操作连续发出多个信号（如 `drag_ended` + `target_mode_ended`），第一个信号的处理函数修改了数据结构（如从 `hand` erase 卡牌并装入骰子），但第二个信号的处理函数使用过时的缓存数据（如 `last_hand` 仍包含已移除的卡牌），触发回收/重建逻辑（如 `_reclaim_card_node_from_dice`）撤销了第一个信号的效果。对象从目标位置被拉回，但数据层已不含此对象，彻底消失。

**检测信号**：
- 一个操作发出多个信号，信号处理有先后顺序（同一函数内连续 `signal_a.emit()` + `signal_b.emit()`）
- 后续信号的处理函数使用缓存/副本数据（如 `last_hand`、`_cached_list`、`snapshot`）
- 缓存数据在第一个信号处理时未被同步更新
- 第一个信号成功执行（日志/断点确认），但最终结果被撤销
- 用户报告"操作成功后对象又消失了"或"闪了一下就没了"

**修复**：在第一个信号的处理函数中，修改数据结构后**同步更新所有可能被后续信号使用的缓存**。

```gdscript
# 修复前：load_card_to_dice 修改 hand 但未更新 last_hand
func load_card_to_dice(card, card_node):
    _dice_cards[dice_index] = card
    bc.card_system.hand.erase(card)
    current_hand_cards.erase(card)
    # ... 飞入动画 ...
    _active_dice_index = -1
    return true
    # ↑ 此后 target_mode_ended → ensure_cards_layout_state
    #   → update_hand_display(last_hand) 用过时 last_hand
    #   → _reclaim_card_node_from_dice 把骰子里的牌拉回 → 吞牌

# 修复后：同步更新 last_hand
func load_card_to_dice(card, card_node):
    _dice_cards[dice_index] = card
    bc.card_system.hand.erase(card)
    current_hand_cards.erase(card)
    # ... 飞入动画 ...
    _active_dice_index = -1
    # 同步更新缓存，防止后续信号用过时数据回收
    if bc:
        last_hand = bc.card_system.get_hand().duplicate()
    return true
```

**关键**：grep 所有 `last_hand`/缓存变量的赋值点，确认每次数据结构变更后缓存都同步更新。特别注意信号发出顺序中，后续信号 handler 是否依赖缓存。

### 函数返回混合类型 + == 比较触发运行时错误 — Invalid operands

**模式**：函数无返回类型注解，根据不同条件返回不同类型的值（如 Dictionary 或 Object），调用方用 `==` 比较返回值与其他值，当类型不匹配时触发 `Invalid operands 'Object' and 'Dictionary' in operator '=='` 运行时错误。

**检测信号**：
- 函数无返回类型注解（`func foo():` 而非 `func foo() -> X:`）且有多个 return 语句返回不同类型
- 调用方用 `==` 或 `in` 比较该函数的返回值
- 日志中出现 `Invalid operands 'X' and 'Y' in operator '=='` 错误

**检测方法**：
1. grep 无返回类型注解且有多条 return 的函数
2. grep 这些函数的调用点，检查是否有 `==` 比较返回值
3. 用 Godot 日志文件（`%APPDATA%/Godot/app_userdata/<project>/logs/`）搜索 `Invalid operands` 错误的堆栈跟踪定位具体行

**修复**：在比较前先用 `is` 检查类型，短路求值避免不同类型比较：

```gdscript
# 修复前：enemy(Object) == hover_target(可能Dictionary) 触发运行时错误
enemy_node.set_highlight_for_target(enemy == hover_target)

# 修复后：先检查类型，Dictionary 时不执行比较
var target_is_obj: bool = hover_target is Object
enemy_node.set_highlight_for_target(target_is_obj and enemy == hover_target)
```

**关键**：GDScript 引擎层面的运行时类型错误只打印到日志文件/stderr，不会被 `push_error` 或自定义错误处理捕获。须启用 Godot file logging（`ProjectSettings.set_setting("debug/file_logging/enable_file_logging", true)`）并读取日志文件才能发现这类错误。

### 管线重构后逻辑重复应用 — 数值被平方/翻倍

**模式**：将某段修正逻辑（如倍率、偏移）从调用方移入管线方法（或反向）时，两端都保留了同一逻辑，导致修正被应用两次。典型场景：按模式 C/E 重构时，把 `effect_resolver._resolve_heal` 中的 `heal_mult` 倍率移入 `player_manager.heal()` 内部，但 `_resolve_heal` 也保留了倍率计算，实际治疗量 = base × mult × mult。

**检测信号**：
- 重构涉及"把逻辑从 A 移到 B"，且 A 和 B 都保留了对同一数据的修正
- 运行时数值与预期不符但无报错（如治疗量偏大、伤害偏高）
- 两端代码各自看都"正确"——只有对比两处实现才能发现重复
- `--headless --import` 语法检查通过（这是逻辑 bug 不是语法 bug）

**检测方法**：重构后 grep 被移动的逻辑关键词（如 `heal_mult`、`get_mult`），确认只在管线方法内部出现一次，调用方不再重复计算：
```
rg -n "heal_mult|get_mult.*heal" --glob '*.gd'
```

**修复**：选择一端作为唯一应用点（通常是管线方法内部，符合"管线负责完整修正"原则），删除另一端的重复逻辑。若调用方需要知道修正后的值，从管线方法的返回值获取。

```gdscript
# 修复前：倍率在 _resolve_heal 和 heal() 内各乘一次
func _resolve_heal(base_heal, source, target):
    var heal_mult = target.buff_manager.get_mult("heal")  # 第一次乘
    var final_heal = int(base_heal * heal_mult)
    var actual = target.heal(final_heal)  # heal() 内部又乘一次

# 修复后：倍率只在 heal() 内部应用
func _resolve_heal(base_heal, source, target):
    var actual = target.heal(base_heal)  # heal() 内部统一处理倍率+钩子
```

**关键**：此 bug 恰好发生在模式 C/E 的重构过程中——"把效果逻辑移入管线方法"时最易引入。重构后必须验证：被移动的逻辑在原位置已删除，且新位置只应用一次。推演一个具体数值（如 mult=1.5, base=10 → 应得 15 而非 22）可快速确认。

### 信号签名变更后 emit 调用点不匹配 — 静默运行时错误

**模式**：重构时改变了信号的参数数量（如 `signal stats_changed(strength, dexterity)` → `signal stats_changed(strength)`），但某个 `.emit()` 调用点仍传旧参数数量（如 `stats_changed.emit(player_strength, player_dexterity)`）。GDScript 的 `--headless --import` 语法检查**不会报错**——信号参数不匹配是运行时问题，不是编译期问题。

**检测信号**：
- 信号定义的参数数量与某些 emit 调用点不一致
- `--headless --import` 通过但运行时信号回调收到错误参数数量
- 常见于"删除某属性"重构（如删除 dexterity 后 stats_changed 从 2 参数改 1 参数，但 save_manager 的 emit 未同步）

**检测方法**：重构信号签名后，grep 所有 `.emit(` 调用点，逐一确认参数数量与新签名匹配：
```
rg -n "signal_name.emit\(" --glob '*.gd'
```

**修复**：更新所有 emit 调用点的参数列表与新签名一致。同时检查 `signal_name.connect()` 的回调函数签名是否匹配。

**关键**：信号参数数量变更属于"静默破坏"——编译器不报错，只在运行时回调收到错误参数时才暴露。重构信号签名后必须主动 grep 所有 emit/connect 点验证。

### 循环中 early-exit 跳过资源回收 — 对象泄漏

**模式**：结算/处理循环中，某些条目因条件不满足（如目标已死）被 `continue`/`break` 跳过，但跳过的代码块中包含资源回收步骤（如将卡牌放回牌库）。被跳过的条目既未执行效果也未回收，从所有数据结构中消失。

**检测信号**：
- 循环体内有 `continue`/`break`，且循环末尾有资源回收代码
- 回收代码在 `continue` 之后（被跳过）
- 用户报告"对象消失"且数量不守恒
- 条件触发场景：多对象操作同一目标、目标在处理过程中状态变更（如被击杀）

**修复**：用 `should_execute` 标志替代 `continue`，将效果执行放在 `if should_execute:` 块内，资源回收放在条件块外（循环体末尾），确保每条目都执行回收。

```gdscript
# 修复前：continue 跳过回收
for play in plays:
    if target.is_dead:
        continue  # 牌不回收，丢失！
    execute_effect(play)
    recycle(play)

# 修复后：标志替代 continue，回收始终执行
for play in plays:
    var should_resolve := not target.is_dead
    if should_resolve:
        execute_effect(play)
    # 无论是否结算效果，都必须回收
    recycle(play)
```

**关键**：检查循环中所有 `continue`/`break`/`return` 路径，确认每条路径都有对应的资源回收。数量守恒是验证手段：处理前后对象总数应不变。

## 涌现式实现审计（钩子链路完整性检查）

当项目有钩子链架构（如 `HookChain` + `HookRegistry` + `EffectResolver`）且 AGENTS.md 要求"效果必须走完整钩子链路、禁止表面模拟"时，执行此审计。

### 审计目标

确认每个卡牌效果/buff/遗物效果走完整管线（触发→预处理→执行→后处理→结算），而非直接修改数值或硬编码 if 分支特化。

### 审计流程

#### 1. 先读设计文档与核心架构

并行读取：钩子注册表（常量定义）、钩子链执行器（register/trigger）、效果解析器（分发 handler）、buff 管理器（buff→钩子注册）、玩家/敌人单位（受击链）、遗物管理器、战斗控制器（攻击链触发）。理解"完整链路"应包含哪些阶段。

#### 2. grep 搜索直接数值修改（偷懒红旗）

```
# HP/max_hp/block/base_strength 等核心数值的直接赋值/增减
\.hp\s*[-+]?=|\.hp\s*=|\.block\s*[-+]?=|\.current_hp\s*[-+]?=|\.max_hp\s*[-+]?=|\.base_strength\s*[-+]?=|\.base_dexterity\s*[-+]?=

# 其他状态字段
\.energy\s*[-+]?=|\.speed\s*[-+]?=|\.stacks\s*[-+]?=|\.duration\s*[-+]?=
```

逐条判断：在效果逻辑里（偷懒）还是在管线底层 take_damage/gain_block/heal 内部（合理）。判断标准：**效果 handler 直接改数值 = 偷懒；管线函数内部改数值 = 合理**。

#### 3. grep 搜索硬编码 if 分支特化

```
if.*has_buff\(|if.*has_relic\(|if.*is_awakened\(
```

逐条判断：该 buff/遗物是否已在 `_register_buff_hook` / `_register_hooks` 中注册了钩子回调。**已注册钩子 + 又有硬编码 if 分支 = 部分偷懒**；**未注册钩子 + 硬编码 if 分支 = 完全偷懒**。

#### 4. grep 搜索管线函数调用与信号发射

```
take_damage|\.heal\(|gain_block|\.pay_life\(    # 管线函数调用
emit_signal|\.emit\(                              # 信号/事件发射
```

检查效果 handler 是否调用了管线函数（如 `target.take_damage()`）而非直接改数值。检查管线函数内部是否 emit 了信号（如 `hp_changed.emit()`）。

#### 5. grep 搜索偷懒标记注释

```
暂时|临时先|先这样|todo|TODO|FIXME|hack|Hack|HACK|硬编码|特化|模拟
```

#### 6. 交叉引用：钩子定义 vs 触发 vs 注册

三个维度交叉检查每个钩子：
- **定义**：在 `hook_registry.gd` 常量区 + `_HOOK_DOCS` 列表中
- **触发**：`grep "HOOK_XXX"` 确认有 `hook_chain.trigger(HOOK_XXX, ...)` 调用
- **注册**：`grep "HOOK_XXX"` 确认有 `hook_chain.register(HOOK_XXX, ...)` 调用

**定义了但从未 trigger** = 钩子形同虚设，未来相关涌现会失败（如 `HOOK_CALC_BLOCK` 定义了但 `gain_block` 未触发它）。

#### 7. 交叉引用：buff 注册 vs 硬编码处理

对 `buff_manager._register_buff_hook` 中每个 buff id：
- 确认它注册了哪个钩子
- grep `has_buff("该id")` 确认没有在别处硬编码 if 分支处理同一效果

**同一效果既注册钩子又硬编码 if** = 双路径，维护风险，应统一到钩子。

#### 8. 交叉引用：遗物效果 vs 硬编码分支

对 `relic_manager` 中注册的钩子 vs `battle_controller` 中 `if is_awakened("xxx")` 硬编码分支：
- 通过钩子注册的效果 = 涌现式 ✅
- 硬编码 `if is_awakened` 特化分支 = 偷懒 ❌（应改为注册新钩子）

### 报告格式

按四类分类输出，每条带文件:行号和判断：
1. **管线架构**：核心组件、完整链路是否存在、架构层面红旗（如代码重复、定义未触发的钩子）
2. **卡牌效果**：逐效果列出是否走管线
3. **buff/遗物**：逐 buff/遗物列出是钩子注册还是硬编码 if
4. **偷懒红旗清单**：直接改数值 / 跳过钩子的每处，标注"偷懒"或"合理"及理由

### 涌现式风险预警

对每个偷懒红旗，推演"未来新增什么效果会与此组合失败"。例如：
- `damage_boost` 直接改 `base_strength` → 未来"攻击力提升被遗物翻倍"遗物对此无效
- `after_image` 硬编码改 `max_hp` → 未来"受到 max_hp 降低时触发"反应对此EFFECT对此无效
- `gain_block` 未触发 `HOOK_CALC_BLOCK` → 未来"格挡值被遗物修正"遗物对此无效

## 涌现式修复模式（将偷懒硬编码改为钩子注册）

审计发现偷懒红旗后，按以下标准技术路径修复。核心原则：**效果通过钩子 ctx 传递意图，流程处 trigger 后从 ctx 读取结果应用**，而非直接改数值或硬编码 if 分支。

### 模式 A：buff 硬编码 if 分支 → 注册到钩子通过 ctx 传递

**偷懒形态**：`take_damage` 里 `if buff_manager.has_buff("xxx"): max_hp -= amount` 直接改数值。

**修复路径**：
1. 在 `hook_registry.gd` 新增对应阶段的钩子常量 + `_HOOK_DOCS` 文档条目（如 `HOOK_ON_DAMAGE_RECEIVED`，在受击最开头、格挡前触发）
2. 在 `buff_manager._register_buff_hook` 的 `match buff.id:` 分支注册该 buff 到新钩子，回调写 ctx 字段而非直接改数值：
   ```gdscript
   "after_image":
       hook_chain.register(HookRegistry.HOOK_ON_DAMAGE_RECEIVED,
           func(v, c): c["max_hp_reduction"] = v; return v, 10, _hook_id("after_image"))
   ```
3. 在 `take_damage` 开头 trigger 钩子，从 ctx 读取效果并应用：
   ```gdscript
   var recv_ctx: Dictionary = {}
   hook_chain.trigger(HookRegistry.HOOK_ON_DAMAGE_RECEIVED, amount, recv_ctx)
   if recv_ctx.has("max_hp_reduction"):
       max_hp = maxi(max_hp - recv_ctx["max_hp_reduction"], 1)
       if current_hp > max_hp: current_hp = max_hp
       hp_changed.emit(current_hp, max_hp)
   ```
4. 删除原硬编码 `if has_buff` 分支
5. 在 `_unregister_buff_hook` 补 unregister 新钩子阶段

**关键**：回调不直接改 owner 数值（BuffManager 无 owner 引用），只写 ctx 字段；流程处统一应用 ctx 中的效果。这样多个 buff 可叠加 ctx 字段（如 `max_hp_reduction` 累加），涌现式组合自然生效。

### 模式 B：跨单位效果 → 通过攻击链 ctx 传递标记

**偷懒形态**：`_resolve_damage` 里 `var prevent_death = source.buff_manager.has_buff("thin_burial")` 硬编码检查攻击方 buff 来决定目标是否死亡。

**修复路径**：攻击方 buff 应挂在攻击链钩子（如 `HOOK_ON_ATTACK_HIT`），在 ctx 标记意图，`_resolve_damage` 从 ctx 读取标记传给目标的 `take_damage`：
1. buff 注册到 `HOOK_ON_ATTACK_HIT`，回调写 `c["prevent_target_death"] = true`
2. `_resolve_damage` 在 trigger 攻击链后从 ctx 读取：`var prevent_death = ctx.get("prevent_target_death", false)`
3. 传给 `target.take_damage(dmg, ignore_block, prevent_death)`
4. 删除硬编码 `has_buff` 检查

### 模式 C：效果 handler 直接改数值 → 调用带信号的 Manager 方法

**偷懒形态**：`_resolve_damage_boost` 里 `source.base_strength += value` 直接改属性，无信号/事件。

**修复路径**：给 Manager 添加封装方法，内部改数值并 emit 信号，效果 handler 调用方法：
1. 在 `PlayerManager` 添加信号 `signal strength_changed(new_value: int)` 和方法：
   ```gdscript
   func increase_strength(amount: int) -> void:
       base_strength += amount
       strength_changed.emit(base_strength)
   ```
2. 效果 handler 改为 `source.increase_strength(value)`
3. 未来"攻击力提升时触发"的反应可连接 `strength_changed` 信号

同理 `increase_max_hp(amount)`、`increase_dexterity(amount)` 等。`max_hp` 变化还需同步 `current_hp`（若.5 上限）和 `hp_changed` 信号。

### 模式 D：流程级遗物硬编码 if is_awakened → 流程级钩子链

**偷懒形态**：`battle_controller._on_draw_phase` 里 `if relic_manager.is_awakened("xxx"): draw_count = ...` 硬编码遗物觉醒态分支。

**修复路径**：流程级效果需要流程级钩子链（单位级 HookChain 不适用）：
1. 在 `hook_registry.gd` 新增流程钩子常量（如 `HOOK_ON_DRAW_COUNT`、`HOOK_ON_DECK_EXHAUSTED`、`HOOK_ON_BATTLE_VICTORY`）
2. 给 `BattleController` 添加 `var hook_chain: HookChain`，在 `_init`/`_ready` 中初始化
3. 遗物注册到流程钩子（遗物 manager 需引用 `battle_controller.hook_chain`），回调返回修正后的值或写 ctx
4. `battle_controller` 在对应流程 trigger 钩子，使用返回值：
   ```gdscript
   draw_count = hook_chain.trigger(HookRegistry.HOOK_ON_DRAW_COUNT, draw_count, {})
   ```
5. 删除硬编码 `if is_awakened` 分支

### 模式 E：钩子定义但从未 trigger → 补触发点

**偷懒形态**：`HOOK_CALC_BLOCK` 在 `hook_registry.gd` 定义了，但 `gain_block` 直接 `block += amount` 未触发钩子，导致 dexterity buff 注册的回调永不执行。

**修复路径**：
1. 在 `gain_block` 内部 trigger 钩子，用返回值替代直接赋值：
   ```gdscript
   func gain_block(amount: int) -> void:
       if amount <= 0: return
       var ctx: Dictionary = {}
       var final = int(hook_chain.trigger(HookRegistry.HOOK_CALC_BLOCK, amount, ctx))
       if final <= 0: return
       block += final
       block_changed.emit(block)
   ```
2. buff（如 dexterity）注册到该钩子返回修正值，移除旧的硬编码辅助路径（如 `get_total_block()` + `_execute_player_auto_block()` 特化调用）

### 修复优先级排序

1. **高**：效果 handler 直接改核心数值（hp/max_hp/base_strength）→ 模式 C
2. **高**：buff 硬编码 if 改数值 → 模式 A
3. **高**：跨单位硬编码 if → 模式 B
4. **中**：遗物流程级硬编码 if is_awakened → 模式 D
5. **中**：反击等事件型硬编码 if → 模式 A（用事件型钩子如 `HOOK_ON_BLOCKED`）
6. **低**：钩子定义未 trigger → 模式 E

### 修复后验证

- 语法检查：`godot --headless --path . --quit`
- 逐个偷懒红旗确认已删除硬编码分支
- 至少推演一个"与其他效果组合"的场景：新钩子注册的回调能否被其他效果通过同一 ctx 字段叠加
- 确认 `_unregister_buff_hook` 注销了所有新注册的钩子阶段（否则 buff 到期后回调残留）

## 设计意图检查要点

### 卡牌对象生命周期

核心约束：同一卡牌对象全程复用，不应额外实例化。检查：
- 创建：是否用 `scene.instantiate()` 而非自拼节点
- 转移：是否用 `reparent()` 而非删除+重建
- 回收：是否从节点池回收而非重新实例化

### UI 节点复用

核心约束：UI 节点全程复用。检查：
- 显示/隐藏：用 `visible` 属性而非 `queue_free()` + 重建
- 内容更新：修改属性而非替换节点

### 状态转换完整性

检查状态机所有状态转换路径，确认每个状态的入口/出口都正确执行初始化/清理。

## 提交规范

每个独立修复立即提交，提交信息格式：
```
修复/清理 + 简述

详细说明原因和修复方案。
```

多修复可合并为一个提交，但需在提交信息中逐条列出。
