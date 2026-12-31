---
name: windows-dev-env-toolchain-migration
description: >-
  Windows 开发机上卸载/重装开发工具链（Node+nvm、Python
  等）、环境变量体检修复、注册表卸载项残留清理的标准流程：先侦察再动手、注册表备份、UAC 提权静默卸载/安装、用户与系统 PATH 精准清洗、PATH
  逐项存在性/重复/相对路径/失效变量排查、删缓存与全局包、用新进程重建 PATH 做验证闭环；卸载项残留审计覆盖 MSI
  ProductState、Package Cache、InstallShield 等七类误报甄别与 dry-run→提权删除→复扫。含 CLI
  输出捕获技巧（Start-Process 重定向避免 PowerShell NativeCommandError）、Test-Path 通配符与含空格
  UninstallString 解析陷阱、提权脚本纯 ASCII 化与 git-bash 路径改写坑清单（.codeartsdoer 会拒绝 cmd /c
  调用）。
---

# Windows 开发环境工具链迁移

## 何时使用

- 用户要求"卸载 X、装 Y"、"清理残留环境变量"、"版本管理器命令找不到"
- 需要改动用户/系统 PATH、HKCU/HKLM 环境变量、Program Files 下的程序目录
- 需要卸载 MSI / Inno Setup 安装的程序，或用安装包静默安装
- 怀疑"装了但命令不可用"（安装存在但 PATH 未配置的半残状态）
- 用户要求"检查环境变量有没有无效项/失效项/别的问题""顺便帮我修一下"

## 第 0 步 侦察（全部只读，不动任何东西）

一次性并行收集，避免边改边猜：

```powershell
where node; node -v; where npm; npm -v; where nvm; nvm version
[Environment]::GetEnvironmentVariable("Path","User")
[Environment]::GetEnvironmentVariable("Path","Machine")
Get-ItemProperty "HKCU:\Environment" | Select-Object * -ExcludeProperty PS*
Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment" | Select-Object * -ExcludeProperty PS*
Get-ItemProperty HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*,
                 HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*,
                 HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\* |
  Where-Object {$_.DisplayName -match "Node|nvm|npm"} |
  Select-Object DisplayName,DisplayVersion,InstallLocation,UninstallString
Test-Path <各候选目录>            # 程序目录、全局包目录、缓存目录
(Get-Item <symlink> -Force).Target  # 符号链接/目录联接指向
Get-Process <name> | ...           # 是否有运行中进程占用文件
(Get-Item $installer).VersionInfo   # 安装包真实厂商/版本，确认是哪家的 nvm
```

判断要点：
- 注册表卸载项存在 ≠ 命令可用，必须同时核对 PATH 条目
- 注册表环境变量存在但 `[Environment]::GetEnvironmentVariable(...,"User")` 读不到时，先怀疑是被卸载器清理过
- 安装包 `VersionInfo` 能确认产品：`Author Software Inc.` = nvm-windows

## 第 1 步 备份（改动前）

```powershell
reg export "HKCU\Environment" "$env:TEMP\hkcu-env-backup-<标签>.reg" /y
reg export "HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Environment" "$env:TEMP\hklm-env-backup-<标签>.reg" /y
```

HKLM 导出只需读权限，不需要提权。同时在回复里向用户列出现状（哪些目录、多少 MB、哪些 PATH 项），因为改 PATH 后无法凭代码回滚完整清单。

## 第 2 步 卸载（UAC 提权 + 静默）

当前 shell 通常不是管理员，用 `Start-Process -Verb RunAs -Wait` 触发 UAC；**执行前明确告知用户会弹 UAC、需要点"是"**。

```powershell
# MSI
Start-Process -FilePath "msiexec.exe" -ArgumentList @("/x","{GUID}","/qn","/norestart") -Verb RunAs -Wait
# Inno Setup（unins000.exe）
Start-Process -FilePath "<dir>\unins000.exe" -ArgumentList @("/VERYSILENT","/SUPPRESSMSGBOXES","/NORESTART") -Verb RunAs -Wait
```

卸载后必须回读验证：注册表卸载键消失、程序目录消失。MSI 版 Node 卸载会**自动移除**系统 PATH 里的 `C:\Program Files\nodejs\`，不必再手动改系统 PATH——先验证再决定要不要提权改 HKLM。

卸载版本管理器前，先把它的 `installs\<version>` 目录复制到用户 Downloads 作离线后备（单版本约 250MB），防止新版本下载失败后完全没 Node 可用。

## 第 3 步 清洗残留

按"目录 → 变量 → PATH"顺序：

1. 目录：全局包目录（`AppData\Roaming\npm`）、缓存（`AppData\Local\npm-cache` 等）、卸载器未删的分支目录。删除用 `deleteFile` 工具；超过 100MB / 5000 文件的大目录会提示不备份（不可恢复），删除前在回复里说清体积。
2. 变量：`[Environment]::SetEnvironmentVariable("<NAME>",$null,"User")`（User 级不需要提权）。
3. PATH 精准改写：拆 `-split ";"` → `Where-Object { $_ -ne "" -and (<要删的项> -ne ...) }` → `-join ";"` 写回，顺带去空项。**不要整串重写或去重排序**，只删目标项，避免破坏其它工具的路径顺序。

```powershell
$p=[Environment]::GetEnvironmentVariable("Path","User")
$items = $p -split ";" | Where-Object { $_ -ne "" -and ($_.TrimEnd("\") -ne "<要删的路径>") }
[Environment]::SetEnvironmentVariable("Path", ($items -join ";"), "User")
```

MSI 卸载已带走系统 PATH 项时，跳过 HKLM 改写（少一次 UAC）。

## 第 4 步 安装

Inno Setup 安装包静默参数：`/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /NOICONS`，同样 `-Verb RunAs -Wait`。用安装包默认安装路径（与厂商默认一致，避免自造路径后再改 PATH）。

安装完立即回读环境变量与 PATH，确认安装器自己把目录加进去了；若 `NVM_SYMLINK` 之类变量为空，先查该版本是否已改用别的目录（见 references），不要急着手补变量。

## 第 5 步 验证（新进程，必须重建 PATH）

当前进程的 PATH 是旧的，验证要用注册表值重建：

```powershell
$env:Path = [Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [Environment]::GetEnvironmentVariable("Path","User")
```

依次验证：版本管理器列表/默认版本 → 运行时版本 → 包管理器版本 → 实际解析路径 `(Get-Command node).Source` → 链接目标 → 包管理器 registry/prefix/cache → 真实连通性（如 `npm ping`）。

最后告知用户：**已打开的终端、IDE、Agent 进程仍是旧 PATH，需重启才能生效**；全局包已按选择清理，需要时重装。

## 第 6 步（可选）环境变量体检与全量修复

用户只说"看看环境变量有没有问题/帮我修"、不涉及装卸软件时走这条。

```powershell
# PATH 逐项存在性（Machine、User 各一次）
$u=[Environment]::GetEnvironmentVariable("Path","User"); $i=0
$u -split ";" | ForEach-Object { $i++; $e = if($_ -eq ""){"<EMPTY>"} elseif(Test-Path $_){"OK"}else{"MISSING"}; "{0,2} {1,-8} {2}" -f $i,$e,$_ }

# 变量值指向是否存在
(Get-ItemProperty "HKCU:\Environment").PSObject.Properties | ForEach-Object { if($_.Name -ne "Path"){ "{0} = [{1}]" -f $_.Name,$_.Value } }
```

判读要点：
- 单字母值（如 `D`）＝ 原路径被分号拆坏（`D;\Program Files\...`），要和下一项拼回绝对路径
- 以 `\` 开头＝ 依赖当前盘符的相对路径，`where` 能命中只是"当前目录恰在该盘"的假阳性
- 同目录带/不带尾 `\` 各一份＝ 重复项，用 `TrimEnd("\")` 归一化后去重
- PATH 缺失项先分清"软件已卸载"还是"软件换位置"：`Get-Command <cmd>` + 候选目录 `Test-Path` 找真路径，能找到就改绝对路径，找不到才删
- 变量类：失效的 `JAVA_HOME` 用 `java -version` 反查真实 JDK 根再对齐；名字含空格或值带尾分号的变量（IDE 手写遗留）、指向已消失的 `*_VM_OPTIONS` 一律删；第三方宏/脚本变量保留不碰
- 机器级 `TEMP=C:\WINDOWS\TEMP`、`USERNAME=SYSTEM` 只报告不动（进程内会被覆盖）

修复顺序与脚本要点、提权脚本模板、验证清单、实测坑（MSYS 把 `D:\` 改成 `D:/`、无 BOM UTF-8 中文乱码）见 `references/windows-env-var-audit-and-repair.md`。

**让 npm 本地安装的 CLI 全局可用**（安装目录只有 `package.json` + `node_modules`，没有全局 prefix）：命令入口是 `<安装目录>\node_modules\.bin\<cmd>.cmd|ps1`，把该 `.bin` 目录追加到**用户 PATH 末尾**即可（无需 UAC）。加之前先 `Get-Command <cmd> -All` 确认没有同名冲突；该目录会一并暴露依赖里的其它 shim（acorn、semver、yaml 等），一般可接受，需要严格隔离时另建只含目标 wrapper 的 bin 目录。验证用重建 PATH 后的 `Get-Command <cmd>` + `<cmd> --version` + `<cmd> <子命令> --help`。

## 第 7 步（可选）注册表卸载项残留审计

用户说"把卸载项也清理了""应用列表里还躺着卸载掉的东西"时走这条。

- 三个扫描根：`HKLM`、`HKLM\WOW6432Node`、`HKCU` 下的 `...\CurrentVersion\Uninstall`
- 判定顺序：`SystemComponent=1` 跳过 → MSI 用 `WindowsInstaller.Installer.ProductState()`（5=已安装）→ `UninstallString` 含 `Package Cache` 一律保留 → `InstallLocation` 存在则保留 → InstallShield 卸载器 + `InstallLocation` 不存在判残留 → 从 `UninstallString` 分级提取路径 Test-Path → 父/祖父目录存在且非空则保留（版本子目录变了）→ 否则残留
- 首轮扫描误报率很高（实测 40 条候选只有 14 条真残留）：无引号含空格路径、`[ ]` 通配、Package Cache、版本目录、空壳目录都要人工二次核验
- dry-run 出标签表 → 人工核对 → `-Apply` 提权删除 → 复扫 `STALE_COUNT=0` 并抽查关键软件（7-Zip/Git/VS Code/NVM/Steam 等）仍在
- 删除只改"应用"列表，不动已安装软件；对应 `InstallShield Installation Information\{GUID}` 残留目录需另删（删前看父目录剩余项）
- 脚本与完整规则表：`references/windows-uninstall-entry-residue-audit.md`、`scripts/audit-uninstall-entries.ps1`

## 工具执行技巧

- 捕获带 stderr 进度刷屏的 CLI 输出：`Start-Process -FilePath <exe> -ArgumentList <args> -NoNewWindow -Wait -RedirectStandardOutput $o -RedirectStandardError $e`，再 `Get-Content`。直接 `& $exe ... 2>&1` 在 PowerShell 里会把 stderr 包装成 `NativeCommandError` 噪音，掩盖真正的失败原因。
- 查 CLI 的 help/子命令能力：`Start-Process <exe> -ArgumentList "help"` 或 `"<cmd>","--help"`，输出重定向到 `$env:TEMP\*.txt`。若该 CLI 自身报 `unexpected argument help`，说明它是新版子命令式 CLI（如 nvm 2.x），改用 `<cmd> --help` 逐层探。
- 从二进制提取配置项名：`[Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($exe))` 后用正则匹配 `NVM_[A-Z_]+` / `*mirror*`，比猜环境变量名可靠。
- 排查下载慢/超时：用 `curl.exe -s -L -o NUL -w "%{http_code} %{time_total} %{url_effective}"` 看是否 302 重定向、跟随后的耗时、是否被系统 HTTP 代理影响；`(Get-Item ...)` 不可用时用 `Test-NetConnection -Port` 探代理端口。
- 浏览器/系统代理可能让 CLI 的短超时失败而 PowerShell/curl 成功，判断"源是否可达"要同时测"最快的那条路"，而不只看"能不能通"。
- **git-bash 会改写传入 PowerShell 的 Windows 路径**：`powershell -Command '... "D:\Program Files\x\y" ...'` 写进注册表可能变成 `D:/Program Files/x/y`（含空格路径更常见）。写前用 `$bs=[char]92` 拼接，或写完 `Get-ItemProperty` 回读并 `.Replace("/",[string][char]92)` 修正。
- **提权脚本要保持纯 ASCII**：PowerShell 5.1 读无 BOM UTF-8 中文会乱码，中文路径改用 `-like "*xft*"` 通配匹配，或用 `[string][char]0x7A0B + [string][char]0x5E8F` 构造；脚本写到用户 TEMP 的绝对路径（提权后 `$env:TEMP` 变成 `C:\WINDOWS\TEMP`），结果 `Out-File` 到固定日志路径供父进程读回。
- **Test-Path 默认支持通配符**：`[Saier]`、`[x]` 这类目录名会被当成字符类，存在也判为不存在。路径存在性判断一律用 `-LiteralPath`；遇到含 `"` 的整串参数（如带参数的 UninstallString）会抛"路径中具有非法字符"，要 try/catch 包一层。
- **UninstallString 解析要分级**：先整串 Test-Path → 再按第一个 `.exe` 截断 → 最后才按空格取首段。直接对未加引号的含空格路径 `-split " "` 会得到 `C:\Program`，造成大面积误判。
- 本环境不允许通过 `cmd /c` 调用外部程序（会以"命令格式错误"拒绝），一律改用 PowerShell 的 `Start-Process` 或直接 `&`。

## 常见陷阱

- **半残安装**：程序装了、卸载键在，但 PATH 没配 → 命令找不到。不要直接"重装"，先判断是缺 PATH 还是真损坏；缺 PATH 修 PATH，配置不一致就卸载重装。
- **卸载 Node 不能只看目录**：MSI 卸载器会清理自己的 PATH 项；绿色版不会，必须手动清 PATH。
- **杀进程**：卸载前查是否有进程占用目标目录（Home/IDE 可能常驻），本项目禁止通配符杀进程（见 AGENTS.md 进程管理规则），只按精确 PID/窗口标题处理。
- **不要相信"退出码 0"**：msiexec/unins 静默卸载后必须回读注册表键与目录。
- **PATH 改写后立即生效范围**：注册表已改但已开进程不知情，验证必须重建 PATH，交付时必须提醒重启。

## 参考

- `references/windows-node-nvm-migration.md` — nvm-windows 2.0.1 实测（PATH 模型、镜像 3s 预算超时、Node 版本安装与验证命令）
- `references/windows-env-var-audit-and-repair.md` — 环境变量体检与修复：PATH 逐项/重复/相对路径/失效变量判读表、保序重建脚本、系统级提权脚本模板、验证清单与 MSYS 路径改写等实测坑
- `references/windows-uninstall-entry-residue-audit.md` — 注册表卸载项残留判定规则（MSI ProductState / Package Cache / InstallShield / 父目录版本差异）、七类误报表、dry-run→提权删除→复扫流程
- `scripts/audit-uninstall-entries.ps1` — 卸载项审计/清理脚本：默认只出报告，`-Apply` 删除 STALE 项，`-LogPath` 指定 UTF-8 日志
