# doc/ — 人类文档

`doc/` 放**给人读、需要长期维护**的文档：会话台账、待解问题、术语、设计/规范摘要。
**证据和过程产物不放这里**，放 `.dsh/work/<任务>/`（任务卡、批次、日志、截图、结果 JSON、备份清单）；`doc/` 只链接过去，不复制。

## 按任务找入口（2026-12-31）

| 我要做什么 | 先看什么 | 再核对什么 |
|---|---|---|
| 判断一条说法现在算不算数 | [方向与废弃台账](direction.md) §1–3 → [决策记录](../.dsh/shared/decisions.md) | [当前状态](../.dsh/shared/current-state.md) 与对应版本的代码；旧截图、旧门禁只证明当时 |
| 改组牌、保存、战前出战 | [组牌规则](deck-config-spec.md) §2 → [稀有度](rarity.md) §6 | [引擎运行规范](architecture.md) §2，勿套用到战斗内生成牌 |
| 改装牌、费用、速度、对拼或驱动 | [战斗规则](battle-rules.md) §1–5、§9 | [引擎运行规范](architecture.md) §3–4；箭头几何看 [arrow-subsystem.md](arrow-subsystem.md) |
| 写效果、被动，查伤害、胜负与存档 | [引擎运行规范](architecture.md) §5–7 → [时点](battle-rules.md) §6、[被动](passives.md) §8 | [框架缺口](framework-gaps.md)、[数据校验](data-validation.md)；奖励数值不是定稿 |
| 复现或交接 | [引擎运行规范](architecture.md) §8 → [随机种子](seed-mechanics.md)、[验证边界](../.dsh/shared/verification.md) | [会话台账](session-log.md)、[待解问题](open-questions.md) |

玩法看专项规则，运行顺序与写入者看引擎规范；两者不一致要标差异并同步修订。`drafts.md`、`plans.md` 是想法，不覆盖规格；根目录历史正文按 [direction.md](direction.md) 保留。

## 索引

| 文档 | 内容 | 什么时候看 |
|---|---|---|
| [to-confirm.md](to-confirm.md) | **文档速览（五分钟版）**：五份新文档各 4~5 行浓缩摘要，给主人扫一眼用；不是门槛，文档都能直接实施 | 想快速知道"这几份文档大概讲了什么"时 |
| [direction.md](direction.md) | **方向与废弃台账**：当前 7 条方向、哪些旧内容已不算数、哪些待定 | 确认"现在往哪做"时 |
| [attributes.md](attributes.md) | **角色属性**：属性清单、数值尺度、玩家与敌人的默认数值、无限骰、成长来源 | 改数值 / 设计敌人 / 调平衡时 |
| [passives.md](passives.md) | **角色被动**：被动是什么、怎么挂在钩子链上、和遗物的关系 | 设计被动 / 把遗物改造成被动时 |
| [progression.md](progression.md) | **成长线**：经验/等级/奖励发放的方向与边界 | 改成长、加奖励来源时 |
| [drafts.md](drafts.md) | **草稿箱**：还没定稿的想法，不构成规格 | 想找以前记下的点子时 |
| [plans.md](plans.md) | **计划记录（未开任务）**：2026-12-29 记下的 UI 特效、探索日志区域改造、玩家文本防开发语境泄露；只是计划，不构成规格 | 想找已记下但还没开任务的计划时 |
| [battle-rules.md](battle-rules.md) | **战斗规则口径表**：v0.4 设计口径（属性注入、区间速度、拼点重写、时点框架与 timing 字段、能量队列） | 改战斗规则 / 判断某张卡怎么算时 |
| [architecture.md](architecture.md) | **引擎运行规范**：两条端到端调用链、状态写入者、拒绝与恢复、预演边界及扩展约束 | 查代码入口、改底层或接模拟时 |
| [rarity.md](rarity.md) | **稀有度规范**：五档定义、评级流程、数值预算、现有卡评级建议、改档时要动哪些文件 | 加新卡定稀有度时 |
| [items-and-progression.md](items-and-progression.md) | **物品与成长（暂定）**：物品 JSON 字段、背包（20 格 / 纯文本）、升级奖励表、掉落表；数据层已落地，整套还没定，做前先讨论（见 §6 待讨论） | 做物品 / 背包 / 升级 / 掉落前，先看 §6 并和主人讨论 |
| [glossary.md](glossary.md) | **术语表**：容易误解或与判定相关的词，每词一行，唯一出处 | 读文档 / 写结论前对齐用词 |
| [coding-principles.md](coding-principles.md) | **编程规范**（只写能判定的）：三条刹车、查重动作、维护回路 | 每次写代码前 |
| [data-validation.md](data-validation.md) | **数据校验**：载入时校验什么、`check_data.ps1` 怎么跑、退出码、已知口径（缺美术只警告） | 改 `data/` 下 JSON 或怀疑数据写错时 |
| [session-log.md](session-log.md) | 会话管理台账：每个会话/阶段的目标、做了什么、产物、状态、未完成项 | 接手/续做前，想知道上次停在哪 |
| [open-questions.md](open-questions.md) | 现在回答不了的问题：为什么答不了、谁拍板、影响、建议下一步 | 做决定前，避免重复讨论或拍脑袋 |
| [framework-gaps.md](framework-gaps.md) | **框架缺口台账**：通道已通、内容还没做的地方，以及内容阶段要填什么 | 做内容阶段时，先看"哪些已经能填了" |
| [owner-qa.md](owner-qa.md) | 主人可能会问的 9 个问题（大白话版） | 想快速理解门禁/驱动/存档边界时 |
| [godot-mcp.md](godot-mcp.md) | Godot MCP / gdmcp：headless 起服务、doctor 与读命令、只按 PID 停、未验证项 | 想用 gdmcp 读脚本 / 场景 / 项目设置时 |
| [harness-v1-design.md](harness-v1-design.md) | 测试引擎 v1 设计：确定性底座、三层省钱架构、protocol v1、用例/证据、token 账 | 讨论"要不要做测试引擎/MCP、怎么省 token"时 |
| [seed-mechanics.md](seed-mechanics.md) | 随机种子机制：种子来源、Fisher-Yates 实测步骤、线性还是树、读档漂移、最小改动清单 | 想搞懂"同 seed 怎么复现/为什么复现不了"时 |
| [coding-rules-ab.md](coding-rules-ab.md) | 编程规则 A/B 对照（2026-11-28）：旧规矩 vs 这套规矩的成本与收益 | 怀疑规则是不是"装饰"时 |
| [ui-design-concerns.md](ui-design-concerns.md) | UI / 战斗演出**设计上已知会硌人**的地方：现象、风险、可选方案、建议、状态（不是 bug 清单） | 改 UI/演出前先扫一遍；改完回来更新状态 |
| [arrow-subsystem.md](arrow-subsystem.md) | **箭头子系统**：骰子→骰子箭头的唯一模型（只记来源/目标节点、`_rebuild_arrows()` 重建、lane 分道、对拼归属） | 改箭头几何 / 排查箭头交叉或闪烁时 |
| [ui_kit_spec.md](ui_kit_spec.md) | UI 部件规格：像素风**现行**规则（§9）、动效（§10）、卡图尺寸（§11）、文字色（§12）；矢量线已作废 | 做 / 改 UI 部件时 |
| [ui-theme.md](ui-theme.md) | UI 主题 `ui/theme.tres`：只有颜色/线宽/字号/字体，值必须与 `PixelStyle` 逐项对齐 | 改主题或配色时 |
| [map-ui-spec.md](map-ui-spec.md) | 地图 UI 规范：**§A 现行实现**（固定层 / 镜头平移 / 实时连线，2026-12-06）+ 朴素版形式与历史样张 | 改地图界面时 |
| [deck-config-spec.md](deck-config-spec.md) | **卡组配置 / 战斗准备界面规范**（2026-12-06）：布局尺寸、卡组管理规则（名字/保存=9张/删除确认）、战斗准备 3×3 一页 | 改卡组管理或战斗准备界面时 |
| [map-current-design.md](map-current-design.md) | 现有地图界面逆向说明（只读）：从 `map_screen.gd` 等反推的结构 | 改地图前想先知道现状时 |
| [card-face-spec.md](card-face-spec.md) | 卡面规范 v1：尺寸表、色板、画法参数，唯一口径在 preset JSON | 做 / 改卡面素材时 |
| [font_tiers.md](font_tiers.md) | 字号档位 v1：zpix 只允许 12 的整数倍（12/24/36/48） | 设字号、查灰边问题时 |
| [assets-inventory.md](assets-inventory.md) | `assets/` 素材包清单（阶段 3）：每个子目录的体积/文件数/引用，只列不删 | 想删素材、查"这个目录还有没有用"时 |
| [assets-layout.md](assets-layout.md) | 素材布局总览：我们在用什么、放在哪、谁在用 | 找素材、决定新素材放哪时 |
| [cleanup-list.md](cleanup-list.md) | 清理盘点：删什么/留什么、为什么，附引用检查方法 | 做清理任务前 |

`baseline/skill-before-20261128/` 是 2026-11-28 改 skill 前的只读快照，不是现行规范，别照着改。

## 两个目录怎么分

| | `doc/` | `.dsh/work/` |
|---|---|---|
| 放什么 | 结论、台账、待解问题、规范、给人看的说明 | 任务卡、批次、日志、截图、结果 JSON、备份清单 |
| 生命周期 | 长期，持续更新 | 按任务，只增不改 |
| 谁读 | 人，以及 agent 当背景读 | 验收/复现时当证据 |
| 写法 | 短、可检索、带链接 | 原始、可复现、不修饰 |

## 维护规则

- 每开一个新会话/阶段：在 [session-log.md](session-log.md) 追加一行。
- 出现"现在答不了"的问题：进 [open-questions.md](open-questions.md)，五格写全。
- 出现新术语（易混 / 与判定相关）：先加到 [glossary.md](glossary.md)，别在正文里各解释一遍。
- **UI / 战斗演出相关改动完成后**：回来更新 [ui-design-concerns.md](ui-design-concerns.md) 对应条目的状态和建议；新隐患追加编号，旧条目不删。
- 改完本索引里的文档（或 `AGENTS.md`）：跑一次 [scripts/check/check_norms.ps1](../scripts/check/check_norms.ps1)，绿了再交付。
- 文档里只给证据路径，不复制代码和长日志。
- 不写凭据、账号、本机用户名路径。
- 本目录只放文档；代码/数据/场景的改动走各自任务，不在这里贴 diff。

## 已知边界

- **根目录旧文档暂未搬迁**（[README.md](../README.md)、[GAME_DESIGN.md](../GAME_DESIGN.md)、[PROJECT_STATE.md](../PROJECT_STATE.md)、[开发计划.md](../开发计划.md)）：它们有引用（`card-pm` skill 引 `开发计划.md`，`.dsh/shared/project.md` 引另外三份），**搬迁需同步改 skill 里的路径**，单独任务处理。当前以 `.dsh/shared/current-state.md` 为准。
- `doc/` **已纳入 git**（2026-12-01，`.gitignore` 根白名单加 `!doc/`）：新增/修改文档走 `git add doc`；`baseline/` 快照一起入库。
- 2026-12-31 起 `tools/`、`AGENTS.md`、`.dsh/shared/` 与技能等随仓库收录（[D-014](../.dsh/shared/decisions.md)）；[规范自检](../scripts/check/check_norms.ps1) 不需要启动 Godot。
- 证据入口在 `.dsh/work/`；每个任务一行见 [session-log.md](session-log.md) 台账。
