# 验证与门禁（Verification）

> 最后验证：2026-12-31（本机 Godot 4.7.1 实跑：门禁 238/238、error_probe 4/4、一致性 steps=8；见下方 2026-12-31 行）
> **版本边界（2026-12-31）**：旧实测只属于当时的输入路径与环境，不能证明本轮运行结果。`9e0261bf` 之后的入口以 §1.1、§5 和 [引擎运行规范 §8](../../doc/architecture.md) 为准；§1.2、§1.3 和 §6 保留历史证据。
> **2026-12-31 晚实跑（本机 Godot 4.7.1，`84da2909` + 黄金基线更新）**：`run_gate.ps1 -Golden compare` → `pass=238 fail=0 result=PASS`；`-Case error_probe -Golden off` → 4/0 PASS；`action_consistency.tscn` → PASS steps=8；`check_data.ps1` → PASS errors=0 warnings=1；`check_norms.ps1` → 23/0。窗口实机、动画、存档等仍未覆盖，见 [current-state.md](current-state.md) §3。
> 原则：**通过 ≠ 无问题。** 门禁只覆盖它编码的类别；verifier 仍要读 diff、做判断。

## 1. 原环境快照（2026-11-25）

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

**当时的结论：只有一个战斗用例（`battle_baseline`）**。
其余 6 个门禁（parse/scene/data/effect/diff/all）仍未落地；`gate_effect` 这类静态检查仍靠人读 diff。

## 1.1 入口怎么跑（一条命令）

```
# 有正常写权限的机器（PowerShell 7 或 Windows PowerShell 5.1 都行）
pwsh       -NoProfile -File .\scripts\test\run_gate.ps1 -Golden compare
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\test\run_gate.ps1 -Golden compare

# 反例/错误检测专项
... -Case error_probe -Golden off

# 2026-12-31 新增内存用例：不走存档与场景导航，仍需要 Godot
... -Case battle_requests
```

- 退出码：`0` 全 PASS ｜ `10` 有 FAIL ｜ `20` harness 自错 ｜ `30` 没拿到 SUMMARY（崩溃/超时）｜ `40` 环境错。
- **真值只认 `[gate] SUMMARY pass= fail= result= seed=`**：Godot 里脚本 parse error 时进程仍可能退 0。
- 2026-11-24 实测：`pass=21 fail=0 result=PASS seed=20261124`，exit 0，耗时约 1.5 秒；
  同命令连跑两次 stdout 的 sha256 相同。
- 沙箱注意：本机没有 `pwsh`，只能用 `powershell`；`run_gate.ps1` 是 **UTF-8 with BOM**（5.1 无 BOM 会按 ANSI 读，
  中文路径变乱码 → 误报 40）。写不了 `user://` 的环境里引擎会启动即崩（signal 11），
  `run_gate.ps1` 已用 `--log-file <可写目录>` 绕开，并把同一路径用 `--log-path=` 传给 harness。

### 1.1.1 统一入口与 pre-push（P0-3，2026-12-31 起）

**一条命令跑本机全量 headless 检查**（在仓库根目录）：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check\run_all.ps1
# 指定 Godot / 本次日志根目录 / seed（seed 默认 20261124）：
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check\run_all.ps1 -Godot <godot_console.exe> -OutDir <可写目录> -Seed 20261124
```

- **按顺序含 5 项**：[check_norms.ps1](../../scripts/check/check_norms.ps1) → [check_data.ps1](../../scripts/check/check_data.ps1) → [run_gate.ps1](../../scripts/test/run_gate.ps1) `-Case all -Golden compare` → `run_gate.ps1 -Case error_probe -Golden off` → [action_consistency.tscn](../../scripts/test/action_consistency.tscn)（headless，沿用 §1.3 的命令，另加 `--log-file` 指向本次 run 目录）。[run_all.ps1](../../scripts/check/run_all.ps1) 不重复实现检查逻辑，只调用既有脚本/命令并汇总。
- **Godot 解析**：`-Godot` → `$env:GODOT_BIN` → `scripts/test/run_gate.ps1` 的默认路径（按 UTF-8 读取）。`run_all.ps1`、钩子与安装脚本均为 ASCII，避免 Windows PowerShell 5.1 对无 BOM UTF-8 的误读；解析失败直接报 `ENV-ERROR godot-not-found`。
- **判定真值**：每项都必须子进程退出码 0 **并且**捕获输出里有真值 SUMMARY 才算 PASS——`[check] SUMMARY pass=N fail=0`（且 N>0）、`[data] SUMMARY errors=0 warnings=N`、`[gate] SUMMARY pass=N fail=N result=PASS seed=<请求的 seed>`（compare、error_probe 各一条）、`[consistency] SUMMARY result=PASS seed=<请求的 seed>`。缺 SUMMARY、FAIL、退出码非 0、seed 不符都算失败；`check_data` 的 warnings 与 `check_norms` 的 WARN 不改变该项 PASS（沿用各脚本既有契约）。
- **退出码**：`0` = 5/5 全 PASS；`1` = 至少一项 FAIL（含缺 SUMMARY）；`40` = 环境错（Godot/helper 不存在、输出根不可写）。各步跑完后再给出 `[run_all] VERDICT=...` 汇总（Godot 路径预检失败会在启动检查前直接 40）。
- **日志位置**：默认根 `%TEMP%\card-run-all\`；每次新建唯一 `run-<yyyyMMdd-HHmmss>-<id>\`，不覆盖旧运行或证据目录。`-OutDir` 只作为根目录，仍会在其下新建本次 run 子目录。run 内有 `01-check_norms.log`、`02-check_data.log`、`02-check_data.godot.log`、`03-run_gate_compare.log`、`04-error_probe.log`、`05-action_consistency.log`、`05-action_consistency.godot.log`、`summary.txt`、`summary.json`；`run_gate` 自己的 `gate-output.txt`/`godot.log` 在其 `run_gate_compare\`、`error_probe\` 子目录。排查先看 `summary.txt`，再按失败项看对应日志。
- **耗时提示**：2026-12-31 本机实跑（Windows PowerShell 5.1，Godot 4.7.1 mono official，seed=20261124）：全量 `run_all.ps1` **约 7–8 秒**（首轮 wall 7s，各项 0.5/1.2/2.0/1.6/1.4s；文档改完后的最终回归 wall 8s；均 exit 0、5/5 PASS）；pre-push 直接实跑约 8 秒。含两轮 Godot 战斗门禁和 7200 帧上限的一致性测试，不适合每次保存/pre-commit 跑；默认放 pre-push / 里程碑 / 收尾验收。若并发导致偶发失败：只重跑一次 `run_all.ps1` 并保留两次 run 目录，报告注明；不要放宽断言。
- **范围**：仅 headless 检查，不调用 `run_harness.ps1`、不驱动窗口；一致性命令的 `--log-file` 指向本次 run 目录（不写默认 `user://logs`）。2026-12-31 实跑中一致性进程的 TestDriver autoload 仍打印 `Failed to listen on port 9876: error 22`（窗口 harness 占用；一致性测试不走该 socket），真值 `[consistency] SUMMARY result=PASS seed=20261124`；Godot 退出时还有 ObjectDB/资源泄漏 warning，不影响 SUMMARY/退出码，记录在此不算“无报错”。
- **失败路径实测 2026-12-31**：`$env:GODOT_BIN='C:\nonexistent\godot.exe'; powershell ... run_all.ps1` → 只输出 `[run_all] ENV-ERROR godot-not-found: C:\nonexistent\godot.exe`，**exit 40**，未启动任何 Godot 检查。另用无输出、exit 0 的占位 `-Godot`（证据目录里的 `noop-godot.cmd`）实测：`check_data`/`gate_compare`/`error_probe` 以 exit 30 报无 SUMMARY，`action_consistency` 子进程 exit 0 但缺 `[consistency] SUMMARY`，run_all 同样判 FAIL，**exit 1**（`VERDICT=FAIL passed=1 failed=4 total=5`）；也就是“子进程退出码 0 但没拿到真值 SUMMARY”绝不会算 PASS。

**pre-push 钩子**（默认全量，紧急可跳过）：

- 安装（幂等，写本仓库本地配置 `core.hooksPath=scripts/hooks`）：
  `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\hooks\install.ps1`
  等价手工：`git config core.hooksPath scripts/hooks`。若本地 `core.hooksPath` 已有别的值，安装脚本会拒绝（exit 1）；确认要覆盖才加 `-Force`；脚本重复运行第二次起输出 `already installed` 且不改配置。卸载/恢复：`git config --unset core.hooksPath`（若原先是别的值就改回原值）。
- [pre-push](../../scripts/hooks/pre-push)（POSIX sh，Git for Windows 的 sh 执行）忽略 `<remote-name> <remote-url>` 与 stdin 的 ref 列表，直接跑 `scripts/check/run_all.ps1` 全量；非零退出码原样返回给 git，阻止 push。Windows 上不依赖 POSIX 执行位；类 Unix 检出如缺执行位先 `chmod +x scripts/hooks/pre-push`。
- **紧急跳过**（默认永远全量；只用于紧急情况）：`CARD_SKIP_PRE_PUSH=1 git push`（PowerShell：`$env:CARD_SKIP_PRE_PUSH='1'; git push`）。只识别值 `1`，其它值照常跑。跳过时钩子只打印 `[pre-push] SKIPPED ...` 并 exit 0，不调用任何检查。
- 2026-12-31 验证（**未真的 git push/commit/stash**）：直接 `sh scripts/hooks/pre-push origin https://example.invalid/card.git` → 全量 5/5 PASS、exit 0（约 8 秒）；`CARD_SKIP_PRE_PUSH=1 sh ...` → exit 0 且立即跳过；`GODOT_BIN='C:\nonexistent\godot.exe' sh ...` → exit 40 且打印 BLOCKED；`git -c core.hooksPath=scripts/hooks hook run pre-push -- origin https://example.invalid/card.git` → 经 git 调用同一钩子，5/5 PASS、exit 0。安装脚本的幂等与拒绝覆盖/`-Force` 已实测，验证完已把本地 `core.hooksPath` 恢复为未设置（即当前克隆仍**未**自动启用钩子，需按上面命令安装）。

**CI（可选，尚未在 GitHub 实跑）**：[.github/workflows/checks.yml](../../.github/workflows/checks.yml) 在 `push` / `pull_request` / `workflow_dispatch` 上，用 `windows-latest` 下载 Godot `4.7.1-stable` mono win64 官方 release（`https://github.com/godotengine/godot/releases/download/4.7.1-stable/Godot_v4.7.1-stable_mono_win64.zip`，SHA-256 `764a089809fb1a6f745686ce9f6d3ca83adce8fb60fb9a4e2324b63baaebaa45`；版本/资产地址与 digest 于 2026-12-31 经 GitHub API `releases/tags/4.7.1-stable` 查得），`--headless --import` 后跑 `run_all.ps1`，并上传日志 artifact。**此工作流未在 GitHub 上实跑，待首个 PR/推送验证**；本轮只有本地入口/钩子证据。`.gitignore` 已加 `!.github/` 让工作流可被 git 跟踪；本地 pre-push 钩子不会在云端生效，CI 与钩子互不替代（CI 不能替代本地窗口 harness 的验证）。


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

每个检查一个独立命令；统一入口 `run_all.ps1` 串起全量（§1.1.1；只接 pre-push，未接 pre-commit）。

| 命令 | 检查 | 速度 | 何时 |
|---|---|---|---|
| `gate_parse` | GDScript 语法/解析；改动脚本逐个 `analyze_script` 或 `--headless --import` | 快 | 每次 |
| `gate_scene` | 改动的 `.tscn` 能加载；脚本/资源引用存在 | 快 | 每次 |
| `gate_data` | 卡牌/敌人/遗物 JSON：schema、ID 唯一、`effect_type`/`buff_id`/卡牌引用存在 | 快 | 每次 |
| `gate_effect` | AGENTS.md 红旗：效果里直接改 `hp/block`、硬编码 `if has_buff`、钩子定义未 trigger、`暂时/先这样/TODO` | 快 | 每次 |
| `gate_test` | 回归测试场景：固定 seed、足够 `--quit-after` 帧数、解析 PASS/FAIL —— **已落地 1 个用例**：`run_gate.ps1`（`battle_baseline` + `error_probe`） | 慢 | pre-push / 里程碑 |
| `gate_diff` | 改动是否只在任务范围；无残留 `print`、无 `taskkill` 通配符、无未跟踪的必需文件 | 快 | 每次 |
| `gate_all` | **已落地为 `scripts/check/run_all.ps1`**（§1.1.1）：固定顺序串 5 项，某项失败也继续跑完再汇总，最终非零退出 | 本机约 7–8s | pre-push / 里程碑 / 收尾 |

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

- `all` 运行 `battle_baseline` 和 `battle_requests`；错误探针另跑。前者仍是 6×斩击 vs 哥布林的合成夹具，不是可配置的玩家出战卡组；后者见 [针对性用例](../../scripts/test/battle_request_cases.gd)；2026-12-31 P0-1 补充的内存用例见 [覆盖用例](../../scripts/test/battle_coverage_cases.gd)（多敌人短局、DEFEAT、牌组耗尽、两个被动、时点补漏、隔离存档失败路径；`-Golden compare` 实跑 `pass=400 fail=0 result=PASS seed=20261124`，`error_probe` 4/0）。仍不覆盖全流程、多敌人长局、窗口交互/动画与真实 `user://` 存档往返；存档用例只在 OS 临时目录，用替换 `SAVE_PATH` 重载同一份 `save_manager.gd` 源码，不调用真实存档。同归于尽未裁决，门禁不写胜负断言。
- `--golden=compare` 仍是默认值。旧 2 回合基线来自旧驱动（直接传出牌数组，未移出手牌、没有目标骰），已作废；2026-12-31 晚主人确认新版规则无误后，`battle_baseline.json` 已更新为 5 回合（玩家 HP 45→36、哥布林 12→7→2→2→0）。不能用"重录"代替规则核对：要改黄金必须说明规则依据并复跑 compare。
- `test_scene/` 与开发工具已纳入仓库，手工脚本仍不是门禁；`scripts/test/` 才是。历史检出缺插件的判断不外推到当前版本。
- gdmcp 依赖编辑器连接；编辑器未开时只能做静态检查 + 上面这条 headless 门禁。
- 门禁不能证明"好玩"；可玩性靠盲测 + 玩家日记，不靠门禁。
- 门禁不能证明"需求被正确理解"；AC 由 designer/用户确认。
- 驱动流程**没有进门禁**：完整玩家流程靠 `card-game-driver` 实跑，换 seed / 新地图要重跑。
- 一致性测试（`action_consistency.tscn`）是**独立命令**，没接进 `run_gate.ps1`；改战斗入口后要手动跑（已接入统一入口 `run_all.ps1`，见 §1.1.1）。
- 旧 `reward:back` / `RewardScreen` 记录不代表当前入口；现在是胜利返图后展示一次性结算浮窗。
- 动作 id 不稳定是设计使然：卡 `play:<instance_id>` 每次进战斗变、地图 `map:node:<uid>` 每局变——必须每次 `get_actions` 重新拿，不能缓存。
- `user://` 写失败只在受限会话（Low IL）出现（2026-11-25 两轮复验）；正常权限可写，`开始游戏 → 确认` 会真的覆盖 `user://savegame.json`（`scripts/save_manager.gd:9`）。
- Godot 4.7.1 没有 `--user-data-dir`；盲测/自动化前必须备份 `%APPDATA%\Godot\app_userdata\card` 整目录（或只走「继续游戏」），跑后恢复并核 SHA——本次流程见 `evidence/full-access.md`。
- 根 `game_test_skill.md` 是旧文档（说 autoload 常驻、含 taskkill），**不要照它做**；以 `card-game-driver` 为准。

## 6. harness baseline 历史（2026-11-24，当时的完成项与待办）

1. ✅ 确认 Godot 能启动项目：`--headless` + `--log-file <可写路径>`（不写 `user://` 的沙箱也能跑）。
2. ✅ TestDriver 加载方式：第 9 个 autoload + `-- --harness` 门控（正常游玩不监听）。
3. ✅ 最小链路跑通并加码：不是"打一张牌截图"，而是整场战斗 + 21 条断言 + `[gate] SUMMARY` + 退出码。
4. ✅ `scripts/test/` 纳入 git 的前提已做（删 `.gitignore` 那一行）；`test_scene/` 保持原样不动。
5. ✅ 结果已写回本文件 §1。

仍待办：

- `scripts/test/` 的 git 暂存需要重跑一次 `git add scripts/test/`（旧快照问题，见 task 实现报告）。
- 其余 6 个门禁（parse/scene/data/effect/diff/all）仍未落地；`gate_all` 只预留了位置。（2026-12-31 更新：data 检查与统一入口 `run_all.ps1` 已落地，见 §1.1.1；parse/scene/effect/diff 等仍未独立落地。）
- 干净检出问题（`addons/` + `MCPRuntimeProbe`）需要用户决定：放行 `addons/` 还是去掉该 autoload。

> 运行时门禁只覆盖它编码的那一个用例；`PASS` 不等于"功能没问题"。
