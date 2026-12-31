---
id: 2026-10-28-zhipu-web-search-401-fallback-bilibili-webfetch
title: ZhipuWebSearch 401 令牌过期时降级到 bilibili-mcp-js + webfetch 的联网检索降级链
category: agent-ops
nature: technique
created_at: 2026-10-28T19:06:38
updated_at: 2026-10-28T20:31:25
tags: [web-search, fallback, bilibili, webfetch, degradation]
keywords: ZhipuWebSearch, 401, 令牌过期, bilibili-mcp-js, bilibili-search-summary, webfetch, fallback, degradation chain, OpenGameArt, Kenney, 联网检索降级, 教程搜索, 免费资源
problem_patterns: ZhipuWebSearch返回401令牌已过期, 需要联网找教程/免费资源但主搜索工具失效, agent外部检索工具不可用时的降级路径
source_sessions: ses_e7dd8b4d0ffetvlcmF2i0tPtQ0
project: card
severity: low
quality_score: 78
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-28-mcp-web-search-401-degrade-bilibili-webfetch]
---

> **归档说明**：本经验已合并入 `workflow/2026-10-28-mcp-web-search-401-degrade-bilibili-webfetch.md`（含 4 级降级链与兜底纯本地方案，内容更完整）。本文件保留历史记录，活跃检索请查阅主文件。

# ZhipuWebSearch 401 令牌过期时降级到 bilibili-mcp-js + webfetch 的联网检索降级链

## Scenario
Agent 需要联网检索游戏开发教程、免费美术资源等内容，主检索工具 ZhipuWebSearch 因令牌过期返回 401 失效。需要一条不放弃联网能力、改用其他可用联网工具的降级路径，而非直接回退到不联网的领域知识。

## Key Signals
- `ZhipuWebSearch_web-search` 调用返回：`401 {"error":{"code":"401","message":"令牌已过期或验证不正确"}}`。
- 任务仍需联网结果（教程链接、资源站点），不能仅靠领域知识满足。
- 环境中还存在其他联网 MCP 工具：`bilibili-mcp-js_bilibili-search-summary`（B 站视频搜索）、`webfetch`（抓取指定 URL）。

## Essence
工具失效降级不只有"放弃联网回退领域知识"一条路。当主搜索 API 鉴权失败但任务仍需联网结果时，**换一个不依赖同一令牌的联网工具**（bilibili 搜索 + webfetch 直抓）往往仍能完成任务。关键判据：失效是鉴权层（令牌）而非网络层（断网），且存在异构联网工具。

## Approach
1. 识别失效层级：401/403 属鉴权层 → 换工具可能有效；超时/Unable to connect 属网络层 → 换工具大概率也失效，应回退领域知识。
2. 鉴权层失效降级链：`ZhipuWebSearch` → `bilibili-mcp-js_bilibili-search-summary`（搜教程视频，按关键词）→ `webfetch`（直抓已知资源站点 URL，format=markdown）。
3. bilibili 搜索：用 `tool_search` 找到 `bilibili-mcp-js_bilibili-search-summary` → `tool_describe` 加载 schema → `tool_call` 执行，keyword 限中文短词。
4. webfetch 直抓：对已知资源站（如 `opengameart.org`、`kenney.nl`）直接 fetch 列表页，从 markdown 提取资产链接。
5. 若 bilibili + webfetch 也都失败，再回退到不联网的领域知识 + 代码审查（见相关经验 2026-10-07-web-tool-failure-fallback-domain-knowledge）。

## Faster Next Time
- 遇到 401 先看错误消息是否含"令牌"/"token"/"auth"——是则走换工具降级，不要直接放弃联网。
- 平时积累已知优质资源站 URL（OpenGameArt、Kenney、itch.io free assets），webfetch 直抓比通用搜索更稳。
- bilibili 搜索对"教程/资源"类需求命中率高（中文开发社区），对 API/文档类需求命中率低，后者应优先 webfetch 官方文档站。
- 降级成功后记录实际有效的工具组合，下次直接跳过失效工具。

## Applicability Boundaries
- 适用：主搜索工具鉴权失败（401/403）、任务仍需联网结果、环境中存在异构联网工具（bilibili/webfetch）。
- 不适用：网络层故障（断网、DNS 失败）——换工具也无效，应回退领域知识；任务可纯靠领域知识完成时无需此降级。
- bilibili 搜索仅返回视频简介列表，无法获取视频内详细步骤；需详细内容时配合 webfetch 抓视频描述外链（如 YouTube 链接）。

## Evidence or Examples
- 实际降级成功案例：ZhipuWebSearch 两次 401 后，改用 `bilibili-search-summary`（keyword="像素风 UI 设计"、"Godot 卡牌 卡框"）命中多个教程视频（如 BV1yM4y1Y7Cs 像素风UI界面设计、BV1nG411u761 Saint11 像素UI章），再用 `webfetch` 抓 `opengameart.org`、`kenney.nl/assets/tag:pixel` 获取 CC0 资源清单。
- 与现有经验互补：`2026-10-07-web-tool-failure-fallback-domain-knowledge` 处理"所有联网工具都失败 → 回退领域知识"；本经验处理"主工具失败但换联网工具仍可行"的中间降级层。
- session: ses_e7dd8b4d0ffetvlcmF2i0tPtQ0。