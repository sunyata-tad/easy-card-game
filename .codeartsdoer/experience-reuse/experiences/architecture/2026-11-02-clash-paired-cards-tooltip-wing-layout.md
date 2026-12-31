---
id: 2026-11-02-clash-paired-cards-tooltip-wing-layout
title: 并排卡牌各自带悬浮小框时的"翅膀式外挂"防重叠布局
category: architecture
nature: decision
created_at: 2026-11-02T21:08:29
updated_at: 2026-11-02T21:19:49
tags: [ui-layout, geometry, anti-overlap, paired-cards, tooltip]
keywords: [并排卡牌, 悬浮小框, 防重叠, 翅膀式外挂, 负空间, 几何计算, 对拼结算, wing-layout]
problem_patterns: [two-side-by-side-elements-with-attached-popups, negative-available-space-between-paired-anchors]
source_sessions: [ses_e63d9057cffefeVlw7B3mi3s5Y]
project: card
severity: medium
quality_score: 91
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences: [2026-11-02-static-geometry-proof-ui-panel-overlap, 2026-11-02-placeholder-data-geometry-check-screenshot-verify-layout, 2026-11-02-resolve-effect-explanation-independent-box-vs-merged-panel, 2026-10-30-godot-vbox-separation-floating-ui-overlap-geometry, 2026-10-30-multi-constraint-layout-geometry-enumerate-verify]
---

# 并排卡牌各自带悬浮小框时的"翅膀式外挂"防重叠布局

## Scenario

两张卡牌左右并排显示（如对拼结算动画：玩家卡在左、敌方卡在右，中间 gap=24px），每张卡牌各自带一组悬浮解释小框（来源标注/词条解释）。原始设计把每张卡的小框放在其**右侧**（单卡场景的默认位置），但两卡并排时卡 A 右侧空间与卡 B 左侧空间是同一段中间区域，两组小框必然撞在一起。

此类问题在"双角色对拼结算"、"左右并排对话框气泡 + 注释"、"分屏对比 + 各自 tooltip"等场景都会复现。

## Key Signals

几何检查出现**负可用空间**是核心信号。对单卡：小框放右侧，空间充足；对并排双卡：

```
可用空间 = gap - 0.5*(card_w_a + card_w_b) - panel_padding
        ≈ 24 - 108.8 - 24 = -108.8 px  （负数）
```

负数意味着两组小框在中间区域必然重叠。若只看视觉截图不先做几何计算，会反复调位置打补丁而不收敛。

## Essence

核心矛盾：单卡场景的"小框放右侧"惯例与并排场景"中间空间不足"冲突。根本约束是**两组小框不能争抢同一段中间空间**。

解法不是"缩小小框"或"加大 gap"（治标），而是**把两组小框分别推向各自卡牌的外侧**，让中间区域只留两张卡本体 + gap，彻底消除争抢。形象称为"翅膀式外挂"：两卡如身体，小框如向两侧展开的翅膀。

## Approach

1. **先做几何计算确认是否真的负空间**：`可用 = gap - 0.5*(w_a+w_b) - padding`。若为正，单卡惯例可直接复用，无需特殊处理。
2. **若为负，采用翅膀式外挂**：
   - 卡 A（左）的所有小框（含其 player sources + enemy sources）合并到卡 A **左侧**，垂直堆叠
   - 卡 B（右）的所有小框合并到卡 B **右侧**，垂直堆叠
   - 中间区域只放两张卡本体 + gap，不放任何小框
3. **定位公式**（以卡 A 左侧为例）：
   - 面板 x = `card_a_left_edge - panel_width - margin`
   - 多面板垂直堆叠：从卡 A 垂直中心向上/下展开，每个面板 y = `center_y - total_height/2 + accumulated_height`
4. **动画淡入/淡出/清理**对左侧组和右侧组分别独立处理，互不影响。
5. **验证**：几何检查输出"卡 A 面板最右 x"与"卡 B 面板最左 x"，差值应为正且明显大于 0（本次案例 265.6px）。

## Faster Next Time

- **先算几何再写代码**：用 `可用 = gap - 0.5*(w_a+w_b) - padding` 一行公式判断是否需要特殊布局，避免写完才发现重叠再返工。
- **截图验证必配几何数值**：截图视觉可能因 DPI/缩放误导，几何数值是硬证据。两者都过才算真过。
- **识别"双锚点争抢中间空间"模式**：任何两个并排元素各自带向中间延伸的附属 UI，都先怀疑负空间，直接套翅膀式外挂。

## Applicability Boundaries

- **适用**：两个元素水平并排，各自带一组附属小框，且单卡场景小框默认放右侧（会撞中间）。
- **不适用**：
  - 单个元素带小框（直接放右侧即可）
  - 两卡垂直堆叠（上下方向空间通常充足，且冲突模式不同）
  - 小框数量极少（1 个）且可放在卡牌上方/下方避开中间
  - 卡牌尺寸远小于 gap（中间空间充足，无需特殊处理）
- **需重新评估**：若卡牌缩放系数变化导致 card_w 变大，原负空间会更负，翅膀式仍适用；若 gap 被显著加大到正值，可回退单卡惯例。

## Evidence or Examples

本项目 `scripts/battle/ui_controller.gd` 的 `show_clash_resolve_animation`：
- 改造前：卡 A 右面板左缘 = `target_a.x + card_size_a.x + 12`，卡 B 左面板右缘 = `target_b.x - card_size_b.x - 12 - ls.x`，可用空间 ≈ **-108.8px**（必然重叠）
- 改造后：卡 A 所有面板合并到左侧、卡 B 所有面板合并到右侧，几何检查输出"卡A面板最右 x=443.2, 卡B面板最左 x=708.8, 间距=265.6px（不重叠✓）"
- 截图分析确认：`[卡A面板组×3] ←空隙→ [卡A] [gap] [卡B] ←空隙→ [卡B面板组×2]`，两侧面板组各自向外扩展，无交叉干扰