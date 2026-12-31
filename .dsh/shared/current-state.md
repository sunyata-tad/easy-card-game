# 当前状态（Current State）

> 最后更新：2026-12-31（源码与离线模拟 + 晚间本机 Godot 4.7.1 实机验收，见 §2.13 末条）。本轮看 §2.13；§2.1–2.12 为原环境的历史记录，包括当时的路径、行号、WIP、门禁和截图，不代表这次检出。
> 实机验收：2026-12-31 晚 · 本机 Godot 4.7.1 · `84da2909` + 黄金基线更新 —— P0-1 补充内存用例后门禁 400/400 PASS（`run_gate.ps1 -Golden compare`，两次运行逐条断言哈希一致；`error_probe` 4/0）、一致性 steps=8 PASS、数据校验 PASS、规范自检 23/0（见 §2.13 末条）。
> 本轮工作区：`main`，`HEAD` 与 `origin/main` 同为 `7ba14b305e78ecd9aff44002dfd4ed3f0acfe368`（`84da2909` 重构 + 黄金基线更新为 5 回合），开工 `git status --porcelain` 为空（工作区干净）。
> 注意：2026-12-31 起开发资料（`.dsh/skills`、`.dsh/shared`、`AGENTS.md`、`test_scene/`、`tools/` 等）已纳入版本库，改动会出现在 git status；`.dsh/work/` 任务产物仍默认忽略
> 规则：**先核对，再相信。** 本文件的每条"事实"都应能追溯到代码/命令；不确定的放"待验证"。

## 1. 一句话

Godot 4.7 卡牌游戏。先按 [任务导航](../../doc/README.md) 找玩法依据；[引擎运行规范](../../doc/architecture.md) 追踪规划、结算、奖励和存档的写入者与失败边界。

**2026-12-04 ~ 12-06 又有大改**（细节见 §2.8）：遗物系统改成「角色被动」（被动 = 常驻 buff）、结算显示改成钩子调用面板 + 对拼三段演出、伤害来源改成三态、稀有度定五档、素材合并进 `assets/`。

## 2. 按版本记录的事实

### 2.1 环境
- Godot 4.7.1 console：`D:\游戏开发\Godot_v4.7.1-stable_mono_win64\Godot_v4.7.1-stable_mono_win64_console.exe`（存在）。
- **headless 可启动（2026-11-24 实测）**：`--headless --quit-after 120 --path .` → exit 0。早前在受限沙箱里出现的 `signal 11` 是"写不了 `user://`"导致，**不是项目问题**；判断"能否跑"必须看有写权限的环境。
- 本机只有 Windows PowerShell 5.1，`pwsh` 不在 PATH；脚本用 `powershell -NoProfile -ExecutionPolicy Bypass -File ...` 调用。
- gdmcp：`.gdmcp/bin/gdmcp.exe`（存在，项目本地，不在 PATH）。
- **gdmcp 已验证（2026-12-01，headless 只读）**：`--headless --editor --path . -- --mcp-server` 起服务后，`doctor` 返回 `editor_connected:true`（Godot 4.7.1-stable / 插件 1.0.8），`scripts read` / `project info` / `scenes list` 均 `ok:true`。先前 `SERVICE_UNREACHABLE` 的原因是 `mcp_settings.cfg` 的 `auto_start=false` 且没传 `--mcp-server`。详见 [doc/godot-mcp.md](../../doc/godot-mcp.md)；安全约束见其 §6（保持 `auto_start=false`、开 `auth_enabled` + 强 token、别把 9080 暴露到 LAN）。
- godot_mcp 插件在 `project.godot` 中启用（`res://addons/godot_mcp/plugin.cfg`）。
- Autoload：`GameManager`、`GameData`、`SaveManager`、`CardPoolManager`、`UIStyle`、`TransitionManager`、`SettingsManager`、`MCPRuntimeProbe`。

### 2.2 仓库
- 分支 `main`；远端 `origin git@github.com:sunyata-tad/easy-card-game.git`。
- 入库前最近提交：`afb25dff feat: harness 语义动作层（get_actions / act / wait_until）`、`9ba855ea feat: 音效与动效素材链路`（2026-11-27 核对）。
- 2026-12-01 入库：`doc/` 与 `scripts/check/` 纳入 git（`.gitignore` 加 `!doc/`）；本次提交见 `git log`，不写死 hash。
- 2026-11-27 核对时工作区 0 行；当时的 `test_driver.gd` 修改与 `run_harness.ps1` 新增已在 `afb25dff` 提交。
- 2026-12-01 核对：工作区 14743 行未提交（`assets/` 批量删除等，属用户 WIP），未处理、未 commit；2026-12-06 核对升到 ≈14883 行（素材合并后又多了一批删除/新增），同样未处理。
- `tools/` 被 `/*` 白名单忽略（**刻意不进 git**）；`assets/sfx/reel.wav`、`assets/fx/*_preview.png`、`assets/ui/svg_example/` 也在 `.gitignore` 末尾被排除（演示产物）。
- 2026-11-24 的 17 个 WIP 改动已由 `9e4a7e18 wip: 保存工作区改动` 收进历史。
- `.dsh/`、`test_scene/` 全局忽略（`.gitignore` 第 36/39 行）；根 `game_test_skill.md` 被 `/*` 白名单忽略（第 8 行）。

### 2.3 战斗代码
- `scripts/battle/battle_controller.gd`（**919 行**）已有能量、骰子槽、速度、`PLAYER_SELECT` 状态、`_resolve_clash_pair()` 对拼结算、`_pending_plays` 速度排序。
- **旧世界已清（2026-11-24，共 281 行）**：`_perform_attack` / `play_card` / `end_player_turn` / `_on_player_turn_phase` / `_on_enemy_turn_phase` / `_execute_enemy_turns`、`turn_manager.gd` 整类、`state_machine` 的 `PLAYER_TURN`/`ENEMY_TURN`、`battle_rules` 的 `from_json`/`query`/弃牌字段、`player_manager.get_expected_attack_damage`、`enemy_system` 三个、`card_system` 四个、`buff_manager` 四个、`hook_chain.clear_hook`。
- `scripts/battle/state_machine.gd`（94 行）现在的状态只有：INIT / DRAW_PHASE / TURN_PREPARE / ENEMY_SELECT / PLAYER_SELECT / RESOLVING / TURN_END / VICTORY / DEFEAT。`is_player_turn()` 只剩 `PLAYER_SELECT` 一种为真。
- `scripts/battle/enemy_ai.gd` 已有基于牌组的 AI 决策与 AI 钩子（`HOOK_AI_*`）。
- `scripts/ui/dice_hex.gd`、`scripts/ui/clash_arrow.gd` 存在，说明骰子 UI 与对拼连线已实现。
- **已对账（2026-11-24）**：`battle_rules.gd` 的旧弃牌字段（`discard_attack_per_turn`/`discard_to_max_at_end`）与 `from_json()`/`query()` **已删除**（T-20261124-delete-old-world）。仍在生效的是 `initial_draw_count=5`、`turn_draw_count=1`；`max_hand_size=10` 半死（复制给 card_system，但抽牌不检查上限）。`roll_speed()` 保留，玩法随机走 `BattleRules.rng`（独立流，测试用 `seed_rng()` 固定）。

### 2.4 测试与验证（2026-11-24 重建）

- **门禁已落地**：`scripts/test/run_gate.ps1` 一条命令跑完战斗验收基线与 21 条断言。
  `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\test\run_gate.ps1` → `[gate] SUMMARY pass=21 fail=0 result=PASS seed=20261124`，exit 0（约 3 秒）。
  **真值只认 `[gate] SUMMARY`**，进程退出码只做诊断（0/10/20/30/40）。
- **反例已验**：把 `battle_rules.gd:14` 的 `initial_draw_count` 5→3 → exit 10 + 2 条 FAIL 带期望/实际；手改回后 sha256 与原文件一致。
- **`get_errors` 已修**：唯一真源 = 引擎日志文件（`log_tail.gd` 按偏移读完整行），`_error_log` 内存通道已删；`-Case error_probe` 注入前 0 条 → 注入后 2 条。
- **TestDriver 加载**：第 9 个 autoload，`_ready()` 用 `OS.get_cmdline_user_args().has("--harness")` 门控；正常游玩不监听 9876（已实测），测试模式才 `listen(127.0.0.1:9876)`。
- **完整玩家流程已用驱动跑通（2026-11-25）**：`scripts/test/run_harness.ps1` 起游戏（必须 `-- --harness`，后台 job + `-KeepAlive`），`test_scene/game_test_tool.py` 批量操作；实测 主菜单 → 地图 → 战斗 → RewardScreen → 返回地图，23 条命令逐条通过。证据见 `.dsh/work/T-20261125-agent-playtest/`。
- **驱动增量（只加不改语义，2026-11-25）**：`get_state` 补 `scene_file` / `dice[].value` / `enemy_dice` / `hand_visible`；`list_buttons` 补 `disabled` / `visible` / 弹窗 `cancel_text`；`click` 支持弹窗取消键并拒绝点击隐藏节点；`end_turn` 按 `EndTurnButton`（不再硬编码"结束回合"）。门禁仍 21/21（2026-11-25 15:07 / 15:18 / 15:26 三次，`[gate] SUMMARY pass=21 fail=0 result=PASS`）。
- **写权限（2026-11-25 两次环境复验）**：Low IL 会话里游戏写不了 `user://`（`SaveManager: Failed to open save file`，是环境限制）；切到 danger-full-access 后复验：`user://` 可写、`SaveManager` 无报错、`menu:confirm`/开始游戏会**真的覆盖** `savegame.json`（跑前备份 369 个文件，跑后逐文件 SHA 校验恢复，存档回到原值）。Godot 4.7.1 没有 `--user-data-dir`，隔离只能靠备份/恢复。证据：`.dsh/work/T-20261125-agent-playtest/evidence/full-access.md`。
- **输入层改造（2026-11-25，T-20261125-player-actions）**：新增 `scripts/test/player_actions.gd`（harness-only）+ TestDriver `get_actions` / `act` / `wait_until`；`battle_controller.request_select_dice / request_play_card / request_select_target / request_unload_dice / request_end_turn` 是规范入口，旧 UI handler 改为调用它们（UI 与 act 同一条链）。动作 id：`play:<instance_id>` / `dice:<slot>` / `unload:<slot>` / `target:e:s` / `battle:end_turn` / `map:node:<uid>` / `menu:start|continue|confirm` / `battle:deploy` / `reward:back`。
- **一致性验证（2026-11-25）**：`scripts/test/action_consistency.tscn` 固定 seed 组装两场相同战斗，A 走旧 UI handler、B 走 `act`，6 个稳定点 `get_state` 逐字段 diff **PASS**。旧 23 条命令保留（legacy，语义未动）。
- **脚本进 git**：`.gitignore` 已删 `scripts/test/` 忽略行，`git ls-files scripts/test` = 8 个文件（已随 `afb25dff` 提交）。
- **注意**：`test_scene/` 仍是 untracked（`game_test_tool.py`、`test_clash_real.tscn` 等），与本门禁无关。
- 无 CI；`gate_parse/scene/data/effect/diff` 仍未落地（只有 `gate_test` 这一条）。
- **已知盲区**：门禁的"运行期引擎错误数=0"断言统计窗口止于 `quit()` 之前；退出期泄漏（`1 RID / 69 ObjectDB / 28 resources`）不进日志文件，故该断言不等于"整次进程零错误"。

### 2.5 文档漂移
| 文档 | 标注日期 | 状态 |
|---|---|---|
| `README.md` | 早期 | 描述旧规则（大卡组/无能量/15 张卡），不可信 |
| `GAME_DESIGN.md` | 2026-08-28 | 描述"无能量 + 弃牌攻击"，早于 2026-10-22 的重构 |
| `PROJECT_STATE.md` | 2026-08-28 | 同上；已知问题 BUG-1~5 可能已过期 |
| `EFFECT_HOOKS.md` | 2026-08-07 | 钩子规范仍有参考价值，但含已删除的"蓄力"说明 |
| `game_test_skill.md` | 2026-11 左右 | **已被 `.dsh/skills/card-game-driver/SKILL.md` 取代**；原文仍有两处错：说 TestDriver autoload 常驻（实际要 `-- --harness`）、含 taskkill（违反 AGENTS.md）。未删，留作历史 |
| `AGENTS.md` | 2026-12-01 | 红线仍有效；**2026-12-01 已修**：删掉末尾 5 个不存在的 memory 引用，工作方式/验证纪律改为指向 `project.md`/`verification.md`，顶部加「必读 3 个」 |
| `doc/README.md` | 2026-12-01 | **已修**：索引 5→18 篇；2026-12-01 起 `doc/` 已入库（`!doc/`），`tools/` 仍不进 git；自检脚本指向 `scripts/check/` |
| `doc/cleanup-list.md` | 2026-12-01 | 隐私清理：本机用户名路径改为 `%TEMP%\card-cleanup-20261128\` |
| `scripts/check/check_norms.ps1` | 2026-12-01 | 从 `tools/check/` 迁入并入库；依赖本机 `AGENTS.md` / `.dsh/`，属 dev 备份 |
| `doc/godot-mcp.md` | 2026-12-01 | **新建**：gdmcp headless 只读验证（doctor + scripts read + project info + scenes list）；写操作未验证 |
| `doc/glossary.md` | 2026-12-01 | **新建**：17 个易混/判定相关术语，每词一行、一个唯一出处 |
| `doc/coding-principles.md` | 2026-12-01 | 有效；2026-12-01 末尾补「维护回路」（先脚本化 → 规则只写一处 → skill 只留入口） |
| `doc/assets-layout.md` | 2026-12-06 | **已按合并后现状重写**：14 个子目录、三类来源（生成流程 / 已清空 / 外部占位）、§4 已删清单补齐 AI 占位背景与散来源旧框 |
| `doc/passives.md` | 2026-12-03/04 | 新建的设计文档，第 1 步 + 样板 P-1 已落地（`data/passives/`），见 §2.8 ① |
| `doc/rarity.md` | 2026-12-03 | 新建：五档定义与三轴模型；卡框已重生成，`unique` 映射 2026-12-06 已跟上（§2.8 ④） |

### 2.6 旧经验库
- `.codeartsdoer/experience-reuse/experiences/` 有约 248 份经验（含归档），记录了 2026-09 至 2026-11 的重构、bug、UI、测试方法。
- 这些是**只读参考**；高价值结论提炼进 `decisions.md` / `verification.md`，原文不动。

### 2.7 素材链路（2026-11-27 新建；2026-12-06 路径同步到合并后的 `assets/`）

- **工具在 `tools/`，刻意不进 git**：`tools/sfx/gen_sfx.py`、`tools/fx/gen_fx.py`、`tools/art/svg2png.py`。三个脚本都按 `__file__` 推算项目根（上两级），可整目录拷到别的项目。
- **参数在 `assets/`，进 git（这是素材的源码）**：`assets/sfx/presets/*.json`（5 个音效）、`assets/fx/presets/*.json`（3 个动效）、`assets/svg/example/*.svg`、`assets/pixel/ui_kit/*.json`、`assets/cards/presets/*.json`、`assets/bg/presets/*.json`。
- **成品也在 `assets/`，进 git**：`assets/sfx/reel.wav`、`assets/ui/pixel_kit/*.png`、`assets/cards/*.png`、`assets/bg/*_px.png`；帧序列产物（`assets/fx/<name>/frame_NN.png` + `<name>_sheet.png`）目前已删，要用再 `tools/fx/gen_fx.py` 重跑。
- 2026-12-01 核对：工作区已删除 `assets/audio/sfx/`、`assets/fx/`（未提交）；重生成见上面命令，参数与生成器未动。
- 2026-12-06：原 `art_assets/` 里的参数与成品已并入 `assets/`，原目录只剩脚本 + `.cache/`（分类见 [doc/assets-layout.md](../../doc/assets-layout.md)）。
- 命令（cwd 在项目根）：
  - `python tools/sfx/gen_sfx.py` → 15 个 wav，全部 -1.0 dBFS
  - `python tools/fx/gen_fx.py --preview 4` → 3 组帧序列
  - `python tools/art/svg2png.py --in assets/svg --out assets/ui --scale 3`
- 音频规范由脚本强制：44.1kHz / 单声道 / 16bit / -1 dBFS / 5ms 淡入淡出 / 去直流；单条上限 2 秒。
- SVG 栅格化走 Godot `Image.load_svg_from_string()`，**零第三方依赖**（本机 pypi 不通，装不了 cairosvg/resvg）。脚本把 `APPDATA`/`LOCALAPPDATA` 指到 `art_assets/.cache/appdata`（构建缓存，保留原路径）；`.cache/` 已在该脚本目录的 `.gitignore` 里忽略。
- **未实现**：`kind: "music"`（BGM/配乐）会明确拒绝而不是静默出错；扩它要补音高层（notes/MIDI）、结构层（tempo/sections）、无缝循环三样。
- **未接入**：目前没有任何场景或节点消费这些 wav / 贴图。
- skill：`.dsh/skills/sfx-generation/SKILL.md`、`.dsh/skills/art-asset-generation/SKILL.md`。

### 2.8 2026-12-04 ~ 12-06 的大改（当时版本）

**① 被动系统：遗物 → 角色被动**

- 口径：**被动 = 常驻 buff**（无层数、不到期、回合结束不衰减），一个被动可以挂多个 hook。规范在 [doc/passives.md](../../doc/passives.md) §8。
- 数据：`data/passives/*.json`（现有 2 个：`guard_plus.json`、`terminal_cycle.json`）；加载器 `scripts/systems/passive_database.gd` 把它强制构造成常驻 `BuffData`（层数/期限由数据库覆盖，数据写错不生效）。
- 效果注册表：`scripts/effects/buff_effects.gd`（`BuffEffects.register()` 注册一个 builder；数据侧写 `hooks: [{hook, effect, priority, params}]`）。注册点 `scripts/effects/buff_manager.gd:72`；`scripts/systems/data_validator.gd:225` 会校验 effect 名有没有注册。
- 挂到玩家：`BattleController._load_player_passives()`（`scripts/battle/battle_controller.gd:152`，遍历 `GameData.player_passives`）；增删查在 `scripts/game_data.gd:132` 起；存档 `scripts/save_manager.gd:107/207`（旧存档没有 `player_passives` 键时按"默认无被动"兜底）。
- **终末轮回已迁成被动**：`data/passives/terminal_cycle.json`（走 BuffEffects）；`scripts/systems/relic_manager.gd`、`relic_data.gd`、`relic_database.gd` 顶部标「已迁移，待删」，只留对照。

**② 结算显示：钩子调用面板 + 对拼三段演出**

- 面板：`scripts/ui/hook_log_panel.gd`。每行「图标占位 + `来源名称：生效效果`」，按**触发顺序**从上到下；**每侧最多 10 行**（`MAX_ROWS`），**第 8 行起渐隐 0.8 / 0.6 / 0.4**；**左右两块**按"这条效果属于谁"分侧，分侧不动触发顺序（`hook_log_panel.gd:248`）。
- **先算后播（2026-12-06 改）**：面板条目由 `scripts/effects/settle_preview.gd` 在动效**之前**预演好（只走 `EffectResolver.compute_attack_damage()` / `base_value_for()` / `DamageIntake` 这类纯计算，不扣血不加 buff），创建面板时整份 `set_entries()`，**第一帧就是完整内容、没有任何占位行**。**面板只记修正**：力量/虚弱/易伤/减伤这类改变结果的钩子才上屏，**卡牌自身效果不显示**（没有"斩击：造成 5 点伤害"这种行）；**一条修正都没有就不建面板**（普通攻击什么都不显示）。真实施加仍在动画之后（血条不会提前掉）。`HookCallLog` 现在只作调试/日志用，面板不读它。
- 对拼三段：`scripts/ui/clash_show.gd`（段1 拼点 → 段2 判定 → 段3 伤害落地），入口 `ui_controller.begin_clash_resolve_animation()`（`scripts/battle/ui_controller.gd:2059`，多一个 `clash_entries` 参数），由 `battle_controller._resolve_clash_pair()` 按段驱动。**段3 也有面板**：受击侧修正（易伤/减伤/残像/薄葬），内容由 `settle_preview.preview_landing()` 预演。
- 规格在 [doc/battle-rules.md](../../doc/battle-rules.md) §5.2「结算面板 · 最终效果规格」（验收标准）：只收录起了作用的效果、攻击方与受击方都收录、按归属分左右、不收录卡牌基础效果与纯结算步骤、无条目不显示。
- 受击侧口径抽在 `scripts/effects/damage_intake.gd`（钩子修正 + 护甲拆分）：`PlayerManager.take_damage` / `EnemyUnit.take_damage` 与预演共用同一份，别各写一遍。预演期间 `settle_preview.is_active()` 为真，改状态的钩子（终末轮回的"伤害转移"）自己跳过。
- 卡牌尺寸（2026-12-06）：结算缩放口径在 `HandLayoutPresets.RESOLVE_SINGLE_SCALE = 1.0`（单张居中，原 0.5）/ `RESOLVE_CLASH_SCALE = 1.5`（对拼并排，原 1.0）；骰子槽悬浮预览 `ui_controller.DICE_PREVIEW_SCALE = 1.0`（原 0.5）。手牌 `CARD_SCALE` 仍是 1.0。
- 时长口径（[doc/battle-rules.md](../../doc/battle-rules.md)、[doc/ui-design-concerns.md](../../doc/ui-design-concerns.md) C-24/C-25 记的）：对拼 **≈1.11s**（0.22 + 0.62 + 0.27）；单张 **≈1.40s**（卡动画 ≈1.25 + 0.15 淡出）。伤害阶段不再停留，面板与卡同生同灭。headless 整段跳过；`--harness` 有窗口时用 0.5 倍时长。

**③ 伤害来源三态**

- `PlayerManager.take_damage(amount, source = null)`（`scripts/systems/player_manager.gd:57`）、`EnemyUnit.take_damage(amount, ignore_target_block, prevent_death, source = null)`（`scripts/systems/enemy_unit.gd:58`）。
- 判定统一走 `scripts/effects/damage_source.gd`：`kind()` → `"unit"` / `"none"`；`damage_is_from(source, side)` 在 `source == null`（中毒 / 环境 / 规则这类无来源伤害）时**一律 false** —— 即**不算"某方造成"**。不要再各处自己写 `source is PlayerManager`。

**④ 稀有度五档**

- 五档 `basic / common / rare / epic / unique`：颜色 / 中文名 / 排序权重在 `scripts/ui_style.gd:15-39`，字段在 `scripts/card_data.gd:11`；规则见 [doc/rarity.md](../../doc/rarity.md)。
- 卡框已按新五档重生成：`assets/cards/frame_{basic,common,rare,epic,unique}.png`；旧档 `frame_uncommon` 已删。
- ✅ **已修（2026-12-06）**：`UIStyle.rarity_frame_path()`（`scripts/ui_style.gd:72-78`）删掉了 `unique → frame_epic.png` 特判和那句旧注释，五档一律走 `frame_<rarity>.png`、未知档回退 `basic`。验证：门禁 `pass=21 fail=0 result=PASS` + 临时探针（五档 `loader=true file=true`，探针已删）。

**⑤ 素材合并进 `assets/`**

- 原 `art_assets/` 的内容（卡图 / 背景 / draft / svg / presets…）全部并入 `assets/`，`assets/` 是唯一素材目录（530 文件 / ≈27.31 MB）；原目录只剩 12 个 AI 生成脚本 + `.cache/` + `__pycache__/`（21 文件 / ≈68 KB），不再放图片。
- 文档里的路径已全量改成 `assets/`（只有 `.cache` 这类构建缓存保留原路径）。分类与"哪些已被清空"见 [doc/assets-layout.md](../../doc/assets-layout.md)。

### 2.9 UX-20261206：卡组配置 / 战斗准备 / 地图 / 箭头（2026-12-06 当日完成并实测）

> 需求与设计：`.dsh/work/T-20261206-ux-polish/{task,design}.md`；截图证据：同目录 `evidence/shots/`。
> 规范：[doc/deck-config-spec.md](../../doc/deck-config-spec.md)（新建）、[doc/map-ui-spec.md](../../doc/map-ui-spec.md) §A（新增）、
> [doc/ui-design-concerns.md](../../doc/ui-design-concerns.md) C-21/C-22 修订 + C-26（新增）。

- **卡组配置**：重排为「顶栏动作 + 左 3×3 + 右卡库 4 列」；状态机 = 新建 / 保存 / 删除 / 切换，
  保存不再要求重新输名字（打开即载入最近卡组）；保存**必须正好 9 张**（主人拍板）；删除二次确认；
  未保存有「● 未保存」+ 离开确认；名字 = 文件名，非法字符拒绝；`get_all_deck_names()` 按 mtime 倒序。
  实测：`14_deck_config.png`、`15_saved.png`（状态行「卡组「1」已保存」+ 文件 mtime 更新）、`15_delete_dialog.png`。
  战斗前 → 编辑卡组 → 返回也实测通过（`36_deck_clean.png` / `36_back_prebattle.png`；进去不再误报「未保存」）。
  未跑：不满 9 张被拒 / 非法字符 / 重名覆盖（驱动不能右击加卡、不能输入文字）。
- **战斗准备**：保留左右分栏，右栏加高到 590，卡组 3×3、130×170 全尺寸、一页 9 张不滚动；「出战」<9 张时禁用；
  全部按钮显式尺寸，`skin_tree(resize=false)`（旧版被强制 200×40，「出战」右边缘出屏）。实测：`19_prebattle.png`。
- **地图**：整屏从 VBox 流改成**固定层**（Header 40 / InfoPanel 152 / MapStage 196..648 / LogPanel 覆盖层）；
  点交互物改为信息区内**就地替换**——实测点前点后 MapStage(0,196,1152,452)、LogPanel(12,512,480,126)、
  Header(12,4,1128,40)、InfoPanel(40,44,1072,152) **完全不变**（`04_result.json`）。
  移动改成**镜头平移**：3×3 窗口整体位移（0.45s），所有节点从 `final-pan` 到 `final`，进入滑入/离开淡出；
  **能走就一定有动画**（删掉 `has_movement` 门控）。连线改 `RoadLayer._draw` 实时画：数据 `MapController.get_link_pairs()`
  只含真实连接，端点中心到中心、4px 硬边、斜向 2px 阶梯、可达金/不可达灰；动画期间每帧重画跟着节点。
  实测：`12_pan_mid1.png`（平移前 + 4 条真实连线）、`13_pan_mid1.png`（平移中，线跟着走、旧描述未换）、`13_pan_end.png`（终态）。
  **踩到的坑**：`map_controller` 每次移动先发 `interactable_deselected` 再发 `location_changed`，
  前者会把新地点内容提前贴到信息区（看起来像"没有动画"）——已在 `_on_interactable_deselected()` 用 `is_animating` 挡住。
- **战斗箭头**：`PixelArrow` 去掉 1px 脉动（敌方改**静态虚线** 8/6），链路改**连续像素路径**（2px 采样 + 4×4 方块 + 网格去重），
  箭头尖改 2px 网格扫描三角（16 档）；多箭头同目标按 `ARROW_LANE_GAP=10px` 分道（`ui_controller._relayout_arrow_lanes()`，幂等）。
  实测：`26_arrow_active.png`（平滑路径 + 目标括号；与 0.3s 后的 `26_arrow_active2.png` 哈希完全一致 = 不闪）。
  未实测：多箭头同目标实拍（驱动没有鼠标悬停命令）。
- **手牌**：`HandLayoutPresets.FAN_CENTER_BIAS = 25` → 扇形中心从屏幕 476 移到 **501**（可用区 [20,1002] 中点），
  9 张左右留白 72/72；1~12 张不越界且中心不跳。
- **门禁**：改动后 `run_gate.ps1` → `[gate] SUMMARY pass=21 fail=0 result=PASS seed=20261124`（2026-12-06 19:11）。

### 2.10 对拼参与模型 / 不占骰位卡 / 手牌视觉居中 / 胜利结算窗（2026-12-06 第二轮）

> 需求与设计：`.dsh/work/T-20261206-defclash/{task,design}.md`；证据：同目录 `shots/`（截图）与 `%TEMP%\card-harness-9876-*.log`。
> 规范：[doc/battle-rules.md](../../doc/battle-rules.md) §5.1（配对）/ §5.2 / §5.4（效果顺序，只记文档）/ §9（NoClash / NoDice）、
> [doc/card-face-spec.md](../../doc/card-face-spec.md) §3（手牌视觉居中）、[doc/ui-design-concerns.md](../../doc/ui-design-concerns.md) C-27（胜利窗）。

- **生效类型数据声明（2026-12-06 晚）**：19 张卡加 `effect_kind` = `attack` / `defense` / `support`（引擎用，**卡面不显示**）；
  `CardData.effect_kind` / `is_defense_card()`。纯防御卡判定只读这个声明，不再看 `target_type`/效果列表。
- **参与对拼改成声明制**：默认所有卡参与；数据标签 `NoClash` 声明不参与（薄葬）。
  `battle_controller._play_participates()` 只看这个声明，删掉了"有伤害或有护甲才参与"的效果类型判断。
  **不做分类显示**：`NoClash`/`NoDice` 只是引擎标签，从词条/筛选里隐藏，卡面描述也不写（主人 2026-12-06 晚拍板）。
- **防御对 = 两次单张（2026-12-06 晚修正）**：参与对拼的卡里有一张**纯防御卡**（`effect_kind == "defense"`）→
  先按卡面完整打出防御卡，再把攻击卡按一次**单方面攻击**结算；**不比较差值、不触发 `clash.*`**。
  带护甲的攻击卡（伤害+护甲，如攻守兼备）不是纯防御卡 → 护甲在拼点步骤 1 先结算，再比差值。
  实现 `_resolve_defense_pair()`；配对集合改 `{plays, kind}`，执行列表按 `clash`/`defense`/`single` 分派。
- **掩护（拉怪）**：速度更快的**纯防御卡** → 把一张低速攻击的目标改到自己骰子，组成防御对（每张最多一条）。
  本轮实测双方速度相同没触发，**未实拍**。
- **条件伤害（2026-12-06 晚）**：`first_damage_base(card, source, target)` 先判条件；条件不满足 = 这张牌不发起攻击（返回 -1），
  攻击力按 0 且不参与伤害加成。`damage_if_debuff` 未满足、`intent_damage` 按意图分支。
- **拼点伤害基数修 bug**：`effect_resolver.first_damage_base()` 原来只认 `effect_type == "damage"`，
  截除/贪食/契约这类条件伤害在拼点里一直算 0；现在覆盖 `damage / damage_if_debuff / damage_if_kill_max_hp / damage_and_stun_intent / contract`。
  副作用：这些卡在拼点里变强（正确的方向，但强度要重看）。
- **不占骰位（NoDice）**：`request_play_free_card()` + `_perform_free_card()` + `card_system.remove_from_hand_only()`；
  PLAYER_SELECT 直接从手牌打出、扣能量、立即结算、洗回，不占骰/不参与速度与对拼。寒芒出鞘已加 `NoDice`（引擎标签，卡面不写）。
  手牌显示时机不变（点骰子后才滑入——那是区分角色/骰子的设计）。
  实测：`no_dice=true`、能量 5→4、手牌移除、搜索到伤害卡、洗回（`47_result.json`）。敌方 AI 不用这类卡。
- **旧存档兼容**：`save_manager` 恢复牌组时 `tags` 与卡牌定义取**并集**（旧存档缺新标签会把 NoClash/NoDice 吃掉）。
- **手牌视觉居中**：`HandLayoutPresets.get_card_position(..., center_local_x)`，中心 = 屏幕中线（576），不再按"可用位置"算；
  证据 `48_hand_center.png`（4 张卡中心 ≈570）。上一轮的 501/+25px 口径作废。
- **胜利结算窗**：`victory_reward_overlay.gd` 改成显式全屏 anchors+offsets、`open()` 等一帧再居中、暗底 0.35、面板 alpha 0.92、420×220、淡入。
  构造验证：`panel_center=(576,324)`；**真实战斗胜利画面未捕到**（测试战斗没打完）。
- **门禁**：`pass=21 fail=0 result=PASS`（2026-12-06 22:52，防御对改成两次单张之后）；规范自检 `check_norms pass=23 fail=0`。

### 2.11 地图小改（2026-12-06 晚）：真实地名 / 去空图标框 / 交互弹窗

> 证据：`.dsh/work/T-20261206-defclash/shots/80_map_names.png`（地图）、`81_interact_popup.png`（交互弹窗）、`82_settlement_preview.png`（结算窗预览）。

- **地点名**：信息区第一行改为九宫格上该地点的显示名（无尽模式「第 6 层·战斗」、营地；普通地图真实地名）；
  删掉 `_place_name()` 的「塔门」占位（旧版所有地点同名）。
- **「这里有：」按钮**：`PixelScreenKit.make_action_button(..., with_icon=false)`，没有图标就不画 16×16 空图标位（左内边距 30→10）。
- **交互改成弹窗**：点单位 → 屏幕正中的半透明弹窗（`scripts/ui/interactable_popup.gd`，形态同 C-27）：
  单位名 / 描述 / 动作按钮 / 关闭；点空白也关。**信息区始终显示地点介绍**，不再被替换。
  旧的 `InteractionActions` 节点与就地切换逻辑已删除；动作仍走 `request_interact()`，状态变化会重新弹。
- **胜利结算窗**：`victory_reward_overlay.gd` 在**真实胜利流程**里验证（harness 调试动作 `debug:kill_enemies` → 胜利 → 回地图 → 弹窗，
  `95_real_victory.png`）：居中 `panel_center=(576,324)`、暗底 0.35、面板 0.92，显示 `经验 +10 / 金币 +10 / 获得 材料 ×1`。
  调试动作在 `scripts/test/player_actions.gd`，只在 harness 动作表里出现，正常游玩没有。
- **文字色统一（C-29，2026-12-06 晚，两轮）**：`PixelStyle` 文字层级 `TEXT_PRIMARY #E6E2DA`（标题）/ `TEXT_BODY #D6D0C4`（正文）/
  `TEXT_SECONDARY #C4BEB4`（标签）/ `TEXT_HINT #A89F92`（弱化）/ `TEXT_BUTTON #E9C97E`（可点击按钮）/ `TEXT_DANGER #F07A6E` / `TEXT_SUCCESS #9AD48F` / `TEXT_INFO #8FC7E8`。
  第一轮只扫了脚本字色，漏了**全局主题** `ui/theme.tres`（`Label = #C8A55A` 12px 金棕，地图描述/日志发闷的根因）；第二轮把主题默认值也改成
  `Label=body / Button=金黄（hover #FFF3DC）/ 禁用 #8A7A5A / LineEdit 占位 #8F8371`，并定死层级：标题近白 > 按钮金黄 > 正文暖灰 > 标签 > 弱化。
  规范 [ui_kit_spec.md](../../doc/ui_kit_spec.md) §12；截图 `110_map_text2.png`、`111_popup_text2.png`、`112_menu_text2.png`、`113_deckconfig_text2.png`。
- 门禁 `pass=21 fail=0`、`check_norms pass=23 fail=0`（2026-12-06 23:24）。

### 2.12 2026-12-06 会话收尾

**交付**
- UX 四组：卡组配置（保存=9 张、删除确认、未保存标记、默认载入最近卡组）、战斗准备 3×3 全尺寸、地图固定层/镜头平移/实时连线、箭头连续像素路径 + 同目标分道 + 手牌视觉居中（屏幕中线 576）。
- 对拼模型：数据层 `effect_kind`（attack/defense/support，卡面不显示）、默认全卡参与 + `NoClash`、**防御对=两次单张**（先防御卡、后单方面攻击）、掩护、条件伤害先判条件（不满足=不攻击）、`first_damage_base` 覆盖全部伤害类型。
- 不占骰位 `NoDice`（寒芒出鞘）：直接打出、扣能量、立即结算、洗回；旧存档 tags 取并集。
- 地图：真实地点名（删「塔门」）、交互按钮无空图标框、点击单位改居中弹窗（不覆盖地点介绍）。
- 文字色：`PixelStyle` 文字层级 + **全局主题** `ui/theme.tres` 默认值（Label=正文暖灰、Button=金黄），规则 [ui_kit_spec.md](../../doc/ui_kit_spec.md) §12 / [ui-theme.md](../../doc/ui-theme.md)。
- 胜利结算窗：居中 + 半透明，**真实胜利流程验证**（harness 调试动作 `debug:kill_enemies`，`95_real_victory.png`）。

**验证**：门禁 `pass=21 fail=0`、`check_norms pass=23 fail=0`；用户存档已恢复（`savegame.json` mtime 21:30:01，371 文件 SHA 一致）。

**未实拍/未做**：防御对、掩护、条件伤害（`damage_if_debuff` 目前没有卡使用）的真实战斗分支；卡组配置的键盘/右击操作。

**已澄清 / 已补实拍（2026-12-07）**
- **不占骰位的卡没有"选目标"步骤**：效果按 `target = 自己` 结算——自伤 / 自增益都是**正常设计**，卡面写"对自己造成 X"即可，不是 bug、不需要拦截。
- **战斗构图（C-30，2026-12-07 两轮）**：手牌区 `HandArea` 240→200（手牌卡屏幕位置不变）；玩家/敌方区域下移 40 后**再下移 20**（offset_top 110、bottom 460）；
  横向靠近（`EnemyArea` offset_left 250→210、玩家 `PLAYER_X` 130→170，弦长约 740）；箭头基础 `arc_ratio` 0.18→0.30；
  **取消台沿金色横线**（`gen_bg.py` 不再写 `ramp[3]` 亮线，重生成三张背景；`battle_bg.gd` 脚底对账删除，C-19 取消）；
  **角色槽 1.5×**（`ActorSlot.tscn` 60×80→90×120）。实拍 `171_layout3.png`、`172_final.png`。
- **箭头子系统（2026-12-16 收尾）**：箭头只记来源/目标骰子，`_rebuild_arrows()` 每次从节点位置重建；
  起点/终点统一到骰子最上方顶点（同点收束、无间隔），箭头头沿曲线切线；同目标 lane 按来源 x 升序、
  fan `(i-(n-1)/2)*36`（最左弧最高）→ 嵌套不交叉；对拼与普通共用同套几何。
  对拼归属：同一颗敌方骰只保留**最后设置**的那个（后设置的覆盖先前的，被覆盖的骰恢复普通蓝箭头）。
  详见 `doc/arrow-subsystem.md`；实拍 `513_lane_x.png`（两骰 6/6 → 一敌骰：一个对拼 + 一条普通蓝，无两次交叉）。
  mock 已全部删除（`MockData`/`MockFriend`/`MOCK_*`/`_mock_*` 等）。
  harness 调试：`debug:boost_speeds`（玩家骰速度 = 敌方最高 +1，并刷新数字）。
  **2026-12-16 备份丢失**：`%TEMP%\card-userdata-backup-20261206b` 已被系统清空（0 文件），
  当时存档是 12-16 的测试档；12-06 21:30 的原档无法从该备份恢复。

### 2.13 2026-12-31 · T-20261231-engine（基于 `9e0261bf`，工作树改动）

- 规则依据：[D-015 至 D-020](decisions.md)、[组牌 §2](../../doc/deck-config-spec.md)、[战斗 §2.1、§4、§5、§9](../../doc/battle-rules.md)。12 月初旧版的掷速说明、紫卡限一、箭头按最后点击覆盖和无目标门禁不再是依据。
- `DeckManager.validate_deck` 收敛编辑、保存、出战；`TurnPlan.commit` 接管持牌、目标与整批扣费，`PlayOrder.build` 给预览与实际结算共用。`CardSystem` 区分离手、撤销、回收；`CardSelection` 允许无控件的模拟回应。法师只换两张，AI 禁用免骰。
- `EffectResolver.register_attack_handler` 提供攻击描述，`AttackEffects.split_clash` 分离攻击与独立后续，`HookChain` 预演默认不运行未声明安全的回调。击杀看 `EnemyUnit.take_damage` 回执，`on_kill_enemy` 在发布终局前处理。真实入口与未迁移部分见 [运行规范 §4–8](../../doc/architecture.md)。
- 离线核对：`git diff --check` 无差异格式问题；`scripts/check/check_norms.ps1` 报 23 通过、0 失败、1 条旧素材路径警告。18 张非模板卡的效果均有注册；8 份敌人定义的显式卡组无缺失引用或免骰牌。旧 UI 装牌字段、手拼确认、两套拼点伤害表已无 GDScript 定义或引用。
- 会话证据 `files/engine-check.cjs`（非项目依赖）：Node 读取并转换选定函数体，集合、信号、引擎对象等用替身。原 21 组模拟含中途扣费失败回滚、新注册键和变参、双方意图、嵌套补刀与最后一敌；模板与时点复核增补 4 组（单张/拼点各测延迟命中、显式暂停恢复），共 25 组符合断言。**不是 Godot 实测**，不证明 GDScript 可编译、协程、UI 或随机序列。项目回归用例见 `scripts/test/battle_request_cases.gd` 和 `action_consistency.gd`。
- 黄金差异反例：假定旧首轮仍是「攻守兼备」对两张「斩击」，按真实目标，第一张互指只落 5 点差值，另一张被护甲挡住。离线枚举 18 种降序玩家槽速与敌速组合，都是玩家 45 / 哥布林 12；旧记录为 40 / 2。没有重放种子，没有改黄金文件或比较函数。
- **本机实跑验收（2026-12-31 晚，Godot 4.7.1，HEAD `84da2909`）**：`run_gate.ps1 -Golden compare` 初跑 237 pass / 1 fail（仅旧黄金 2 回合 vs 实跑 5 回合）；在重构前 `9e0261bf` 上同一门禁 21/21 PASS、为旧 2 回合。逐回合核对新版规则并确认无误后，用 `-Golden write` 更新 `scripts/test/golden/battle_baseline.json` 为 5 回合，复跑 `pass=238 fail=0 result=PASS`。`-Case error_probe -Golden off` 4/4 PASS；`action_consistency.tscn` PASS steps=8；`check_data.ps1` PASS errors=0 warnings=1；`check_norms.ps1` 23/0 warn=1；无头启动 exit 0、无脚本/解析错误。证据：`.dsh/work/T-20261231-pull-test-84da2909/`、`.dsh/work/T-20261231-golden-update/`。
- **2026-12-31 晚 P0-1 补充内存门禁**：新增 [`scripts/test/battle_coverage_cases.gd`](../../scripts/test/battle_coverage_cases.gd)（`gate_battle.gd` 的 `all` / `battle_requests` 路径接入，固定 `seed=20261124` 门禁、覆盖用例内部夹具 `seed=20261231`）：多敌人（>=2 敌同时亮意图、按完整数组索引含已死占位选目标、击杀一个后剩余继续、最终胜利只发一次 `battle_ended`）、DEFEAT（0 血、恰一次 `battle_ended(false)`、无胜利奖励）、牌组耗尽（空牌组/单张牌组按现有 `CardSystem` 抽牌行为）、被动 `guard_plus`（格挡 5→6）与 `terminal_cycle`（觉醒负血、全体伤害转移、抽到 10 手牌、牌空觉醒死亡、胜利回 50%）、时点补漏（当前时点即场一次、`play.post` 跨回合不重放）、隔离存档失败路径（写失败 `false`、无档/坏档 `{}`，仅 OS 临时目录）。`run_gate.ps1 -Golden compare` → `[gate] SUMMARY pass=400 fail=0 result=PASS seed=20261124`（两次运行 `[case]` 行 sha256 一致）；`-Case error_probe -Golden off` → `pass=4 fail=0 result=PASS`。证据：`.dsh/work/T-20261231-followup/gate/`、报告 `.dsh/work/T-20261231-followup/gate-report.md`。

## 3. 待验证（不要当事实用）

- 2026-12-31 晚已实机验证：脚本编译/加载、门禁（含新内存用例，黄金已更新）、错误检测器、UI 与 act 一致性、数据校验、规范自检（见 §2.13 末条）。窗口 harness 两场自然战斗已补（见下条 P0-2）；**仍未人工目视/覆盖**：动画细看、逆流两步真实 UI 选择、真实 `user://` 存档往返、多敌人长局与全流程；多敌人短局/失败/耗尽/被动只做了内存门禁用例。
- 2026-12-31 晚 P0-1 补充内存门禁（覆盖用例见 §2.13 末条）：多敌人、DEFEAT、牌组耗尽、`guard_plus` / `terminal_cycle` 被动五个钩子、时点补漏、隔离存档失败路径均进入 `battle_requests`；门禁 `pass=400 fail=0 result=PASS seed=20261124`（+162 条断言），`error_probe` 4/0。真实 `user://` 存档未触碰；同归于尽仅做不入门的现状探针（`.dsh/work/T-20261231-followup/probe/`），未写胜负断言。证据：`.dsh/work/T-20261231-followup/gate/`。
- 2026-12-31 晚 P0-2 窗口 harness 实机（无尽两场自然战斗 / 3 回合，1600×900）：菜单→地图→战前→战斗→揭速/装牌→卸牌→重装→确认→胜利返图 + 一次性结算浮窗→关闭全跑通；`battles_won=2, cards_played=7, gold=20, max_hp 50→55` 跨场生效；userdata 371 文件备份后已完全恢复（sha 一致）。**当时发现（2026-12-31 晚 P1-A 已处理）**：① `scripts/test/test_driver.gd` 的 `_poll_socket` 在测试工具断连后每次报 `ERROR: Condition "!is_open()" ... get_available_bytes`（187 行日志里 33 条 ERROR 全是它），`get_errors` 因此恒非空（测试设施问题，非产品报错）→ **已修**：`poll()` 发现对端断开 / 读写失败时关闭并清理当前连接（`_drop_socket_client()`），同一 harness 进程可多批顺序重连；socket 批处理结果透传 `get_errors` 的 `detector_broken`。headless 对照（9877，4 批顺序连接）：修前 36 行日志 5 条 ERROR 全是该条；修后 11 行 0 ERROR、4 批全成功、`get_errors` `data=[]` / `detector_broken=false`，注入 2 条探针错误能读到后继续重连恢复正常；`run_all.ps1` 5/5 PASS（check_norms 23/0、check_data errors=0、gate compare 400/0、error_probe 4/0、consistency PASS）。证据 `.dsh/work/T-20261231-followup/driver/`、`.dsh/work/T-20261231-followup/driver-report.md`。② 终局时 `act battle:end_turn` 返回/稳定在 `scene=BattleScene, battle=VICTORY`，约 0.3–0.8s 后才进 MapScreen，调用方须再 `wait_until scene=MapScreen`（且过渡瞬间 `get_state`/`get_actions` 可能分别显示 MapScreen / BattleScene，以 `wait_until scene=MapScreen` 为准）→ **已写进 skill**：`.dsh/skills/card-game-driver/SKILL.md` 与 `.dsh/skills/card-playtester/SKILL.md`。原证据留在 `.dsh/work/T-20261231-followup/ui-report.md`、`ui-real/`。
- 2026-12-31 晚 P0-3 自动化：`scripts/check/run_all.ps1` 统一入口本机两次 5/5 PASS（约 8s：check_norms 23/0、check_data errors=0、gate compare 400/0、error_probe 4/0、action_consistency PASS seed=20261124）；`scripts/hooks/pre-push` 已验证（`git hook run` 执行 exit 0，紧急跳过 `CARD_SKIP_PRE_PUSH=1`）；`.github/workflows/checks.yml` **未在 GitHub 实跑**，真实 push 触发钩子也未验证。
- 主菜单 → 地图 → 战斗 → 结算**已用 driver 人工跑通一次（2026-11-25），但没进门禁**；换 seed/新地图仍要人跑。
- `DEFEAT` / 多敌人 / 牌组耗尽 已由内存门禁短局覆盖（见上条）；完整玩家流程仍未用驱动验证。
- 结算页 `退出` 按钮实测停在原页（疑似无效），未单独排查。
- `gdmcp` 的写操作（`scenes open/save`、`nodes set`、`project settings` 写）与 GUI / runtime 截图未验证；已验的读操作见 [doc/godot-mcp.md](../../doc/godot-mcp.md)。
- 旧文档里的 BUG-3/4/5（地图总览拖动/缩放/自动缩放）现在是否仍存在。
- 旧黄金只记录「6×斩击 vs 哥布林」；其它敌人/卡牌组合没有黄金快照。
- 这两个新 skill（`sfx-generation` / `art-asset-generation`）是否真的会被 DSH 扫描到并命中，**未在项目会话里试过**；只验证了文件存在且与源一致。
- `tools/` 已按 D-014 入库，未在本工作区重建素材。
- 工作流升级（Copilot 式：任务单 + 每任务 worktree + diff 审阅）**待实施**，等 DSH 0.2.3 后；见 `decisions.md` D-013。当前仍走 QQ 轮次 + 项目会话。
- 结算时长（对拼 ≈1.11s / 单张 ≈1.40s）是文档口径，2026-12-05 记的；**2026-12-06 这一轮没重新实测**，改演出或改数值后要重测。
- `unique` 稀有度：五档映射 2026-12-06 已修（见 §2.8 ④），但 `data/cards/` 里仍然**没有** `unique` 卡 → 只验了 `rarity_frame_path()` 的返回值，**真实出牌/牌组界面上显示 unique 框**这条路径还没被跑到。
- 被动已进门禁（2026-12-31，见上条）：`guard_plus` / `terminal_cycle` 两个数据文件经 `PassiveDatabase → _load_player_passives` 真实路径装载并在 `battle_coverage_cases.gd` 断言钩子行为；真实 UI 表演、真实 `user://` 存档往返与多 hook 长局仍要人跑。

## 4. 入口地图

| 区域 | 入口 |
|---|---|
| 项目配置 | `project.godot` |
| 战斗总控 | `scripts/battle/battle_controller.gd` |
| 组牌与战前 | `scripts/deck_manager.gd`、`scripts/pre_battle_card_select.gd` |
| 战斗参数与速度 | `scripts/systems/battle_rules.gd`、`scripts/battle/turn_plan.gd` |
| 规划、配对与等待 | `scripts/battle/turn_plan.gd`、`play_order.gd`、`card_selection.gd` |
| 状态机 | `scripts/battle/state_machine.gd` |
| 效果解析与攻击描述 | `scripts/battle/effect_resolver.gd`、`scripts/battle/attack_effects.gd` |
| 钩子注册 | `scripts/effects/hook_registry.gd` |
| 钩子链 | `scripts/effects/hook_chain.gd` |
| Buff | `scripts/effects/buff_manager.gd` |
| 被动数据 / 加载 | `data/passives/*.json`、`scripts/systems/passive_database.gd`（被动 = 常驻 buff） |
| 被动效果注册表 | `scripts/effects/buff_effects.gd` |
| 伤害来源三态 | `scripts/effects/damage_source.gd`（`kind()` / `damage_is_from()`） |
| 结算钩子面板 | `scripts/ui/hook_log_panel.gd`（左右两块 / 每侧 10 行 / 第 8 行起渐隐） |
| 对拼三段演出 | `scripts/ui/clash_show.gd` + `ui_controller.begin_clash_resolve_animation()` |
| 稀有度 / 卡框 | `scripts/ui_style.gd`（`RARITY_COLORS/CN/ORDER`、`rarity_frame_path()`） |
| 素材布局 / 清单 | `doc/assets-layout.md`（`assets/` 是唯一素材目录）、`doc/assets-inventory.md` |
| 玩家/敌人 | `scripts/systems/player_manager.gd`、`scripts/systems/enemy_unit.gd` |
| 敌人 AI | `scripts/battle/enemy_ai.gd` |
| 卡牌数据 | `data/cards/*.json`、`data/decks.json`、`data/buffs.json` |
| 测试驱动 | `scripts/test/test_driver.gd`、`test_scene/game_test_tool.py`、`scripts/test/run_harness.ps1` |
| Godot MCP（headless 读） | `.gdmcp/bin/gdmcp.exe` + `addons/godot_mcp`；见 `doc/godot-mcp.md` |
| 音效生成 | `tools/sfx/gen_sfx.py` + `assets/sfx/presets/` |
| 动效生成 | `tools/fx/gen_fx.py` + `assets/fx/presets/` |
| SVG 栅格化 | `tools/art/svg2png.py`（走 Godot，无第三方依赖） |
| 素材 skill | `.dsh/skills/sfx-generation/`、`.dsh/skills/art-asset-generation/` |
| 输入层动作 | `scripts/test/player_actions.gd`（get_actions/act/wait_until 的动作层）、`scripts/test/action_consistency.tscn`（UI vs act 一致性） |
| 游戏驱动 skill | `.dsh/skills/card-game-driver/SKILL.md`（盲测配套 `card-playtester`） |
| **战斗验收门禁** | **`scripts/test/run_gate.ps1`** → `scripts/test/gate_battle.tscn` / `gate_battle.gd` |
| 断言器 / 引擎日志读取 | `scripts/test/harness_assert.gd`、`scripts/test/log_tail.gd` |
| 黄金基线 | `scripts/test/golden/battle_baseline.json`（`-Golden compare\|write\|off`） |
| 规则红线 | `AGENTS.md` |
| 规范自检（dev 备份，依赖本机 `.dsh/`） | `scripts/check/check_norms.ps1` |
| 钩子规范（旧） | `EFFECT_HOOKS.md` |

## 5. 维护规则

- 任何规则、入口、数据格式变更后，更新本文件，并写：日期 + commit + 工作区状态。
- 新事实必须带证据（文件:行 / 命令输出 / 运行结果）。
- 不确定的写进第 3 节"待验证"，不要写成事实。
- 本文件超过两周没更新时，verifier 应在验收报告里标"状态快照可能过期"。
