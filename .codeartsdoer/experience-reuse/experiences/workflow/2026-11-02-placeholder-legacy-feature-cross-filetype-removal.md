---
id: 2026-11-02-placeholder-legacy-feature-cross-filetype-removal
title: 占位遗留特性的跨文件类型系统性删除——代码+数据JSON+文档MD迭代grep零残留
category: workflow
nature: methodology
created_at: 2026-11-02T20:13:47
updated_at: 2026-11-02T20:53:20
tags: [placeholder-legacy-removal, cross-filetype-grep, iterative-zero-residual, code-data-doc-sync, feature-deletion-flow]
keywords: [占位遗留, 遗留特性删除, 跨文件类型, 代码+数据+文档, 迭代grep, 零残留验证, dexterity, counter_stance, 文档过时引用, 特性整体移除, 删引用再删定义, grep所有文件类型]
problem_patterns: [删除占位遗留特性时遗漏数据JSON或文档MD中的引用, 删代码后文档仍引用已删特性误导未来开发, 跨代码+数据+文档三层的特性删除无系统流程, 编译通过但文档过时引用未察觉]
source_sessions: [ses_e63e47f83ffeqCu3uoKXlZLzJw]
project: card-godot
severity: medium
quality_score: 80
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-09-09-dead-code-removal-systematic-flow
  - 2026-11-02-signal-signature-change-emit-arity-mismatch
  - 2026-11-02-emergent-refactor-post-fix-verification-loop
  - 2026-10-30-data-driven-field-chain-audit-no-hardcode
---

# 占位遗留特性的跨文件类型系统性删除——代码+数据JSON+文档MD迭代grep零残留

## Scenario

项目演进中，某些特性是早期设计未确定时的**占位实现**（如先用 dexterity/counter_stance 占位，后确定战斗系统后发现不需要）。这些特性虽已"决定删除"，但它们的引用散布在**三种文件类型**：代码脚本（变量/方法/信号/钩子注册）、数据 JSON（buff 定义/卡牌效果配置/模板说明）、文档 MD（设计文档/状态文档/钩子规范）。删代码后编译通过 ≠ 删除完成——数据 JSON 里的残留定义会导致运行时数据加载异常，文档 MD 里的过时引用不会导致编译错误但会**误导未来开发**（按文档实现已删特性）。需要一套跨文件类型的系统性删除流程，确保三层全部清除。

与 `2026-09-09-dead-code-removal-systematic-flow` 的区别：那个经验删**无人引用的死代码**（找无引用的删掉）；本流程删**仍被引用但应移除的特性**（先删所有引用点，再删定义，跨三种文件类型）。

## Key Signals

- 用户说某特性是"占位遗留""最开始没确定时占位的""先删除吧"——这是**删除决策**信号，非修复信号。
- 特性引用跨三种文件类型：代码 `.gd`（变量/方法/信号）、数据 `.json`（buff/卡牌配置）、文档 `.md`（设计/状态/规范）。
- 删完代码后编译通过，但 `grep` 在数据 JSON 或文档 MD 中仍有命中——残留引用。
- 文档中的特性引用不会导致编译错误，但未来开发者按文档实现会写出已删特性的代码。
- 特性有对应的信号/钩子/方法名，删除时需同步处理信号签名变更（见 `2026-11-02-signal-signature-change-emit-arity-mismatch`）。

## Essence

占位遗留特性的删除是**反向引用清理**：不是"找无引用的删掉"，而是"决定删某特性后，找所有引用点逐一删除"。引用点分布在三种文件类型，每种的残留后果不同：

| 文件类型 | 残留后果 | 编译器是否报错 |
|---------|---------|--------------|
| 代码 `.gd` | 引用已删定义 → 编译失败或运行时崩溃 | 是（编译失败）或否（运行时） |
| 数据 `.json` | 数据加载异常或已删 buff/效果被引用 | 否（运行时才暴露） |
| 文档 `.md` | 未来开发按过时文档实现已删特性 | 否（永远不报错，但误导） |

**关键洞察**：文档残留是**最隐蔽的**——永不报错，但持续误导。跨文件类型删除必须覆盖文档层，不能只删代码+数据就宣布完成。

## Approach

### 第一步：全局 grep 列出全部引用点（三层）

```bash
# 代码层
grep -rn "<特性名>" scripts/ --include="*.gd"
# 数据层
grep -rn "<特性名>" data/ --include="*.json"
# 文档层
grep -rn "<特性名>" *.md
```

合并为引用清单，按文件类型分组。这是删除的"检查表"。

### 第二步：删代码层（引用点 → 定义）

1. 删所有引用点（调用方、connect、emit、信号处理）。
2. 删定义（变量、方法、信号、钩子注册）。
3. 若特性有对应信号 → 同步处理信号签名变更（见相关经验）。
4. 若特性有对应钩子 → 删钩子注册回调，评估钩子常量是否保留（可能供未来用）。

### 第三步：删数据层

1. 删 buff/效果定义（`data/buffs.json` 等）。
2. 删卡牌效果配置中引用该特性的字段（`data/cards/*.json`）。
3. 删模板说明中的该特性示例（`data/cards/_模板_卡牌名.json` 的注释字段）。

### 第四步：删文档层

1. 删设计文档中的该特性引用（`GAME_DESIGN.md` 等）。
2. 删状态文档中的该特性描述（`PROJECT_STATE.md` 的 buff 列表/效果类型/属性体系等）。
3. 删钩子规范文档中该特性作为"注入点示例"的提及（`EFFECT_HOOKS.md`）。
4. **文档改写而非删除**：若该特性是某段落的示例，改用其他现存特性替换，而非删整段。

### 第五步：迭代 grep 确认零残留

```bash
# 全局搜索（不限文件类型）
grep -rn "<特性名>" . --include="*.gd" --include="*.json" --include="*.md"
```

若有命中 → 回去补改。若零命中 → 进入第六步。

### 第六步：编译验证 + 提交

1. 编译验证（代码层）：用 `--headless --import` 或临时 autoload 技术确认编译通过。
2. git 提交：`git add -u`（只加已跟踪文件，排除 untracked 临时文件）。

## Faster Next Time

- **收到"这是占位遗留，先删除"类决策时，第一步全局 grep 三层**：代码+数据+文档，列出全部引用点再动手。不要只删代码就以为完成——数据和文档残留后果不同但都需清除。
- **文档残留最隐蔽**：永不报错但持续误导未来开发。跨文件类型删除必须覆盖文档层，这是最易遗漏的一层（因为"文档不影响运行"的直觉会让人跳过）。
- **迭代 grep 直到零命中**：删一轮 grep 一轮，有残留再删，直到全局 grep 零命中。不要删一轮就宣布完成——首轮 grep 常漏（如文档里的特性名用了不同大小写/中文别名）。
- **特性有信号时同步处理信号签名**：删特性常伴随删信号参数（如 dexterity 删除导致 `stats_changed` 从 2 参数变 1 参数），须按 `2026-11-02-signal-signature-change-emit-arity-mismatch` 的流程 grep 全部 emit/connect 调用点。
- **特性有钩子时评估钩子常量去留**：特性删除后，其专用钩子常量可能保留（供未来其他特性用）或删除（若明确不再用）。保留时更新文档移除该特性作为"注入点示例"的提及。
- **`git add -u` 排除 untracked 临时文件**：删除流程中可能产生临时检查脚本，提交时用 `git add -u`（只加已跟踪文件的修改）避免把临时文件提交进去。

## Applicability Boundaries

- **适用**：决定删除某特性（而非修复），该特性引用跨代码+数据+文档三种文件类型。
- **适用**：特性是"占位遗留"——早期设计未确定时的占位实现，后确定不需要。删除是正确决策（而非修复使其生效）。
- **不适用**：删除**无人引用的死代码**——用 `2026-09-09-dead-code-removal-systematic-flow` 的分层清理流程（找无引用的删掉），本流程是"决定删某特性后找所有引用点逐一删除"。
- **不适用**：特性只存在于代码层（无数据/文档引用）——直接删代码 + grep 确认零残留即可，无需跨文件类型流程。
- **不适用**：修复特性使其正确生效——这是修复任务，不是删除任务。需先向用户确认是"删除"还是"修复"（见 `2026-11-02-emergent-refactor-post-fix-verification-loop` 的设计语义确认层）。
- **局限**：grep 依赖特性名文本匹配，若特性在文档中用了别名/翻译名/缩写（如 dexterity 在中文文档里写"敏捷"），按英文特性名 grep 会漏列文档残留。需同时 grep 特性的所有名称变体。
- **与相关经验的关系**：本流程是 `2026-09-09-dead-code-removal-systematic-flow`（死代码清理）的**对偶**——前者删无引用的代码，本流程删有引用的特性。两者共用"grep 零残留验证"闭环，但删除方向相反。与 `2026-11-02-signal-signature-change-emit-arity-mismatch`（信号签名变更）常配套使用——删特性常伴随删信号参数。

## Evidence or Examples

项目 `card-godot`（Godot 4 / GDScript 卡牌游戏）删除 dexterity 和 counter_stance 两个占位遗留特性的实例（session `ses_e63e47f83ffeqCu3uoKXlZLzJw`）：

- **触发决策**：用户说"这两个东西是遗留的内容，先删除吧，它们来自最开始没有确定当前战斗系统时占位的卡牌"。

- **dexterity 删除（引用跨 12+ 文件）**：
  - 代码层：`player_manager.gd`（base_dexterity 变量/get_dexterity/get_total_block）、`buff_manager.gd`（钩子注册）、`effect_resolver.gd`（base_stat 处理/buff 创建配置）、`battle_controller.gd`（赋值/sync/_execute_player_auto_block）、`game_data.gd`（player_dexterity 变量/stats_changed 信号签名/use_attribute_point_dexterity 方法）、`save_manager.gd`（存档/读取/emit）、`start.gd`/`game_manager.gd`（初始化赋值）、`ui_controller.gd`（显示）、`card_ui.gd`（base_stat 处理）、`map_screen.gd`（属性点 UI）、`actor_slot.gd`（NO_STACK_BUFFS）。
  - 数据层：`data/buffs.json`（dexterity 条目）、`data/cards/_模板_卡牌名.json`（模板说明 4 处）。
  - 文档层：`GAME_DESIGN.md`、`PROJECT_STATE.md`（6 处）、`EFFECT_HOOKS.md`。

- **counter_stance 删除（引用跨 7 文件）**：
  - 代码层：`player_manager.gd`（counter_damage 信号/触发）、`buff_manager.gd`（注册）、`effect_resolver.gd`（handler/函数/配置）、`battle_controller.gd`（连接/回调）、`actor_slot.gd`（NO_STACK_BUFFS）。
  - 数据层：`data/buffs.json`、`data/cards/_模板_卡牌名.json`。
  - 文档层：`PROJECT_STATE.md`、`EFFECT_HOOKS.md`、`hook_registry.gd` 文档注释。

- **迭代 grep 零残留验证**：
  - 首轮删完后 `grep -rn "dexterity\|counter_stance\|counter_damage" scripts/ data/ *.md` 仍有 25 处命中（多为文档注释和模板说明）。
  - 补改文档注释和模板说明后再次 grep → 零命中。
  - 代码和数据文件 `grep` 零命中确认。

- **信号签名变更配套**：dexterity 删除导致 `stats_changed` 信号从 2 参数变 1 参数，`save_manager.gd:194` 的 emit 残留 2 参数（见 `2026-11-02-signal-signature-change-emit-arity-mismatch`）。

- **编译验证**：Godot `--headless --import` 通过（信号参数不匹配是运行时错误，编译期不报）。

- **git 提交**：`git add -u`（排除 untracked 的 `test_scene/` 目录），31 个文件，+475/-282 行，commit `89292771`。

- **教训**：首轮删除后 grep 仍有 25 处残留（多为文档），说明"删代码+数据就完成"的直觉是错的——文档层是最易遗漏的一层，需迭代 grep 直到全局零命中。