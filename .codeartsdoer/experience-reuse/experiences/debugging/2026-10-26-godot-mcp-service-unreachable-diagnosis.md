---
id: 2026-10-26-godot-mcp-service-unreachable-diagnosis
title: Godot MCP 服务器 SERVICE_UNREACHABLE 排障决策树
category: debugging
nature: methodology
created_at: 2026-10-26T20:55:04
updated_at: 2026-10-26T20:55:04
tags: [gdmcp, Godot-MCP-Native, MCP服务器, 连接失败, 排障]
keywords: [SERVICE_UNREACHABLE, gdmcp doctor, mcp_settings.cfg, http_port 9080, auto_start, plugin.cfg, Godot MCP Native, editor MCP server, connection refused, service unreachable]
problem_patterns: [gdmcp CLI 报 SERVICE_UNREACHABLE 无法连接 Godot 编辑器 MCP 服务, plugin.cfg auto_start=true 但 MCP 服务未实际运行]
source_sessions: [ses_e97e79d10ffex7zO1lr70Nrf0S]
project: card
severity: medium
quality_score: 82
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-08-gdmcp-cli-runtime-testing-pitfalls]
---

# Godot MCP 服务器 SERVICE_UNREACHABLE 排障决策树

## Scenario

通过 gdmcp CLI（Godot-MCP-Native 插件生成的项目本地命令行工具）对 Godot 项目进行运行时操作（打开游戏、截图、查询节点树）时，CLI 调用立即失败，返回 `SERVICE_UNREACHABLE` 错误。此时 Godot 编辑器可能已打开、插件已安装、配置文件中 `auto_start=true`，但 MCP HTTP 服务并未真正监听端口，导致所有 runtime/scenes/nodes 类命令全部不可用。初次遇到时容易误判为 gdmcp 路径问题或项目配置问题。

## Key Signals

- **最早可信信号**：`gdmcp --json doctor` 返回：
  ```json
  {"ok":false,"error":{"code":"SERVICE_UNREACHABLE","message":"Godot service is unreachable: error sending request for url (http://127.0.0.1:9080/cli/v1/doctor)","retryable":true}}
  ```
- **误导线索**：plugin.cfg 中 `auto_start=true`、`mcp_settings.cfg` 中 `transport_mode="http"` 且 `http_port=9080` 都正确，容易让人以为服务应该已在运行。
- **关键区分**：配置"应该自动启动"≠ 服务"实际在监听"。auto_start 只在编辑器加载插件时生效，若编辑器未运行或插件未激活，服务不会启动。

## Essence

gdmcp CLI 是一个**纯客户端**，它通过 HTTP 请求连接 Godot 编辑器内由 Godot-MCP-Native 插件启动的 MCP 服务端。`SERVICE_UNREACHABLE` 表示客户端无法连上 `http://127.0.0.1:<port>`，根因链为：

1. MCP 服务端进程不存在（Godot 编辑器未运行，或插件未激活，或 auto_start 未真正生效）。
2. 端口未监听（服务端未启动成功，或端口被占用导致绑定失败）。
3. 防火墙/网络隔离阻断本地回环（罕见，Windows 本地回环默认放行）。

`auto_start=true` 只是插件的声明意图，真正触发服务启动的是"编辑器加载并启用插件"这一运行时事件。若编辑器从未在安装插件后重启过，或插件被禁用，auto_start 不会生效。

## Approach

按以下顺序逐层排除（从最常见到最罕见）：

1. **确认 Godot 编辑器正在运行**：
   ```bash
   tasklist | grep -i godot    # Windows (git-bash)
   ```
   若无 Godot 进程，先启动编辑器并打开项目。gdmcp CLI 不能独立工作，必须依赖运行中的编辑器。

2. **确认端口在监听**：
   ```bash
   netstat -ano | grep 9080    # 查找配置中的 http_port
   ```
   若无监听，说明编辑器内插件服务未启动。

3. **检查 MCP 配置文件**（确认 CLI 连接的端口与服务端一致）：
   ```bash
   cat "C:/Users/<user>/AppData/Roaming/Godot/app_userdata/<project>/mcp_settings.cfg"
   ```
   关键字段：`transport_mode="http"`、`http_port=9080`、`auto_start`。CLI 默认回退端口也是 9080。

4. **检查插件配置**（确认插件声明了 auto_start）：
   ```bash
   cat addons/godot_mcp/plugin.cfg
   ```
   确认 `[mcp] auto_start=true` 且插件已在编辑器中启用（`project.godot` 的 `[editor_plugins] enabled` 列表含插件）。

5. **重启编辑器让 auto_start 生效**：
   - 安装/修改插件后必须重启 Godot 编辑器，auto_start 才会触发服务启动。
   - 重启后再次 `netstat -ano | grep 9080` 确认端口已监听。
   - 若仍不监听，在编辑器内手动启用/禁用插件切换一次，或检查编辑器日志面板是否有插件启动报错。

6. **再次验证**：
   ```bash
   ./.gdmcp/bin/gdmcp.exe --json doctor
   ```
   `ok:true` 即连接成功。

## Faster Next Time

- 遇到 `SERVICE_UNREACHABLE`，**第一步先 `tasklist | grep -i godot` 确认编辑器在运行**，不要先查配置——最常见的根因就是编辑器没开或刚装完插件没重启。
- `auto_start=true` 是声明不是保证，安装/更新插件后**必须重启编辑器**才能让服务真正启动，这是最高频的遗漏步骤。
- 排障顺序固定为：编辑器进程 → 端口监听 → 配置文件端口一致 → 插件启用状态 → 重启。不要先翻配置文件，配置通常是对的，问题在运行时。
- gdmcp CLI 路径问题（`command not found`）与 `SERVICE_UNREACHABLE` 是两类不同故障：前者是 CLI 找不到，后者是 CLI 找到了但连不上服务端。先区分再排查（见 `2026-10-08-gdmcp-cli-runtime-testing-pitfalls`）。

## Applicability Boundaries

- **适用**：使用 Godot-MCP-Native 插件 + gdmcp CLI 时出现 `SERVICE_UNREACHABLE` 或 HTTP 连接被拒。
- **适用**：插件安装/更新后 gdmcp 突然不可用（auto_start 未重新触发）。
- **不适用**：gdmcp 命令本身找不到（`command not found`）——那是 CLI 路径问题，见相关经验。
- **不适用**：gdmcp 能连上但返回过期数据——那是缓存问题，见 `2026-10-08-gdmcp-cli-runtime-testing-pitfalls`。
- **版本依赖**：配置文件路径（`AppData/Roaming/Godot/app_userdata/<project>/`）和端口（9080）可能随 Godot 版本或插件版本变化，排查时以实际 `mcp_settings.cfg` 为准。

## Evidence or Examples

- 项目 `card`（Godot 4.7.1 + Godot-MCP-Native 1.0.8）：
  - `gdmcp --json doctor` 返回 `SERVICE_UNREACHABLE`，URL 为 `http://127.0.0.1:9080/cli/v1/doctor`。
  - `mcp_settings.cfg` 内容：`transport_mode="http"`, `http_port=9080`, `auto_start=false`（注意：配置文件中 auto_start=false，与 plugin.cfg 的 `[mcp] auto_start=true` 不同——配置文件值以最后保存为准，编辑器内手动停止过服务会写回 false）。
  - `plugin.cfg`：`[mcp] auto_start=true`，但服务未运行。
  - `tasklist` 无 Godot 进程匹配（编辑器未运行或未打开该项目）。
  - 排障结论：需先启动 Godot 编辑器并打开 card 项目，让插件激活并启动 MCP 服务，gdmcp 才能连接。
- 配置文件位置（Windows）：`C:/Users/<user>/AppData/Roaming/Godot/app_userdata/<project_name>/mcp_settings.cfg`
- CLI 位置（项目本地）：`<project_root>/.gdmcp/bin/gdmcp.exe`