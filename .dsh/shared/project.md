# 项目契约（Project Contract）

> 最后更新：2026-12-31
> 适用：本项目所有角色 skill。任何项目请求，先由 `card-pm` 读取本文件。
> 规则：本文件只写"每次开工都要知道"的事实与边界；易变事实放 `current-state.md`。

## 1. 身份与所有权

- 项目：Godot 4.7 卡牌 roguelike（当前仓库 `D:\游戏开发\项目文件\card`）。
- 所有者 / 最终验收人：用户。**只有用户能做产品接受**。
- 单人项目：没有同事、没有 Jira、没有 PR、没有交付分支。
- 代理角色：PM 调度；designer / implementer / verifier / tester / auditor 执行。
- 代理不得替用户做产品决定；不得把"技术通过"说成"用户接受"。
- 用户可能没有精力跟流程。**流程由 PM 持有，用户只负责：说想要什么、确认复述、玩结果、做产品决定。**

## 2. 仓库与工作区

- 仓库根：`D:\游戏开发\项目文件\card`（含 `.git`）。
- 当前分支：`main`。
- 远端：`origin git@github.com:sunyata-tad/easy-card-game.git`。
- **工作区可能长期是脏的**：用户会把未完成的改动留在工作区。任何任务开始时必须记录 `git status --porcelain`，不得擅自 commit / stash / 覆盖用户的 WIP。
- **默认不做写操作**：commit、push、tag、合并、删除文件，只有用户明确授权才做。
- 每次任务开始记录环境锚点：`git rev-parse HEAD` + `git status --porcelain` + Godot 版本。

### 2.1 git 收录范围（公开仓库；2026-12-31 起开发资料也入库）

**2026-12-31 用户决定：临时要在外面拉取使用，公开仓库不再收窄为"只收录游戏本身"，提示词、技能、经验、工具等开发资料一并入库。**（原 2026-11-24 "只收录游戏本身"的规则作废，见 D-014。）

| 收录 | 不收录（`.gitignore` / 子目录 `.gitignore` 忽略） |
|---|---|
| 游戏本身：`project.godot`、`scripts/`、`scenes/`、`data/`、`ui/`、`assets/`、`art_assets/`、`export_presets.cfg`、`icon.svg`、`addons/` | `.dsh/work/`（任务产物、截图证据；自身 `.gitignore` 忽略） |
| 游戏文档：`README.md`、`GAME_DESIGN.md`、`PROJECT_STATE.md`、`EFFECT_HOOKS.md`、`doc/` | `.gdmcp/`、`.codegraph/`（本机工具二进制 / 索引缓存） |
| 开发资料：`.dsh/`（README、skills、shared；work 除外）、`AGENTS.md`、`开发计划.md`、`game_test_skill.md` | `.codeartsdoer/` 内的 `.codebase/`、`turbocontext.db`、`temp/`、`test_run/`、`mcp/`、`.manager-history.jsonl`、`.session-traces.jsonl` |
| 开发工具与测试：`tools/`、`test_scene/`、`scripts/test/`、`scripts/check/`、`.vscode/`、`.arts/` | `__pycache__/`、`*.pyc`、`tmp_expB/`、`test_screenshots/`、`single-par-tmp/`、`nul`、`.godot/` |

注意：
- `scripts/test/` 和 `project.godot` 里的 `TestDriver` autoload 绑在一起——若哪天要排除它，必须同时从 `project.godot` 移除 autoload，否则干净克隆启动会报"脚本不存在"。
- 仓库是公开的：凭据、密钥、token、账号信息永远不入库；提交前自己扫一眼。

## 3. 不要碰

- Godot 编辑器进程。绝不 `taskkill /F /IM Godot*` 或 `Stop-Process "Godot*"`；只杀自己启动的测试窗口，记录 PID，按 PID 杀。
- `.godot/`、`user://`、`test_screenshots/`、生成资源、导出产物。
- 用户的未提交改动、用户正在编辑的场景/脚本。
- 与本任务无关的脚本、场景、数据、规则。
- 任务卡没有授权的公共接口、战斗规则、存档格式。
- 发现需要动上述内容时，停下来报告 PM，由 PM 问用户。

## 4. 任务启动清单（PM 执行）

1. 读本文件、`current-state.md`、`decisions.md`（按需）。
2. `git status --porcelain`：脏则问用户 "commit / stash / 忽略 / 只读"，不得默认处理。
3. `git log --oneline -5`；`git branch --show-current`；有远端则 `git fetch` 并看是否落后。
4. 读 `开发计划.md`，确认本次任务条目；没有则和用户一起写一条。
5. 分配任务号 `T-YYYYMMDD-slug`（例：`T-20261124-perpetual-motion`）。
6. 理解这次要的结果；估一下规模（小 / 中 / 大），不要机械套模式。
7. 只要结论：写 `decision.md` 或直接答；要改项目：写任务卡；**AC 未确认前不进实现**。
8. 写下本次"不要碰"清单（比第 3 节更具体）。
9. 确认授权范围：是否允许 commit / push / tag / 改 `开发计划.md`。

## 5. 推荐流程（可以裁剪）

1. **理解请求**：用户这次要什么结果？边界在哪？
2. **可行性**：做得到吗？引擎 / 内容 / 测试成本 / 时间够吗？
3. **只要结论**：给结论、依据、选项、风险；停。
4. **要改项目**：设计（按需）→ 说清范围 → 实现 → 验收（按需）→ 测试（按需）→ 交付。
5. 小任务可以合并步骤；不要为了走完流程而走。

> 模糊时默认先理解、先可行性，不默认动手。
> 分析不自动变成实现；要改项目时用户会明说。

## 6. 工作方式

- 用户当前指令优先；偏离时说明原因。
- 用户是最终验收人；AI 只汇总证据，不替用户说“接受”。
- 要改项目前说清改什么；高风险（动规则/存档/公共接口/大删大改/新场景）停一下问。
- “测试”先分清：跑现有测试 / 试玩现有 build=只读；验证假设=实验；验收测试=实现之后。没有 build 就报告缺口，不为了测试去实现。
- 给完结论 / 改完就停；不自动找“下一步”。
- 不为了流程而流程；小任务三行能说清就三行。

## 7. 里程碑收尾

1. 所有相关任务卡关闭（verifier PASS）。
2. 证据归档（`.dsh/work/T-.../`）。
3. 干净检出 + 全量门禁通过（没有 CI 就手动跑）。
4. 更新 `current-state.md` / `decisions.md`；必要时更新 README / GAME_DESIGN。
5. 打 tag（经用户授权），如 `v0.x-playtest-N`。
6. 清理临时分支、截图、调试文件。
7. 给用户一页摘要：改了什么、已知坏什么、下一步建议。

## 8. `开发计划.md`

- 这是用户的想法入口。PM 每次开工先读，提议下一条；不擅自大改。
- 建议状态：`待确认 / 设计中 / 实现中 / 待验收 / 已完成 / 搁置 / 放弃`。
- 建议"本期"最多 3 条，防止同时开太多。
- 完成后：**经用户同意**再改状态；删除还是归档由用户决定。
- 用户在外部记录的想法，回来粘进 md 即可；PM 可以帮助整理成条目。

## 9. 明确指令 > 配置

- 用户当前指令优先于任何 skill 的默认流程。
- 偏离默认流程时，在执行报告里写一行：`偏离：<原默认> → <实际>，原因：<...>`。
- 不确定是否该偏离时，先问用户，不要自作主张。

## 10. 与旧工具的关系

- `.codeartsdoer/` 是旧工作流的经验库，**只读参考，不在这里改**。
- `.codeartsdoer/skills/` 的旧技能不直接复用；需要的内容提炼进 `.dsh/skills` 或 `.dsh/shared`。
- 旧文档（README / GAME_DESIGN / PROJECT_STATE / EFFECT_HOOKS / game_test_skill）可能过期；引用前先核对 `current-state.md` 与代码。

## 11. 两条硬规则（从历史病因提炼，2026-11-24 起）

> 来历见 `retro.md`：这个项目长成这样，主因是"新流程上线不删旧路径"和"就近修改导致单文件膨胀"。这两条是止血带。

**R1 旧路径必须删**
替换/重构类任务的 AC 必须含一条「旧路径已删除」，列出符号清单 + grep 证据（0 定义 0 引用）。
只停止调用、代码还留在树里的，视为未完成。确需保留 → `decisions.md` 记原因 + 复活条件。
纯新增功能不适用。

**R2 800 行预警**
新文件 >500 行要说明为什么不能拆，>800 行拒绝（除非用户明确同意）。
已有 >800 行文件（当前：`ui_controller.gd` 2437 / `map_screen.gd` 1243 / `battle_controller.gd` 1022）净增 >50 行必须带拆分计划。
数行数用 `[System.IO.File]::ReadAllLines(path).Count`；`Get-Content .Count` 会少算。

> 补充：`project.godot` / `.import` / `.uid` 是引擎写的东西，格式会自己变。判定见 `conventions.md`（`project.godot` 只看键集合，不看空行）。
