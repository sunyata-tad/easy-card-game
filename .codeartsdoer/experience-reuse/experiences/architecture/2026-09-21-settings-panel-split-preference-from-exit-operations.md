---
id: 2026-09-21-settings-panel-split-preference-from-exit-operations
title: 游戏设置界面拆分：偏好设置与存档退出操作应分离为独立面板
category: architecture
nature: decision
created_at: 2026-09-21T15:29:47
updated_at: 2026-10-06T19:19:32
tags: [设置界面, 偏好面板, 架构拆分, 持久化分离, Godot]
keywords: [settings panel, preference vs exit, settings manager, user preferences, save game separation, popup panel, autoload singleton, UI split decision, 持久化生命周期, 偏好独立于存档]
problem_patterns: [设置弹窗混杂偏好与退出操作, 偏好与存档持久化耦合, 设置界面无法跨场景复用]
source_sessions: [ses_f3d554e82ffeeYrSTF0axxkSN8]
project: card
severity: medium
quality_score: 84
hit_count: 2
last_hit_at: 2026-10-28T18:56:17
low_quality_hit_count: 0
tier: A
related_experiences: [2026-09-21-godot-fullscreen-mode-switch-decision, 2026-09-09-godot-window-auto-scale-stretch-config, 2026-09-22-popuppanel-size-zero-control-minimum-size-not-propagated]
---

# 游戏设置界面拆分：偏好设置与存档退出操作应分离为独立面板

## Scenario

游戏开发中，"设置"入口往往从简单的退出菜单演化而来。最初只有一个弹窗放"保存返回主菜单/保存退出/取消"三个按钮，名义叫"设置"但实质是退出操作。当需要加入真正的偏好选项（全屏、音量等）时，面临一个架构决策：把新偏好塞进现有弹窗，还是拆分为独立面板？

这个决策在以下情况会被触发：
- 现有"设置"弹窗只有存档/退出操作，没有偏好选项
- 新需求要求加入全屏、音量等持久化偏好
- 偏好需要跨场景复用（主菜单、战斗界面都要有设置入口）
- 偏好的持久化生命周期与存档不同（删档不应重置全屏偏好）

## Key Signals

- 设置弹窗内容只有"保存返回/保存退出/取消"，无任何偏好项 → 名不副实
- 新偏好（全屏）的持久化应独立于存档（删档不重置全屏） → 生命周期不同
- 设置入口将来要挂到多个场景（主菜单、战斗界面） → 需要复用
- 偏好变更应立即生效（切全屏 → 立即应用），退出操作是离散动作 → 交互语义不同

## Essence

**核心张力：偏好设置与存档退出操作在语义、复用、持久化三个维度上不同，混在一个弹窗里会导致演化困难。**

三个维度的差异：

| 维度 | 偏好设置（全屏/音量） | 存档退出操作（保存返回/退出） |
|---|---|---|
| **语义** | 连续状态，可反复切换，立即生效 | 离散动作，一次性触发 |
| **复用** | 需跨场景挂载（主菜单/战斗/地图） | 通常只在游戏内场景 |
| **持久化** | 独立文件（`user://settings.json`），独立于存档 | 存档文件（`user://savegame.json`） |

**被否决的方案**：把偏好塞进现有退出菜单弹窗
- 否决理由 1：语义混杂，弹窗越来越大，用户找不到退出按钮
- 否决理由 2：偏好和退出耦合，改一处影响另一处
- 否决理由 3：无法独立复用偏好面板到其他场景

**采用的方案**：拆分为独立面板 + 独立持久化
- 偏好区：独立 `SettingsPanel`，通过 autoload `SettingsManager` + `user://settings.json` 持久化
- 操作区：保留在原退出菜单逻辑里
- 两者可视觉上合并在一个弹窗内（分区显示），但代码和持久化独立

## Approach

1. **识别拆分信号**：检查现有"设置"弹窗内容，若只有退出/存档操作而无偏好项，且新需求要加偏好 → 触发拆分
2. **创建独立偏好持久化**：
   - 新建 autoload `SettingsManager`（单例节点）
   - 存储文件 `user://settings.json`，独立于存档文件
   - 暴露 `get_setting(key)` / `set_setting(key, value)` + `setting_changed` 信号
   - 启动时读取并应用偏好（如全屏模式）
3. **创建独立偏好面板**：
   - 独立 `SettingsPanel`（纯代码构建 `PopupPanel` 或 `.tscn`）
   - 偏好区：全屏开关、音量滑块等，变更 → 立即生效 + 写回 settings
   - 操作区（可选合入）：保存返回主菜单/退出游戏，放在最下方
   - 平台条件渲染：仅桌面平台显示全屏选项（`OS.has_feature("pc")`）
4. **接入现有场景**：将原"设置"按钮的回调改为实例化 `SettingsPanel`，删除旧的内联弹窗代码
5. **验证持久化独立性**：删除存档文件后，偏好设置应保持不变

## Faster Next Time

- 看到"设置"弹窗只有退出操作 → 立即识别为伪设置，不要往里加偏好
- 新偏好需求的持久化与存档不同 → 必须独立文件，不要塞进存档结构
- 偏好面板要跨场景复用 → 从一开始就做成独立类/场景，不要内联在某个场景脚本里
- 偏好变更立即生效 → 面板内控件 `pressed`/`value_changed` 信号直连 `SettingsManager.set_setting`，不要等"确认"按钮
- 平台条件渲染在面板构建时判断，不要在显示时判断 → 移动端直接不创建全屏控件

## Applicability Boundaries

- 适用于偏好与退出操作共存的设置界面，且偏好有独立持久化需求
- 不适用于纯退出菜单（无偏好需求）——无需拆分，保持简单
- 不适用于偏好必须与存档耦合的场景（如"难度"影响存档有效性时可能需要耦合）
- 独立持久化文件方案适用于 Godot 4.x（`user://` 路径跨平台适配）；其他引擎需替换为对应的用户数据目录机制
- 平台条件渲染 `OS.has_feature("pc")` 适用于 Godot 4.x；其他引擎需使用对应的平台检测 API

## Evidence or Examples

- 项目 `card` 的 `map_screen.gd` 原有 `_show_settings_dialog()`（行 1138）只包含"保存返回主菜单/保存退出/取消"三个按钮，无偏好项
- 用户需求：在设置中加入"是否全屏"选项（电脑平台），以及音量设置入口
- 用户确认拆分方案：菜单上方为设置（界面设置含全屏、音量入口），下方为退出（回到主界面/退出游戏）
- 用户明确：设置的更改用于全平台，只有全屏按钮仅适用于 PC
- 拆分后新建 `scripts/settings_manager.gd`（autoload）管理 `user://settings.json`，默认 `fullscreen=false`/`master_volume=1.0`
- 注：本经验为架构决策，`SettingsManager` 代码已编写但尚未经运行时验证，`SettingsPanel` 尚未实现