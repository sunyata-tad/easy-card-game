---
id: 2026-09-21-gdmcp-cli-local-path-and-script-verification
title: gdmcp CLI 为项目本地可执行文件：用 analyze_script 验证 GDScript 而非依赖 PATH
category: agent-ops
nature: technique
created_at: 2026-09-21T15:54:48
updated_at: 2026-10-07T02:43:11
tags: [gdmcp, Godot MCP, CLI 路径, 脚本验证, 误报, 项目本地工具, PATH 检测]
keywords: [gdmcp, Godot MCP Native, project local CLI, .gdmcp/bin/gdmcp.exe, analyze_script, audit_project_health, tools.search, tools.schema, doctor, broken scripts false positive, PATH not found, which gdmcp, project local tool detection, node_modules/.bin, tool path resolution]
problem_patterns: [gdmcp 命令不在 PATH 导致误判工具不可用, 脚本修改后无法确认编译通过, audit_project_health 误报 broken scripts, 项目本地安装的 CLI 工具不在系统 PATH 中 which 找不到误判未安装]
source_sessions: [ses_f3d554e82ffeeYrSTF0axxkSN8, ses_eed8d047bffeQ2Q8AUbI0XvXIw]
project: card
severity: medium
quality_score: 89
hit_count: 1
last_hit_at: 2026-10-16T17:39:51
low_quality_hit_count: 0
tier: S
related_experiences: [2026-10-07-gdmcp-cli-project-local-path-not-in-path]
---

# gdmcp CLI 为项目本地可执行文件：用 analyze_script 验证 GDScript 而非依赖 PATH

## Scenario

在 Godot 项目中使用 gdmcp（Godot MCP Native 插件生成的 CLI）进行运行时测试和脚本验证时，Agent 习惯性用 `which gdmcp` 或 `godot` 查找命令，发现不在 PATH 后误判工具不可用，放弃自动化验证。实际上 gdmcp 是项目本地可执行文件，需要用正确路径调用。

## Key Signals

- `which gdmcp` 返回 `no gdmcp in (...)` → 误判工具未安装
- `godot: command not found` → Godot CLI 也不在 PATH
- 项目根目录下存在 `.gdmcp/bin/gdmcp.exe` → 实际工具在此
- 用户提示"我打开了 CLI"但 Agent 仍报告失败 → 路径探测方式错误

## Essence

**gdmcp 是项目本地 CLI，不是全局安装命令**。Godot-MCP-Native 插件会在项目下生成 `.gdmcp/bin/gdmcp.exe`，必须用该路径调用，而非依赖 PATH 查找。`which`/`command -v` 找不到不代表工具不存在。

**验证脚本应优先用 `analyze_script`，而非 `audit_project_health`**。`analyze_script` 对单个脚本返回精确的结构分析（extends_from、functions、signals、properties、line_count），编译错误会直接体现。`audit_project_health` 扫描全项目时可能误报 broken scripts（已知坑：`detect_broken_scripts` 不检测引用缺失且可能误报损坏），不能作为脚本正确性的唯一判据。

## Approach

1. **定位 gdmcp 可执行文件**（按优先级）：
   ```bash
   # 优先：项目本地路径
   ./.gdmcp/bin/gdmcp.exe --json doctor
   # 次选：PATH 中的 gdmcp（如果用户全局安装）
   gdmcp --json doctor
   ```
   `doctor` 返回 JSON 含 `editor_connected`、`godot_version`、`runtime_running`、`project_path`，用于确认连接状态。

2. **验证单个 GDScript 脚本**（推荐方式）：
   ```bash
   ./.gdmcp/bin/gdmcp.exe --json tool-call.analyze_script --script-path res://scripts/xxx.gd
   ```
   成功返回 `extends_from`、`functions`、`signals`、`properties`、`line_count`；有语法错误时 `ok: false` 或返回空结构。

3. **查找可用工具及 schema**（不熟悉工具名时）：
   ```bash
   ./.gdmcp/bin/gdmcp.exe --json tools.search --query "reload script"
   ./.gdmcp/bin/gdmcp.exe --json tools.schema --name analyze_script
   ```
   `tools.search` 按关键词返回工具列表（含 schema_hash）；`tools.schema` 返回完整 input_schema 用于构造参数。

4. **健康检查的局限**：`audit_project_health` 可用于全局扫描，但报告的 `broken_scripts` 需用 `analyze_script` 逐个复核——误报率较高，尤其对含中文路径或复杂引用的项目。

## Faster Next Time

- **不要用 `which gdmcp` 判断可用性**：直接试 `./.gdmcp/bin/gdmcp.exe --json doctor`，成功即可用
- **脚本验证首选 `analyze_script`**：单脚本精确分析，不触发全项目扫描的误报噪声
- **遇到 `audit_project_health` 报 broken scripts 时**：用 `analyze_script` 逐个复核报错文件，多数情况是误报
- **不熟悉工具名时**：先 `tools.search` 查关键词，再 `tools.schema` 看参数定义，避免猜参数
- **gdmcp 无法启动游戏运行时**：需用户在编辑器按 F5 启动，gdmcp 运行时工具（`assert_runtime_condition` 等）才能用
- **项目本地 CLI 工具通用检测法**：先查 `./node_modules/.bin/`、`./.gdmcp/bin/`、`./.husky/` 等约定本地路径，再查 PATH；`which`/`where` 找不到 ≠ 工具未安装
- **在 Agent 自动化流程中**：封装工具路径解析逻辑（先探测项目本地 bin，再回退 PATH），不要硬编码命令名假设它在 PATH

## Applicability Boundaries

- 适用于安装了 Godot-MCP-Native 插件的 Godot 4.x 项目（项目下有 `.gdmcp/bin/` 目录）
- 适用于任何项目本地安装的 CLI 工具不在系统 PATH 中的检测场景（gdmcp、husky、项目本地 .bin 等）
- gdmcp 路径 `.gdmcp/bin/gdmcp.exe` 为 Windows 形式；Linux/macOS 可能是 `.gdmcp/bin/gdmcp`，跨平台脚本需判断后缀
- `analyze_script` 仅做静态结构分析，不替代运行时测试；逻辑正确性仍需运行时验证
- `audit_project_health` 误报问题在不同项目严重程度不同，需根据项目特点判断是否可信
- gdmcp 依赖编辑器已连接（`editor_connected: true`），编辑器未打开时 doctor 会失败
- `.gdmcp/` 目录由 Godot-MCP-Native 插件生成，若插件未安装或版本不同，路径可能变化

## Evidence or Examples

- 项目 `card` 中 `which gdmcp` 返回 `no gdmcp in (...)`，但 `./.gdmcp/bin/gdmcp.exe --json doctor` 成功返回 `editor_connected: true, godot_version: "4.7.1-stable (official)"`
- 用 `analyze_script` 验证 `res://scripts/settings_manager.gd` 返回 `extends_from: "Node", functions: [_ready, get_setting, set_setting, ...], signals: [setting_changed]`，确认脚本结构正确
- `audit_project_health` 报告 6 个 broken scripts（含 `settings_scene.gd`、`player_manager.gd`、`card_ui.gd`），但逐个用 `analyze_script` 复核均通过，确认为误报
- gdmcp 无直接启动游戏的工具，`tools.search "run game play start runtime"` 未返回启动类工具，需用户手动 F5