# 验证与门禁（Verification）

> 最后验证：2026-11-25（新增驱动/盲测两个 skill 的实跑验证；门禁仍 21/21）
> 原则：**通过 ≠ 无问题。** 门禁只覆盖它编码的类别；verifier 仍要读 diff、做判断。

## 1. 当前真相（先读这段，再信任何命令）

| 项 | 状态 |
|---|---|
| Godot | 4.7.1；console exe 在 `D:\游戏开发\Godot_v4.7.1-stable_mono_win64\`（存在） |
| gdmcp | `.gdmcp/bin/gdmcp.exe` 存在；2026-11-24 `doctor` 返回 `SERVICE_UNREACHABLE`（编辑器/MCP 未运行） |
| godot_mcp | 插件已在 `project.godot` 启用 |
| TestDriver | `scripts/test/test_driver.gd`，**已是第 9 个 autoload**，但自身门控：只有命令行 `-- --harness` 才启动（否则 `set_process(false)` 直接返回，不监听 9876）。`listen(port, "127.0.0.1")` 只绑 loopback |
| 驱动入口 | `scripts/test/run_harness.ps1`：起 `-- --harness`、轮询 9876、只停自己写下的 PID（校验 exe + 启动时间）；DSH 里需后台 job + `-KeepAlive` |
| `test_scene/` | 仍是 untracked 的旧手工脚本（只 print + 无条件 quit），**不作为门禁**；新门禁在 `scripts/test/` |
| CI | 无 |
| 稳定 headless 测试 | **有**：`scripts/test/run_gate.ps1`（见 §2.1），固定 seed 跑真战斗，输出 `[gate] SUMMARY` + 退出码 |
| 错误检测 | `get_errors` / 响应里的 `game_errors` 现在读**引擎日志文件**（`scripts/test/log_tail.gd`），已用"注入错误能读到"验证（AC7） |

**结论：项目现在有可重复的运行时验收入口，但它只覆盖一个用例（`battle_baseline`）**。
其余 6 个门禁（parse/scene/data/effect/diff/all）仍未落地；`gate_effect` 这类静态检查仍靠人读 diff。

## 1.1 入口怎么跑（一条命令）

```
# 有正常写权限的机器（PowerShell 7 或 Windows PowerShell 5.1 都行）
pwsh       -NoProfile -File .\scripts\test\run_gate.ps1 -Golden compare
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\test\run_gate.ps1 -Golden compare

# 反例/错误检测专项
... -Case error_probe -Golden off
```

- 退出码：`0` 全 PASS ｜ `10` 有 FAIL ｜ `20` harness 自错 ｜ `30` 没拿到 SUMMARY（崩溃/超时）｜ `40` 环境错。
- **真值只认 `[gate] SUMMARY pass= fail= result= seed=`**：Godot 里脚本 parse error 时进程仍可能退 0。
- 2026-11-24 实测：`pass=21 fail=0 result=PASS seed=20261124`，exit 0，耗时约 1.5 秒；
  同命令连跑两次 stdout 的 sha256 相同。
- 沙箱注意：本机没有 `pwsh`，只能用 `powershell`；`run_gate.ps1` 是 **UTF-8 with BOM**（5.1 无 BOM 会按 ANSI 读，
  中文路径变乱码 → 误报 40）。写不了 `user://` 的环境里引擎会启动即崩（signal 11），
  `run_gate.ps1` 已用 `--log-file <可写目录>` 绕开，并把同一路径用 `--log-path=` 传给 harness。


## 1.2 驱动 / 盲测验证（2026-11-25）

目标：**skill 里声明的每条能力都要真跑通**；跑不通的补项目侧，或从 skill 删掉。
证据目录：`.dsh/work/T-20261125-agent-playtest/`（`batches/` = 发出去的 JSON，`evidence/` = 结果摘要）。

| 能力 | 结果 | 证据 |
|---|---|---|
| 启动 + 连接 | `ping → pong`；`run_harness.ps1` 打印 `ready pid=... port=9876` | `evidence/run-log.md` |
| 主菜单 → 地图 | `start.tscn` →（存档弹窗）确认 → `MapScreen` | `batches/20_*`、`evidence/flow.md` |
| 地图 → 战斗 | 第N层 → interactable → 战斗 → 出战 → `BattleScene` | `batches/24_*`、`30_*` |
| 战斗内操作 | `select_dice` / `play_card` / `select_enemy_dice` / `unload_dice` / `play_to_target` / `end_turn` 全成功 | `batches/25/27/31_*` |
| 战斗 → 结算 | 击杀后 `scene=RewardScreen`，有 `返回地图` | `evidence/flow.md` |
| 结算 → 返图 | `返回地图` → `MapScreen` | `batches/29_*` |
| 截图 | 批次 `screenshot` 与 `screenshot` 命令都产出 PNG | `evidence/screenshots.md` |
| 报错检测 | `inject_error` 后 `get_errors` 恰好 2 条；`detector_broken=false` | `evidence/errors.md` |
| 弹窗取消 / 隐藏按钮 | `canceled dialog: 取消`；再点 `确认` → `dialog hidden (not clickable)` | `batches/35/36_*` |
| 全权限：`user://` 可写 | `screenshot user://full_access_screenshot.png` 成功；`savegame.json` SHA 从 `C11C…` 变 `D96E…`；无 `SaveManager` 报错 | `evidence/full-access.md`、`shots-full/result40.json` |
| 全权限：存档恢复 | 跑前 369 文件备份 + SHA 清单；跑后 369/369 一致，`savegame.json` 回到 `C11C…` | `evidence/userdata-manifest-before.tsv`、`full-access.md` §5 |
| 全权限：`-Stop` 校验 | 命令行可读（不再 "unreadable"），`stopped pid=11568`，exit 0 | `evidence/full-access.md` §3 |
| 门禁 | `[gate] SUMMARY pass=21 fail=0 result=PASS seed=20261124`（2026-11-25 15:07 / 15:18 / 15:26 三次，最后两次含全权限） | `evidence/gate.txt`、`evidence/logs/gate-output-fullaccess.txt` |

**没覆盖**：DEFEAT、多敌人、牌组耗尽、正常中等完整性环境下的存档写入。这些不要写成"已验证"。

## 1.3 输入层（语义动作）验证（2026-11-25）

目标：agent 用**动作 id** 驱动，且与玩家点击走同一条 `request_*` 链；旧 23 条命令保留（legacy，语义未动）。
证据：`.dsh/work/T-20261125-player-actions/evidence/`（`p0-p1.md`、`consistency.txt`、`shots/`）。

| 项 | 结果 |
|---|---|
| `get_actions`（菜单/地图/战斗/出战） | 列出对应动作，含 `kind/label/enabled/params/needs` |
| `act` 战斗 5 动作 | `dice` / `play:<instance_id>` / `target` / `unload` / `battle:end_turn` 成功 |
| `act` 流程 | `menu:start` / `menu:confirm` / `map:node:*` / `action:战斗` / `battle:deploy` 成功 |
| 错误码 | `needs_dice`、`needs_target`、`wrong_state`、`not_found`、`disabled`、`timeout` 都实测到 |
| `wait_until` | `scene=` / `battle=` / `awaiting_target=true` / `turn>=2` 均能匹配；超时返回 `timeout` |
| 批量 `act` | 一条命令执行"选交互物+战斗"、`target+end_turn` |
| 一致性 | 同 seed 两场（旧 UI handler vs `act`），6 个稳定点 `get_state` 逐字段 diff **PASS** |
| 门禁 | `pass=21 fail=0 result=PASS`（多次，见 `evidence/gate-*.txt`） |

一致性怎么跑：

```
<godot_console> --headless --fixed-fps 60 --quit-after 7200 --path <项目根> \
  res://scripts/test/action_consistency.tscn -- --harness --seed=20261124
# 真值：[consistency] SUMMARY result=PASS
```

**没覆盖**：`reward:back` 在无尽模式不可达——`battle.gd:188-195` 胜利后直接回地图，`RewardScreen` 只走非无尽/`endless_layer=0` 分支；设置/卡组配置等场景没有动作。

## 2. 门禁设计（待落地）

每个检查一个独立命令；`gate_all` 串联；快速检查进 pre-commit，全量进 pre-push / 里程碑。

| 命令 | 检查 | 速度 | 何时 |
|---|---|---|---|
| `gate_parse` | GDScript 语法/解析；改动脚本逐个 `analyze_script` 或 `--headless --import` | 快 | 每次 |
| `gate_scene` | 改动的 `.tscn` 能加载；脚本/资源引用存在 | 快 | 每次 |
| `gate_data` | 卡牌/敌人/遗物 JSON：schema、ID 唯一、`effect_type`/`buff_id`/卡牌引用存在 | 快 | 每次 |
| `gate_effect` | AGENTS.md 红旗：效果里直接改 `hp/block`、硬编码 `if has_buff`、钩子定义未 trigger、`暂时/先这样/TODO` | 快 | 每次 |
| `gate_test` | 回归测试场景：固定 seed、足够 `--quit-after` 帧数、解析 PASS/FAIL —— **已落地 1 个用例**：`run_gate.ps1`（`battle_baseline` + `error_probe`） | 慢 | pre-push / 里程碑 |
| `gate_diff` | 改动是否只在任务范围；无残留 `print`、无 `taskkill` 通配符、无未跟踪的必需文件 | 快 | 每次 |
| `gate_all` | 按快→慢串联，失败即停，输出可指导修复 | — | pre-push / 里程碑 |

### 门禁输出约定
```
[gate:data] data/cards/foo.json:12: buff_id "bleed" 不存在于 data/buffs.json
  fix: 在 buffs.json 增加 bleed，或改成已存在的 id
```
- 必须带 `file:line` + 修复建议。
- 失败必须能让人知道"改哪里"，不能只报"failed"。

### 规则维护
- 常见误报：**修规则**，不要习惯性加 `# gate-ignore`。
- 确需豁免：在 `verification.md` 记录原因 + 期限 + 谁批准；到期必须处理。
- 每次修规则，补一个能复现原误报的用例。

## 3. 确定性要求

- 固定 Godot 可执行文件路径与版本；报告里记录版本。
- 测试固定 seed，并把 seed 写进报告；随机数不得依赖时间。
- 不依赖网络、系统时间、当前鼠标位置、窗口大小。
- 等待用帧数/固定时间，不用"睡一会儿"；`--quit-after` 是**帧数**，不是秒数。
- 测试前记录 `git status --porcelain`；测试后确认没有额外文件变化。

## 4. 证据类型（没有证据 = 未完成）

| 类型 | 要求 |
|---|---|
| 命令输出 | 命令 + 退出码 + 关键输出行；日志存 `.dsh/work/T-.../evidence/` |
| 日志 | Godot 日志路径 + 行号；错误必须原文引用，不转述 |
| 截图 | 路径 + 截图时间 + 对应操作步骤；UI 改动必须有 |
| 状态 dump | `get_state` / 节点属性 / 存档 JSON；关键字段要列出来 |
| diff | `git diff` 片段 + `git diff --stat`；用于证明"只改了这些" |

证据必须属于**本次**运行：带时间戳或 run id；不得复用上次截图/日志。

## 5. 已知限制

- 运行时门禁只覆盖 **1 个用例**（6×斩击 vs 哥布林，2 回合胜利）＋1 个错误检测用例；
  DEFEAT、多敌人、牌组耗尽、长战斗都没覆盖。
- `--golden=compare` 是默认值：用户 WIP 落地后 `res://scripts/test/golden/battle_baseline.json` 会变，
  门禁会 FAIL——这是"变更检测"的正常行为，需要显式 `--golden=write` 并 diff 确认是预期变更。
- 门禁假设了 `battle_controller` 的一批内部契约（`confirm_player_plays` 收显式数组、相位顺序、
  `battle_ended` 恰好一次、`_pending_plays` 字段名）。这些文件是用户 WIP，漂移会造成假失败。
- 干净检出跑不起来（独立问题）：`addons/` 不在 git + `project.godot` 的 `MCPRuntimeProbe` uid autoload，
  新克隆启动即报错，会让"0 引擎错误"断言失败。
- `test_scene/` 仍是 untracked 的旧手工脚本，不作为门禁；`scripts/test/` 才是。
- gdmcp 依赖编辑器连接；编辑器未开时只能做静态检查 + 上面这条 headless 门禁。
- 门禁不能证明"好玩"；可玩性靠盲测 + 玩家日记，不靠门禁。
- 门禁不能证明"需求被正确理解"；AC 由 designer/用户确认。
- 驱动流程**没有进门禁**：完整玩家流程靠 `card-game-driver` 实跑，换 seed / 新地图要重跑；门禁仍只覆盖战斗基线。
- 一致性测试（`action_consistency.tscn`）是**独立命令**，没接进 `run_gate.ps1`；改战斗入口后要手动跑。
- `reward:back` / `RewardScreen` 只在非无尽战斗出现；无尽模式胜利直接回地图（`battle.gd:188-195`），本次实跑没走到 `reward:back`。
- 动作 id 不稳定是设计使然：卡 `play:<instance_id>` 每次进战斗变、地图 `map:node:<uid>` 每局变——必须每次 `get_actions` 重新拿，不能缓存。
- `user://` 写失败只在受限会话（Low IL）出现（2026-11-25 两轮复验）；正常权限可写，`开始游戏 → 确认` 会真的覆盖 `user://savegame.json`（`scripts/save_manager.gd:9`）。
- Godot 4.7.1 没有 `--user-data-dir`；盲测/自动化前必须备份 `%APPDATA%\Godot\app_userdata\card` 整目录（或只走「继续游戏」），跑后恢复并核 SHA——本次流程见 `evidence/full-access.md`。
- 根 `game_test_skill.md` 是旧文档（说 autoload 常驻、含 taskkill），**不要照它做**；以 `card-game-driver` 为准。

## 6. harness baseline 现状（2026-11-24 已完成）

1. ✅ 确认 Godot 能启动项目：`--headless` + `--log-file <可写路径>`（不写 `user://` 的沙箱也能跑）。
2. ✅ TestDriver 加载方式：第 9 个 autoload + `-- --harness` 门控（正常游玩不监听）。
3. ✅ 最小链路跑通并加码：不是"打一张牌截图"，而是整场战斗 + 21 条断言 + `[gate] SUMMARY` + 退出码。
4. ✅ `scripts/test/` 纳入 git 的前提已做（删 `.gitignore` 那一行）；`test_scene/` 保持原样不动。
5. ✅ 结果已写回本文件 §1。

仍待办：

- `scripts/test/` 的 git 暂存需要重跑一次 `git add scripts/test/`（旧快照问题，见 task 实现报告）。
- 其余 6 个门禁（parse/scene/data/effect/diff/all）仍未落地；`gate_all` 只预留了位置。
- 干净检出问题（`addons/` + `MCPRuntimeProbe`）需要用户决定：放行 `addons/` 还是去掉该 autoload。

> 运行时门禁只覆盖它编码的那一个用例；`PASS` 不等于"功能没问题"。

