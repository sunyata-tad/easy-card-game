# 会话管理台账（Session Log）

> 用途：记录每个会话/阶段做了什么、产物在哪、停在哪。给人看，不替代证据。
> 规则：
> - 每开一个新会话或阶段，追加一行；同一会话的多个阶段分行写，不合并。
> - 会话 id 短号取 `DSH_SESSION_ID` 的前 8 位。
> - 只写目标、动作、产物链接、状态、未完成项；不复制代码、不贴长日志。
> - 证据留在 `.dsh/work/<任务>/`，这里只给路径。
> - 状态只有三种：进行中 / 已完成 / 已停。
> - 时间用本机时间（Asia/Shanghai）。
> - 不写凭据、账号、本机用户名路径。

## 台账

| # | 会话 id | 时间 | 目标 | 做了什么 | 产物 | 状态 | 未完成项 |
|---|---|---|---|---|---|---|---|
| 1 | `88228f2e`（阶段一） | 2026-11-25 | 把"agent 玩游戏"沉淀成两个 skill，并补齐项目支撑 | 建 `card-game-driver`（驱动）/`card-playtester`（盲测）；驱动实跑菜单 → 地图 → 战斗 → 结算；门禁 21/21 | `.dsh/work/T-20261125-agent-playtest/`（`task.md`、`evidence/flow.md`、`evidence/gate.txt`、`batches/`、`evidence/shots-full/`） | 已完成 | 结算页 `退出` 无反应未排查；DEFEAT / 多敌人 / 牌组耗尽未验；完整流程未进门禁（见 [open-questions.md](open-questions.md)） |
| 2 | `88228f2e`（阶段二） | 2026-11-25 15:20–15:26 | 切 `danger-full-access` 后复验写权限与存档安全 | 复验 `user://` 可写、截图/存档真落盘；跑前备份 user 目录 369 文件 / 74.7 MB + SHA 清单；跑后恢复并逐文件校验 369/369 一致，`savegame.json` SHA 回到 `C11C…` | 同目录：`evidence/full-access.md`、`evidence/userdata-manifest-before.tsv`、`logs/*fullaccess*`、`evidence/shots-full/` | 已完成 | 隔离只能备份/恢复（Godot 4.7.1 无 `--user-data-dir`）；先前 Low IL 的写失败已判定为环境限制，不是项目问题 |
| 3 | `88228f2e`（阶段三） | 2026-11-25 | 输入层改造：`get_actions` / `act` / `request_*` 单一入口 | 新增 `player_actions.gd` 与 `get_actions` / `act` / `wait_until`；战斗、UI、菜单、地图、出战、结算加 `request_*`；同 seed 一致性 diff PASS steps=6；门禁 21/21；两个 skill 默认写法切到动作 id | `.dsh/work/T-20261125-player-actions/`（`task.md`、`evidence/p0-p1.md`、`evidence/consistency.txt`、`evidence/gate.txt`、`batches/`、`evidence/shots/`） | 进行中 | 未 commit；`reward:back` 在无尽模式不可达、未覆盖；一致性测试只覆盖 2 回合/单敌人且未进门禁；设置/卡组配置无动作 id。代码与证据已落地，等用户验收后再改"已完成" |
| 4 | `75537043`（本会话） | 2026-11-25 | 只建 `doc/`：会话台账 + 待解问题 + 索引 | 新建 `doc/session-log.md`、`doc/open-questions.md`、`doc/README.md`；未改代码/数据/场景，未 commit | 无 `.dsh/work` 产物（纯文档，产物即本目录） | 已完成 | 根目录旧文档未搬迁（见 open-questions 第 10 条）；`doc/` 尚未纳入 git（根白名单） |
| 5 | `2faf5d28`（本会话） | 2026-12-01 18:34 | 把开发规范收成三件套（必读 / 术语表 / 自检脚本），并修已知文档腐烂 | 新建 `doc/glossary.md`（17 词）；`AGENTS.md` 加「必读 3 个」、与 `project.md`/`verification.md` 重复的正文改指针、删 5 个不存在的 memory 引用；新建 `tools/check/check_norms.ps1`（`pass=22 fail=0`，exit 0）；`doc/README.md` 索引 5→18 篇；`current-state.md` 修 HEAD 矛盾 + 漂移表；`coding-principles.md` 加维护回路 | `.dsh/work/T-20261201-dev-norms/`（`before/` 5 个文件 + `manifest.tsv` SHA256） | 已完成 | 检查脚本 dev-only（`tools/` 不进 git）；skill 正文未动 |
| 6 | `2faf5d28`（本会话） | 2026-12-01 19:15 | 把 `doc/` 与规范自检脚本纳入版本库 | 隐私清理（`cleanup-list.md` 本机用户名路径 → `%TEMP%` 备份目录）；`.gitignore` 加 `!doc/`；自检脚本 `tools/check/` → `scripts/check/` 并同步改引用；`check_norms.ps1` `pass=22 fail=0`；commit（未 push，未写死 hash） | `.dsh/work/T-20261201-dev-norms/`（`before-2/` 8 个文件 + `manifest.tsv`） | 已完成 | 未 push；14743 行 WIP 未碰 |
| 7 | `2faf5d28`（本会话） | 2026-12-01 23:52 | gdmcp 当新功能补入口（AGENTS / skills / 自检） | `AGENTS.md` 加「编辑器操作（gdmcp，可选）」3 条；`card-implementer` 检查点加「场景优先 gdmcp」；`card-game-driver` 加「编辑器 MCP（可选）」；`card-pm` 索引加 `doc/godot-mcp.md`；`check_norms.ps1` 加第 5 条检查（文档存在则 AGENTS 必须链接）；check `pass=23 fail=0` | `doc/godot-mcp.md`（前一轮已建） | 已完成 | `AGENTS.md` / `.dsh/skills` 不进 git；未 push |
| 8 | `2faf5d28`（本会话） | 2026-12-02 19:15 | 记录「Copilot 式 agent-native 工作流」决策（不改代码） | 追加 `decisions.md` D-013（待实施，等 DSH 0.2.3 rc/beta）；`current-state.md` §3 加一条；本次只写文档 | 无（纯决策记录） | 已完成 | 未 push；14743 行 WIP 未碰 |

## 追加模板

```markdown
| N | `<8位 id>`（阶段） | YYYY-MM-DD HH:MM | 这次要的结果 | 实际做了什么 | `.dsh/work/<任务>/` 或文档路径 | 进行中/已完成/已停 | 没做完的、卡住的 |
```

## 维护提示

- 会话结束前补本行；标"进行中"的行下次接着补，不要为同一阶段新开一行。
- 状态改"已完成"时，证据路径要写到能直接点开的那一层，不写目录泛称。
- 未完成项如果升级成"现在答不了"，抄一条进 [open-questions.md](open-questions.md)，这里只留指针。
