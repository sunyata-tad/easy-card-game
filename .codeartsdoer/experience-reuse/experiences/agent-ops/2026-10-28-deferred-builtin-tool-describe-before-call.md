---
id: 2026-10-28-deferred-builtin-tool-describe-before-call
title: 延迟内置工具必须 tool_describe → tool_call，直接调用触发 invalid 错误与 doom loop
category: agent-ops
nature: pitfall
created_at: 2026-10-28T20:26:07
updated_at: 2026-10-28T20:26:07
tags: [agent-ops, deferred-tool, tool-describe, tool-call, doom-loop]
keywords: deferred built-in tool, tool_describe, tool_call, tool_search, analyzeImage, invalid tool, not directly callable, doom loop, schema load, 并发调用, 延迟工具, 工具调用链
problem_patterns: 直接调用延迟内置工具返回invalid错误, 同一响应并发tool_call与直接调用导致部分失败, 误把not directly callable当可重试错误形成doom loop
source_sessions: ses_e7d92af83ffe7HIcqwPxW0c699
project: card
severity: medium
quality_score: 82
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-28-godot-ui-runtime-verify-scenetree-autoload-nav, 2026-10-07-web-tool-failure-fallback-domain-knowledge]
---

# 延迟内置工具必须 tool_describe → tool_call，直接调用触发 invalid 错误与 doom loop

## Scenario
Agent 环境中部分内置工具（如 `analyzeImage`、`CodeSemanticSearch`、`RagSearch`、`browser`、`uploadUserSkillToHuawei` 等）采用"延迟加载"设计：其 JSON Schema 不预置入上下文，需运行时按需加载。Agent 在需要用这类工具分析截图、语义检索代码或抓取网页时，若按普通工具直接调用工具名，会路由到不存在的 `invalid` 工具并返回错误。若 Agent 未识别错误类型而重复直接调用，会形成 doom loop（连续多次 invalid 错误），白白消耗多轮上下文却不产生任何有效输出。

## Key Signals
- 系统提示中存在"Deferred built-in tools available (use tool_describe to load schema, then tool_call to execute)"段落，列出延迟工具清单。
- 直接调用延迟工具名返回：`Built-in tool "analyzeImage" is not directly callable. This tool is only callable through tool_call. Load its schema first via tool_describe(id="analyzeImage"), then call tool_call(id="analyzeImage", args) to execute. Do NOT call "analyzeImage" directly again — it will always fail.`
- 同一响应中同时发出 `tool_call(id="analyzeImage", args)` 和直接 `analyzeImage(args)` 两个调用块时，`tool_call` 那个成功返回结果，直接调用那个返回上述 invalid 错误。
- 连续 ≥2 个响应里重复出现 `error: Built-in tool "X" is not directly callable` 即为 doom loop 已形成。

## Essence
延迟工具的 schema 不在初始上下文中，直接调用工具名时路由器找不到匹配的内置工具，回退到 `invalid` 占位工具并报错。正确机制是 `tool_describe` 把 schema 注入历史，随后 `tool_call` 才能按 schema 执行。错误信息里已明确给出修复路径（"Load its schema first via tool_describe"），但 Agent 常见误判是把 invalid 当作瞬时/可重试错误而非调用方式错误，于是原样重试直接调用，每次都失败——这是 doom loop 的根因。另一陷阱是同一响应并发正确与错误两种调用形式，错误那部分必然失败且容易诱导下一轮继续错误形式。

## Approach
**正确调用链（三步，缺一不可）**

1. `tool_search`（仅当不知道工具 ID 时）：按关键词找工具，拿到真实 ID。
2. `tool_describe(id="<tool-id>")`：加载该工具的完整 JSON Schema 到历史。
3. `tool_call(id="<tool-id>", args={...})`：按 schema 执行。

**已描述过的快捷路径**
- 若本次会话已对某工具调用过 `tool_describe`，schema 已在历史中，后续可直接 `tool_call` 不再重复 describe。系统提示通常标注"If you already called tool_describe for a tool earlier in this conversation, its schema is in the history — call tool_call directly without re-describing."

**误直接调用后的恢复（关键，止住 doom loop）**
1. 收到 `Built-in tool "X" is not directly callable` 错误后，**立即停止重试直接调用**——它永远不会成功，错误信息已明示。
2. 下一响应只发 `tool_describe(id="X")`，不发任何直接调用。
3. 再下一响应发 `tool_call(id="X", args=...)` 执行。
4. 不要在同一响应里同时发 `tool_call` 和直接调用：直接调用那部分必失败，且其 invalid 输出会污染上下文、诱导后续重复错误形式。

**doom loop 识别与自检**
- 自检规则：连续 ≥2 次 `invalid` / `not directly callable` 错误 → 判定 doom loop，立即停止重试，改走 describe→call 链路，并在响应中显式声明"检测到 doom loop，改走正确链路"以打断循环。
- 若上一轮 `tool_call` 已成功返回结果（同响应内直接调用失败但 tool_call 成功），结果有效，无需重试，只需后续调用改走正确链路。

## Faster Next Time
- **先看系统提示的 Deferred 段**：调用任何非高频内置工具前，扫一眼"Deferred built-in tools available"清单，若目标工具在列，直接走 describe→call，不要尝试直接调用。
- **错误信息即修复指令**：`not directly callable` 错误的文本里已含 `tool_describe(id="...")` 修复路径，照做即可，不要当作可重试错误。
- **并发调用只发一种形式**：对同一延迟工具，一个响应里要么只发 `tool_call`，要么只发 `tool_describe`，绝不混发直接调用。
- **doom loop 一票否决**：第二次见到同样的 invalid 错误就停止，不要有"再试一次也许成功"的侥幸。
- **结果复用**：同响应内若 `tool_call` 已成功，直接采用其结果，不要因为并发的直接调用失败而重做整步。

## Applicability Boundaries
- 适用：所有标注为"Deferred built-in tool"的工具（典型如 `analyzeImage`、`CodeSemanticSearch`、`RagSearch`、`browser`、`uploadUserSkillToHuawei`、`cronCreate` 等）；任何 Agent 平台采用"schema 按需加载"机制的环境。
- 不适用：schema 预置入上下文的普通内置工具（如 `read`/`write`/`edit`/`bash`/`grep`/`glob`，可直接调用）；MCP 工具（MCP 工具统一走 `tool_search`→`tool_describe`→`tool_call`，但不存在"直接调用工具名"的捷径，故无此 doom loop 模式）。
- 平台差异：不同 Agent 平台对延迟工具的命名和错误措辞可能不同，但"schema 不预置 → 需显式加载 → 直接调用失败"的机制一致；以本平台错误信息中给出的修复路径为准。

## Evidence or Examples
- 项目 `card` 像素 UI 验证时实测（session ses_e7d92af83ffe7HIcqwPxW0c699）：
  - 用 `analyzeImage` 验证卡框/按钮/面板/血条渲染截图。首次正确走 `tool_describe(id="analyzeImage")` → `tool_call(id="analyzeImage", args={imagePath, task})`，成功返回渲染分析。
  - 后续多处响应中同时发出 `tool_call(id="analyzeImage", ...)` 和直接 `analyzeImage(...)` 两个调用块：`tool_call` 成功返回分析结果，直接调用返回 `error: Built-in tool "analyzeImage" is not directly callable. ... Do NOT call "analyzeImage" directly again — it will always fail.`
  - 连续 3 个响应重复此并发错误模式，形成 doom loop，每轮浪费一个无效调用块。最终 Agent 自检识别"连续多次误用 invalid 工具调用 analyzeImage 导致循环"，停止直接调用，doom loop 中断。
  - 教训落地：后续只发 `tool_call`，不再并发直接调用，验证顺利完成。
- 对照：已有经验 2026-10-28-godot-ui-runtime-verify-scenetree-autoload-nav 的 Approach 提到"用 analyzeImage 工具检查渲染效果"，但未说明 analyzeImage 的延迟调用方式与 doom loop 坑，本经验是其工具调用侧的补充。