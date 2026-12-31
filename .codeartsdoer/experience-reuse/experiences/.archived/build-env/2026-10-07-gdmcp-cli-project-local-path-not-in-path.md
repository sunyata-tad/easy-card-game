---
id: 2026-10-07-gdmcp-cli-project-local-path-not-in-path
title: gdmcp CLI 安装在项目本地 .gdmcp/bin/ 不在系统 PATH 中，which 找不到会误判未安装
category: build-env
nature: pitfall
created_at: 2026-10-07T02:35:00
updated_at: 2026-10-07T02:43:11
tags: [Godot, gdmcp, CLI路径, PATH, 工具检测]
keywords: [gdmcp, gdmcp.exe, .gdmcp/bin, project local, PATH, which, command not found, tool detection, CLI not found, Godot MCP, plugin install path, 误判未安装]
problem_patterns: [which gdmcp 找不到误判工具未安装, CLI 安装在项目本地而非全局, PATH 未包含项目本地 bin 目录]
source_sessions: [ses_eed8d047bffeQ2Q8AUbI0XvXIw]
project: card
severity: low
quality_score: 66
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: B
related_experiences: [2026-09-21-gdmcp-cli-local-path-and-script-verification]
---

> **归档说明（2026-10-07）**：本经验的内容（gdmcp 项目本地路径检测、which 误判、用 .gdmcp/bin/ 调用）已被更全面的经验 `agent-ops/2026-09-21-gdmcp-cli-local-path-and-script-verification`（S 级，quality_score 89）覆盖。该主经验额外包含 `analyze_script` vs `audit_project_health` 脚本验证方法、`tools.search`/`tools.schema` 工具发现流程，并在本次精炼中合并了本经验的泛化点（项目本地 CLI 通用检测法、Agent 路径解析封装）。本文件保留作为历史证据，不再参与默认检索。

# gdmcp CLI 安装在项目本地 .gdmcp/bin/ 不在系统 PATH 中，which 找不到会误判未安装

## Scenario

使用 gdmcp（Godot MCP Native 插件的 CLI）操作 Godot 项目时，需要调用 `gdmcp` 命令执行场景生成、脚本检查、节点操作等。gdmcp 的安装方式是项目本地的：在 Godot 项目中安装 Godot-MCP-Native 插件后，CLI 生成在 `<project>/.gdmcp/bin/gdmcp.exe`（Windows）或 `<project>/.gdmcp/bin/gdmcp`（Linux/Mac）。这个路径不在系统 PATH 中。如果用 `which gdmcp` 或 `where gdmcp` 检测是否安装，会返回空，误判为"未安装"，但实际上 CLI 就在项目本地目录中可用。

## Key Signals

- 执行 `which gdmcp` 或 `where gdmcp` → 无输出 / `not found`
- 误判"gdmcp 未安装"，尝试重新安装或换工具
- 实际上 `ls .gdmcp/bin/gdmcp.exe` 文件存在
- 直接调用 `./.gdmcp/bin/gdmcp.exe` 能正常运行

## Essence

**gdmcp 是项目本地工具，不是全局命令**。安装 Godot-MCP-Native 插件后，CLI 生成在项目根目录的 `.gdmcp/bin/` 下，不会自动加入 PATH。检测和调用 gdmcp 必须用项目本地路径，而非依赖 PATH 查找。

## Approach

1. **检测 gdmcp 是否可用**，不要用 `which`，直接检查项目本地路径：
   ```bash
   # Windows
   ls .gdmcp/bin/gdmcp.exe
   # Linux/Mac
   ls .gdmcp/bin/gdmcp
   ```

2. **调用 gdmcp 时用完整路径或先 cd 到项目根**：
   ```bash
   # 方式 A：完整路径
   ./.gdmcp/bin/gdmcp.exe <command>

   # 方式 B：临时加入 PATH
   export PATH="$PWD/.gdmcp/bin:$PATH"
   gdmcp <command>
   ```

3. **在脚本/Agent 中封装路径解析**，不要假设 gdmcp 在 PATH：
   ```bash
   GDMCP=".gdmcp/bin/gdmcp"
   if [ ! -f "$GDMCP" ]; then
       echo "gdmcp not found. Install Godot-MCP-Native plugin in Godot project first."
       exit 1
   fi
   "$GDMCP" check-scripts
   ```

4. **确认前置条件**：gdmcp CLI 的存在前提是 Godot 项目已安装 Godot-MCP-Native 插件。若 `.gdmcp/` 目录不存在，需先在 Godot 编辑器中安装插件生成 CLI。

## Faster Next Time

- **第一反应**：`which gdmcp` 找不到 ≠ 工具未安装，先查项目本地 `.gdmcp/bin/`
- 项目本地 CLI 工具（gdmcp、husky 等）通用检测法：先查 `./node_modules/.bin/`、`./.gdmcp/bin/` 等约定路径，再查 PATH
- 在 Agent 自动化流程中，封装工具路径解析逻辑，不要硬编码 `gdmcp` 假设它在 PATH
- 若频繁使用，可在 shell profile 中 `export PATH="$PATH:$HOME/.gdmcp/bin"` 加入全局 PATH（但 gdmcp 是项目本地，不同项目路径不同，全局 PATH 加项目路径不通用）

## Applicability Boundaries

- **适用**：使用 gdmcp CLI 操作 Godot 项目的场景（场景生成、脚本检查、节点操作、调试）
- **适用**：任何项目本地安装的 CLI 工具不在系统 PATH 中的检测场景
- **不适用**：全局安装的工具（如 npm、git），这些在 PATH 中，`which` 能找到
- **边界**：gdmcp CLI 路径在不同操作系统后缀不同（.exe / 无后缀），跨平台脚本需判断
- **边界**：`.gdmcp/` 目录是 Godot-MCP-Native 插件生成的，若插件未安装或版本不同，路径可能变化

## Evidence or Examples

- 项目 `card`（Godot 4.x）中 gdmcp CLI 位于 `D:/游戏开发/项目文件/card/.gdmcp/bin/gdmcp.exe`
- `which gdmcp` 无输出，但 `.gdmcp/bin/gdmcp.exe` 文件存在且可执行
- gdmcp skill 文档说明：CLI 由 Godot-MCP-Native 插件在项目本地生成，需在 Godot 项目安装插件后使用