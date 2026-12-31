---
id: 2026-10-08-gdmcp-cli-runtime-testing-pitfalls
title: gdmcp CLI 运行时测试已知坑：路径不在 PATH、缓存致状态过期、截图固定视口尺寸
category: workflow
nature: pitfall
created_at: 2026-10-08T00:45:58
updated_at: 2026-10-08T01:21:54
tags: [gdmcp, Godot-MCP, CLI, runtime-testing, tool-pitfall]
keywords: [gdmcp, gdmcp.exe, Godot MCP Native, CLI path, PATH, cache stale, screenshot viewport, 1152x648, runtime test, project local bin, state not updated, tool pitfall]
problem_patterns: [gdmcp CLI 命令找不到因为不在系统 PATH, 重启 Godot 后 gdmcp 返回过期缓存状态, 截图尺寸固定不反映实际窗口大小]
source_sessions: [ses_ee8c5256dfferGDIOhZ21ftKdv]
project: card
severity: medium
quality_score: 72
hit_count: 4
last_hit_at: 2026-11-01T15:35:00
low_quality_hit_count: 0
tier: A
related_experiences: [2026-09-21-gdmcp-cli-local-path-and-script-verification]
---

# gdmcp CLI 运行时测试已知坑：路径不在 PATH、缓存致状态过期、截图固定视口尺寸

## Scenario

使用 gdmcp CLI（Godot-MCP-Native 插件生成的命令行工具）对 Godot 项目进行运行时测试时，遇到三类反复出现的工具行为陷阱：命令找不到、状态过期、截图尺寸不匹配。这些坑不是 Godot 本身的问题，而是 gdmcp CLI 作为项目本地工具的运行机制导致的，初次使用时容易误判为项目代码问题。

## Key Signals

- **命令找不到**：直接执行 `gdmcp` 报 "command not found" 或 "不是内部或外部命令"
- **状态过期**：重启 Godot 编辑器后，gdmcp 返回的场景树、节点属性仍是旧值，修改未生效
- **截图尺寸固定**：gdmcp 截图始终返回 1152×648 像素，无论实际 Godot 窗口设置为多大

## Essence

gdmcp 是 Godot-MCP-Native 插件在**项目本地**生成的 CLI 工具，其行为有三个关键机制：

1. **CLI 二进制位于项目本地目录** `./.gdmcp/bin/gdmcp.exe`，不会被添加到系统 PATH。必须用完整路径或先 cd 到项目目录用相对路径调用。
2. **内部缓存**：gdmcp 会缓存 Godot 编辑器的场景树和节点状态。Godot 重启后缓存未自动失效，需显式刷新或重启 gdmcp 进程才能拿到最新状态。
3. **截图来源是 Godot 编辑器视口**而非游戏运行窗口：截图尺寸固定为编辑器 2D/3D 视口的渲染分辨率（默认 1152×648），与 `project.godot` 中 `display/window/size` 设置无关。

## Approach

1. **调用 gdmcp 时使用完整路径**（PATH 问题的详细诊断与 `analyze_script` 验证方法见 `2026-09-21-gdmcp-cli-local-path-and-script-verification`）：
   ```bash
   ./.gdmcp/bin/gdmcp.exe <command>
   ```
   或在脚本中先解析项目根目录：
   ```bash
   GDMCP="./.gdmcp/bin/gdmcp.exe"
   "$GDMCP" scene_tree
   ```

2. **获取最新状态前先刷新缓存**：
   - 如果 gdmcp 提供了 refresh/reload 命令，在查询前先执行
   - 如果没有，重启 gdmcp 进程（杀掉旧进程再启动新的）
   - 在 Godot 编辑器中保存场景后再调用 gdmcp，确保修改已持久化

3. **截图尺寸不匹配时不要误判为 bug**：
   - gdmcp 截图反映的是**编辑器视口**而非运行时窗口
   - 如需测试实际窗口尺寸效果，用 Godot 内置截图（`DisplayServer.window_set_flag` 或 `get_viewport().get_texture().get_image()`）而非 gdmcp 截图
   - 如需验证 UI 布局，用 gdmcp 的节点树/属性查询而非截图像素比对

## Faster Next Time

- 首次使用 gdmcp 时，先执行 `./.gdmcp/bin/gdmcp.exe --help` 确认路径和可用命令，不要假设它在 PATH 中
- 每次重启 Godot 后，先执行一次 gdmcp 刷新/重载操作再查询状态，避免拿到过期数据
- 截图比对测试不要硬编码 1152×648，先查询一次截图尺寸确认当前视口大小，或改用节点属性断言
- 如果 gdmcp 返回的结果与预期不符，第一步排查"是否缓存过期"而非"是否代码有 bug"

## Applicability Boundaries

- **适用**：使用 Godot-MCP-Native 插件生成的 gdmcp CLI 进行项目运行时测试
- **适用**：通过 gdmcp 查询场景树、节点属性、截图等操作
- **不适用**：其他 Godot MCP 工具（如基于 GDScript 的 MCP server），路径和缓存机制可能不同
- **不适用**：gdmcp 的截图用于编辑器视口验证（如确认编辑器中节点摆放），此时固定尺寸是正确行为
- **版本依赖**：具体 CLI 路径（`.gdmcp/bin/gdmcp.exe`）和缓存行为可能随 Godot-MCP-Native 插件版本变化

## Evidence or Examples

- 项目 `card`（Godot 4.7）使用 Godot-MCP-Native 插件，gdmcp CLI 位于 `./.gdmcp/bin/gdmcp.exe`
- 运行时测试中截图始终为 1152×648，即使 `project.godot` 设置窗口为 1280×720
- 重启 Godot 编辑器后 gdmcp 返回旧场景树，需重新启动 gdmcp 才能拿到修改后的节点结构
- 这些行为是工具机制而非项目 bug，排查时需先排除工具因素再查代码