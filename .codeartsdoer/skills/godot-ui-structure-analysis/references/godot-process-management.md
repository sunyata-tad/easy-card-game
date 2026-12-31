# Godot 游戏进程管理陷阱

## console exe 启动子进程

`Godot_v4.7.1-stable_mono_win64_console.exe` 会启动 `Godot_v4.7.1-stable_mono_win64.exe` 子进程。`os.kill(pid, 15)` 只杀父进程，子进程残留。需用 `taskkill /F /T /PID <pid>` 或 PowerShell `Stop-Process -Id <pid> -Force` 杀进程树。

## 多进程残留致旧脚本运行

多个 Godot 进程残留时，修改的脚本可能不生效（旧进程在运行旧代码）。启动新测试前先检查并清理残留进程。

## 存档 IN_BATTLE 恢复卡住致 TestDriver 不响应

存档 `progress=IN_BATTLE` 时，游戏启动自动恢复战斗，恢复流程 await/动画卡住导致 `_process` 不调用，TestDriver 无法响应 ping。解决：删除存档文件让游戏从主菜单启动。

## 验证脚本修改是否生效的方法

1. 用 `Get-CimInstance Win32_Process` 查看进程命令行，区分编辑器进程和测试进程
2. 只杀测试进程（用 PID），绝不杀编辑器（绝不用 `taskkill /F /IM Godot*` 杀所有同名进程）
3. 重启游戏后用 ping 确认 TestDriver 响应

## 区分编辑器进程与测试进程

用 PowerShell 查看进程命令行：
```powershell
Get-CimInstance Win32_Process -Filter "Name LIKE 'Godot%'" | Select-Object ProcessId, Name, CommandLine | Format-List
```
- 无参数的 `--path` 或 `--editor` = 编辑器进程，绝不杀
- 有 `--headless` 或由 game_cli.py 启动的 = 测试进程，可杀
- `--recovery-mode` = 编辑器崩溃后重启到恢复模式，需用户手动关闭