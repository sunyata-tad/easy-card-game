# Godot MCP / gdmcp（headless 只读验证）

> 最后验证：2026-12-01（Godot 4.7.1-stable mono / 插件 1.0.8 / `.gdmcp/bin/gdmcp.exe`）
> 结论：**能用**——headless 编辑器带 `-- --mcp-server` 起 HTTP 服务（127.0.0.1:9080）后，`gdmcp` 的 doctor 与读命令实测通过。写操作、GUI 下截图未验证。

## 1. 现状

- 插件：[`addons/godot_mcp`](../addons/godot_mcp)（`project.godot` 已启用），版本 1.0.8，服务默认 `http://127.0.0.1:9080`。
- CLI：`.gdmcp/bin/gdmcp.exe`（项目本地，不在 PATH），命令分组：`doctor / tools / tool-call / editor / scenes / nodes / scripts / resources / project / debug / runtime / batch`。
- 配置在 `user://mcp_settings.cfg`（`%APPDATA%\Godot\app_userdata\card\`）：`transport_mode="http"`、`http_port=9080`、`auto_start=false`、`auth_enabled=false`。
- **`auto_start=false` 是关键**：只开编辑器不会监听 9080，必须传 `--mcp-server`（GUI 里用面板 Start 也行）。headless 没有面板，只能用参数。

## 2. 启动（headless，只读验证用）

```powershell
# 记录 PID；-- 之后的参数才是插件的 user args
$p = Start-Process -FilePath <godot_console_exe> `
  -ArgumentList '--headless','--editor','--path','.', '--','--mcp-server' -PassThru
# 等端口
netstat -ano | Select-String ':9080\s+.*LISTENING'
```

- `*_console.exe` 是包装进程，会再起一个 `Godot_v4.7.1-stable_mono_win64.exe` 引擎进程；**两个都是这次起的**，都要记 PID。本次：包装 21028 → 引擎 21912（9080 的 owner 是引擎）。
- 先查有没有已在运行的 Godot 进程；有就复用，**不要再起**（会抢 9080 且可能干扰用户编辑器）。
- 本次运行环境不写 `.godot/`（沙箱），headless 编辑器会刷 `Cannot create file 'res://.godot/...'`；属环境限制，不影响读命令。

## 3. 已验证命令（2026-12-01，全部只读）

| 命令 | 结果 |
|---|---|
| `gdmcp --json doctor` | `editor_connected:true`、`godot_version:"4.7.1-stable (official)"`、`plugin_version:"1.0.8"`、`runtime_running:false` |
| `gdmcp --json scripts read res://scripts/test/test_driver.gd --lines 1:5` | `ok:true`，返回 5 行（`line_count:5`） |
| `gdmcp --json project info` | `ok:true`；`project_name:"card"`、`main_scene:"res://scenes/start.tscn"` |
| `gdmcp --json scenes list` | `ok:true`；`count:25`，列出 `res://` 下全部场景 |

没做：set 属性、存场景、跑游戏、开 GUI。

## 4. 停（只按自己记录的 PID）

1. 先停引擎 PID（9080 的 owner），再停包装 PID；或终止承载它们的自己起的后台任务。
2. 停完必须确认：`netstat -ano | Select-String ':9080\s+.*LISTENING'` 无输出，且 `Get-Process -Id <PID>` 为空，`gdmcp --json doctor` 回到 `SERVICE_UNREACHABLE`。
3. **禁止** `Get-Process | Where {...} | Stop-Process`、`taskkill /IM Godot*`：会误杀用户编辑器。用户编辑器在跑时直接复用，别另起。
4. 本次实测：`Stop-Process -Id 21912` 被沙箱拒绝（Access denied），最终通过终止自己起的后台任务停掉；两个 PID 均 `gone`，9080 无监听。

## 5. 未验证 / 已知限制

- **写操作全未验证**：`scenes open/save`、`nodes set`、`project settings` 写、脚本写、`project run/stop`。
- **GUI / runtime 未验证**：非 headless 的 `runtime` 截图、debugger 断点、`runtime_running=true` 的流程。
- `--headless --editor` 不传 `--mcp-server` 时不会监听 9080（本次第一次就是这样，超时 90 秒无端口）。
- 排查插件启动看 `%APPDATA%\Godot\app_userdata\card\mcp_server.log`；那里会写 `MCP server not auto-started. Use Start button or --mcp-server flag.`。
- `gdmcp` 是项目本地二进制，`tools/` 之外但同样不保证随仓库分发；换机器需重新放 `.gdmcp/bin/`。

## 6. 安全 / 评价

> 本节的**安全项来自上游 issue / PR，口碑来自 Asset Store 页面，都不是本机复现的结论**；本机只验证了第 3 节的 headless 读命令。

### 安全（上游 issue #78）

- 上游 issue **#78**（2026-10-02，记录时仍 open，1.0.8 受影响）：`/mcp` 默认用 `TCPServer.listen(port)` 绑**所有网卡**；`allow_remote=false` 只保护 `/cli/v1`，**不保护 `/mcp`**。
- 默认 `auth_enabled=false` + `cors_origin="*"` 时，同网段机器或浏览器可调用全部工具（含 `OS.execute` / 执行脚本 → **任意代码执行**）。
- 修复 PR **#73**（loopback）**未合并**。
- 因此用法约束：
  1. **保持 `auto_start=false`**（本项目当前配置就是这样，本次验证也没改它）；
  2. 真要用就开 `auth_enabled=true` + 强 `auth_token`，并只从本机调用；
  3. **不要把 9080 暴露到 LAN / 公网**（别开 `allow_remote`、别做端口转发）；
  4. 用完按第 4 节只停自己记录的 PID。

### 口碑（外部信息，2026-12-01 记录，未独立核实）

- Asset Store 2 条好评：Xylvier（2026-06-24）称配合 Codex 明显改善、少幻觉；Jeff Liu（2026-11-19）。页面把它们归类为"AI / vibe coding"。
- 约 888 star；1.0.8（2026-07-27）之后无新 release；仓库 8/3 之后无提交；19 个 open issue。
- 结论：**功能可用，但维护不活跃、默认配置不安全**——当只读/本地工具用，别默认开。
