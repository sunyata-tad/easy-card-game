# 文件通信测试驱动（Python ↔ Godot autoload）

## 架构

Python 端写 `user://test_cmd.json`，Godot 端 TestDriver autoload 轮询读取并执行，写 `user://test_result.json`，Python 端读取结果。

```
Python: 写 cmd JSON → 轮询 result JSON
Godot:  _process 轮询 cmd → 执行 → 写 result JSON
```

## 关键实现细节

### TestDriver autoload (`scripts/test/test_driver.gd`)

1. **`process_mode = Node.PROCESS_MODE_ALWAYS`** — 必须设置，否则场景树暂停时 `_process` 不被调用
2. **`_busy` 标志** — 执行命令期间设为 true，防止重入。但注意：`_write_result` 应在 delay **之前**调用，避免 await 期间出错导致结果永远不写入
3. **`_get_current_scene()`** — 用 `GameManager.current_scene` 而非 `get_tree().current_scene`，因为游戏可能自定义场景管理
4. **ConfirmationDialog 处理** — 确认弹窗的 OK 按钮不是普通 Button，需 emit `"confirmed"` 信号而非 `"pressed"`
5. **骰子点击** — 骰子是 Control 节点不是 Button，没有 `pressed` 信号。需构造 `InputEventMouseButton` emit `gui_input` 信号
6. **卡牌点击** — emit `ui_controller.card_clicked` 信号（携带 CardData + card_node），而非 emit 卡牌节点的 `drag_ended`

### inspect 命令的属性链遍历

`get_node_or_null()` 只遍历场景树子节点，无法访问对象属性（如 `battle_controller` 是 BattleScene 的属性不是子节点）。需自定义 `_resolve_path`：
- 逐段尝试：先作为子节点 → 再作为对象属性 → 再作为数组索引
- 配合 `_make_json_safe`：Vector2→{x,y}、Color→{r,g,b,a}、Object→str()、Array/Dictionary 递归转换

### Python 端通信 (`test_client.py`)

1. **发送前清除旧 result 文件** — 防止读到上一次命令的结果
2. **轮询超时 30 秒** — 场景过渡期间 TestDriver 可能暂时不处理命令
3. **`wait_for_scene` 重试** — 场景切换不是瞬时的，需循环调用 `get_state` 直到场景名匹配或超时
4. **Windows 文件非原子写入** — 读到空内容或 `{}` 时应重试，不要直接返回

## 已知陷阱

### Godot 4 静默方法调用失败

调用不存在的方法（如 `get_enemies()` 实际名为 `get_all_enemies()`）会导致运行时错误，**静默中止整个函数**，后续代码（包括 `_write_result`）不执行。Python 端收到空响应 `{}` 而非超时或错误。

**排查方法**：逐步裁剪函数到最小版本，逐步加回逻辑直到失败，定位出错的属性/方法名。用 `ping` 命令（返回固定结果）对比验证通信本身是否正常。

### 属性名与方法名验证

Godot 4 中常见属性名与直觉不符：
- CardData: `name`/`type`/`cost`（不是 `card_name`/`card_type`）
- EnemyUnit: `current_hp`/`max_hp`（不是 `hp`/`hp_max`），名字在 `data.name`
- PlayerManager: `current_hp`/`max_hp`（不是 `hp`/`hp_max`）
- EnemySystem: `get_all_enemies()`（不是 `get_enemies()`）

### 场景过渡时序

TransitionManager 的 transition 是多步异步过程（按钮消失 → 黑屏淡入 → 场景切换 → 入场动画 → 黑屏淡出），全程数秒。`GameManager.current_scene` 在 `change_scene` 中更新（场景切换步骤），但 BattleScene 的 `battle_controller` 在 `receive_data` → `_initialize_battle` 中才创建。点击"出战"后需等待足够时间再查询状态。

## 与其他测试方案对比

| 方案 | 适用场景 | 优势 | 劣势 |
|------|----------|------|------|
| 文件通信驱动 | 交互式全流程测试（多回合战斗、地图探索） | 驱动真实游戏、支持点击/选骰子/出牌等交互 | 需处理时序/延迟、通信可能丢消息 |
| Headless Expression | 布局属性验证（位置/尺寸/重叠） | 精确数值、无需截图 | 无法验证视觉效果、无法驱动交互 |
| CLI 截图 + analyzeImage | 视觉布局验证（UI 元素位置/完整性） | 人眼可读、验证渲染结果 | 无法交互、analyzeImage 可能误判 |
