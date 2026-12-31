> ⚠ **状态（2026-12-03）**：已被 `.dsh/skills/card-game-driver/SKILL.md` 取代。本文有两处与现状不符：TestDriver 需 `-- --harness` 才加载；正文含 taskkill，禁止使用。

# AI 游戏测试 Skill

> **已过期（2026-11-25）**：本文说 TestDriver 是常驻 autoload（实际要 `-- --harness`），并教用 `taskkill /f /im Godot*`（违反 `AGENTS.md` 进程规则）。
> 现行做法见 `.dsh/skills/card-game-driver/SKILL.md`：`scripts/test/run_harness.ps1` 起游戏、`test_scene/game_test_tool.py` 批量操作、`run_harness.ps1 -Stop` 只停自己起的进程。
> 本文留作历史，**不要照着做**。
> **2026-12-31 核对**：正文仍是 2026-11 的历史稿。现行语义动作（选牌 `choice:*`、免骰牌）、旧命令转调 `request_*`、胜利一律回地图（不再有 RewardScreen 结算页）都以 `.dsh/skills/card-game-driver/SKILL.md` 为准；下面的启动命令与 `taskkill` 禁止执行。

## 设计原理

AI 通过独立工具 `game_test_tool.py` 与游戏通信，像玩家一样直接操作游戏。
工具一次性接收操作序列，连续执行，到达需要分析的节点时返回状态+截图+报错。
AI 分析结果后决策下一批操作。**只需一次确认，不需连续请求权限。**

### 通信架构

```
AI (CodeArts)
  ↓ 一次性输入操作序列 JSON（只需确认一次）
game_test_tool.py (Python socket 客户端)
  ↓ socket 通信（端口 9876，可靠无竞态）
TestDriver (Godot autoload, socket 服务器)
  ↓ 调用游戏内部 API（像玩家一样操作）
游戏场景
  ↓ 返回状态数据 + 截图 + 报错
工具 → AI
  ↓ AI 分析结果，决策下一批操作
```

### 核心原则

1. **玩家行为边界**：工具只能执行玩家能做的操作（点击/选骰子/出牌/选目标），不调用内部 API 作弊
2. **不漏 bug**：像玩家一样走完整交互路径，攻击卡必须主动选目标
3. **批量决策**：一次性给出操作直到下一个需要分析的节点，中间不停顿
4. **截图+报错**：工具返回截图和执行中的报错，用于 UI 分析和异常排查

---

## 工具使用

### 启动游戏（历史示例，禁止执行）

游戏必须以带 TestDriver autoload 的方式运行（socket 服务器自动启动）：

> 已过期：示例缺 `-- --harness`，TestDriver 不会监听。现行启动用 `scripts/test/run_harness.ps1`（见 `card-game-driver`）。

```bash
start "" "D:\游戏开发\Godot_v4.7.1-stable_mono_win64\Godot_v4.7.1-stable_mono_win64_console.exe" --path "D:\游戏开发\项目文件\card"
```

### 发送操作序列

```bash
python test_scene/game_test_tool.py '{"commands":[...], "screenshot":true}'
```

或从文件读取：

```bash
python test_scene/game_test_tool.py -f commands.json -o result.json
```

### 输入格式

```json
{
  "commands": [
    {"cmd": "click", "args": {"target": "开始游戏"}, "delay": 0.5},
    {"cmd": "click", "args": {"target": "确认"}, "delay": 1.0},
    {"cmd": "wait", "args": {"time": 2.0}},
    {"cmd": "get_state"}
  ],
  "screenshot": true
}
```

### 输出格式

```json
{
  "success": true,
  "results": [
    {"cmd": "click", "success": true, "data": "clicked: 开始游戏"},
    {"cmd": "get_state", "success": true, "data": {"scene": "MapScreen", ...}}
  ],
  "errors": [],
  "screenshot_file": "test_scene/screenshots_tool/screenshot_20260101_120000.png"
}
```

---

## 命令参考

| 命令 | 参数 | 说明 |
|------|------|------|
| `ping` | 无 | 测试通信 |
| `get_state` | 无 | 获取完整游戏状态（场景/手牌/敌人/骰子/能量） |
| `list_buttons` | 无 | 列出所有按钮 |
| `click` | `{"target": "按钮文字"}` | 点击按钮/确认对话框 |
| `select_dice` | `{"index": 0}` | 选择骰子槽 |
| `play_card` | `{"card_name": "烈斩"}` | 点击手牌出牌 |
| `select_enemy_dice` | `{"enemy_index": 0, "slot_index": 0}` | 选敌方骰子（攻击卡选目标） |
| `unload_dice` | `{"index": 0}` | 右键取消骰子装载 |
| `end_turn` | 无 | 结束回合 |
| `wait` | `{"time": 2.0}` | 等待秒数 |
| `screenshot` | `{"path": "..."}` | 截图 |
| `dump_tree` | `{"node_path": "root", "max_depth": 3}` | dump 节点树 |
| `inspect` | `{"node_path": "...", "props": [...]}` | 检查节点属性 |
| `hand_info` | 无 | 手牌/骰子节点详细信息 |

---

## 测试流程

### 1. 从主菜单进入游戏（可连续执行，无需分析）

```json
[
  {"cmd": "click", "args": {"target": "开始游戏"}, "delay": 0.5},
  {"cmd": "click", "args": {"target": "确认"}, "delay": 2.0},
  {"cmd": "get_state"}
]
```

→ 分析节点：确认进入 MapScreen

### 2. 探索地图找战斗（需要分析 interactable 类型）

```json
[
  {"cmd": "click", "args": {"target": "第N层"}, "delay": 0.5},
  {"cmd": "list_buttons"}
]
```

→ 分析节点：查看 interactable 是敌人名（战斗）还是"空楼层"（事件）

**如果是空楼层**：继续点击下一层
**如果是敌人**：连续执行进入战斗

```json
[
  {"cmd": "click", "args": {"target": "敌人名"}, "delay": 0.5},
  {"cmd": "click", "args": {"target": "战斗"}, "delay": 1.0},
  {"cmd": "wait", "args": {"time": 2.0}},
  {"cmd": "click", "args": {"target": "出战"}, "delay": 1.0},
  {"cmd": "wait", "args": {"time": 2.0}},
  {"cmd": "click", "args": {"target": "回合准备"}, "delay": 1.0},
  {"cmd": "get_state"}
]
```

→ 分析节点：确认进入 PLAYER_SELECT 状态，查看手牌/敌人/能量

### 3. 战斗回合操作（每回合需要分析状态后决策）

**分析状态**：查看 `get_state` 返回的 hand/enemies/dice/energy

**决策出牌**（根据手牌和敌人状态选择最优策略）：
1. 选骰子：`{"cmd": "select_dice", "args": {"index": 0}}`
2. 出牌：`{"cmd": "play_card", "args": {"card_name": "烈斩"}}`
3. 攻击卡选目标：`{"cmd": "select_enemy_dice", "args": {"enemy_index": 0, "slot_index": 0}}`
4. 防御卡不需要选目标

**结束回合**：
```json
[
  {"cmd": "click", "args": {"target": "回合开始"}, "delay": 3.0},
  {"cmd": "get_state"}
]
```

→ 分析节点：确认战斗结果（仍在 BattleScene 则继续下一回合，回到 MapScreen 则胜利）

### 4. 验证战斗结果

- 回到 MapScreen = 胜利
- 仍在 BattleScene = 继续战斗
- 游戏卡住/报错 = 异常，需排查

---

## 决策规则

### 需要分析的节点（AI 停下来看数据做决策）

| 节点 | 需要看什么 | 决策什么 |
|------|-----------|---------|
| MapScreen interactable | interactable 类型 | 进入战斗 or 继续探索 |
| 战斗回合开始 | 手牌/敌人/能量/骰子 | 出牌策略 |
| 战斗结算后 | 场景/HP | 继续战斗 or 胜利 |
| 异常/报错 | 错误信息 | 排查 bug |

### 不需要分析的节点（连续执行）

- 主菜单→开始游戏→确认→MapScreen（固定流程）
- 点击敌人→战斗→出战→回合准备（固定流程）
- 策略明确时的出牌操作序列（选骰子→出牌→选目标→结束回合）

### 出牌策略参考

> 历史口径（2026-11-25）：数值与现行可能有出入（例：`烈斩` 现为 3 费）；现行以 `data/cards/` 与游戏为准。

| 卡牌 | 伤害/护甲 | cost | 用途 |
|------|----------|------|------|
| 斩击 | 5伤害 | 0 | 低费补刀 |
| 重斩 | 14伤害 | 1 | 中费输出 |
| 烈斩 | 26伤害 | 2~3 | 高费斩杀 |
| 格挡 | 5护甲 | 0 | 低费防御 |
| 铁壁 | 14护甲 | 1 | 中费防御 |
| 攻守兼备 | 10伤害+10护甲 | 2 | 攻防一体 |

**策略**：高伤害卡优先击杀，防御卡按需使用，能量管理。

---

## 异常处理

| 异常 | 检测方式 | 处理 |
|------|---------|------|
| 游戏卡住 | 命令超时（30s） | 重启游戏进程 |
| 通信断开 | socket 连接失败 | 重启游戏进程 |
| 命令失败 | `success: false` | 记录错误，分析原因 |
| 场景异常 | get_state 返回意外场景 | 截图分析 |
| 游戏崩溃 | 进程消失 | 重启游戏进程 |

### 重启游戏（禁止执行下方 taskkill）

> 按映像名 `taskkill /f /im Godot*` 会杀到编辑器，违反 `AGENTS.md`。只按 PID 停自己起的测试进程：`scripts/test/run_harness.ps1 -Stop`（见 `card-game-driver`）。

```bash
taskkill /f /im Godot_v4.7.1-stable_mono_win64_console.exe
taskkill /f /im Godot_v4.7.1-stable_mono_win64.exe
start "" "D:\游戏开发\Godot_v4.7.1-stable_mono_win64\Godot_v4.7.1-stable_mono_win64_console.exe" --path "D:\游戏开发\项目文件\card"
```

---

## 验证标准

1. **战斗流程完整**：从主菜单→地图→战斗→结算→回到地图
2. **无报错**：执行过程中无游戏报错
3. **UI 正确**：截图验证关键 UI 布局（手牌/骰子/连线等）
4. **交互完整**：攻击卡主动选目标，不跳过交互步骤
5. **状态一致**：get_state 返回的数据与截图一致
