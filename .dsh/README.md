# .dsh — 卡牌项目角色套件 v0.6

> 最后更新：2026-12-31
> 这目录是项目级 skill + 共享事实 + 任务产物。不是插件，不需要安装。

## 入口

任何与项目相关的请求，先加载 **`card-pm`**。

PM 先理解这次要的结果，先看可行性；只要结论就给结论/证据，要改项目就说清范围、做完给证据，然后停。**推荐流程可以裁剪，不是门禁。**

用户只和 PM 对话；其他角色是子代理，问题回传 PM。

## 角色

| skill | 角色 | 主要产出 |
|---|---|---|
| `card-pm` | 入口 / 助理 | 结论、任务卡、证据索引 |
| `card-auditor` | 只读审计 / 评估 | 审计报告 / 决策备忘录 |
| `card-designer` | 需求 + 设计（要改项目时） | 任务卡 + 设计卡 |
| `card-implementer` | 实现（要改项目时） | 代码 + 实现报告 |
| `card-verifier` | 独立验收 | 验收报告（PASS/FAIL/PARTIAL） |
| `card-tester` | 知情测试 | 测试报告 + AC 覆盖表 |
| `card-playtester` | 盲测玩家 | 玩家日记 |
| `card-game-driver` | 游戏驱动（支撑，不是角色） | 启动 / 操作 / 截图 / 报错 |
| `sfx-generation` | 音效（支撑，不是角色） | preset + numpy 合成器 → wav；参数白名单、多 seed 变体 |
| `art-asset-generation` | 素材（支撑，不是角色） | SVG → png；参数化帧序列（光效 / 冲击波 / 扫光） |

角色按需加载，不是每次全用；PM 自己优先读，需要深挖再派对应角色。

## 共享

- `shared/project.md` — 身份、仓库、不要碰、推荐流程、工作方式。
- `shared/current-state.md` — 当前事实与待验证项。
- `shared/decisions.md` — 为什么这样设计、哪些被否决。
- `shared/verification.md` — harness 真相、检查、证据要求。
- `shared/templates/` — 任务卡 / 决策备忘录 / 设计卡 / 实现 / 验收 / 测试 / 玩家日记。

## 工作目录

`.dsh/work/T-YYYYMMDD-slug/` 放任务产物；默认 gitignore，不提交。

任务产物命名：`task.md` / `decision.md` / `design.md` / `impl.md` / `verify.md` / `test.md` / `playtest-diary.md` / `status.md`。

```md
# T-... 状态
- 这次要的结果 / 规模：
- 当前状态：
- 本轮是否改产品文件：
- Owner：
- 产物：
- 下一步（[只读]/[写代码]/[需要确认]）：
- 阻塞：
- 环境：commit / 工作区 / Godot
```

## 怎么用

1. 对 DSH 说“用 card-pm 开始”，或直接提项目请求。
2. PM 先理解这次要的结果，再看可行性。
3. **只要结论**：给结论、依据、选项；停。
4. **要改项目**：说清改什么；高风险停一下；实现/验收/测试按需。
5. 小任务可以合并步骤；不要为了走完流程而走。

## 维护

- 改角色行为 → 改对应 `skills/<name>/SKILL.md`。
- 改项目事实 → 改 `shared/current-state.md`（写日期 + commit/工作区）。
- 改设计取舍 → 追加 `shared/decisions.md`。
- 改流程/目录 → 改本文件 + `shared/project.md`。
- 每次重大变更记日期；过期内容标注而不是悄悄删。

## 状态

v0.6（2026-12-31）：按 `7ba14b30` 核对 10 个 skill 与项目文档：素材参数 / SVG 源已并入 `assets/`，`tools/` 已随 D-014 入 git；`card-game-driver` 补选牌动作、`card-implementer` / `AGENTS.md` 去掉已删除的 `deal_damage()`。当前口径：门禁 `pass=238 fail=0`、规范自检 23/0（见 `shared/current-state.md` §2.13）。

v0.5（2026-11-27）：新增两条素材链路（`sfx-generation` / `art-asset-generation`）。工具在 `tools/`，参数与 SVG 源已并入 `assets/`（D-014 起 `tools/` 也随仓库入库），成品在 `assets/`。

v0.4（2026-11-25）：新增 `card-game-driver`（23 条命令逐条实测 + `scripts/test/run_harness.ps1`）；`card-playtester` 接上驱动，能真跑一局并写日记。门禁仍 21/21。

v0.3（2026-11-24）：重写为提示词风格；可裁剪流程；PM 内置参考索引；只保留少量硬规则。

下一步：

1. ~~修 harness baseline~~（2026-11-24 起可用；2026-11-25 补齐完整玩家流程驱动与两个 skill）。
2. 拿一次真实请求验证这套提示词；卡住了再改，不提前加流程。
3. 把素材接进游戏：目前没有场景在消费音效 wav 与 fx 帧序列（`assets/fx/` 只剩 3 个 preset，帧序列产物已删、要用再跑 `tools/fx/gen_fx.py`；`assets/audio/sfx` 当前不存在，要用再跑 `tools/sfx/gen_sfx.py`）。
