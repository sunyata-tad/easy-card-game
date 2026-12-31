# Windows 注册表卸载项残留审计与清理

## 何时使用

- 用户要求"把卸载项也清理了""清理残留"、应用列表里还躺着早已卸载的软件
- 卸载了程序但 `设置 → 应用` 里仍有条目，或 `InstallLocation` 指向的目录已消失
- 环境变量清理后要一并收尾（见 SKILL.md 第 6 步）

## 三个扫描根

```text
HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall
HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall
HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall
```

同一个程序常在 64 位与 WOW6432Node 各有一条，分别判定。

## 判定规则（按顺序，命中即停）

1. `SystemComponent = 1` → 跳过（系统组件，删了会破坏系统）。
2. `UninstallString` 含 `msiexec` 或 `WindowsInstaller = 1` → MSI 型：
   用 `New-Object -ComObject WindowsInstaller.Installer` 的 `ProductState($ProductCode)` 判定，
   `5` = 已安装 → 保留；其它值 → 残留。**绝不能**用"uninstall.exe 是否存在"判断 MSI 项。
3. `UninstallString` 含 `Package Cache` → **保留**。VC++ / .NET 运行时 / VS 引导程序都注册在这里，
   只是 `C:\ProgramData\Package Cache\{GUID}\*.exe` 被磁盘清理删了；用 `dotnet --list-runtimes`、
   `Get-ChildItem C:\Program Files\dotnet\shared` 交叉验证确实还装着。
4. `InstallLocation` 非空且存在 → 保留。
5. `InstallLocation` 非空但不存在，且 `UninstallString` 在
   `C:\Program Files (x86)\InstallShield Installation Information\` 下 → **残留**
   （Xftp/Xshell 这类 InstallShield 安装：卸载器是通用安装记录，程序目录才是真身）。
6. `UninstallString` 为空 → 保留（信息不足，不判）。
7. 从 `UninstallString` 提取可执行路径，按优先级依次试：
   1) 首个引号内内容；2) 截到第一个 `.exe`（大小写不敏感）为止的子串；3) 才按空格取首段。
   任一路径存在 → 保留。
8. 仍不存在：取 exe 的父目录、再上一级目录，只要有一个存在且**非空** → 保留
   （版本号子目录变了：`MI\AIoT\MiShare\2.5.5.643`、`Timi Personal Computing\GamingBox\1.5.0.882`、
   `WPS Office\12.1.0.29690`）。
9. 以上都不满足 → 残留。

## 常见误报（本次 40 条候选里只有 14 条是真残留）

| 误报类型 | 典型例子 | 根因 | 正确做法 |
|---|---|---|---|
| 未加引号的含空格路径 | `C:\Program Files\bilibili\卸载哔哩哔哩.exe`、火绒、小米系 | `-split " "` 取首段得到 `C:\Program` | 先整串 Test-Path，再按 `.exe` 截断，最后才按空格切 |
| 路径含 `[ ]` | `D:\程序\[Saier]SAI Ver.2` | `Test-Path` 默认支持通配符，`[Saier]` 被当字符类 | 一律 `-LiteralPath` |
| Package Cache 类 | VC++ 2013/2012/v14、Windows Desktop Runtime 6/7/8、.NET SDK | 安装缓存包被清理，产品仍在 | 规则 3 直接保留 |
| 版本号子目录变了 | MIUI+、小米游戏盒子、MiService、WPS | 主目录在，只是版本目录名不同 | 规则 8 看父/祖父目录 |
| 卸载器名不叫 Uninstall.exe | QQ（QQNT）、Steam（steam.exe）、VBCABLE（安装包自身） | 安装目录在 | 规则 8 判父目录非空 |
| 目录存在但已空 | `WeGame\apps\Val`、`WeGameApps\rail_apps` | 游戏已删只剩空壳 | 把"空目录"当不存在 |
| InstallShield 通用卸载器 | Xftp 6 / Xshell 6 | setup.exe 是安装记录不是程序 | 规则 5 单独处理 |

`Test-Path -LiteralPath` 遇到含 `"` 的整串参数会抛"路径中具有非法字符"，必须用 try/catch 包起来。

## 执行流程

1. **dry-run**：脚本输出 `KEEP-MSI / KEEP-PKGCACHE / KEEP-LOC / KEEP-EXE / KEEP-PARENT / STALE-INSTALLSHIELD / STALE` 标签表 → 人工逐条核对，把误报剔除。
2. **提权删除**：`Remove-Item -LiteralPath <PSPath> -Recurse -Force`，HKLM 需 UAC 一次；HKCU 同批顺带删。
3. **复扫**：要求 `STALE_COUNT=0`，并抽查关键软件卸载项仍在（7-Zip、Git、VS Code、NVM、Node.js、Steam、Terraria、WPS 等）。
4. **清理文件残留**：`InstallShield Installation Information\{GUID}` 子目录（对应程序已删）需另一轮提权删除；删前统计父目录剩余项，`=0` 才删父目录。
5. 日志路径写死用户 TEMP 的绝对路径（提权后 `$env:TEMP` 是 `C:\WINDOWS\TEMP`）。

## 可复用脚本

`scripts/audit-uninstall-entries.ps1`：带 `-Apply` 开关；不带则只出报告。
调用：`powershell -NoProfile -ExecutionPolicy Bypass -File <脚本> [-Apply] [-LogPath <路径>]`

## 本次实测（2026-11-23）

- 保留 95 项，删除 14 项：Xftp 6、Xshell 6、AutoHotkey、Office 2010、Navicat 15、Cocos Dashboard、UU加速器、WeGame（旧路径 WeGameFormal）、小黑课堂题库、修仙模拟器、无畏契约助手、Claude Code、Hearthstone Deck Tracker、UC浏览器
- 另删 Xftp/Xshell 的 InstallShield 安装信息目录各约 4.9MB
- 结论：删除只影响"应用"列表，不动任何已安装软件；重装这些软件时卸载项会自动写回