# Godot 资源导入缺失排查

## 症状

- `game_cli.py ping` 超时，TestDriver 不响应
- 游戏进程存活但卡在资源加载阶段，未进入主循环
- `game_stdout.log` 显示大量资源加载错误：
  ```
  ERROR: Unable to open file: res://.godot/imported/button_hover.png-xxx.ctex.
  ERROR: Failed loading resource: res://art_assets/pixel/ui_concepts/button_hover.png.
  ERROR: Error loading custom project theme 'res://ui/theme.tres'
  ```

## 根因

`.godot/imported` 目录缺少 ctex 文件。png 源文件和 .import 文件都存在，但 .import 文件指向的 ctex 路径上没有实际文件。

常见触发原因：编辑器在某次启动时崩溃（如 GDScript 缩进错误），导致资源导入过程中断，留下 0 字节的 .tmp 临时文件但未生成最终 ctex。

## 排查步骤

1. 检查 `game_stdout.log` 是否有 "Unable to open file" 资源错误
2. 确认 png 源文件存在：`ls art_assets/pixel/ui_concepts/*.png`
3. 确认 .import 文件存在（含 path 指向 ctex）
4. 确认对应 ctex 不存在：`ls .godot/imported/ | grep <resource_name>`
5. 检查 .godot/imported 中是否有 .tmp 拗留临时文件：`find .godot/imported/ -name "*.tmp" -type f`

## 解决方法

1. 清理 .tmp 临时文件：`find .godot/imported/ -name "*.tmp" -type f -delete`
2. 关闭所有 Godot 进程（包括恢复模式编辑器，见下节）
3. 重新启动编辑器（正常模式），让它重新导入资源生成 ctex
4. 确认 ctex 文件已生成后再启动测试游戏

## `--headless --import` 的局限性

`godot --headless --import --path <project>` 会触发文件扫描，但可能不生成缺失的 ctex 文件——Godot 发现 .import 文件已存在就认为资源已导入，跳过实际导入步骤。日志显示 "first_scan_filesystem DONE" 但 ctex 仍未生成。

## 编辑器恢复模式（--recovery-mode）

当编辑器因脚本错误（如 GDScript 缩进错误）崩溃后，可能自动重启到恢复模式：
```
godot --path <project> --editor --recovery-mode
```

恢复模式编辑器可能无法正常导入资源。需要用户手动关闭恢复模式编辑器窗口，然后重新启动编辑器（正常模式）让它重新导入资源。

## 区分恢复模式编辑器

用 PowerShell 查看进程命令行，`--recovery-mode` 参数标识恢复模式编辑器：
```powershell
Get-CimInstance Win32_Process -Filter "Name LIKE 'Godot%'" | Select-Object ProcessId, CommandLine | Format-List
```
