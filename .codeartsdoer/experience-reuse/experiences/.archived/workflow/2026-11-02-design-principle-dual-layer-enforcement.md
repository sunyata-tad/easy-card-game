---
id: 2026-11-02-design-principle-dual-layer-enforcement
title: 用 feedback 记忆 + 项目级 AGENTS.md 双层把设计原则从口头共识制度化为强制约束
category: workflow
nature: methodology
created_at: 2026-11-02T15:39:55
updated_at: 2026-11-02T15:48:25
tags: [design-principle-enforcement, agents-md, feedback-memory, project-level-rules, dual-layer, codearts]
keywords: [设计原则强制, AGENTS.md, 项目级规则, feedback记忆, 双层保险, 自动加载, 优先级高于全局, 偷懒红旗清单, 验证要求, 强制要求, CodeArts, 对话注入, 会话加载, 原则制度化]
problem_patterns: [设计原则只在口头共识无法确保未来会话遵守, 单写记忆可能不被加载导致原则被遗忘, 需要把设计原则从共识变成可执行的强制约束, 新会话AI不知道项目有特殊设计原则而按通用方式偷懒]
source_sessions: [ses_e64f35208ffe6xv20yby8mfqnh]
project: card-godot
severity: medium
quality_score: 85
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences:
  - 2026-11-02-project-level-agents-md-enforce-design-principle
  - 2026-11-02-hook-chain-emergent-implementation-audit-methodology
  - 2026-11-02-emergent-hook-refactor-five-patterns-hardcode-to-hook
---

> **归档说明**：本经验已合并到 `agent-ops/2026-11-02-project-level-agents-md-enforce-design-principle.md`（主文件）。两者来自同一 session（`ses_e64f35208ffe6xv20yby8mfqnh`）、同一主题（用 AGENTS.md + feedback 记忆把设计原则制度化为强制约束），相似度约 0.84（问题场景、problem_patterns、keywords、解决方案高度重叠）。主文件 quality_score 更高（90 vs 85）、更聚焦可操作核心（AGENTS.md 怎么写 + 红旗清单），本文件的独特内容（双层互补机制表格、双层互验步骤、AGENTS.md 内容判别、生效验证）已并入主文件。归档原因：高度冗余，合并后避免检索双命中导致选择困难。

# 用 feedback 记忆 + 项目级 AGENTS.md 双层把设计原则从口头共识制度化为强制约束

## Scenario

在长期迭代的项目中，用户与 AI 对话确立了一项重要的设计原则（如"卡牌效果必须涌现式实现，不能表面模拟"）。该原则若只停留在当前对话的口头共识，未来新会话的 AI 不会知道，会按通用方式偷懒实现，导致原则被静默违反、技术债累积。需要一套机制，让该原则在**每次新会话自动生效**，且携带足够的"为什么"上下文让 AI 理解而非机械遵守。

本工作流适用于：项目有反复迭代的设计决策需要长期坚守；该决策违反 AI 的"默认偷懒倾向"（如 AI 默认会用最短路径改数值而非走完整管线）；仅靠记忆或仅靠规则文件都不够，需要双层互补。

## Key Signals

- 用户说"帮我把这个思路写进记忆，并且想办法确保以后的代码遵守这个思路不要偷懒"——明确要求从"共识"升级为"强制约束"。
- 该设计原则与 AI 的默认优化倾向冲突（AI 默认选最短路径，原则要求走完整长路径）。
- 项目是长期迭代的，未来会有多次新会话，每次新会话 AI 上下文为空。
- 单写 project 类记忆：检索时机不确定，可能本次会话需要时未被注入。
- 单写 AGENTS.md 规则：规则是"必须做什么"，但不携带"为什么不能偷懒"的推理上下文。

## Essence

**双层互补机制**：feedback 类记忆携带"为什么"（对话级按需注入，提供推理上下文）+ 项目级 AGENTS.md 携带"必须做什么"（会话级启动自动加载，提供强制约束）。两层各自弥补对方的失效场景：

| 层 | 载体 | 生效时机 | 携带内容 | 单独失效场景 |
|----|------|----------|----------|--------------|
| 强制层 | 项目根目录 `AGENTS.md` | 每次会话启动自动加载，优先级高于全局规则 | 强制要求 + 偷懒红旗清单 + 验证要求 | 只有"必须做什么"无"为什么"，AI 可能机械遵守或遇到未列举情况就绕过 |
| 上下文层 | feedback 类记忆文件 | 检索命中时注入到对话上下文 | 原则的详细推理、来源、反例 | 检索时机不确定，本次会话若未命中则不注入 |

**关键洞察**：AGENTS.md 的"优先级高于全局规则"特性是机制核心——它让项目级特殊原则能覆盖 AI 的全局默认行为（如全局"优先简洁"被项目级"宁可代码量大也要机制完整"覆盖）。feedback 记忆的"自动注入"特性弥补 AGENTS.md 只有规则无推理的不足。

## Approach

### 第一步：写 feedback 类记忆（上下文层）

1. 在记忆目录新建 `feedback_<原则名>.md`，type 设为 `feedback`（feedback 类未来对话会自动注入）。
2. 内容结构：原则陈述 → Why（违反时的具体失败案例）→ How to apply（可执行检查点）。
3. 在记忆索引（MEMORY.md）登记一条，描述带日期和关键词，便于检索。
4. 关键：记忆里写"为什么不能偷懒"的推理链，不写"必须做什么"（那是 AGENTS.md 的职责）。

### 第二步：写项目级 AGENTS.md（强制层）

1. 在项目根目录新建/编辑 `AGENTS.md`（CodeArts 启动时自动加载项目级 AGENTS.md，优先级高于全局规则）。
2. 内容结构（四段式模板）：
   - **原则陈述**：一句话点明原则及其强制性（如"本文件为项目级规则，优先级高于全局规则"）。
   - **强制要求**：编号列出 3-5 条不可违反的硬性要求（每条对应一个偷懒倾向）。
   - **偷懒红旗清单**：列出代码审查时主动寻找的偷懒信号（如"直接修改数值而不走管线""跳过钩子直接调用结算函数"），让 AI 在写代码时自检。
   - **验证要求**：修改相关代码后必须执行的检查（如"确认走的是通用管线不是特化硬编码""至少考虑一个与其他效果组合的场景"）。
   - **相关记忆**：引用第一步的 feedback 记忆文件名，让 AI 知道详细推理在哪。
3. 加入 `# AGENT.MD Priority Rule` 段落，明确"项目级优先于全局"。

### 第三步：双层互验

1. 确认 AGENTS.md 的每条"强制要求"在 feedback 记忆中有对应的"为什么"推理。
2. 确认 feedback 记忆的"How to apply"检查点与 AGENTS.md 的"验证要求"一致。
3. 确认 AGENTS.md 引用了 feedback 记忆文件名，feedback 记忆可被检索注入补充上下文。

### 第四步：用 AGENTS.md 的红旗清单驱动后续审查

1. 原则制度化后，用 AGENTS.md 中的偷懒红旗清单作为审查 checklist，检验既有代码是否已偷懒。
2. 审查方法论见 `2026-11-02-hook-chain-emergent-implementation-audit-methodology`（四类 grep + 三维度交叉引用）。
3. 发现偷懒后的修复路径见 `2026-11-02-emergent-hook-refactor-five-patterns-hardcode-to-hook`（五种标准技术路径）。

## Faster Next Time

- **收到"写进记忆并确保以后遵守"类请求，直接套双层模板**：先 feedback 记忆（Why + How），再 AGENTS.md（必须 + 红旗 + 验证 + 引用记忆），不用反复想"哪种载体够"——单层都不够。
- **AGENTS.md 内容判别**：若某条规则 AI 的全局默认行为已满足，则不必写入（AGENTS.md 应只写"与默认倾向冲突的项目特殊要求"）。写太多通用规则会稀释特殊规则的强制力。
- **偷懒红旗清单是 AGENTS.md 的核心价值**：强制要求告诉 AI"做什么"，红旗清单告诉 AI"写代码时自检什么"。没有红旗清单的 AGENTS.md 等于没有自检机制。
- **验证要求必须可执行**：写"确认走的是通用管线不是特化硬编码"（可 grep 验证），不写"确保涌现式正确"（不可验证）。
- **优先级声明不可省**：AGENTS.md 开头必须声明"优先级高于全局规则"，否则项目级特殊原则无法覆盖 AI 全局默认行为。

## Applicability Boundaries

- **适用**：项目有与 AI 默认倾向冲突的长期设计原则（如"宁可代码量大也要机制完整" vs AI 默认"优先简洁"）；该原则需要每次新会话自动生效；该原则有可列举的偷懒红旗信号。
- **适用**：平台支持项目级 AGENTS.md 自动加载且优先级高于全局（如 CodeArts）。若平台不支持项目级规则文件，则强制层失效，只剩 feedback 记忆单层。
- **不适用**：一次性脚本或短期实验项目（无需长期坚守原则）；该原则与 AI 默认倾向一致（无需强制，AI 自然会做）；该原则无法提炼出可grep的偷懒红旗（无法自检）。
- **不适用**：原则是"业务逻辑"而非"实现纪律"（业务逻辑应写进设计文档/代码注释，而非 AGENTS.md 强制规则）。
- **局限**：AGENTS.md 的强制力取决于 AI 是否真的读取并遵守——它是"软强制"（AI 可能仍绕过），非编译器级硬约束。红旗清单提高自检概率但不保证 100%。feedback 记忆的注入取决于检索命中，非保证注入。
- **与相关经验的关系**：本工作流是"原则制度化"的上游，`2026-11-02-hook-chain-emergent-implementation-audit-methodology`（审计）和 `2026-11-02-emergent-hook-refactor-five-patterns-hardcode-to-hook`（修复）是制度化的下游——先制度化原则，再用原则驱动审查，再修复发现的偷懒。

## Evidence or Examples

项目 `card-godot`（Godot 4 / GDScript 卡牌游戏）的实例（session `ses_e64f35208ffe6xv20yby8mfqnh`）：

- **上下文层**：新建 `feedback_card_emergent_full_implementation.md`（type: feedback），内容含原则陈述 + Why（涌现式设计的核心是效果间能互相作用，偷懒会让未来组合静默失败）+ How to apply（5 条检查点），并在 MEMORY.md 索引登记。
- **强制层**：项目根目录新建 `AGENTS.md`，四段式结构：
  - 原则陈述："卡牌效果涌现式实现原则（强制）"+"本文件为项目级规则，CodeArts 启动时自动加载，优先级高于全局规则"。
  - 强制要求 5 条：效果必须走完整钩子链路 / 先问真实机制再问怎么实现 / 禁止模拟涌现的快捷写法 / 新增效果必须检查与现存效果的连锁 / 宁可代码量大也要机制完整。
  - 偷懒红旗 5 类：直接修改目标数值而不走管线 / 跳过钩子直接调用结算函数 / 用 if 特殊情况硬编码代替通用机制 / 效果实现里没有触发任何事件 / "暂时先这样实现"注释出现在效果逻辑里。
  - 验证要求：确认走通用管线不是特化硬编码 / 至少考虑一个与其他效果组合的场景 / 发现表面模拟应报告并改为真实机制。
  - 相关记忆引用：`feedback_card_emergent_full_implementation.md` 等。
  - 优先级声明：`# AGENT.MD Priority Rule` 段落。
- **下游联动**：AGENTS.md 制度化后，立即用其红旗清单驱动既有代码审查，发现 10 处偷懒红旗（审查方法论见 `2026-11-02-hook-chain-emergent-implementation-audit-methodology`），制定 10 步修复计划（修复路径见 `2026-11-02-emergent-hook-refactor-five-patterns-hardcode-to-hook`）。
- **生效验证**：本经验文档创建时，AGENTS.md 内容已出现在当前会话的 system prompt 中（证明"启动自动加载"生效），且 feedback 记忆通过经验检索上下文注入到对话开头（证明"自动注入"生效）。