---
id: 2026-10-06-godot-scenetree-script-autonomous-screenshot-test
title: 用 extends SceneTree + --script 自主运行 Godot 截图测试（不依赖编辑器/MCP）
category: agent-ops
nature: technique
created_at: 2026-10-06T21:19:34
updated_at: 2026-10-07T00:04:34
tags: [godot, screenshot-test, scenetree, cli, autonomous, analyzeImage]
keywords: [godot, SceneTree, --script, save_png, user://, screenshot, autonomous test, headless, analyzeImage, viewport, process_frame, scene load, godot CLI]
problem_patterns: [need-to-verify-game-ui-without-editor, cannot-start-game-via-mcp, user-unavailable-to-press-F5]
source_sessions: [ses_eeeaaeb82ffeOZxLL7G3voFz3x]
project: card
severity: medium
quality_score: 88
hit_count: 5
last_hit_at: 2026-11-02T01:43:24
low_quality_hit_count: 0
tier: S
related_experiences: [2026-09-21-gdmcp-cli-local-path-and-script-verification, 2026-10-06-battle-feedback-completeness-exploration-method, 2026-10-06-godot-scenetree-script-autoload-identifier-not-found]
---

# 用 extends SceneTree + --script 自主运行 Godot 截图测试（不依赖编辑器/MCP）

## Scenario

需要验证 Godot 游戏的 UI 布局、动画效果、受击反馈等画面表现，但：
- 用户不在场或不愿手动按 F5 启动游戏并操作 UI
- gdmcp/MCP 运行时工具无法直接启动游戏（`tools.search "run game play start runtime"` 无启动类工具）
- 需要后台静默运行、可重复执行、适合 CI/自动化验证

典型场景：agent 实现了画面震动/受击闪红等视觉效果，需要截图验证画面是否错位、动画是否触发，但无法要求用户手动操作。

## Key Signals

- gdmcp `doctor` 显示 `runtime_running: false`，且无工具能启动游戏运行时
- 用户说"你可以直接运行，这甚至是不需要 mcp 开启的"、"你应当后台自己运行、写脚本操作、截图"
- 需要验证的画面涉及动画/时序（静态脚本分析 `analyze_script` 无法覆盖）
- 已知 Godot 可执行文件路径（通过 `Get-Process` 查找运行中的编辑器进程，或已知安装路径）

## Essence

**Godot CLI 支持 `--script` 参数运行一个 `extends SceneTree` 的脚本，无需打开编辑器、无需 MCP**。该脚本以 `_init()` 为入口（不是 `_ready()`），通过 `process_frame` 信号驱动主循环，可加载任意场景、触发任意游戏逻辑、截图保存到 `user://` 目录，最后 `quit()` 退出。配合 `analyzeImage` 工具分析截图内容，形成"运行→触发→截图→AI 分析"的完整自动化验证闭环。

关键认知：
1. **`extends SceneTree` 而非 `extends Node`**：SceneTree 是场景树本身，脚本直接挂在树根上，`root` 即场景树根节点。
2. **入口是 `_init()` 不是 `_ready()`**：SceneTree 脚本不走常规节点生命周期。
3. **`process_frame` 信号驱动循环**：每帧触发回调，用帧计数器控制时序（加载场景等 N 帧→截图→切换→等 M 帧→截图→退出）。
4. **`user://` 路径跨平台自动适配**：Windows 下解析到 `C:\Users\<user>\AppData\Roaming\Godot\app_userdata\<project_name>\`。

## Approach

1. **定位 Godot 可执行文件**（若不在 PATH）：
   ```powershell
   # 方法1：查找运行中的编辑器进程
   Get-Process | Where-Object { $_.ProcessName -like "*Godot*" } | Select-Object Path
   # 方法2：常见安装路径
   # D:\游戏开发\Godot_v4.7.1-stable_mono_win64\Godot_v4.7.1-stable_mono_win64.exe
   ```
   注意：用普通可执行文件，**不是** `*_console.exe`（那个会带终端窗口）。

2. **编写 SceneTree 测试脚本**（模板）：
   ```gdscript
   extends SceneTree

   var _frames: int = 0
   var _phase: int = 0

   func _init():
       print("=== 截图测试开始 ===")
       process_frame.connect(_on_frame)

   func _on_frame():
       _frames += 1
       if _phase == 0 and _frames == 1:
           var main_scene = load("res://scenes/start.tscn").instantiate()
           root.add_child(main_scene)
       elif _phase == 0 and _frames == 90:  # 等 ~1.5s 让入场动画完成
           _save_screenshot("user://shot_menu.png")
           # 切换场景
           root.get_child(0).queue_free()
           await process_frame
           var battle_scene = load("res://scenes/BattleScene.tscn").instantiate()
           root.add_child(battle_scene)
           if battle_scene.has_method("receive_data"):
               battle_scene.receive_data({"test_mode": true})
           _phase = 1
           _frames = 0
       elif _phase == 1 and _frames == 90:
           # 可在此触发游戏逻辑验证动画（如受击）
           _save_screenshot("user://shot_battle.png")
           print("=== 截图测试完成 ===")
           quit()

   func _save_screenshot(path: String) -> void:
       var img = root.get_viewport().get_texture().get_image()
       img.save_png(path)
       print("已保存: %s" % path)
   ```

3. **运行脚本**（后台静默，给足 timeout）：
   ```bash
   "D:/path/to/Godot.exe" --script scripts/_tmp_shot_test.gd
   ```
   - timeout 建议 60-120s（场景加载+动画+截图保存）
   - 输出会打印脚本里的 `print()`，用于确认执行进度
   - 退出时有 `WARNING: N ObjectDB instances were leaked` 是正常现象（测试脚本不完美清理），不影响截图

4. **定位截图文件**：
   ```bash
   # Windows user:// 目录
   ls "C:/Users/<user>/AppData/Roaming/Godot/app_userdata/<project_name>/shot_*.png"
   ```
   `project_name` 取自 `project.godot` 的 `config/name`。

5. **用 `analyzeImage` 工具分析截图**（AI 视觉验证）：
   - 通过 `tool_search` 找 `analyzeImage`，`tool_describe` 加载 schema，`tool_call` 执行
   - `imagePath` 传截图绝对路径，`task` 详细描述要验证的内容（如"分析玩家区域是否有红色受击闪烁、是否有 -15 伤害飘字、血量是否为 35/50"）
   - 工具返回 OCR 文字、布局分析、颜色状态、对象检测，比单纯看截图更结构化

6. **动态验证动画效果**：在截图前触发游戏逻辑（如 `player_manager.take_damage(15)`），等几帧让动画播放，再截图。可验证闪红、飘字、震动等时序效果。

7. **清理临时脚本**：验证完成后删除 `_tmp_shot_test.gd`，不要提交到版本库。

## Faster Next Time

- **不要先尝试 gdmcp 运行时工具启动游戏**：直接写 SceneTree 脚本，gdmcp 无启动游戏的工具（`tools.search` 确认过）。
- **帧数估算**：60fps 下 90 帧 ≈ 1.5s，足够入场动画完成；复杂动画用 150-200 帧。
- **`await process_frame` 处理场景切换时序**：`queue_free()` 后必须 await 一帧再加载新场景，否则 root 仍有旧场景子节点。
- **截图文件名带前缀**（如 `shot_`）便于后续 `ls shot_*.png` 批量查找，避免与项目原有截图混淆。
- **`analyzeImage` 的 `task` 越详细越好**：明确列出要检查的元素、颜色、数值、布局位置，返回的分析结果更精准。
- **leaked instances 警告忽略**：`ObjectDB instances were leaked at exit` 是测试脚本未完美清理节点所致，不影响截图正确性。
- **Godot 路径优先用 `Get-Process` 查运行中编辑器**：比猜安装路径更可靠。

## Applicability Boundaries

- **适用**：Godot 4.x 项目（`--script` 参数 + `extends SceneTree` 是 Godot 4 API）；需验证 UI 布局/动画/受击反馈等画面表现；用户不可用或需后台自动化；有 Godot 可执行文件访问权限。
- **不适用**：纯逻辑/数据层验证（用单元测试更合适）；需交互式输入（SceneTree 脚本无法模拟鼠标/键盘点击，只能调 API 触发逻辑）；Web 导出目标（`--script` 跑的是桌面运行时）。
- **限制**：脚本无法模拟真实用户输入事件（`Input.action_press` 在 SceneTree 模式下不生效），只能通过直接调用游戏 API（如 `take_damage()`、`receive_data()`）触发逻辑。
- **平台**：Windows 路径示例为 `C:\Users\<user>\AppData\Roaming\Godot\app_userdata\<project>\`；Linux/macOS 的 `user://` 解析路径不同但 API 一致。
- **`analyzeImage` 依赖**：需 Agent 环境提供该工具（通过 `tool_search` 确认可用）。

## Evidence or Examples

- 本会话成功验证流程：写 `scripts/_tmp_shot_test.gd`（33 行）→ 运行 `Godot_v4.7.1-stable_mono_win64.exe --script scripts/_tmp_shot_test.gd`（timeout 90s）→ 输出 "已保存: user://shot_menu.png" / "已保存: user://shot_battle.png" → 截图保存到 `C:\Users\zjm\AppData\Roaming\Godot\app_userdata\card\shot_menu.png`（712KB）和 `shot_battle.png`（440KB）。
- `analyzeImage` 分析菜单截图确认："四个按钮垂直排列、设置按钮已添加、布局居中无异常"。
- `analyzeImage` 分析战斗截图确认："画面整体正常无错位、敌人 30/30 正常、玩家区域正常"。
- 动态验证：脚本中调 `battle_controller.player_manager.take_damage(15)` 后截图，`analyzeImage` 确认"玩家区域明显红色调偏移（受击闪红）、左侧有红色 -15 飘字、血量 35/50"，完整验证了闪红+飘字+血量更新三项反馈。
- 退出时输出 `WARNING: 44 ObjectDB instances were leaked at exit` 和 `ERROR: 20 resources still in use at exit`，截图已正确保存，警告可忽略。
- 被否决方案：用 gdmcp 运行时工具（`assert_runtime_condition` 等）——需用户先 F5 启动游戏，违背"自主运行"目标；要求用户手动 F5 + 操作 UI——违背"后台自己运行"要求。