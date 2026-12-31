---
id: 2026-11-02-placeholder-data-geometry-check-screenshot-verify-layout
title: 占位数据 + 独立测试脚本 + 几何检查 + 截图分析验证 UI 布局
category: testing
nature: methodology
created_at: 2026-11-02T21:08:29
updated_at: 2026-11-02T21:19:49
tags: [ui-layout-verification, placeholder-data, geometry-check, screenshot-analysis, isolated-test]
keywords: [占位数据, 独立测试脚本, 几何检查, 截图分析, UI 布局验证, 不启动完整游戏, 纯布局验证, isolated-render]
problem_patterns: [verify-layout-without-full-game-flow, geometry-overlap-check, visual-confirm-via-screenshot]
source_sessions: [ses_e63d9057cffefeVlw7B3mi3s5Y]
project: card
severity: low
quality_score: 88
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences: [2026-11-02-clash-paired-cards-tooltip-wing-layout, 2026-11-02-static-geometry-proof-ui-panel-overlap, 2026-10-31-file-communication-test-driver-replace-image-recognition, 2026-10-30-multi-constraint-layout-geometry-enumerate-verify, 2026-10-29-analyze-image-misses-small-ui-pixel-verify]
---

# 占位数据 + 独立测试脚本 + 几何检查 + 截图分析验证 UI 布局

## Scenario

需要验证一个 UI 布局改动（如对拼结算时小框防重叠）的视觉效果，但完整验证路径很重：启动游戏 → 进入主菜单 → 导航到战斗 → 触发对拼结算 → hover 卡牌 → 截图。流程长、每步可能卡（存档恢复/弹窗/时序），且 hover tooltip 需要 mouse_entered 事件难以通过 socket 命令精确触发。

当验证目标只是**纯布局几何**（位置/重叠/间距），而非交互流程时，启动完整游戏是过度工程。

## Key Signals

- 验证目标可表述为"元素 A 与元素 B 是否重叠/间距是否为正"——纯几何问题
- 完整验证路径涉及 5+ 步导航且包含难以自动化的交互（hover/拖拽/弹窗）
- 已有布局函数的几何逻辑可独立提取（不依赖游戏状态/存档/敌人数据）

## Essence

布局验证的本质是"几个矩形的相对位置关系"，不依赖游戏运行时状态。因此可以**绕过整个游戏流程**，用一个独立测试脚本 + 占位数据直接渲染目标布局，再用几何数值 + 截图双重确认。

关键洞察：布局函数的几何计算（位置公式、尺寸推导）是纯函数，输入是卡牌尺寸/视口/面板宽度等参数，输出是坐标。用占位数据喂同样的公式，得到的就是真实布局的坐标。

## Approach

1. **识别验证目标是否为纯布局**：若只需确认"位置/重叠/间距"而非"交互触发后的动态行为"，适用此方法。
2. **写独立测试脚本**（GDScript 场景或 Python 脚本）：
   - 复制目标布局函数的几何逻辑（或直接调用）
   - 用占位数据填充：占位卡牌（不同颜色矩形 + 文字标签）、占位小框（固定文本如"力量：伤害+2"）
   - 在视口中央渲染目标布局
3. **几何检查（硬证据）**：脚本运行时 print 关键坐标和差值，如"卡A面板最右 x=443.2, 卡B面板最左 x=708.8, 间距=265.6px"。差值为正且明显大于 0 即不重叠。
4. **截图保存**：脚本保存渲染结果为 PNG（Godot 用 `get_viewport().get_texture().get_image().save_png()`）。
5. **截图分析（软证据）**：用 analyzeImage 工具描述截图，确认视觉布局符合预期（元素位置/颜色/数量）。模型可能误判，所以几何数值是主证据，截图分析是辅助。
6. **两者都过才算真过**：几何数值正确但截图异常 → 几何逻辑与渲染不一致；截图看起来对但几何数值为负 → 视觉巧合/DPI 误导。

## Faster Next Time

- **先问"这是纯布局验证还是交互流程验证"**：纯布局用占位数据法（分钟级），交互流程才启动完整游戏（十分钟级）。
- **几何数值优先于截图**：截图分析可能误判（模型看错/DPI 缩放），几何数值是硬证据。先看数值再看截图。
- **占位数据要覆盖极端情况**：不只测典型数量，测最大面板数（如 3 个 vs 2 个）确认堆叠不溢出。
- **保留测试脚本备用**：放 test_scene/ 下，下次改同类布局直接改占位数据重跑，不用重写。

## Applicability Boundaries

- **适用**：
  - 纯布局几何验证（位置/重叠/间距/对齐）
  - 布局函数可独立提取，不依赖游戏运行时状态
  - 完整验证路径过重（多步导航 + 难自动化的交互）
- **不适用**：
  - 需验证交互触发后的动态行为（hover/click/拖拽后才出现的 UI）
  - 布局依赖运行时数据（如敌人数量从存档读取）
  - 需验证动画时序（淡入淡出顺序/持续时间）
  - 需验证与游戏逻辑的联动（如"只有受伤才显示伤害数字"）
- **前置条件**：布局函数的几何逻辑可独立调用或复制；有截图分析工具（analyzeImage 或同类）。

## Evidence or Examples

本项目验证对拼结算小框防重叠：
- 写 `test_scene/test_clash_layout.gd` 独立场景，复制 `_layout_source_panels_vertical` 几何逻辑
- 占位数据：卡 A 蓝色矩形 + 3 个小框（力量/易伤/破甲），卡 B 红色矩形 + 2 个小框（虚弱/薄葬），gap=24px 黄色半透明标记
- 几何检查输出：`卡A面板最右 x=443.2, 卡B面板最左 x=708.8, 间距=265.6 px (不重叠✓)`、`中间区域: 卡A右边缘=564.0, 卡B左边缘=588.0, gap=24.0 px`
- 截图 `test_scene/clash_layout_test.png` 经 analyzeImage 确认：双卡并排 + 卡A左侧3面板 + 卡B右侧2面板 + 中间gap + 完全不重叠
- 整个验证 < 2 分钟，无需启动完整游戏进入战斗触发对拼