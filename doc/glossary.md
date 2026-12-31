# doc/ 术语表（glossary）

> 最后更新：2026-12-01
> 只收「容易误解」或「与判定相关」的词；通用编程词（类、接口、测试、重构…）不收。
> 每词一行：**是什么** / **容易和什么混** / **唯一出处**。同一个词只在这里定义一次；其他文档直接用词、给链接，不再解释。
> 新词先进这里，再写进正文；总量超过 20 条说明该拆文档了。

| 术语 | 是什么 | 容易和什么混 | 唯一出处 |
|---|---|---|---|
| 涌现 | 效果之间真实发生的组合与连锁反应 | 把"数值算对"、把跳过钩子的直写当成"实现了效果" | [AGENTS.md 涌现原则](../AGENTS.md) |
| 钩子链路 | 触发 → 预处理 → 执行 → 后处理 → 结算，效果必须整条走完 | 只调最终结算函数、直接改 `hp`/`block`（偷懒红旗） | [AGENTS.md](../AGENTS.md)（钩子名以 `scripts/effects/hook_registry.gd` 为准） |
| 对拼（clash） | 双方卡牌互指骰子，伤害互相抵消 | 拦截（单向高速指向、改写 target）；"抵消"也不是"没造成伤害" | [decisions.md D-002](../.dsh/shared/decisions.md) |
| 不参与对拼（NoClash） | 卡牌数据声明的标签：配对时跳过、也不能被拦截 | 和"没伤害/没护甲"混——2026-12-06 起不看效果类型，只看声明 | [battle-rules.md](battle-rules.md) §5.1 / §9 |
| 不占骰位（NoDice） | 卡牌数据声明的标签：PLAYER_SELECT 直接从手牌打出、立即结算，不占骰子/不参与速度与对拼 | 和"0 费卡"混；它仍然花能量，只是不花骰子 | [battle-rules.md](battle-rules.md) §9 |
| 掩护（拉怪） | 没有目标（self）的牌速度更高时，把一张低速攻击的目标改到自己骰子再拼点 | 和"拦截"混：拦截是单向攻击打攻击；掩护是 self 牌主动接 | [battle-rules.md](battle-rules.md) §5.1 |
| 槽位（slot） | 一回合里承载出牌的骰子格，速度骰按槽结算 | 手牌位、角色站位、UI 上的格子 | [decisions.md D-001](../.dsh/shared/decisions.md) |
| 速度骰 | 每个槽掷 `speed` 个 d6 取最高，决定结算顺序 | 伤害骰；骰子点数不是"资源"，是顺序判据 | [seed-mechanics.md](seed-mechanics.md) §1 |
| 控顶 | 确定性改写牌堆顶部顺序，零 RNG 消耗 | 洗牌（要掷随机）、抽牌（不掷）——三者别混 | [decisions.md D-012](../.dsh/shared/decisions.md) |
| 生成牌 | 效果凭空造牌直接进手牌，先过 `can_add_to_hand()`，不塞牌库 | 抽牌、复制、洗回；"放不下"是整条效果不触发，不是生成了再消失 | [decisions.md D-011](../.dsh/shared/decisions.md) |
| 洗回 | 打出/丢弃的牌回抽牌堆；本项目没有弃牌堆 | 弃牌堆、洗牌；洗回 ≠ 洗牌 | [decisions.md D-011](../.dsh/shared/decisions.md) |
| 命名子流 | 从 run seed 按名字派生的独立随机流（map/reward/battle:N/dice） | 全局单 RNG；视觉随机混进断言 | [harness-v1-design.md](harness-v1-design.md) §3 |
| 黄金基线 | 门禁比对的固定战斗快照；预期变更要 `-Golden write` 并 diff | 把它当"正确答案"，而不是"变更检测" | [verification.md §1.1](../.dsh/shared/verification.md) |
| 动作 id | harness 的语义动作名（`play:<id>`、`battle:end_turn`…），每次 `get_actions` 重拿 | legacy 23 条命令；id 会随实例变，不能缓存 | [verification.md §1.3](../.dsh/shared/verification.md) |
| AC | 验收条件：一条只验一件事，用户确认后才进实现 | 需求描述、任务卡标题、测试用例 | [task-card.md](../.dsh/shared/templates/task-card.md) |
| gate | 一条命令跑的自动检查；真值只认 `[gate] SUMMARY` | 手测/截图；进程 exit 0 不等于 PASS | [verification.md §1.1](../.dsh/shared/verification.md) |
| WIP | 用户未提交的改动；不 commit / stash / 覆盖 | 把"未提交"当成"可以顺手清理的垃圾" | [project.md §2](../.dsh/shared/project.md) |
| R1 | 替换/重构类任务必须删旧路径，附 grep 证据（0 定义 0 引用） | 只停调用、代码留在树里；纯新增不适用 | [project.md §11](../.dsh/shared/project.md) |
| R2 | 新文件 >500 行要说明、>800 行拒绝；已有大文件净增 >50 行要带拆分计划 | 与"刹车 1（>500 行不许加功能）"混用——一个是新增，一个是净增 | [project.md §11](../.dsh/shared/project.md) |
| 单一真源 | 一个事实只写一处权威版本，别处只给指针；冲突时以那一处为准 | 把"复制一份方便看"当成同步 | [retro.md](../.dsh/shared/retro.md) |

## 维护

- 新词先在这里加一行，再去正文用；不要在两处各解释一遍。
- 出处文件改名/搬家时，先改这一列的链接，再改正文。
- 词条超过 20 条：先删误收的通用词，再考虑拆成两份表。
