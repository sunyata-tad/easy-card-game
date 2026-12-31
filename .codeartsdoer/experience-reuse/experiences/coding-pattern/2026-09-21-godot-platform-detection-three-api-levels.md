---
id: 2026-09-21-godot-platform-detection-three-api-levels
title: Godot 4 平台检测三层 API：has_feature 优先于 get_name，按语义选择
category: coding-pattern
nature: technique
created_at: 2026-09-21T15:54:48
updated_at: 2026-09-21T15:54:48
tags: [Godot 4, 平台检测, OS, DisplayServer, 跨平台]
keywords: [Godot 4, platform detection, OS.has_feature, OS.get_name, DisplayServer.get_name, mobile, pc, web, JavaScriptBridge, static export pruning, touch screen detection, desktop vs mobile, cross platform UI]
problem_patterns: [需要区分桌面与移动平台以条件显示 UI, 平台检测 API 选择困难, Web 平台设备类型无法直接判断]
source_sessions: [ses_f3d554e82ffeeYrSTF0axxkSN8]
project: card
severity: low
quality_score: 86
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences: [2026-09-21-godot-fullscreen-mode-switch-decision]
---

# Godot 4 平台检测三层 API：has_feature 优先于 get_name，按语义选择

## Scenario

跨平台游戏需要根据运行平台条件化 UI 或行为：桌面端显示全屏选项、移动端隐藏；触屏设备用不同交互模式；Web 导出需检测设备类型。Godot 4 提供三个层次的平台判断 API，选择不当会导致代码冗余或平台误判。

## Key Signals

- 需要条件显示 UI 元素（如全屏选项仅桌面显示）
- 需要区分触屏 vs 鼠标输入模式
- Web 导出后需进一步判断是手机还是电脑浏览器
- 不确定该用 `OS.has_feature`、`OS.get_name` 还是 `DisplayServer.get_name`

## Essence

Godot 4 提供三层平台检测 API，**按推荐顺序选择**：

**1. `OS.has_feature(tag)` —— 最推荐，语义清晰且有编译期裁剪优势**
```gdscript
OS.has_feature("mobile")    # Android / iOS → true
OS.has_feature("pc")        # Windows / Linux / macOS → true
OS.has_feature("web")       # 浏览器导出 → true
OS.has_feature("windows")   # 精确到某平台
```
关键优势：**静态导出时会裁剪不相关平台的代码**。`if OS.has_feature("mobile"):` 块在桌面导出里会被整块剔除，既干净又省体积。

**2. `OS.get_name()` —— 需要精确平台名时用**
```gdscript
match OS.get_name():
    "Android", "iOS":    pass  # 移动
    "Windows", "Linux", "macOS": pass  # 桌面
    "Web":               pass  # 浏览器（需进一步判断设备）
```

**3. `DisplayServer.get_name()` —— 区分"输入方式/UI 模式"**
返回 `"windows"` / `"x11"` / `"macos"` / `"android"` / `"ios"` / `"web"`。和 `OS.get_name()` 类似但聚焦显示/输入子系统，**适合判断"是否触屏"这类 UI 行为差异**。

**Web 平台特殊**：`OS.has_feature("web")` 为 true 时，可能是手机也可能是电脑。需用 JavaScript bridge 检测设备：
```gdscript
if OS.has_feature("web"):
    var ua = JavaScriptBridge.eval("navigator.userAgent")
    # 进一步解析 ua 判断移动端
```

## Approach

1. **按语义选择 API**：
   - 只需"桌面 vs 移动"大类 → `OS.has_feature("pc")` / `OS.has_feature("mobile")`
   - 需要精确平台名（如仅 Windows 做特殊处理）→ `OS.get_name()` match
   - 需要区分输入/显示模式（触屏 vs 鼠标）→ `DisplayServer.get_name()`

2. **条件显示 UI 元素**（典型模式）：
   ```gdscript
   if OS.has_feature("pc"):
       var fullscreen_check = CheckBox.new()
       fullscreen_check.text = "全屏模式"
       add_child(fullscreen_check)
   # 移动端该行不渲染，无需额外 visible 控制
   ```

3. **Web 平台设备检测**：
   ```gdscript
   if OS.has_feature("web"):
       var is_mobile_web = JavaScriptBridge.eval("navigator.userAgent.includes('Mobile')")
   ```

## Faster Next Time

- **首选 `OS.has_feature`**：语义清晰（`"pc"`/`"mobile"`/`"web"`），且有编译期裁剪优势，桌面导出自动剔除移动分支
- **精确平台用 `OS.get_name()` + match**：当需要区分具体 OS（如仅 Windows 特殊处理）时
- **触屏/输入模式用 `DisplayServer.get_name()`**：聚焦显示子系统，适合 UI 交互差异判断
- **Web 平台不能直接定设备**：`has_feature("web")` 只表示浏览器，需 `JavaScriptBridge.eval("navigator.userAgent")` 进一步判断
- **避免在运行时频繁调用**：平台不变，可在 `_ready()` 中缓存为成员变量

## Applicability Boundaries

- 适用于 Godot 4.x（`OS.has_feature` 的编译期裁剪是 Godot 4 导出系统特性）
- `OS.has_feature` 的 tag 集合随版本可能扩展，常用 `"pc"`/`"mobile"`/`"web"`/`"windows"`/`"linux"`/`"macos"`/`"android"`/`"ios"` 稳定可用
- `JavaScriptBridge` 仅在 Web 导出可用，桌面/移动调用会报错，必须先 `OS.has_feature("web")` 守卫
- 编译期裁剪仅在正式导出（release export）时生效，编辑器内运行不裁剪，所有分支均保留
- Godot 3 无 `DisplayServer` 类，用 `OS.get_name()` 或 `OS.has_feature` 即可

## Evidence or Examples

- 项目 `card` 的 SettingsPanel 中全屏选项仅桌面显示：`if OS.has_feature("pc"):` 守卫全屏 CheckBox 创建，移动端不渲染该行
- 用户追问"如何区分电脑和手机" → 确认 `OS.has_feature("pc")` / `OS.has_feature("mobile")` 为推荐方式
- 三种 API 的语义差异：`OS.has_feature` 偏平台大类且支持裁剪，`OS.get_name` 偏精确平台名，`DisplayServer.get_name` 偏显示/输入子系统