---
id: 2026-11-23-windows-msi-node-to-nvm-migration-checklist
title: Windows 从 MSI 直装 Node 迁移到 nvm-windows 的侦察、备份、清理与三步验证清单
category: build-env
nature: methodology
created_at: 2026-11-23T22:43:39
updated_at: 2026-11-23T22:43:39
tags: [nvm-windows, nodejs-migration, PATH-cleanup, registry-backup, windows-toolchain]
keywords: [uninstall MSI Node.js, nvm-windows migration, NVM_HOME NVM_SYMLINK PATH, nvm command not found, msiexec uninstall GUID, unins000 VERYSILENT, Roaming npm cleanup, npm-cache cleanup, stale env vars, new process PATH verification]
problem_patterns: [nvm-installed-but-command-not-found, msi-node-conflicts-with-nvm-symlink, environment-migration-without-full-cleanup]
source_sessions: [ses_df729d5cfffeA6ZziQNN74IgQ7]
project: card
severity: medium
quality_score: 88
hit_count: 1
last_hit_at: 2026-11-23T23:25:00
low_quality_hit_count: 0
tier: S
related_experiences: [2026-11-23-nvm-windows-mirror-config-manifest-timeout, 2026-11-23-powershell-nativecommanderror-not-failure-signal]
---

# Windows 从 MSI 直装 Node 迁移到 nvm-windows 的侦察、备份、清理与三步验证清单

## Scenario

Windows 开发机上 Node 原本由官方 MSI 直装（`C:\Program Files\nodejs` 写入系统 PATH），后来装了 nvm-windows 但"半残"：目录存在、`NVM_HOME` 也已设置，但 `nvm` 命令不可用。用户要求彻底清理残留后改用 nvm 管理 Node 版本。

这类任务的风险点不在"装 nvm"这个动作本身，而在于：多套 Node 来源并存、PATH 逐层残留、旧全局包与缓存分散在多个目录，且卸载/安装都会弹 UAC。目标是**迁移后只保留一条 node 解析路径**。

## Key Signals

- `where node` / `where npm` 指向 `C:\Program Files\nodejs\node.exe`（MSI 直装），而 `nvm version` → `nvm: command not found`。
- `nvm` 安装目录存在（如 `%LOCALAPPDATA%\Author Software\nvm`）且含 `nvm.exe`、`unins000.exe`，说明是安装过但配置不完整。
- 环境变量查询出现"用户已设、PATH 无条目"的半残组合：
  ```
  NVM_HOME  (user)   = C:\Users\<u>\AppData\Local\Author Software\nvm
  NVM_SYMLINK (user) = <空>
  # 但 PATH 中既无 nvm 目录也无 .nodejs 目录
  ```
- 残留清单通常同时存在：`%APPDATA%\npm`（全局包，可能含 @tarojs/pnpm）、`%LOCALAPPDATA%\npm-cache`（可达数百 MB）、`%LOCALAPPDATA%\Corepack`、`.npmrc`。
- 卸载 Node 后 `C:\Program Files\nodejs` 与卸载注册表键同时消失，**系统 PATH 中的 nodejs 条目会被 MSI 自行移除**（不必手改，但要验证）。

## Essence

三个机制决定了迁移必须按顺序做：

1. **nvm-windows 的可见性需要两条 PATH 条目**：`NVM_HOME`（`nvm.exe` 所在目录）与 `NVM_HOME\.nodejs`（node 版本符号链接目录）。只设 `NVM_HOME` 系统变量而不把这两个目录写进 PATH，就得到"已安装但命令找不到"的半残状态。
2. **MSI 直装的 nodejs 目录在系统 PATH 中优先级更高**，会与 nvm 的 symlink 争抢 `node` 解析；因此必须**先卸载 MSI 版 Node**，再启用 nvm，否则即使 nvm 可用，`node -v` 仍指向 MSI 版本。
3. **MSI 卸载只清理自己写入的东西**（目录、卸载键、系统 PATH 条目）；用户级全局包、npm 缓存、旧 `.npmrc`、遗留 `NVM_*` 变量不会被带走，需要单独清扫。

因此可靠的顺序是：**全量侦察 → 备份环境变量注册表 → 卸载 MSI Node → 卸载旧 nvm → 清理用户级残留 → 重装 nvm → 装 Node 并设默认 → 新进程验证**。每一步都做"目录 / 注册表键 / PATH 条目"三处一致性检查，避免重复处理。

## Approach

1. **全量侦察（一次批量查完，避免来回多轮）**
   ```
   where node & where npm & node -v & npm -v
   nvm version
   Get-ChildItem Env: | Where-Object { $_.Name -match 'NVM|NODE|npm' }   # 用户级
   [Environment]::GetEnvironmentVariable('Path','Machine')               # 系统 PATH
   Get-ItemProperty HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*, `
                    HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\* |
       Where-Object { $_.DisplayName -match 'Node|nvm' } |
       Select-Object DisplayName, DisplayVersion, InstallLocation, UninstallString
   Test-Path C:\Program Files\nodejs; Test-Path "$env:APPDATA\npm"; Test-Path "$env:LOCALAPPDATA\npm-cache"
   ```
   记录：Node 版本与安装方式（MSI）、nvm 现有目录、卸载 GUID、残留目录及体积、PATH 中的 node/nvm 条目。
2. **确认是否有 node 进程在跑**（卸载前先确认无占用）：`Get-Process node`；有则先确认来源，避免误杀他人服务。
3. **备份环境变量注册表**（不可逆操作前的唯一退路）：
   ```
   reg export HKCU\Environment "%TEMP%\hkcu-env-backup-nvm-migration.reg" /y
   reg export "HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Environment" "%TEMP%\hklm-env-backup-nvm-migration.reg" /y
   ```
   顺带把待删的 nvm installs 缓存（已装 Node 版本）复制到 `%USERPROFILE%\Downloads\nvm-node-cache` 作离线后备。
4. **卸载 MSI 版 Node**（GUID 从 `UninstallString` 的 `MsiExec.exe /I{...}` 里取）：
   ```
   msiexec /x {GUID} /qn        # 静默；需 UAC 提权
   ```
   验证：`Test-Path C:\Program Files\nodejs` 为 False、卸载键消失、系统 PATH 无 `C:\Program Files\nodejs` 条目。
5. **卸载旧 nvm**（Inno Setup 安装包）：
   ```
   & "$env:LOCALAPPDATA\Author Software\nvm\unins000.exe" /VERYSILENT /SUPPRESSMSGBOXES /NORESTART
   ```
   验证：安装目录与卸载键均消失。
6. **清理用户级残留**（先列体积再删，删除前确认可重建）：
   - `%APPDATA%\npm`（全局包目录）
   - `%LOCALAPPDATA%\npm-cache`
   - `%LOCALAPPDATA%\Corepack`
   - `%USERPROFILE%\.npmrc`
   - 从用户 PATH 中移除指向 `%APPDATA%\npm` 的条目；移除遗留的 `NVM_HOME` / `NVM_SYMLINK` / `NODE_PATH`
7. **安装 nvm**：`& "<下载目录>\nvm-2.0.1-x64-setup.exe" /S`（UAC）。验证三件事：
   ```
   nvm version                                  # v2.0.1
   [Environment]::GetEnvironmentVariable('NVM_HOME','User')   # 已设
   # PATH（用户级）含 ...\nvm 与 ...\nvm\.nodejs 两个条目
   ```
8. **安装 Node 并设默认**：`nvm install <version>`（镜像配置见相关经验），安装后 `nvm list` 应显示 `* <version> (default)`。
9. **三步验证（缺一不可）**：
   ```
   nvm list ; nvm default
   node -v ; npm -v ; where node      # 应指向 ...\nvm\.nodejs\node.exe
   npm ping --registry=<mirror>       # 业务级连通性
   npm config get prefix              # 应为 nvm\installs\<version>，不再污染 Roaming\npm
   ```
10. **在新进程里复验**：已打开的终端 / IDE / Agent 进程持有旧的 PATH 快照，必须重启后才能读到新配置；不要用旧会话里的失败结果判定迁移失败。

## Faster Next Time

- **先判断"是否真的需要重装"**：如果 nvm 目录与 `nvm.exe` 都在、只是 PATH 缺 `NVM_HOME\.nodejs`，补齐 PATH 即可；只有配置混乱 + 用户要求彻底清理时才走全流程。
- **一次性查清四件事再动手**：安装方式（MSI/exe/zip）、卸载 GUID、残留目录清单及体积、PATH 中所有 node/nvm 条目。分多轮试探是这类任务最慢的部分。
- **备份先行**：`reg export HKCU\Environment` 一条命令就够，成本极低；删了 470MB 缓存目录后无法回滚，先复制 nvm installs 作离线后备。
- **每步以三元组验证**："目录是否存在 + 注册表卸载键是否存在 + PATH 条目是否存在"，三者不一致就是残留，先查清再继续。
- **警告信号**：`nvm: command not found` 但目录存在 → 直接查 `NVM_HOME\.nodejs` 是否在 PATH，不要重装。
- **UAC 需提前告知用户**：卸载/安装会连续弹 2~3 次提权窗口，先说明次数避免用户以为卡死。

## Applicability Boundaries

- **适用**：Windows 上把 MSI/exe 直装的 Node 迁到 nvm-windows（2.x），或修复"nvm 半残安装"。
- **适用**：任何需要同时清理"程序目录 + 用户级缓存 + 全局包 + 环境变量 + PATH 条目"的 Windows 工具链迁移。
- **不适用**：Linux/macOS（nvm-sh + `.nvmrc`，无注册表、PATH 入口不同）。
- **不适用**：通过 scoop/winget/volta/fnm 管理的 Node —— 卸载与 PATH 模型不同，需按其包管理器命令处理。
- **前提**：具备管理员权限；卸载前确认无正在运行的 node 进程依赖（尤其被 IDE/构建服务占用时）。

## Evidence or Examples

2026-11-23 本机（Windows）实测迁移：

```
# 侦察发现
C:\Program Files\nodejs\node.exe  → v24.18.0（MSI）
nvm: command not found
NVM_HOME(user) = C:\Users\zjm\AppData\Local\Author Software\nvm   # 已设但 PATH 无条目
未安装项：NVM_SYMLINK(user/machine) = 空
残留：%APPDATA%\npm 147.5MB(11958 files)、%LOCALAPPDATA%\npm-cache 469.7MB(41749 files)
卸载键：Node.js 24.18.0 → MsiExec.exe /I{6178C0C7-...}；NVM for Windows 2.0.1 → unins000.exe
```

```
msiexec /x {6178C0C7-...} /qn   → 注册表键消失、nodejs 目录消失、系统 PATH 条目随之移除
unins000.exe /VERYSILENT        → nvm 目录与卸载键消失
删除 %APPDATA%\npm 与 %LOCALAPPDATA%\npm-cache
nvm-2.0.1-x64-setup.exe /S      → NVM_HOME 已设，PATH 含 ...\nvm 与 ...\nvm\.nodejs
nvm install 24.22.3             → Installed 1 version: 24.22.3 / Completed in 40s
```

最终验证：

```
nvm list     → * 24.22.3 (default)
node -v      → v24.22.3 ; npm -v → 11.19.1 ; npx → 11.19.1
where node   → ...\nvm\.nodejs\node.exe
npm config get prefix → ...\nvm\installs\v24.22.3
npm ping     → PONG (928ms)
```

备份产物：`%TEMP%\hkcu-env-backup-nvm-migration.reg`、`hklm-env-backup-nvm-migration.reg`；v24.18 离线副本在 `%USERPROFILE%\Downloads\nvm-node-cache`（248MB）。