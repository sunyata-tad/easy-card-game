# Godot MCP 服务器配置

## 问题
gdmcp CLI 调用 `doctor` 返回 `SERVICE_UNREACHABLE`（http://127.0.0.1:9080），因为 MCP 服务器未运行。

## 原因
- 用户配置文件 `C:/Users/zjm/AppData/Roaming/Godot/app_userdata/card/mcp_settings.cfg` 中 `auto_start=false`。
- 插件配置 `addons/godot_mcp/plugin.cfg` 中 `[mcp] auto_start=true`，但用户配置覆盖为 false。
- Godot 编辑器未运行时，MCP 服务器不会启动。

## 解决方案
1. 将 `mcp_settings.cfg` 中的 `auto_start` 改为 `true`（持久配置变更，需用户确认）。
2. 后台启动 Godot 编辑器。
3. 等待端口 9080 开始监听。
4. 用 `gdmcp --json doctor` 验证服务可达。

## 注意
- 修改 `mcp_settings.cfg` 是持久配置变更，需用户确认。
- Godot 编辑器必须运行才能提供 MCP 服务。
- gdmcp CLI 位于项目 `.gdmcp/bin/gdmcp.exe`。
