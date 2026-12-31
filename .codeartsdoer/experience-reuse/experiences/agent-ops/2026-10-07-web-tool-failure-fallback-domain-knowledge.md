---
id: 2026-10-07-web-tool-failure-fallback-domain-knowledge
title: 网络检索工具失败时回退到领域知识加代码审查
category: agent-ops
nature: methodology
created_at: 2026-10-07T03:29:35
updated_at: 2026-10-08T00:00:57
tags: [agent-ops, web-search, fallback, domain-knowledge, code-audit]
keywords: [web-search, webfetch, 401, 403, 402, fallback, domain-knowledge, code-review, game-feel, vlambeer, juice, resilience, tool-failure, graceful-degradation]
problem_patterns: ["401 令牌已过期或验证不正确", "webfetch 403 Forbidden", "Unable to connect", "网络检索工具全部失败需回退到领域知识", "agent外部工具不可用时的降级路径"]
source_sessions: [ses_eedc76bc9ffew0KYelUlNlq27X]
project: card
severity: medium
quality_score: 82
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-07-game-feel-diagnosis-from-code-audit]
---

# 网络检索工具失败时回退到领域知识加代码审查

## Scenario

用户要求"查询网上内容"以辅助决策（如优化游戏手感），但 Agent 可用的网络检索工具全部失败：

- `web-search` MCP 工具返回 `401 令牌已过期或验证不正确`。
- `webfetch` 内建工具返回 `403 Forbidden` 或 `Unable to connect`。

此时 Agent 不能卡住、不能放弃、也不能假装查到了。需要一个可执行的回退路径完成用户意图。

## Key Signals

工具失败的典型信号：

```
❌ 调用失败：401 {"error":{"code":"401","message":"令牌已过期或验证不正确"}}
Error calling tool "webfetch": Request failed with status code: 403
Error calling tool "webfetch": Unable to connect. Is the computer able to access the url?
```

特征：
- 多个不同工具同时失败 → 环境问题（令牌/网络），不是 query 问题，重试无意义。
- 401 = 认证问题，需用户刷新令牌；403/Unable to connect = 网络/防火墙问题。
- 用户在等待结果，不能要求用户先修工具再继续。

## Essence

**网络检索是辅助，不是唯一路径**。当外部检索不可用时，Agent 应回退到：

1. **领域专业知识**：Agent 内置的领域知识（如游戏手感理论：Vlambeer 屏幕震动、Juice It or Lose It、Game Feel、Squash & Stretch、Hit Stop）。
2. **代码审查**：grep/read 目标代码，定位现状与理想状态的差距。
3. **两者结合**：用领域知识列出"理想特性清单"，逐项 grep 代码确认是否缺失，产出具体可执行的诊断结论。

这个回退路径产出的结论质量通常**不低于**网络检索（因为结合了项目实际代码），只是缺少外部引用背书。

## Approach

当 web-search/webfetch 失败时，按以下步骤回退：

1. **确认失败是环境问题而非 query 问题**：换 2-3 个不同 url/query 试一次，全失败则是环境问题，停止重试。
2. **向用户透明说明**："网络工具不可用（web-search 令牌过期，webfetch 403）。基于专业知识 + 代码审查分析。"
3. **列出领域知识清单**：根据问题域列出理想特性。例如游戏手感 → Hit Stop、Squash & Stretch、缓动曲线、屏幕震动、粒子特效、音效、输入延迟。
4. **逐项 grep 代码确认现状**：
   - `grep "time_scale|hit_stop|freeze"` → 确认 Hit Stop 是否存在。
   - `grep "TRANS_ELASTIC|TRANS_BACK"` → 确认弹性缓动使用情况。
   - `read` 关键动画代码 → 确认缓动曲线、时长、缩放倍数。
5. **产出差距表**：理想特性 vs 代码现状，标注缺失/不足/正确，按优先级排序。
6. **给出可执行方案**：每项差距给出具体实现方向（代码位置、改动思路、预期效果）。
7. **标注证据强度**：说明结论基于领域知识 + 代码审查，非外部引用；若用户需要权威背书，待网络恢复后补查。

## Faster Next Time

- web-search 401 → 不要重试，立即回退；令牌需用户刷新，Agent 无法自修。
- webfetch 403/Unable to connect → 不要重试其他 url，环境问题，立即回退。
- 平时积累领域知识清单（游戏手感、UI 设计、性能优化等），失败时直接调用，不用临时搜。
- 代码审查回退路径产出的结论，质量往往足够支撑决策；不必因"没查到网上"而降低结论置信度。
- 在回复中明确"基于领域知识 + 代码审查"，让用户知道证据来源，区别于"查了网上说"。

## Applicability Boundaries

- **适用**：网络检索工具失败；问题域属于 Agent 有基础知识的领域（编程、游戏开发、UI/UX、通用工程）；用户需要的是决策支持而非特定引用。
- **不适用**：用户明确要求"必须引用某篇文献/某个权威来源"；问题域 Agent 完全无知识储备（如最新法规、实时股价）；需要精确引用 URL 的场景。
- **边界**：回退结论应标注证据强度；若用户后续要求权威引用，待工具恢复后补查，不要假装领域知识等于权威引用。

## Evidence or Examples

本项目 trace 中的真实回退案例：

用户要求"查询网上内容想一想如何优化"游戏手感。Agent 尝试：
- `ZhipuWebSearch_web-search` → `401 令牌已过期`
- `webfetch` (gdcvault.com, youtube.com) → `403 Forbidden` / `Unable to connect`

回退执行：
1. 透明说明："网络工具不可用（web-search 令牌过期，webfetch 403）。我对游戏手感（Game Feel/Juice）有充分专业知识，让我结合项目代码现状分析。"
2. 领域知识清单：Hit Stop、Squash & Stretch、缓动曲线、屏幕震动、回合横幅、击杀仪式感。
3. 代码审查：
   - `grep "time_scale|hit_stop|freeze"` → 0 结果 → Hit Stop 完全缺失。
   - `read card_ui.gd:541-542` → rotation/scale 飞向中央用默认线性 → 缓动机械。
   - `read ui_controller.gd:265` → 回合横幅仅 modulate:a 线性淡入 → 缺仪式感。
   - `read enemy_ui.gd:185` → 受击仅 modulate 闪红 → 无 scale 形变。
4. 产出 5 项差距表 + 优先级（P0 Hit Stop / P1 Squash&Stretch / P2 缓动 / P3 横幅 / P4 击杀）。
5. 用户接受分析，选择 P0-P2 实施。

结果：回退产出的诊断结论直接被用户采纳并落地，证明领域知识 + 代码审查的回退路径质量足够支撑决策。相关实施经验见 `2026-10-07-game-feel-diagnosis-from-code-audit`。