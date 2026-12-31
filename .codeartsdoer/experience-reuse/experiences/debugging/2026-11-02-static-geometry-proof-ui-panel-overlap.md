---
id: 2026-11-02-static-geometry-proof-ui-panel-overlap
title: 从源代码坐标公式静态证明 UI 面板必然重叠
category: debugging
nature: methodology
created_at: 2026-11-02T21:04:56
updated_at: 2026-11-02T21:19:49
tags: [ui-layout, static-analysis, geometry-overlap, debugging-method, godot]
keywords: [ui-panel-overlap, static-geometry-proof, coordinate-formula, layout-bug, available-space, card-scale, gap-constant, without-running, algebraic-substitution, clash-layout]
problem_patterns: [panel-overlap-without-runtime, formula-based-positioning-overlap]
source_sessions: [ses_e63cadd0cffe4WiEK1Vs03kEqZ]
project: card
severity: medium
quality_score: 82
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences: [2026-11-02-clash-paired-cards-tooltip-wing-layout, 2026-11-02-placeholder-data-geometry-check-screenshot-verify-layout, 2026-11-02-resolve-effect-explanation-independent-box-vs-merged-panel]
---

# 从源代码坐标公式静态证明 UI 面板必然重叠

## Scenario

调查 UI 布局中两个动态定位的面板是否会重叠，但无法或不便运行程序截图验证（headless 环境无 UI、远程开发、或想在实现避让逻辑前先预判必然性）。典型触发：对拼/并排布局中两个元素共享一个间隔常量，怀疑在某种参数下中间区域的面板会撞在一起。

## Key Signals

- 两个面板的位置都由代码中的公式计算（含 scale、gap、offset、size 等常量），而非硬编码固定坐标。
- 怀疑它们重叠，但没有运行时截图证据，启动程序验证耗时或环境不支持。
- 误判线索：试图运行程序截图来"看一眼"，但忽略了对源码中定位公式的静态审视——实际上公式里的常量已经决定了结果。

## Essence

面板是否重叠取决于两面板间的"可用空间"是否为正。当位置由源码中的显式公式计算时，可用空间 = f(常量1, 常量2, ...)，把代码中所有参与计算的常量（scale、gap、卡牌尺寸、margin/padding）代入做代数运算，若结果为负数则证明**必然重叠**，无需运行。本质是把"运行时矩形相交检查"提前到"编译时代数代入"的静态分析方法：重叠是常量取值的必然结果，不是运行时偶然状态。

## Approach

1. **定位公式**：grep 计算两个面板位置/边缘的代码（关键词：`position`、`offset`、`target_gp`、`global_position`、`+ gap`、`- 12` 等），找到两面板相邻边缘的表达式。
2. **提取常量**：在公式附近提取所有参与计算的常量（`card_scale`、`gap`、卡牌宽高、margin/padding 数值），记录每个常量的代码位置。
3. **写出可用空间表达式**：可用空间 = （两面板理论间隔）−（两面板各自占据的宽度）。常见形式：`可用空间 = gap − 0.5*(size_a + size_b) − margin` 或 `可用空间 = (target_b.left_edge) − (target_a.right_edge)`。
4. **代入求值**：把所有常量数值代入，计算可用空间。
5. **判定**：可用空间 < 0 → 必然重叠（证明完成，记录负值大小作为重叠严重程度）；可用空间 ≥ 0 → 不重叠或需进一步检查边界情况（本方法不能给出确定结论）。
6. **标注证据**：每一步附上 `file_path:line_number`，使结论可复核。

## Faster Next Time

- 检查 UI 重叠时，**先看位置是公式计算还是硬编码**：公式计算 → 直接静态代入代数；硬编码 → 运行时矩形相交检查（比较 global_position 与 size）。
- 不必先启动程序截图，读代码中的 `scale`/`gap`/`size` 常量即可快速预判。对拼/并排布局尤其高效：两元素共享一个 gap 常量，可用空间对 gap 极敏感，代入一次即得结论。
- 当可用空间算出为负且绝对值较大（如 −100px 级），说明是结构性必然重叠，不是边界微调能解决的，需要重新设计布局（分侧摆放/避让逻辑）而非调参。

## Applicability Boundaries

- **适用**：位置由源码显式公式计算（含 scale、gap、offset 等可直接读取的常量）。
- **适用**：对拼/并排/堆叠等规则布局，面板间距由少数常量决定。
- **不适用**：位置由布局引擎运行时决定（Container 自动排列、锚点自适应、ContentSize 自动撑开），公式不在源码中显式出现——此时应运行时检查节点 `global_position` 和 `size` 做矩形相交判定。
- **不适用**：位置硬编码为固定坐标——直接比较坐标即可，无需代数代入。
- **局限**：只能证明"必然重叠"（可用空间恒为负），**不能**证明"必然不重叠"（可能存在未覆盖的边界情况，如面板内容动态撑开变大）。证明不重叠仍需运行时验证。

## Evidence or Examples

- 项目：card（Godot 4 + GDScript 卡牌游戏）
- 场景：对拼结算时两张卡牌左右并排显示，每张卡左右各有一个"来源面板"（显示 buff 影响来源），怀疑中间两个面板（卡A右面板 + 卡B左面板）重叠。
- 代码位置与常量：
  - 卡 A 右面板左边缘 = `target_a.x + card_size_a.x + 12`（`scripts/battle/ui_controller.gd:1994`）
  - 卡 B 左面板右边缘 = `target_b.x - card_size_b.x - 12 - ls.x`（`scripts/battle/ui_controller.gd:1998`）
  - `card_scale = 0.68`（`ui_controller.gd:1964`）
  - `gap = 24`（`ui_controller.gd:1967`）
  - 卡牌宽 = 160（`scenes/Card.tscn` 的 `custom_minimum_size`）
- 代入计算：
  - `card_size = 160 × 0.68 ≈ 108.8`
  - `可用空间 = gap − 0.5*(card_size_a.x + card_size_b.x) − 24 = 24 − 108.8 − 24 = −108.8`
- 结论：可用空间约为 **−109px**（负数），卡 A 右面板与卡 B 左面板**必然严重重叠**，且代码中无任何避让/分侧摆放逻辑。这是结构性必然，调 gap 无法解决（gap 需增到约 133 才不重叠，但那样两卡牌间距过大破坏布局）。
- 对比：同一项目另有运行时矩形不重叠检查（headless 检查节点 `global_position`/`size` 属性），适用于布局引擎自动排列的场景；本静态代入法适用于源码显式公式计算的场景，二者互补。
## Chain Position

本经验是"对拼结算 UI 面板重叠"问题的**诊断环节**，与下列经验构成完整链条：

1. **诊断（本经验）**：静态几何证明面板必然重叠 → 确认是结构性问题而非边界微调
2. **解决方案** `2026-11-02-clash-paired-cards-tooltip-wing-layout`：翅膀式外挂布局，把两组小框推向各自卡牌外侧消除争抢
3. **验证** `2026-11-02-placeholder-data-geometry-check-screenshot-verify-layout`：占位数据 + 几何检查 + 截图分析双重确认布局正确
4. **前提** `2026-11-02-resolve-effect-explanation-independent-box-vs-merged-panel`：每条效果独立成框是翅膀式外挂能独立推到两侧的前提

典型工作流：先用本经验静态代入判定是否必然重叠（分钟级）→ 若必然重叠，套用翅膀式外挂方案 → 用占位数据法验证修复后不重叠。