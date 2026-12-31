---
id: 2026-10-31-naming-migration-duplicate-function-cleanup
title: 模型变更后命名迁移的重复函数清理——保留数据驱动字符串标识
category: coding-pattern
nature: methodology
created_at: 2026-10-31T05:27:25
updated_at: 2026-10-31T05:32:37
tags: [命名迁移, 重复函数, 数据驱动字符串, 模型变更, 清理]
keywords: [naming migration, duplicate function, data-driven string, effect_type, JSON key, model change, rename, cleanup, keep string identifier, 命名迁移, 重复函数清理, 保留字符串, 模型变更]
problem_patterns: [模型变更后旧命名函数与新命名功能重复需清理, 删除旧函数时误删数据驱动字符串标识导致数据失效]
source_sessions: [ses_e7201f97bffeL6JlMpfv5khHX7]
project: card-godot
severity: medium
quality_score: 88
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences:
  - 2026-10-26-gdscript-duplicate-function-definition-silent-override
  - 2026-10-29-flag-gated-dead-code-identification
  - 2026-10-26-gdscript-dead-code-three-patterns
---

# 模型变更后命名迁移的重复函数清理——保留数据驱动字符串标识

## Scenario

项目演进中，底层数据模型变更（如从"有弃牌堆"改为"无弃牌堆，牌直接回牌库"）。为适配新模型，新增了一批命名正确的函数（如 `search_and_draw`），但旧的以废弃模型命名的函数（如 `search_discard_and_draw`）仍保留，且**功能与新函数完全重复**（实际操作的都是 `draw_pile`）。旧函数名暗示已不存在的模型概念，每次阅读都需额外思考"这个 discard 函数到底操作哪个堆"，甚至产生误解或幻觉。

清理时有一个关键陷阱：**旧函数名可能被数据驱动的字符串标识（如 effect_type、JSON key、配置项）引用，这些字符串是卡牌/配置数据的契约，不能随函数一起改名**——否则已存在的数据文件会失效。需区分"函数实现"（可删可改）与"数据字符串标识"（必须保留）。

## Key Signals

- 存在一组函数，其**名字引用已废弃的模型概念**（如 `search_discard_*` 但项目已无弃牌堆），但**实现与新命名函数完全重复**（操作同一容器）。
- 函数名导致阅读负担：每次读到 `search_discard_and_draw` 都要停下来想"这操作的是 discard_pile 还是 draw_pile？"——名不副实是信号。
- 数据驱动字符串与函数名耦合：如 effect_type `"search_discard"` 在卡牌 JSON 中硬编码，handler 用此字符串注册，改字符串会导致卡牌数据失效。
- grep 旧函数名既有定义点也有调用点，但调用点都在内部 handler（handler 名本身也是数据驱动的，保留）。

## Essence

核心区分：**"函数实现"与"数据驱动字符串标识"是两层，模型变更时清理策略不同。**

```
层1: 数据驱动字符串标识 (effect_type="search_discard", JSON key)
      └─ 卡牌/配置数据的契约，已存在的数据文件依赖这些字符串
      └─ 不能改名，否则数据失效 → 必须保留

层2: handler 函数名 (_resolve_search_discard)
      └─ 通过字符串注册: register_effect_handler("search_discard", _resolve_search_discard)
      └─ 函数名本身可保留（它只是字符串→实现的映射），改不改不影响数据

层3: 内部调用的数据层方法 (card_system.search_discard_and_draw)
      └─ 功能与新方法 (search_and_draw) 完全重复
      └─ 可删除，调用点改到新方法
```

清理原则：**层1 字符串保留，层2 handler 名可保留（减少改动面），层3 重复实现删除、调用点改到新命名方法。**

## Approach

1. **确认功能重复**：对每个旧命名函数，阅读其实现，确认与新命名函数操作的是同一容器、逻辑完全一致（非"名字像但逻辑不同"）。若逻辑有差异，不能删。

2. **grep 所有引用点，分层处理**：
   - 数据驱动字符串（effect_type、JSON key、配置项）：**保留**。这些是数据文件的契约。
   - handler 注册（`register_effect_handler("old_string", _handler)`）：字符串保留，handler 函数可保留。
   - handler 内部调用（`_resolve_old: cs.old_method()`）：改到新方法 `cs.new_method()`。
   - 数据层旧方法定义：删除（确认无其他外部调用者后）。

3. **删除旧函数定义**：确认旧函数的唯一调用者已改到新函数后，删除旧函数定义。

4. **更新过时注释**：旧函数的文档注释若引用废弃模型概念（如"从弃牌堆搜索"），更新为新模型描述（如"从牌库搜索"）。handler 函数的注释也同步更新。

5. **验证**：
   - 语法检查（`godot --headless --quit`）。
   - grep 旧函数名确认只剩数据字符串和 handler 名（这些是预期保留的），无残留的函数定义或内部调用。
   - 运行依赖该 effect_type 的卡牌效果，确认数据驱动链路未断。

## Faster Next Time

- **命名迁移时先 grep 数据字符串**：决定删什么前，先 grep 旧名字的所有出现，区分"函数定义/调用"（可改）与"数据字符串"（保留）。不区分就动手容易误删数据契约。
- **handler 名是"减震器"**：handler 函数名（如 `_resolve_search_discard`）夹在数据字符串和实现之间，保留它可减少改动面——只改 handler 内部的调用点，不动 handler 名和注册字符串。
- **名不副实是技术债**：每次阅读旧名字都需额外思考成本。模型变更后应及时清理，不要留到"下次重构"——幻觉风险随时间累积。
- **与"标志门控死代码"的区别**：`2026-10-29-flag-gated-dead-code-identification` 是"旧流程分支永不执行"（条件门控）；本经验是"旧命名函数仍被调用但功能与新函数重复"（命名迁移）。前者删分支，后者删函数+改调用点+留字符串。
- **与"重复定义静默覆盖"的区别**：`2026-10-26-gdscript-duplicate-function-definition-silent-override` 是"同名函数重复定义导致静默覆盖"（bug）；本经验是"不同名但功能重复"（技术债），无 bug 但有阅读负担。

## Applicability Boundaries

- **适用**：底层数据模型变更（如弃牌堆→无弃牌堆、单币种→多币种）后，旧命名函数与新命名功能重复；旧名字引用已不存在的概念，造成阅读负担或幻觉；存在数据驱动字符串与函数名耦合，需区分清理。
- **不适用**：旧函数与新函数功能实际不同（名字像但逻辑不同，删除会丢功能）；旧函数名仍准确反映当前模型（无需迁移）；无数据驱动字符串耦合（可自由改名函数和字符串）。
- **语言无关**：该模式与具体语言无关。GDScript 的 effect_type 字符串、Python 的配置 key、Java 的注解属性、JSON 的字段名等数据驱动标识均适用"保留字符串"原则。
- **风险等级**：中。误删数据驱动字符串会导致已存在数据文件失效（运行时找不到 handler），但不会编译报错（字符串是运行时查找）——属于静默失效，需运行时验证。

## Evidence or Examples

项目本地证据（card-godot，2026-10-31，会话 ses_e7201f97bffeL6JlMpfv5khHX7）：

- **模型变更**：项目从"杀戮尖塔式有弃牌堆"改为"无弃牌堆，牌直接回牌库"（`get_discard_pile_count` 硬返回 0，`manual_shuffle_discard_to_draw` 是 `pass`）。
- **重复函数**：`card_system.gd` 中4个 discard 命名函数（`search_discard_pile` / `search_discard_and_draw` / `search_discard_by_tag` / `search_discard_and_draw_by_tag`）实际操作的都是 `draw_pile`，与 `search_and_draw` / `search_and_draw_by_tag` 功能完全重复。
- **数据驱动字符串**：`effect_resolver.gd:530,532` 注册了 `"search_discard"` 和 `"search_discard_by_tag"` 两个 effect_type 字符串——卡牌 JSON 数据用这些字符串指定效果类型，**必须保留**。
- **清理操作**：
  - 删除 `card_system.gd` 中4个重复的 discard 函数定义。
  - `effect_resolver.gd` 的 `_resolve_search_discard` / `_resolve_search_discard_by_tag` 内部调用从 `cs.search_discard_and_draw(...)` 改到 `cs.search_and_draw(...)`。
  - 保留 effect_type 字符串 `"search_discard"` / `"search_discard_by_tag"` 和 handler 函数名（卡牌 JSON 数据依赖它们）。
  - 更新过时注释（"从弃牌堆搜索"→"从牌库搜索"）。
- **验证**：`godot --headless --quit` 无报错；grep 确认旧函数名只剩 effect_type 字符串和 handler 名（预期保留），无残留函数定义或内部调用。
- **用户决策**：用户明确要求改名——"其名字容易使得下次阅读时额外思考或者产生误解或幻觉"，确认了名不副实的阅读负担是清理动机。