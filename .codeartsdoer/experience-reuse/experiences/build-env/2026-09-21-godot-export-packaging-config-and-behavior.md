---
id: 2026-09-21-godot-export-packaging-config-and-behavior
title: Godot 4 打包（Export）流程关键配置与打包后窗口行为
category: build-env
nature: technique
created_at: 2026-09-21T14:49:47
updated_at: 2026-09-21T14:49:47
tags: [Godot 4, export, 打包, release, embed_pck, CLI, 窗口行为]
keywords: [Godot 4, export template, export_presets.cfg, script_export_mode, embed_pck, release build, CLI export, godot --export-release, window size after export, stretch config packaged, console wrapper, custom_template]
problem_patterns: [打包配置项含义不明, 打包后窗口行为与编辑器运行不一致, export template 版本不匹配]
source_sessions: [ses_f3d554e82ffeeYrSTF0axxkSN8]
project: card
severity: medium
quality_score: 88
hit_count: 2
last_hit_at: 2026-11-23T22:23:49
low_quality_hit_count: 0
tier: S
related_experiences: [2026-09-09-godot-window-auto-scale-stretch-config]
---

# Godot 4 打包（Export）流程关键配置与打包后窗口行为

## Scenario

Godot 项目需要从编辑器开发走向分发给玩家时，涉及 Export Preset 配置、export template 安装、debug/release 选择、资源打包方式（embed_pck）和 CLI 自动化打包。多个配置项含义不直观，且打包后的运行时行为（尤其是窗口大小）与编辑器内运行存在差异，容易踩坑。

## Key Signals

- `export_presets.cfg` 中 `export_path=""`、`custom_template/release=""` 均为空 → 尚未配置输出路径和离线模板
- `script_export_mode=2` → release 模式（GDScript 编译优化、去 debug 断言）
- `embed_pck=false` → 导出生成 `xxx.exe` + `xxx.pck` 两个文件
- `godot` CLI 不在 PATH → 无法命令行打包
- 打包后初始窗口大小 = `display/window/size`，**不是**编辑器运行时窗口大小

## Essence

**Godot 4 打包流程的五个关键知识点**：

1. **Export Template 版本必须对应**：`godot 4.7` 需要 4.7 版本的 export template。通过 `Editor → Manage Export Templates → Download` 一次性下载。`custom_template/release=""` 表示用全局安装的模板；离线分发时手动指定本地 release 模板路径。

2. **Debug vs Release**：`script_export_mode=2` 即 release 模式。release 不带编辑器、不打印 verbose 日志、运行更快。**测试时也要跑一遍 release 版**，因为 debug 下窗口/输入行为可能与 release 有细微差异（尤其 `OS.is_debug_build()` 分支）。

3. **embed_pck 单文件分发**：`embed_pck=false` → exe + pck 两文件；`embed_pck=true` → pck 嵌入 exe 末尾，单 exe 分发。对资源量不大的项目推荐 `embed_pck=true`。

4. **CLI 打包命令**：
   ```bash
   godot --export-release "Windows Desktop" bin/card.exe
   godot --export-debug "Windows Desktop" bin/card_debug.exe
   ```
   CLI 用的 godot 必须是**普通可执行文件**，不是 `Godot_v4.7-stable_win64_console.exe`（console wrapper 会带终端窗口）。

5. **打包后窗口行为**：打包后初始窗口大小 = `display/window/size`（如 1152×648），**不是**编辑器里运行时的大小。stretch 配置（`canvas_items` + `keep`）在打包后同样生效，用户拖拽改变窗口大小 → 内容自动重排缩放，无需任何代码。

## Approach

1. **安装 export template**：`Editor → Manage Export Templates → Download`，确认版本与引擎版本一致
2. **配置 export_presets.cfg**：
   - 设 `export_path` 为输出路径（如 `bin/card.exe`）
   - 设 `embed_pck=true` 做单文件分发（资源量小时推荐）
   - 填 `application/product_name`、`application/company_name` 等元信息
3. **CLI 打包**（CI/自动化用）：
   ```bash
   # release 版（给玩家）
   godot --export-release "Windows Desktop" bin/card.exe
   # debug 版（带控制台，调试用）
   godot --export-debug "Windows Desktop" bin/card_debug.exe
   ```
4. **验证 release 行为**：打包后独立运行 exe，确认：
   - 初始窗口大小 = `display/window/size` 配置值
   - 拖拽窗口边缘，内容自动缩放（stretch 配置生效）
   - 无 debug 断言差异（`OS.is_debug_build()` 分支在 release 中走 false 路径）

## Faster Next Time

- 打包前第一件事：检查 `export_path` 是否为空，否则打包无输出
- `custom_template/release=""` 报错时 → export template 未下载或版本不匹配，先去 `Editor → Manage Export Templates` 检查
- CLI 打包报 "console wrapper" 相关错误 → 换用不带 `_console` 后缀的 godot 可执行文件
- 打包后窗口大小不对 → 检查 `display/window/size`，而非编辑器运行时窗口大小
- `script_export_mode` 速查：`0`=debug，`1`=release（带调试符号），`2`=release（纯）

## Applicability Boundaries

- 适用于 Godot 4.x（Godot 3 的 export 配置路径和命令不同）
- CLI 命令适用于 Windows/Linux/macOS，但可执行文件名和 console wrapper 命名因平台而异
- `embed_pck=true` 适用于资源量不大的项目；大型项目嵌入 pck 会导致 exe 体积过大，可考虑外部 pck + 下载更新
- 打包后窗口行为结论依赖 `display/window/size` 配置，若代码中动态修改窗口大小则不适用
- stretch 配置在打包后生效的前提是 `project.godot` 中已正确配置（参见相关经验 `2026-09-09-godot-window-auto-scale-stretch-config`）

## Evidence or Examples

- 项目 `card` 的 `export_presets.cfg`（打包前）：
  ```ini
  [preset.0]
  name="Windows Desktop"
  platform="Windows Desktop"
  export_path=""           # 未配置输出路径
  script_export_mode=2     # release 模式
  binary_format/embed_pck=false  # 双文件分发
  custom_template/release=""     # 用全局模板
  ```
- 项目 `card` 的 `project.godot` 窗口配置：
  ```ini
  [display]
  window/size/width=1152
  window/size/height=648
  window/stretch/mode="canvas_items"
  window/stretch/aspect="keep"
  ```
- 打包后初始窗口为 1152×648（非编辑器运行时大小），拖拽窗口内容自动等比缩放
- `godot` CLI 不在 PATH，需配置环境变量或使用完整路径调用