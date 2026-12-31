# nvm-windows 2.0.1 实测笔记（Node 工具链迁移）

2026-11-23 在一台 Windows 开发机上完成：卸载 MSI 版 Node 24.18.0 + 卸载半残 nvm 2.0.1 → 清理 PATH/全局包/缓存 → 重装 nvm 2.0.1 → 安装 Node 24.22.3。以下为实测事实。

## 2.0.1 的安装布局与 PATH 模型

| 项 | 值 |
|---|---|
| 安装器 | Inno Setup（有 `unins000.exe`），静默参数 `/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /NOICONS` |
| 默认安装目录 | `%LOCALAPPDATA%\Author Software\nvm` |
| 环境变量 | `NVM_HOME`（User 级）= 上述目录；`NVM_SYMLINK` 可以为空 |
| PATH | 安装器自动把 `NVM_HOME` 与 `NVM_HOME\.nodejs` 加进 **用户** PATH |
| `.nodejs` | 目录链接，指向 `NVM_HOME\.shim`；`node`/`npm` 解析到 `NVM_HOME\.nodejs\*` |
| 配置存储 | `nvm config`（不依赖 `settings.txt`；本机旧版残留的 settings.txt 为空也不影响） |

1.x 的"`NVM_HOME` 与 `NVM_SYMLINK` 都必须进 PATH"经验不适用于 2.x——2.0.1 靠 `NVM_HOME\.nodejs`。排查"nvm 命令找不到"时看 `NVM_HOME` 与 `NVM_HOME\.nodejs` 是否都在用户 PATH。

## 命令面（2.0.1 是子命令式 CLI，兼容 1.x 常用子集）

```powershell
nvm version            # v2.0.1
nvm list / ls          # "* 24.22.3 (default)"
nvm default            # 当前默认版本
nvm install <ver>      # 如 nvm install 24.22.3
nvm use <ver>
nvm config list        # 全部配置项
nvm config get node_mirror
nvm config set node_mirror=<url> npm_mirror=<url>
nvm doctor             # 检查目录布局、ACL、信任缓存
```

`nvm help` 会返回 `error: unexpected argument help`，要按 `<command> --help` 逐层探。

## 镜像与 3 秒预算（本机关键坑）

- 2.0.1 **不读** `NVM_NODEJS_ORG_MIRROR` 环境变量，设了仍回退 `https://nodejs.org/dist`。
- 拉 version manifest 时每个镜像只有 **3 秒** 预算（`failed to fetch version manifests from any server (budget 3s)`）。
- 实测 `https://nodejs.org/dist/index.tab` 约 2.7s；系统 HTTP 代理（如 `127.0.0.1:26561`）会让它直接超时。
- `https://npmmirror.com/mirrors/node` 会 302 到 CDN，跟随约 1.5s，仍可能踩线。
- 可用配置（实测 40 秒装完 24.22.3）：

```powershell
nvm config set node_mirror=https://cdn.npmmirror.com/binaries/node npm_mirror=https://registry.npmmirror.com
```

要点：`node_mirror` 指向**无重定向**的 CDN 根，而不是会 302 的镜像根。

## npm 行为

- `npm_mirror` 会落进该 Node 版本的 npm 配置：`npm config get registry` = `https://registry.npmmirror.com`。
- `npm config get prefix` = `NVM_HOME\installs\v<ver>`，不再使用 `%APPDATA%\npm`；**全局包按 Node 版本隔离**，切换版本后需重新安装。
- 缓存仍在 `%LOCALAPPDATA%\npm-cache`（删除后首次 npm 命令会自动重建）。
- 全局包会提示 npm 新版本（如 12.x），非必须升级。

## 完整验证序列（新进程重建 PATH 后）

```powershell
$env:Path = [Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [Environment]::GetEnvironmentVariable("Path","User")
nvm list; nvm default
node -v; npm -v; npx --version
(Get-Command node).Source          # 应指向 ...\nvm\.nodejs\node.exe
(Get-Item "$env:LOCALAPPDATA\Author Software\nvm\.nodejs" -Force).Target   # 应指向 .shim
npm config get registry; npm config get prefix; npm config get cache
npm ping --registry=https://registry.npmmirror.com
```

## 迁移前后清理清单

- `C:\Program Files\nodejs` + 系统 PATH 的 `C:\Program Files\nodejs\`：MSI 卸载自动处理，回读确认即可。
- 用户 PATH 的 `%APPDATA%\npm`、`%APPDATA%\npm` 目录（全局包 shim）、`%LOCALAPPDATA%\npm-cache`。
- `HKCU\Environment` 的旧 `NVM_HOME`/`NVM_SYMLINK`：nvm 卸载器会清掉自己写的那份，但仍要回读确认。
- 旧版本管理器目录（卸载后若仍存在，父目录 `Author Software` 空壳一并删）。
- 卸载前把 `NVM_HOME\installs\v<ver>` 复制到 `Downloads\nvm-node-cache\v<ver>` 作离线后备（单版本约 248MB），新版本下载失败时可直接回填 installs。