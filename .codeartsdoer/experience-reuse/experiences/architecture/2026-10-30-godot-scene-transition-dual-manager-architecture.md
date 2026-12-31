---
id: 2026-10-30-godot-scene-transition-dual-manager-architecture
title: Godot 场景切换双管理器架构——过渡管理器包装场景管理器，token 重入保护 + 入场动画 duck-typing 约定
category: architecture
nature: technique
created_at: 2026-10-30T14:52:00
updated_at: 2026-10-30T14:52:00
tags: [scene-transition, autoload, transition-manager, reentrancy-guard, entry-animation]
keywords: [godot, scene-transition, TransitionManager, GameManager, autoload, Callable, token-reentrancy-guard, play_entry_animation, duck-typing, fade-transition, CanvasLayer]
problem_patterns: [multi-scene-switch-needs-transition-and-reentrancy-guard, new-scene-entry-animation-without-explicit-registration]
source_sessions: ses_e78f74c7affeb3ulsxQaIC37cI
project: card
severity: medium
quality_score: 83
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-29-scene-transition-consistency-audit]
---

# Godot 场景切换双管理器架构——过渡管理器包装场景管理器，token 重入保护 + 入场动画 duck-typing 约定

## Scenario
项目有多个场景（主菜单/地图/战斗/奖励/结束等）需要切换，且要求：切换时有黑屏淡入淡出过渡、按钮点击有消失/碎片反馈、快速连点不会导致切换错乱（重入保护）、新场景加载后能自动播放入场动画。需要决定如何组织"实际场景切换"与"过渡动画"的职责，以及如何处理重入和入场动画的接驳。

## Key Signals
- 场景切换同时涉及两个关注点："实际切换"（free 旧场景、load/instantiate 新场景、传递数据）和"过渡动画"（黑屏淡入淡出、按钮反馈），两者时序耦合但职责不同。
- 用户快速连点按钮时，多次触发 transition 会让多个 await 链交错，导致状态错乱（旧链在新链开始后仍继续执行）。
- 新场景加载后想播入场动画（按钮错峰滑入等），但过渡管理器不认识具体场景类型，无法硬编码调用。

## Essence
职责分离为两个 autoload 单例：**SceneManager（如 GameManager）负责实际切换**（load/instantiate/queue_free/add_child/数据传递/emit 信号），**TransitionManager 负责过渡包装**。TransitionManager.transition(callable, from_btn) 接收一个 Callable（通常是 `GameManager.go_to_xxx.bind(...)`），先播过渡动画再 `callable.call()`——过渡管理器不需要知道切到哪个场景，只负责"包一层动画"。

重入保护用 **token 版本号**而非布尔标志：每次 transition 递增 `_transition_token`，每个 await 后校验 token 是否仍是自己的版本，不匹配则安全 return。这比 `_is_transitioning` 布尔标志更可靠——布尔标志下第二次触发会直接执行 callable 并重置，但第一次的 await 链仍在进行，可能在中途修改 overlay 状态。

新场景入场动画用 **duck-typing 约定**：过渡完成后 `if new_scene.has_method("play_entry_animation"): new_scene.play_entry_animation()`。新场景无需显式注册或连接信号，实现该方法即自动被调用。

被否决的替代方案：
1. **单管理器同时负责切换和过渡**：职责耦合，过渡时序与场景加载逻辑混在一起，难以单独调整过渡效果或单独测试切换逻辑。
2. **直接 get_tree().change_scene() 无过渡**：无动画体验差，且无重入保护，连点会报错或跳错。
3. **布尔标志 _is_transitioning 做重入保护而非 token**：连续两次快速触发时，第二次看到标志为 true 走降级路径直接 callable.call() 并重置，但第一次的 await 链仍在进行，可能在第二次之后继续修改 overlay 透明度/鼠标过滤，导致状态错乱。token 版本号让旧 await 链在每个 await 点自行退出。

## Approach
1. **定义两个 autoload**：GameManager（场景切换）+ TransitionManager（过渡包装），在 project.godot [autoload] 段注册。
2. **GameManager 维护 SCENES 路径映射表**（enum GameScene → "res://scenes/xxx.tscn"）和 change_scene(scene_type, data) 方法：load → instantiate → queue_free 旧场景 → add_child 新场景到 root → 通过 receive_data 传递数据 → emit scene_changed。
3. **提供 go_to_xxx 快捷方法**（go_to_map、go_to_battle、go_to_main_menu 等），内部调 change_scene，便于用 .bind() 传参后作为 Callable 交给 TransitionManager。
4. **TransitionManager.transition(callable, from_btn) 流程**：
   - 重入保护：若 _is_transitioning，token+1 抢占，直接 callable.call() 并重置 overlay（降级）。
   - 按钮消失+碎片动画（BTN_VANISH_DURATION，如 0.2s），await 后校验 token。
   - 黑屏淡入 _play_cover()（CanvasLayer layer=100 + ColorRect BLACK，COVER_DURATION 如 0.3s），await tween.finished 后校验 token。
   - callable.call()（实际场景切换）。
   - await get_tree().process_frame 一帧后，检测新场景 has_method("play_entry_animation") 并调用。
   - 黑屏淡出 _play_uncover()（UNCOVER_DURATION 如 0.35s）。
5. **所有场景跳转按钮统一调** `TransitionManager.transition(GameManager.go_to_xxx.bind(args...), btn)`，禁止直接 change_scene/go_to_xxx 绕过过渡。
6. **新场景若需入场动画**，实现 `func play_entry_animation()` 方法，无需显式注册。

## Faster Next Time
- 场景切换职责分离为"切换"和"过渡"两个 autoload，过渡管理器接收 Callable 包装实际切换——此模式可直接套用到任何需过渡的多场景项目。
- 重入保护用 token 版本号（每次递增 + await 后校验）而非布尔标志，避免连续触发时旧 await 链状态错乱。
- 新场景入场动画用 has_method duck-typing 约定，无需显式注册/连接信号，新增场景只需实现 play_entry_animation() 即可。
- 新增场景跳转时一律走 TransitionManager.transition(callable, btn)，从源头避免绕过过渡（配合 scene-transition-consistency-audit 定期审计）。

## Applicability Boundaries
- **适用**：多场景项目且需过渡动画；Godot 4（autoload + Callable + Tween + await）；存在快速连点风险需重入保护。
- **不适用**：单场景应用；无过渡需求（直接 change_scene 即可）；headless 自动化测试场景（过渡动画拖慢测试，可绕过 TransitionManager 直接调 callable）。
- **重新评估条件**：若场景切换延迟敏感（如战斗中快速切场景），0.3s+0.35s 过渡可能过长，需调短 COVER/UNCOVER_DURATION 或提供跳过过渡的快速路径；若场景数量增长到需动态加载/异步加载，change_scene 的同步 load 可能造成卡顿，需改为 ResourceLoader.load_threaded_request。

## Evidence or Examples
- 项目 card（Godot 4.7）实现：
  - `scripts/game_manager.gd`：SCENES 路径表（9 个场景 enum→path，第 24-34 行），change_scene() 做 load/instantiate/queue_free/add_child/数据传递（第 57-80 行），go_to_map/go_to_battle 等快捷方法。
  - `scripts/transition_manager.gd`（87 行 autoload）：transition(callable, from_btn) 第 34-71 行，COVER_DURATION=0.3/UNCOVER_DURATION=0.35/BTN_VANISH_DURATION=0.2，CanvasLayer layer=100 + ColorRect BLACK（第 16-27 行），_transition_token 版本号重入保护（第 14、42-44、51-52、55-56 行），第 63-64 行 has_method("play_entry_animation") duck-typing 调用。
  - `scripts/start.gd:88` 实现 play_entry_animation()（按钮错峰滑入淡入）；`scripts/settings_scene.gd:15` 同。
  - `project.godot:20,25` 注册 GameManager 和 TransitionManager autoload。
  - 全项目约 20 处 TransitionManager.transition 调用（start/battle/reward/relic_reward/map_screen/settings/deck_config/game_over），无直接 get_tree().change_scene 绕过。