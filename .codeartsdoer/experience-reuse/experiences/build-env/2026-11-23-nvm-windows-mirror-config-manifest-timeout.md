---
id: 2026-11-23-nvm-windows-mirror-config-manifest-timeout
title: nvm-windows 的镜像只能通过 config set 配置，且镜像地址若发生 302 重定向会触发版本清单抓取超时
category: build-env
nature: pitfall
created_at: 2026-11-23T22:43:39
updated_at: 2026-11-23T22:43:39
tags: [nvm-windows, node-mirror, npm-mirror, china-network, cli-config]
keywords: [nvm install failed, failed to fetch version manifests, budget 3s, NVM_NODEJS_ORG_MIRROR, nvm config set node_mirror, cdn.npmmirror.com, npmmirror 302 redirect, node_mirror configuration, nvm-windows 2.0.1]
problem_patterns: [nvm-install-manifest-timeout, mirror-env-var-ignored, mirror-redirect-breaks-fetch]
source_sessions: [ses_df729d5cfffeA6ZziQNN74IgQ7]
project: card
severity: high
quality_score: 92
hit_count: 1
last_hit_at: 2026-11-23T23:25:00
low_quality_hit_count: 0
tier: S
related_experiences: [2026-11-23-windows-msi-node-to-nvm-migration-checklist, 2026-11-23-powershell-nativecommanderror-not-failure-signal]
---

# nvm-windows 的镜像只能通过 config set 配置，且镜像地址若发生 302 重定向会触发版本清单抓取超时

## Scenario

在 Windows 上用 nvm-windows（2.x）安装 Node 版本，出现：

```
FAILED v24.22.3: failed to fetch version manifests from any server (budget 3s):
Get "https://nodejs.org/dist/index.tab": context deadline exceeded
1 version(s) failed to install
```

而直接用 curl 访问 nodejs.org / npmmirror 均返回 200，说明网络本身通畅。此时本能地会去设 `NVM_NODEJS_ORG_MIRROR` 环境变量，但设了也不生效。

## Key Signals

- **错误文案里的关键信息**：`failed to fetch version manifests from any server (budget 3s)` —— 这是**固定 3 秒预算**，不是网络超时的偶发失败；两个源都在预算内取不到就会连续失败。
- **`nvm config list` 显示 `node_mirror : https://nodejs.org/dist`**，即官方源：说明用户设置的环境变量没有被配置层采纳。
- **curl 测试出现 302**：
  ```
  HTTP/1.1 302 Moved Temporarily
  Location: https://cdn.npmmirror.com/binaries/node/index.tab
  ```
  带 `-L` 跟随后是 `200 time=1.58s`，不跟随则拿到 302，nvm 的抓取逻辑把它当失败/超时。
- **旁证**：`nvm --help` 里没有 `node_mirror` 之类参数，但存在 `nvm config`（含 `set`），说明配置走的是持久化配置文件而非环境变量。

## Essence

两个独立约束叠加导致失败：

1. **配置入口不同**：nvm-windows 2.x 的镜像由 `nvm config set node_mirror=... npm_mirror=...` 写入自身配置，**不读**从 nvm-sh（Linux/macOS）沿用过来的 `NVM_NODEJS_ORG_MIRROR` 环境变量。照着 Linux 经验设环境变量属于无效操作——看起来"设了镜像"，实际 `nvm config list` 仍是官方源。
2. **抓取有硬预算 + 不跟随重定向**：版本清单（`index.tab` / `index.json`）抓取每个源只有约 3 秒预算；常见国内镜像 `https://npmmirror.com/mirrors/node` 会 302 跳转到 `https://cdn.npmmirror.com/binaries/node`，跳转 + 抓取超出预算即失败。**必须直接配置最终 CDN 直链**，而不是带跳转的镜像入口。

推论：镜像相关问题要先区分"配置没生效"和"配置生效但目标地址不可用"两类，分别用 `nvm config list` 和 `curl -i/-L` 证伪，不要混在一起猜。

## Approach

1. **先确认当前实际配置**（而不是当前环境变量）：
   ```
   nvm config list
   ```
   关注 `node_mirror`、`npm_mirror`、`proxy` 三项；若仍是 `https://nodejs.org/dist`，说明镜像根本没配上。
2. **探测镜像入口是否直连 200**（带跳转与不带跳转各测一次）：
   ```
   curl -sS -o NUL -w "code=%{http_code} time=%{time_total}\n" https://npmmirror.com/mirrors/node/index.tab
   curl -sS -i https://npmmirror.com/mirrors/node/index.tab | head -n 5     # 看有无 302/Location
   curl -sSL -o NUL -w "code=%{http_code} time=%{time_total}\n" https://cdn.npmmirror.com/binaries/node/index.tab
   ```
   选择**无跳转且耗时明显低于 3s** 的地址。
3. **写入 nvm 自身配置**（不是环境变量）：
   ```
   nvm config set node_mirror=https://cdn.npmmirror.com/binaries/node npm_mirror=https://registry.npmmirror.com
   nvm config list   # 复核已生效
   ```
4. **重新安装并确认实际耗时**：
   ```
   nvm install 24.22.3
   ```
   成功时输出 `Installed 1 version ... Completed in 40s`。
5. **验证工具链而非只看安装日志**：
   ```
   nvm list        # 应有 * <version> (default)
   node -v
   npm -v
   npm ping --registry=https://registry.npmmirror.com
   ```
6. **npm 侧独立配置**：`npm_mirror` 在 nvm 内生效，但全局 npm 的 registry 建议显式设置一次 `npm config set registry https://registry.npmmirror.com`，避免不同 npm 版本行为差异。

## Faster Next Time

- **看到 `failed to fetch version manifests ... (budget 3s)`，先跑 `nvm config list`**，不要先去改环境变量——这是最常见的误判入口。
- **只要镜像 URL 出现 302，就直接换 CDN 直链**：`npmmirror.com/mirrors/node` → `cdn.npmmirror.com/binaries/node`。
- **别指望"调大超时"**：预算是 nvm 内部策略，不能靠配置放宽；只能换更快或直连的源。
- **一次性把两个镜像都配好**（node + npm），避免装完 Node 又卡在 `npm install`。
- **企业代理环境**：`nvm config list` 会提示检测到的系统代理（如 `http://127.0.0.1:26561`），代理链路上 302 更易超预算；可用 `nvm config set proxy=...` 显式指定或直连 CDN。

## Applicability Boundaries

- **适用**：Windows + nvm-windows 2.x（实测 2.0.1）；公司网络/国内网络下 Node 版本清单抓取超时。
- **适用**：任何"镜像配置后仍超时"的排查，只要抓取有固定时间预算且镜像入口存在跳转。
- **不适用**：Linux/macOS 的 nvm-sh —— 那边确实使用 `NVM_NODEJS_ORG_MIRROR` 环境变量，本文的"环境变量无效"结论不成立。
- **不适用**：纯 DNS/证书问题；若 `curl` 直连也失败而非 302，应先排查网络与证书（必要时 `nvm install --insecure` 仅作临时手段）。

## Evidence or Examples

2026-11-23 将本机 Node 迁到 nvm 管理后安装 24.22.3 的实测过程：

```
# 失败：官方源在 3s 预算内取不到
FAILED v24.22.3: failed to fetch version manifests from any server (budget 3s):
Get "https://nodejs.org/dist/index.tab": context deadline exceeded

# 设了环境变量后仍然失败（无效配置入口）
NVM_NODEJS_ORG_MIRROR 已设 → nvm config list 仍显示 node_mirror: https://nodejs.org/dist

# 配 npmmirror 入口仍失败：该入口 302 → cdn.npmmirror.com
FAILED v24.22.3: failed to fetch version manifests from any server (budget 3s): context deadline exceeded

# 改为 CDN 直链后成功
nvm config set node_mirror=https://cdn.npmmirror.com/binaries/node
Now using Node.js v24.22.3 by default.
Installed 1 version: 24.22.3
Completed in 40s

# 验证
nvm list → * 24.22.3 (default)
node -v  → v24.22.3 ; npm -v → 11.19.1
npm ping → PONG (928ms)
```

环境：Windows，nvm-windows 2.0.1（Community Edition），系统代理 `http://127.0.0.1:26561`。