---
id: 2026-10-28-mcp-web-search-401-degrade-bilibili-webfetch
title: MCP 联网检索令牌过期降级链（ZhipuWebSearch 401 → B站搜索 + webfetch 抓资源站）
category: workflow
nature: methodology
created_at: 2026-10-28T20:21:41
updated_at: 2026-10-28T20:31:25
tags: [mcp, web-search, degrade-chain, bilibili, webfetch]
keywords: ZhipuWebSearch, 401, 令牌过期, bilibili-mcp-js, webfetch, OpenGameArt, Kenney, CC0, 降级链, 联网检索, 免费资源, 教程搜索
problem_patterns: MCP网页搜索工具返回401令牌过期, 需要联网找教程/资源但主搜索API失效, 需要免费CC0游戏美术资源但无法搜索
source_sessions: ses_e7dd8b4d0ffetvlcmF2i0tPtQ0
project: card
severity: low
quality_score: 78
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-28-pixel-art-ui-asset-putpixel-generation-pipeline, 2026-10-07-free-ai-image-pixel-art-pipeline, 2026-10-07-web-tool-failure-fallback-domain-knowledge]
---

# MCP 联网检索令牌过期降级链（ZhipuWebSearch 401 → B站搜索 + webfetch 抓资源站）

## Scenario
开发中需要联网查找教程（如像素风 UI 设计教程）或免费 CC0 游戏美术资源（卡框、UI 边框、按钮素材）。主搜索工具 `ZhipuWebSearch` 是 MCP 服务，其令牌可能过期或验证失效，导致所有搜索调用返回 401。需要一条不依赖主搜索工具的降级检索链，仍能获取教程视频和资源站点信息。

## Key Signals
- `ZhipuWebSearch_web-search` 调用返回：`401 {"error":{"code":"401","message":"令牌已过期或验证不正确"}}`。
- 多次重试同一工具均 401（非偶发），且无法在当前环境刷新令牌。
- 任务仍需联网信息（教程链接、资源 URL），不能跳过检索直接编造。

## Essence
MCP 搜索工具的令牌由外部服务签发，会过期且 Agent 环境内通常无法自助刷新。降级链的核心是"按工具可替代性排序"：①通用网页搜索（ZhipuWebSearch）→ ②垂直平台搜索（bilibili-mcp-js 搜中文视频教程）→ ③直接抓取已知资源站点（webfetch + 预知 URL）。后两级不依赖 Zhipu 令牌，可独立完成检索。B站搜索适合找中文教程视频（有播放量/时长/标签筛选），webfetch 适合抓取已知 CC0 资源站点（OpenGameArt、Kenney）的页面内容。

## Approach
**前置判据：识别失效层级**
- 401/403 属**鉴权层**失效（令牌/权限问题）→ 换异构联网工具可能有效，走下方降级链。
- 超时/Unable to connect/DNS 失败属**网络层**失效（断网）→ 换工具大概率也失效，直接回退领域知识（见 2026-10-07-web-tool-failure-fallback-domain-knowledge）。

**降级链（按顺序尝试，任一级成功即满足）**

1. **首选：ZhipuWebSearch**（正常时）
   - `tool_search` 找到 `ZhipuWebSearch_web-search` → `tool_describe` 加载 schema → `tool_call` 搜索。
   - 若返回 401，立即进入降级，不要重试同一工具。

2. **降级 1：bilibili-mcp-js 搜索中文视频教程**
   - `tool_search` 找 `bilibili-mcp-js_bilibili-search-summary` → `tool_describe` → `tool_call`。
   - 关键词用中文（如"像素风 UI 界面 教程"、"Godot 卡牌 动态效果"）。
   - 返回结果含 `bvid`、`url`、`play_count`、`tag`，按播放量筛选高质量教程。
   - 适用：找操作教程、设计流程、引擎技巧类视频。

3. **降级 2：webfetch 直接抓取已知资源站点**
   - 预知 CC0 游戏美术资源站点 URL，用 `webfetch`（builtin Web 工具）抓取页面内容。
   - 常用站点：
     - OpenGameArt：`opengameart.org/content/<asset-slug>`（CC0/CC-BY，搜 2D art / UI）
     - Kenney：`kenney.nl/assets/tag:interface` + `kenney.nl/assets/tag:pixel`（全 CC0，含 UI 边框/按钮/面板 9-slice）
   - `webfetch` 返回 markdown，从中提取资源链接和许可信息。
   - 适用：找免费可商用素材、确认资源许可。

4. **兜底：纯本地方案**
   - 若联网全失败，改用纯代码描点生成（见 2026-10-28-pixel-art-ui-asset-putpixel-generation-pipeline），不依赖任何外部资源。

## Faster Next Time
- **401 立即降级**：ZhipuWebSearch 首次 401 即切换降级链，不要重试（令牌过期不会自愈）。
- **预存资源站点 URL**：把 OpenGameArt/Kenney 等常用 CC0 站点 URL 存在 skill 或经验里，webfetch 直接抓取比重新搜索快。
- **B站关键词用中文**：bilibili-mcp-js 搜索中文教程效果远好于英文，用"引擎名 + 主题 + 教程"格式。
- **按播放量筛选**：B站结果按 `play_count` 降序取前 3-5 个，过滤掉低质量/广告视频。
- **许可确认**：抓到资源后务必确认许可（CC0 可商用免署名，CC-BY 需署名），webfetch 页面中通常有 license 字段。

## Applicability Boundaries
- 适用：MCP 搜索工具令牌过期/失效、需联网找教程或 CC0 资源、Agent 环境无法刷新令牌。
- 不适用：ZhipuWebSearch 正常时（直接用主搜索更全面）；需搜索学术论文/英文技术文档（B站和游戏资源站覆盖不到，可尝试 webfetch 抓 Google 结果页）；离线环境（全链路均不可用，走兜底纯本地方案）。
- bilibili-mcp-js 限制：只能搜B站视频，返回的是视频简介非全文；适合找教程入口，深度内容仍需看视频。
- webfetch 限制：需预知目标 URL，不能自主搜索；适合抓已知站点，不适合开放式检索。

## Evidence or Examples
- 项目 `card` 找像素风 UI 教程和资源时实测：
  - ZhipuWebSearch 两次调用均 401（`令牌已过期或验证不正确`）。
  - 降级到 bilibili-mcp-js：搜"像素风 UI 界面"找到 BV1yM4y1Y7Cs（21086 播放，32分钟 UI 设计教程）、BV1nG411u761（42798 播放，Saint11 像素宝典 UI 章）等；搜"Godot 卡牌"找到 BV1264y1177q（Light2D 卡牌 hover 动效）。
  - 降级到 webfetch：抓 `opengameart.org/content/40x56-card-frames-without-the-art` 等卡框资源页；抓 `kenney.nl/assets/tag:interface` 确认有 CC0 像素 UI 包。
  - 最终教程和资源链接汇入方案文档，用户确认后进入实现阶段。
- 对照：同项目 AI 生图 API 也有类似失效降级（见 2026-10-07-free-ai-image-pixel-art-pipeline），本经验是"联网检索"侧的降级补充。