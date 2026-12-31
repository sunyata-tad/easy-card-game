---
id: 2026-10-31-hexagonal-honeycomb-layout-radius-formula
title: 六边形蜂窝排列填满容器的最大半径公式——r = min(s.x/√3, s.y/2)
category: coding-pattern
nature: technique
created_at: 2026-10-31T01:24:04
updated_at: 2026-10-31T04:34:00
tags: [六边形排列, 蜂窝布局, 几何公式, UI布局, Godot]
keywords: [hexagonal layout, honeycomb, 蜂窝排列, 六边形, 外接圆半径, pointy-top, 填满容器, 无缝贴合, 布局几何, r = min(s.x/√3, s.y/2)]
problem_patterns: [容器内六边形蜂窝排列尺寸计算, 蜂窝布局节点遮挡或溢出, 排列算法与容器尺寸耦合]
source_sessions: [ses_e7400d9c7ffe38Dl2jZXaly7mR]
project: card
severity: medium
quality_score: 82
utility_score: 80
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-30-data-driven-position-layout-replace-algorithm, 2026-10-28-battle-ui-left-right-layout-multi-character-slot]
---

# 六边形蜂窝排列填满容器的最大半径公式——r = min(s.x/√3, s.y/2)

## Scenario

在战斗场景 UI 中需要将多个角色单位（如敌人骰子）以六边形蜂窝（honeycomb）方式排列在给定容器区域内。目标是在容器内尽可能大地排列六边形，使节点之间无缝贴合不遮挡，同时填满容器宽度。

当敌人数量可变时，固定半径或简单等分会导致：数量少时节点过小留白多，数量多时节点过大溢出或互相遮挡。

## Key Signals

- 蜂窝排列的节点互相遮挡或溢出容器边界
- 固定半径在不同数量下表现不一致（少时太小、多时太大）
- 逐个调参式微调半径无法稳定收敛，参数脆弱

## Essence

对于 **pointy-top**（尖朝上）方向的六边形蜂窝排列，设六边形外接圆半径为 r，容器可用尺寸为 s = (s.x, s.y)：

- 六边形**宽度**（水平，尖到尖）= `2r`
- 六边形**高度**（垂直，边到边）= `r√3`
- 交错排列时水平列间距 = `1.5r`，垂直行间距 = `r√3`

要使单个六边形**填满容器**的两个约束方向，取两个方向各自求出的最大 r 的**较小值**：

```
r = min(s.x / √3, s.y / 2)
```

- `s.x / √3`：由容器**宽度**约束推出的 r（宽度对应六边形高度方向 r√3）
- `s.y / 2`：由容器**高度**约束推出的 r（高度对应六边形宽度方向 2r）

取 `min` 是因为两个方向约束必须同时满足；取等号（填满）是为了让六边形尽可能大以填满容器。

## Approach

1. 确定容器可用尺寸 `s`（读取 `Control.size`，注意布局前 size 为 0 需 `call_deferred` 延迟读取）。
2. 确认六边形方向：**pointy-top**（尖朝上）用本公式；**flat-top**（边朝上）需交换 √3 和 2 的位置。
3. 计算 `r = min(s.x / sqrt(3), s.y / 2)`。
4. 用 r 推导每个六边形的中心坐标：
   - 水平列间距 `1.5r`，垂直行间距 `r√3`
   - 奇数行偏移 `0.75r` 实现交错贴合
5. 验证：检查所有六边形外接矩形不超出容器边界，相邻六边形不重叠。

## Faster Next Time

- 先确认六边形方向（pointy-top vs flat-top），方向不同公式中 √3 和 2 的位置互换。
- 容器尺寸用 `Control.size` 而非手算 anchor+offset（布局引擎已自动反映在 size 中）。
- 当排列数量可变且需要精确控制位置时，优先考虑**数据坐标驱动**（JSON 配置 position_x/y）替代算法排列，避免算法参数脆弱。
- 验证布局用像素级检查（PIL 读取截图像素或节点 global_rect 不重叠），不依赖 AI 图像分析（会遗漏小元素）。

## Applicability Boundaries

- **适用**：需要在固定容器内排列大小一致的正六边形蜂窝布局，且要求填满容器。
- **适用**：pointy-top 方向六边形（公式中 √3 对应宽度约束，2 对应高度约束）。
- **不适用**：flat-top 方向需交换 √3 和 2 的位置：`r = min(s.x / 2, s.y / √3)`。
- **不适用**：六边形大小不一致的排列（本公式假设统一半径）。
- **不适用**：敌人数量可变且需要精确控制每个位置时，应改用数据坐标驱动（JSON 配置坐标），而非算法排列。
- **不适用**：容器尺寸在布局前读取（size 为 0），需 `call_deferred` 延迟到帧末。

## Evidence or Examples

- 项目 `card` 战斗场景中敌人骰子排列：敌人数量可变，需蜂窝布局填满敌人区域容器。
- 公式 `r = min(s.x / sqrt(3), s.y / 2)` 实现无缝贴合，填满节点宽度。
- 后续该场景从算法排列重构为**数据坐标驱动**（`BattleConfig` 类加载 `data/battles/` JSON 配置，`EnemyUnit` 携带 `position_x/y`），因算法排列在敌人数量变化时参数脆弱。参见 `architecture/2026-10-30-data-driven-position-layout-replace-algorithm.md`。
- 验证依据：公式基于六边形几何关系（宽度 2r、高度 r√3）的约束求解，数学推导可靠；运行时布局验证在该场景重构为数据坐标驱动后完成，参见上述关联经验的布局验证证据（Godot CLI 截图验证 + 编译通过，多敌人数量下布局稳定无遮挡）。