---
name: card-game-driver
description: 用 TestDriver socket 驱动卡牌项目（Godot 4.7）跑真实玩家流程：带 --harness 启动、批量点按钮/选骰/出牌/选目标/结束回合、截图、读引擎报错；只做玩家能做的操作。
---

# card-game-driver — 游戏驱动

> 最后核对：2026-12-31（语义动作、请求入口与胜利返图按 `7ba14b30` 核对；P1-A：断连清理、多批顺序重连与终局等待已补）

## 一句话

通过 `scripts/test/test_driver.gd` 的 socket 接口操作正在运行的游戏，像玩家一样点按钮、选骰子、出牌、选目标、结束回合，并把**状态、截图、引擎报错**带回来。

## 什么时候用

- 需要真的把游戏跑起来验证流程（主菜单 → 地图 → 战斗 → 结算）。
- 盲测玩家（`card-playtester`）要操作游戏。
- 排查只有运行时才出现的问题（UI、报错、卡死）。

不用于：静态检查（用门禁）、改代码、改数值。

## 前置

- Godot console exe：脚本会自动找（`-Godot` → `$env:GODOT_BIN` → 项目上一级的 `Godot*\*_console.exe`）。
- Python 3（`test_scene/game_test_tool.py`）。
- 端口 **9876**，只绑 `127.0.0.1`；`TEST_DRIVER_PORT` / `-Port` 可改。

## 启动：必须带 `--harness`

`test_driver.gd` 只在命令行 `--` 之后的 user args 里出现 `--harness` 时才监听；正常游玩 / 编辑器 F5 不会监听。**不要**用普通方式启动后期待 socket 可用。

DSH 里命令进程一结束会收拾整棵进程树，所以必须放**后台 job** 并加 `-KeepAlive`：

```
& .\scripts\test\run_harness.ps1 -Port 9876 -Resolution "1600x900" -KeepAlive
```

- 看到 `[harness] ready pid=... port=9876` 才算起来。
- 端口已有人在听时脚本只打印 `ready (already listening; not started by this script)`：不重复起、也不碰别人的进程。
- 结束（只停自己写下的 pidfile；会校验 exe 路径 + 启动时间，拒绝停别人的 Godot）：

```
& .\scripts\test\run_harness.ps1 -Port 9876 -Stop
```

- 退出码：`0` 就绪 / 已就绪 / 已停；`21` 进程早退；`22` 超时（已清理自己起的进程）；`23` 找不到 exe；`24` 拒绝停（pidfile 校验不过）。
- 日志在 `%TEMP%\card-harness-<port>-<时间>.log`，`[TestDriver]` 行和引擎报错都在里面。

## 发一批命令

用 JSON 文件（推荐），别在 PowerShell 里拼带引号的 JSON——5.1 会把内嵌引号吃掉：

```
python test_scene/game_test_tool.py -t 120 -d <截图目录> -f batch.json -o result.json
```

- `-f` 输入 JSON（UTF-8；带 BOM 也认）
- `-o` 结果写文件（**读这个文件，不要读控制台**）
- `-t` socket 超时秒（默认 30；批次里 `wait` 多就加大）
- `-d` 截图目录（默认 `<test_scene>/screenshots_tool`，按脚本位置解析，不依赖 cwd；`TEST_SCREENSHOT_DIR` 也可）
- `-p` 端口（默认 9876 / `TEST_DRIVER_PORT`）

批量格式：

```json
{
  "commands": [
    {"cmd": "click", "args": {"target": "开始游戏"}, "delay": 1.5},
    {"cmd": "get_state"}
  ],
  "screenshot": true,
  "screenshot_each_step": false,
  "stop_on_error": false
}
```

- 每条命令 `delay` 默认 0.3s；`screenshot: true` 在批次末尾截一张。
- 返回：`success`、`results[]`（每条 `cmd/success/data/error`）、`errors[]`、`game_errors[]`、`screenshot_file`。
- `get_errors` 的结果在 `results[]` 对应条目的 `data` 与 `detector_broken` 字段里（`false` 才说明日志检测器在工作）。每次工具进程退出都会断开连接，同一 harness 进程支持多批顺序重连；2026-12-31 P1-A 起正常断开不再在引擎日志留下 `!is_open()` ERROR，所以无注入时 `get_errors.data=[]` 才是干净的。
- **中文显示**：PowerShell 控制台会把 UTF-8 显示成乱码。按钮文字、卡名一律以 `-o` 的 JSON 文件为准（用 read 工具看），不要从控制台复制。

## 语义动作（默认用法，2026-11-25 起）

不再靠按钮文字/卡名/坐标/手牌下标；用**动作 id**，和玩家点击走同一条 `request_*` 链。

```json
{"cmd": "get_actions"}
→ {"state": {"scene": "BattleScene", "battle": "PLAYER_SELECT", "turn": 1},
   "actions": [{"id": "dice:0", "kind": "dice", "label": "骰子 0 (4)",
                "enabled": true, "params": {"slot": 0, "value": "4", "card": null}, "needs": []}]}
```

```json
{"cmd": "act", "args": {"id": "dice:0"}}
{"cmd": "act", "args": {"actions": [{"id": "dice:0"}, {"id": "play:<instance_id>"},
                                     {"id": "target:0:0"}, {"id": "battle:end_turn"}]}}
→ {"ok": true, "code": "ok", "state": {...}}   // 批量：{"results": [...] , "state": {...}}
```

```json
{"cmd": "wait_until", "args": {"cond": "battle=PLAYER_SELECT", "timeout": 10}}
→ {"matched": true, "waited": 0.4, "state": {...}}
```

- `act` 默认等状态稳定（连续 3 次轮询相同；`timeout` 默认 8s）；`battle:end_turn` 与 `choice:*` 会等过 `RESOLVING/TURN_END/ENEMY_SELECT`（等待选牌 `choosing=true` 是稳定点）。等不到 → `code="timeout"`（动作可能已生效，看 `state`）。
- **终局（胜利）**：`act battle:end_turn` 可能返回/稳定在 `{"scene":"BattleScene","battle":"VICTORY"}`，约 0.3–0.8s 后才切到 `MapScreen`。**调用方必须再 `wait_until scene=MapScreen`** 再读浮窗/地图；不要只等 `battle=PLAYER_SELECT`（胜了不会再进，会超时）。过渡瞬间同一批里 `get_state` 可能已是 `MapScreen` 而 `get_actions` 仍显示 `BattleScene`（顺序差异）——**以 `wait_until scene=MapScreen` 为准**。
- `wait_until` 条件可组合（逗号=同时满足）：`scene=<stem>`、`battle=<状态机名>`、`awaiting_target=true|false`、`choosing=true|false`、`turn>=N` / `turn<=N`。`turn` 从第一次 `PLAYER_SELECT` 记 1。
- 错误码：`wrong_state`（相位/场景不对）、`not_found`（id 不存在/旧卡）、`disabled`（按钮/槽位/能量不允许）、`needs_dice`（该先选骰）、`needs_target`（还有攻击卡没选目标）、`timeout`。被拒的请求可带 `error` 文字，以 `code` 为准。

### 动作 id

| 类别 | id | 说明 |
|---|---|---|
| 卡 | `play:<CardData.instance_id>` | 每次进战斗会变；从 `get_actions` 拿，不要猜。免骰牌（`params.no_dice=true`）直接打出，不用选骰/目标 |
| 骰子 | `dice:<slot>` | 选中/切换激活骰子 |
| 卸骰 | `unload:<slot>` | 只有该槽装了牌才出现 |
| 目标 | `target:<enemy_idx>:<slot_idx>` | 等待目标时出现；索引按完整敌人数组（含已死敌人）与槽位 |
| 选牌回应 | `choice:confirm` / `choice:skip` | 只在 `choosing=true`（效果等待选牌）时出现，此时没有其他战斗动作；`confirm` 传 `params.instance_ids`（数组，从 `get_actions` 的 `params.options` 取），`skip` 不用参数 |
| 推进回合 | `battle:end_turn` | 相位自动分派：`TURN_PREPARE` 时只有 `battle:end_turn`（标签「回合准备」，揭速）与 harness 调试动作；`PLAYER_SELECT` 是标签「回合开始」的确认（整批扣费 + 结算） |
| 地图 | `map:node:<uid>` | 楼层 `layer_N`；交互物 `map:node:interactable:<id>`；动作 `map:node:action:<id>:<动作>` |
| 流程 | `menu:start` / `menu:continue` / `menu:confirm` / `battle:deploy` | 菜单/确认/出战 |
| 旧兼容 | `reward:back` | 只在 `RewardScreen` 场景列出（现行胜利一律回地图，不再进入；结算为返图后的一次性浮窗） |
| 调试（harness） | `debug:kill_enemies` / `debug:boost_speeds` | 只用于造胜利 / 加速对拼验证；不是玩家动作，不算自然流程证据 |

典型一回合：`battle:end_turn`（准备，揭速）→ `dice:0` → `play:<id>` → `target:0:0` → `battle:end_turn`（确认，扣费并结算）→ `wait_until battle=PLAYER_SELECT`。速度在准备时揭示，装卸/改目标/确认都不重掷；普通牌装槽只预留费用，确认时才整批扣费（`doc/battle-rules.md` §2.1、§4）。

若这一步是胜利回合（打死最后一个敌人），不要把 `battle=PLAYER_SELECT` 当收尾条件：改用 `wait_until scene=MapScreen`（见上面「终局」条）。

## 旧命令（legacy 命令仍保留）

> 命令名与参数保留；2026-12-31 核对 `scripts/test/test_driver.gd`：它们也转调同一套 `request_*`，只有真实请求被受理才返回成功（失败返回 `success:false` + `error=<code>`）。只建议在**验证 UI 本身**（按钮/弹窗/坐标/动画/截图问题）时用。
> 正常驱动请用上面的 `act`；用旧命令时按钮文字/卡名仍要以 `-o` 的 JSON 为准。下表是 23 条常用 legacy 命令；`test_driver.gd` 另有 `hover_at` / `click_at` / `release_at` 三条坐标输入命令（不是玩家语义动作）。


| 命令 | 参数 | 实测行为 / 注意 |
|---|---|---|
| `ping` | — | 返回 `pong`；启动后先发它 |
| `get_state` | — | 非战斗：`scene`、`scene_file`、`scene_children`。战斗额外给 `hand`、`enemies`、`player`、`dice`、`enemy_dice`、`dice_targets`、`battle_state`、`active_dice`、`awaiting_dice_target`、`draw_pile_count`、`hand_visible`、`choosing`、`turn`；`player` 里另有 `reserved_energy` / `available_energy` |
| `get_scene` | — | `{"scene": "MapScreen"}` |
| `get_scene_info` | — | 场景名 / class / `scene_file` / `in_battle` / 子节点 / 按钮 |
| `list_buttons` | — | `[{text, path, disabled, visible}]`；弹窗条目 `type:"dialog"`，有取消键时带 `cancel_text`。**自己按 `visible`/`disabled` 过滤**；已关闭但没销毁的弹窗仍会列出（`visible:false`） |
| `click` | `{"target": "文字"}` | Button 按文字**精确**匹配；弹窗按 ok 文字（如 `确认`）或 cancel 文字（如 `取消`）。**隐藏节点拒绝点击**（返回 `button hidden`） |
| `select_dice` | `{"index": 0}` | 需要战斗中且索引有效；成功后 `get_state.active_dice` 改变、手牌滑入（`hand_visible=true`） |
| `unload_dice` | `{"index": 0}` | 右键卸载该骰子装载的卡 |
| `play_card` | `{"card_name": "烈斩"}` | 先 `select_dice`；装载到该骰子，攻击卡进入等目标状态（`awaiting_dice_target`） |
| `select_enemy_dice` | `{"enemy_index": 0, "slot_index": 0}` | 攻击卡的选目标（转调 `request_select_target`）。**以 `get_state.dice_targets` 是否变化为准**；无效请求返回 `success:false` + `error=<code>` |
| `play_to_target` | `{"card_name","enemy_index","enemy_slot_index"}` | 一步装载 + 选目标；要求 `battle_state=PLAYER_SELECT` 且已选骰子 |
| `end_turn` | — | 按 `EndTurnButton`；按钮文字会变（`回合准备`/`回合开始`），命令不依赖固定文字 |
| `inspect` | `{"node_path","props":[...]}` | 从当前场景解析路径（`battle_controller/ui_controller/...`）；只可靠返回**属性**，方法名会返回 Callable 文本 |
| `dump_tree` | `{"node_path","max_depth"}` | 节点树文本；`root/...` 从根节点开始 |
| `hand_info` | — | 手牌/骰子节点/容器计数，调试用 |
| `get_viewport_info` | — | `viewport_size`、`scene_size`；战斗中另有 root/布局计算值 |
| `screenshot` | `{"path": "绝对路径.png"}` | 存 PNG；绝对路径与 `user://` 都可（2026-11-25 全权限复验）；受限会话里 `user://` 可能写不了，优先绝对路径 |
| `click_and_capture` | `{"text","count","frame_interval","dir"}` | 按按钮后连拍；`dir` 默认 `user://capture_seq/`（可写时可用），不确定就传绝对路径 |
| `wait` | `{"time": 2.0}` | 等待 |
| `wait_stable` | `{"max_wait","stable_frames"}` | **只判场景名稳定**，不代表动画结束 |
| `press_key` | `{"key":"enter\|escape\|space"}` | 只支持这三个键 |
| `get_errors` | — | 读引擎日志**新增**行；结果在 `results[]` 条目的 `data`（错误行数组）与 `detector_broken`（`true`=日志不可读/检测器坏了，不等于"没错误"；`false`=检测器可读） |
| `inject_error` | — | 自检：注入 1 条 `push_error` + 1 条空调用错误，之后 `get_errors` 应看到 2 条 |

返回里的 `game_errors` 是同一批命令执行期间的引擎错误；`errors[]` 是命令失败。

## 批量决策：哪些连着跑，哪些停下看

**可以连着跑（固定流程，可一条 `act` 批量）**
- 菜单：`menu:start` → `menu:confirm`
- 进战斗：`map:node:interactable:<id>` → `map:node:action:<id>:战斗` → `battle:deploy`
- 一回合：`dice:<slot>` → `play:<id>` →（攻击卡）`target:e:s` → `battle:end_turn`

**必须停下看 `get_actions` / `get_state`**
- 每次到地图：节点/交互物随机，按 id 走；`enabled=false` 的不要点
- 战斗每回合开始：手牌/骰子点数/能量变了，重新拿 actions
- `needs` 里有 `dice` / `target`：说明还差前置动作
- `game_errors` 非空时

**别硬编码**：卡 id（instance_id）、地图节点 uid、按钮文字每局都会变；一律以 `get_actions` 为准。地图第一层不保证是战斗（2026-11-25 实测可能是宝箱/空楼层）。

## 已实测的完整路径（2026-11-25）

```
start.tscn（menu:start / menu:continue）
  →（有存档）ConfirmationDialog → menu:confirm
  → MapScreen（map:node:<楼层>；map:node:interactable:<id>）
  → map:node:action:<id>:战斗 → PreBattleCardSelect → battle:deploy
  → BattleScene（battle:end_turn 准备 → PLAYER_SELECT）
  → dice:<slot> → play:<id> → target:e:s
  → battle:end_turn（确认，扣费并结算）
  → 胜利一律回 MapScreen（battle.gd `_on_battle_ended`；2026-12-31 核对：结算界面已废弃，返图后显示一次性结算浮窗，不再进 RewardScreen）；`act battle:end_turn` 若先返回 `BattleScene / VICTORY`，再 `wait_until scene=MapScreen` 等返图（约 0.3–0.8s）
```

- （2026-11-25 旧口径，已过期，不要再据此推规则）当时把对拼理解成“高伤减低压”；现行规则见 `doc/battle-rules.md` §2.1/§4/§5：准备时揭速、确认时整批扣费、先护甲再加成再相减、单向拦截要严格更快、防御对是两次单张、`NoClash`/`NoDice` 各自跳过。当时驱动没移出手牌、没选目标骰，2 回合的旧记录作废；黄金基线已按新规则更新为 5 回合。
- 手牌是**点骰子后才滑入**（`hand_visible`），不是每回合常驻。
- 菜单 `menu:start` 只在有存档时弹确认；`menu:confirm` 平时返回 `wrong_state`。
- 正常权限下 `menu:confirm` 会**真的覆盖存档**（先备份，见玩家边界）。

## 异常处理

| 现象 | 判断 | 处理 |
|---|---|---|
| `无法连接游戏 (端口 9876)` | 没起 / 没带 `--harness` / 已退出 | 重新 `run_harness.ps1`，先 `ping` |
| socket 超时 | 批次总时长超过 `-t` | 加大 `-t` 或拆批次 |
| 场景不对 | 弹窗/动画/切场景 | 截图 + `list_buttons` 再决定 |
| `button not found` | 文字不对/该按钮不存在 | 用 `list_buttons` 的真实 `text`；`disabled` 的按钮别点 |
| `dialog hidden (not clickable)` | 弹窗已关闭但节点还在树里 | 先让弹窗出现（点触发按钮）再点确认/取消 |
| `SaveManager: Failed to open save file` | 沙箱不给写 `user://`（环境限制，不是产品 bug） | 记录为环境限制；别当回归 |
| `get_errors` 空 | 可能只是这段时间没有新错误 | 先确认 `detector_broken=false`（socket 结果在 `results[]` 对应条目）；空数组 ≠ 无错误。P1-A 起正常断开/重连不会再多出 `!is_open()` ERROR |
| 进程早退 | 看 `[harness] FAIL: process exited early` | 读 `%TEMP%/card-harness-*.log`，**不要 taskkill** |

## 已知坑：进战斗后再截结算/奖励 / 进战前选牌

**症状**：`act map:node:interactable:endless_battle_N` 返回 True，界面也确实弹出「战斗」确认按钮，
但接下来 `click`（`path` / `node_path` 两种写法）都报 `button not found: `（名字为空），
`click_at` 猜坐标连着点空。

**原因**：那是地图上的**连锁确认**——`act` 只打开了确认层，真正的「战斗」按钮是**二层语义动作**，
`get_actions` 在弹窗帧才会把它列出来。

**正解（2026-11-29 实测通过）**：
```json
[{"cmd":"act","args":{"id":"map:node:interactable:endless_battle_3"},"delay":3.0},
 {"cmd":"get_actions","args":{}},
 {"cmd":"act","args":{"id":"map:node:action:endless_battle_3:战斗"},"delay":5.0}]
```
`get_actions` 返回里会出现：
```json
{"id": "map:node:action:endless_battle_3:战斗", "label": "战斗",
 "params": {"action": "战斗", "interactable_id": "endless_battle_3"}}
```
执行它 → 直接进 `PreBattleCardSelect`（再 `battle:deploy`（出战）才真正进战斗）。

**别做的事**：别去猜弹窗按钮的坐标；两次点空就停手，改用 `get_actions`。
`dump_tree` 里弹窗按钮的 rect 有时拿不到（还没 layout 完）。

## 玩家边界（硬规则）

- 只做玩家能做的操作：点可见按钮、选骰、出牌、选目标、结束回合。
- **不**用 `inspect`/`dump_tree`/`get_errors` 去改状态；它们是只读调试，不是玩家动作。
- **不**直接调用游戏内部函数改数值/加牌/改 HP。
- 隐藏的东西点不到（驱动也会拒绝）——这本身是"玩家也点不到"，不是绕过理由。
- **存档**：正常权限下 `开始游戏 → 确认` 会**真的覆盖** `user://savegame.json`；自动化/盲测前先备份 `%APPDATA%\Godot\app_userdata\card` 整目录，跑完恢复并核 SHA（Godot 4.7.1 没有 `--user-data-dir`）。
- 不 taskkill / 不按进程名杀 Godot；只 `run_harness.ps1 -Stop` 停自己起的进程。
- 不 commit/push；不改产品代码；发现 bug 记录，不顺手修。

## 编辑器 MCP（可选，不替代本驱动）

- 何时用：看场景树 / 读脚本 / 编辑器截图 / 调试器时用 `gdmcp`；跑玩家流程仍用本驱动。
- 起法：headless 起编辑器并带 `-- --mcp-server`，等 9080，`gdmcp --json doctor` 见 `editor_connected:true` 再用。
- 停法：只停自己记录的 PID（包装 + 引擎），确认 9080 关闭；不用通配符/映像名杀 Godot。
- 安全与未验证项见 `doc/godot-mcp.md`：默认 `auto_start=false`，别把 9080 暴露到 LAN。

## 相关

- `scripts/test/test_driver.gd`（驱动 + 命令实现）
- `scripts/test/run_harness.ps1`（启动/等端口/只停自己）
- `test_scene/game_test_tool.py`（Python 客户端）
- `.dsh/skills/card-playtester/SKILL.md`（用这套能力做盲测）
- `.dsh/shared/verification.md`（门禁与证据要求）
- 门禁：`powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\test\run_gate.ps1`（真值只认 `[gate] SUMMARY`）
