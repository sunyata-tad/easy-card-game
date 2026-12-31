---
id: 2026-11-02-ui-layout-verification-placeholder-vs-real-device
title: UI 布局验证的占位模拟与实机测试层级纪律
category: testing
nature: methodology
created_at: 2026-11-02T22:09:57
updated_at: 2026-11-02T22:22:02
tags: [ui-layout, verification, placeholder, real-device, screenshot, godot]
keywords: [占位模拟, 实机测试, ColorRect, 真实场景, analyzeImage, 几何验证, 截图验证, 布局重叠, 验证纪律, UI 布局]
problem_patterns: [placeholder-passes-but-real-fails, user-rejects-placeholder-as-real]
source_sessions: [ses_e63709ebdffestLsKLkQfokU5B]
project: card
severity: high
quality_score: 88
utility_score: 100
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences:
  - 2026-11-02-godot-scenetree-script-await-process-frame-not-trigger
  - 2026-11-02-test-light-subclass-bypass-forced-init-args
  - 2026-11-02-godot-autoload-stale-reference-socket-hang
---

# UI 布局验证的占位模拟与实机测试层级纪律

## Scenario

验证 UI 元素的布局关系（不重叠、间距正确、视觉位置符合设计）时，开发者常先用占位元素（ColorRect、假数据、纯几何计算）快速验证布局逻辑。这在几何层面正确，但不等于真实渲染正确。当用户或评审者要求"实机画面"时，占位模拟的结果会被直接否定，需要升级到用真实资源 + 实际代码渲染的实机测试。

典型触发：卡牌游戏对拼结算时两张卡牌各自带若干来源解释小框，需验证小框不重叠。开发者先用 ColorRect 占位卡牌 + 复制几何定位逻辑渲染截图，几何检查通过（间距 265.6px），但用户指出"这不是实机画面"。

## Key Signals

- **用户否定信号**："这似乎不是实机画面" / "这不是真的游戏画面" / "我要看实际运行的效果"
- **占位模拟的特征**：用 ColorRect/Panel 当假卡牌、手动复制几何公式定位、未加载真实 PackedScene、未调用实际业务代码
- **几何正确但渲染可能失败的原因**：真实 `Card.tscn` 的 `setup()` 依赖场景树节点查找、资源加载（art texture）可能失败、`_init` 可能要求参数、动画 `await` 链可能卡住
- **占位模拟能验证的**：纯几何数学（坐标计算、间距公式、避让逻辑）
- **占位模拟不能验证的**：真实卡牌尺寸（`get_combined_minimum_size` 依赖子节点）、真实渲染外观、业务代码副作用

## Essence

布局验证存在三个层级，逐层增强，按需选择但不要把低层级结果当作高层级结论：

| 层级 | 方法 | 验证范围 | 局限 |
|:---|:---|:---|:---|
| L1 几何计算 | 直接算面板边缘坐标，确认间距 > 0 | 数值正确性 | 不反映真实尺寸/渲染 |
| L2 占位模拟 | ColorRect 占位 + 复制定位逻辑 + 截图 | 布局逻辑 + 视觉示意 | 不走真实 setup/资源/业务代码 |
| L3 实机测试 | 真实 PackedScene + 实际业务代码渲染 + 截图 + analyzeImage | 真实渲染 + 业务副作用 | 需构造场景上下文，可能遇到 _init 依赖 |

**核心纪律**：L1/L2 通过后不能宣布"布局正确"，只能说"几何/布局逻辑正确"。要宣布"视觉效果正确"必须做 L3。用户要求"实机画面"时直接跳到 L3，不要用 L2 结果应付。

## Approach

1. **L1 几何计算**（最快）：在代码里 print 面板边缘坐标和间距，确认数值满足约束（如间距 > 0）。用于定位逻辑改动的快速自检。
2. **L2 占位模拟**（较快）：用 ColorRect 当占位元素，复制待验证的定位函数逻辑，渲染截图。用于验证新写的布局函数几何是否自洽。**不要把 L2 截图当作实机画面给用户确认。**
3. **L3 实机测试**（较慢但权威）：
   - 加载真实 PackedScene（如 `Card.tscn`）实例化真实节点
   - 调用实际业务代码（如 `UIController._create_source_panels` / `_layout_source_panels_vertical`）
   - 若业务类 `_init` 要求完整场景树，用轻量内部子类 override `_init` 只设必要字段绕过 setup
   - 用 `extends Control` + `.tscn` 场景运行（不要用 `extends SceneTree` + `--script`，`await process_frame` 不触发会超时卡死）
   - 截图保存后用 `analyzeImage` 分析视觉效果（模型不支持直接读图片输入）
4. **analyzeImage 验证**：给 analyzeImage 明确的检查清单（"是否有两张卡牌左右并排"、"左组小框与右组小框是否有明显间隔无重叠"），让它逐项确认。

## Faster Next Time

- **识别用户要的是哪一层**：用户说"测试截图看看"→ 可能接受 L2；用户说"实机" / "这不是实机画面" → 必须 L3
- **L2 截图主动标注**：在 L2 截图里加文字标注"占位模拟，非实机"，避免误当实机结果
- **L3 常见卡点预判**：业务类 `_init` 要参数 → 用轻量子类绕过；`extends SceneTree` + `--script` → 改 `extends Control` + `.tscn`；autoload 引用已删除文件 → 先清理 project.godot
- **几何 + 截图 + analyzeImage 三件套**：L3 时三者都做——print 几何数值确认、截图保存、analyzeImage 分析，三者交叉验证避免单点误判

## Applicability Boundaries

- **适用**：UI 元素布局关系验证（不重叠/间距/对齐）、需要真实渲染外观确认的场景、用户要求"实机画面"时
- **不适用**：纯逻辑/算法验证（不需要渲染）、纯数据流验证、单元测试（用断言而非截图）
- **L2 足界警告**：当布局依赖真实节点的 `get_combined_minimum_size()`（依赖子节点树）、依赖资源加载（art texture）、依赖业务 setup 副作用时，L2 结果不可信，必须 L3

## Evidence or Examples

- **项目实例**：卡牌对拼结算小框防重叠验证
  - L1：`print("卡A面板最右 x=%s, 卡B面板最左 x=%s, 间距=%s px" % [..])` → 间距 265.6px
  - L2：ColorRect 占位卡牌 + 复制 `_layout_source_panels_vertical` 逻辑 → 截图 `clash_layout_test.png`，analyzeImage 确认布局 → 用户否定"不是实机画面"
  - L3：`load("res://scenes/Card.tscn").instantiate()` 真实卡牌 + `UIController._create_source_panels` 实际代码 + 轻量子类绕过 `_init` → 截图 `clash_real_test.png`，analyzeImage 确认"两张真实卡牌左右并排，每张旁边带边框来源小框垂直堆叠，左右两组小框中间有明显间隔、无重叠" → 用户认可
- **L3 卡点实录**：
  - `UIController._init(root: Control)` 要求 1 个参数 → `UIController.new()` 报 "Expected 1 argument(s)"
  - `extends SceneTree` + `--script` 运行 → `await get_tree().process_frame` 不触发，60 秒超时
  - 修复：改 `extends Control` + `.tscn` 场景运行 + 内部类 `class _LightUI extends UIController` override `_init` 只设 `root_node`