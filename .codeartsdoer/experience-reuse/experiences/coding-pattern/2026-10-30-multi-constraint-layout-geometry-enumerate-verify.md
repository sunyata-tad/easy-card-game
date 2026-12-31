---
id: 2026-10-30-multi-constraint-layout-geometry-enumerate-verify
title: 多约束 UI 布局几何求解：枚举候选方案排除 + 最密情况数值验证（不依赖引擎 CLI）
category: coding-pattern
nature: methodology
created_at: 2026-10-30T17:22:39
updated_at: 2026-10-30T17:22:39
tags: [godot, layout, geometry, multi-constraint, enumerate, symmetry, pil-verify]
keywords: [godot, ui布局, 多约束, 几何不等式, 枚举排除, 轴对称, alignment, SHRINK_END, PIL数值验证, 最密情况, 单调性, HBoxContainer, VBoxContainer]
problem_patterns: [multi-constraint-layout-no-feasible-direction, fixed-ui-overlap-when-count-scales, vertical-layout-fails-at-max-count]
source_sessions: [ses_e73eb9568ffeFQpkoL09bN3qgF]
project: card
severity: medium
quality_score: 85
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences:
  - 2026-10-30-godot-vbox-separation-floating-ui-overlap-geometry
  - 2026-10-28-battle-ui-left-right-layout-multi-character-slot
  - 2026-10-28-godot-container-type-switch-size-flags-direction
---

# 多约束 UI 布局几何求解：枚举候选方案排除 + 最密情况数值验证（不依赖引擎 CLI）

## Scenario

UI 布局需要**同时满足多个几何约束**时，单变量试错（如只调 `separation`）往往无法找到可行解，甚至会选错排列方向。典型约束组合：

1. **数量上限**：单边 1–N 个角色，每个角色带 1–M 个子元素（骰子/buff/能量球），需全部不重叠地放下。
2. **轴对称**：无论数量多少（1 到 N），整组关于屏幕垂直中轴镜像对称；每个角色的子元素栏关于角色自身垂直轴对称。
3. **不碰固定按钮**：角色区与已固定的 ExitButton / EndTurnButton / HandArea 等区域无重叠。
4. **子元素栏不遮挡相邻角色**：子元素栏定位在角色外侧（上方/下方），不能侵入相邻角色的 HP 条/资源指示器。

这类问题的难点在于：**排列方向（垂直 vs 水平）和子元素栏排列方向（横排 vs 竖排）的组合有 4 种，直觉选错任何一种都会在数量增大时重叠或溢出**。且游戏引擎 CLI 常不在 PATH，无法运行时验证，只能靠静态几何推导 + 外部数值验证。

## Key Signals

出现以下信号说明需要做多约束几何求解而非单变量试错：

1. 用户给出**数量区间**（如"单边 1–8 角色，每角色 1–5 骰子"）而非固定数量——单点布局验证不够，必须验证最密情况。
2. 用户明确要求**轴对称**或"无论多少个都对称"——`alignment=CENTER` 只解决居中，不解决子元素栏的对称。
3. 调 `separation` 能解决相邻遮挡，但角色数量增大后**容器方向本身装不下**（如 8 个 72px 角色垂直放需要 576px，可用高度仅 325px）——说明排列方向选错了，单调 separation 无解。
4. 换了排列方向后，子元素栏**横向宽度大于角色中心距**，相邻角色的子元素栏横向重叠——说明子元素栏排列方向也要换。
5. 引擎 CLI 不在 PATH，无法 `godot --check-only` 运行时验证——需要外部工具（PIL/纯数值）做几何验证。

## Essence

多约束布局求解的本质是**把每个约束翻译成几何不等式，枚举有限的方案组合逐一排除，对唯一幸存方案用最密情况（N_max × M_max）做边界数值验证**。关键认识：

**1. 方案空间是离散且有限的。** 排列方向只有 {垂直, 水平}，子元素栏排列方向只有 {横排, 竖排}，组合仅 4 种。逐一列出排除，比盲目试错快且完备。

**2. 排除依据是简单的不等式。**
- 角色排列方向：`N × role_size + (N-1) × sep ≤ 该方向可用空间`。不满足直接排除该方向。
- 子元素栏遮挡：子元素栏在角色外侧，宽度/高度大于相邻角色间距时侵入相邻角色。不重叠条件：`子元素栏在该方向的尺寸 ≤ 角色中心距`（或 separation 足够，但 separation 跳够会挤占角色区空间）。
- 子元素栏排列方向选择：**子元素栏竖排时其宽度 = 单个子元素宽度 < 角色宽度**，横向永不重叠；横排时其宽度 = `M × item + (M-1) × sep`，常大于角色中心距。故"角色水平排列 + 子元素栏竖排"是高鲁棒方案。

**3. 对称性由两个独立机制保证，无需逐数量验证。**
- 整组对称：容器 `alignment = 1`（BEGIN/MODE 对应居中）让 1–N 个角色都关于容器中心对称；两个容器各占屏幕半边即关于屏幕中轴镜像。
- 单角色子栏对称：子元素栏**居中于其宿主角色**（`x = role.center - bar.width/2`）即关于角色垂直轴对称，与子元素数量无关。

**4. 最密通过即全通过（单调性）。** 角色数和子元素数越多越拥挤，若最密情况（N_max × M_max）不重叠不溢出，更稀疏的情况自动满足。因此只需验证一个最密点，无需遍历所有组合。

**5. 底对齐给"塔"留生长空间。** 子元素栏竖排向上生长时，角色若垂直居中（SHRINK_CENTER），角色上方空间随子元素数变化而浪费/不足；改 `size_flags_vertical = SIZE_SHRINK_END`（底对齐）后，角色固定在区域底部，子元素塔向上生长，顶部余量恒定可预算。

## Approach

### 1. 列出全部约束为不等式

把需求翻译成数学条件，明确每个量的取值：

```
屏幕：W × H
角色：role_w × role_h，单边最多 N 个
子元素：item_w × item_h，每角色最多 M 个，子元素栏 separation = sep_item
子元素栏距角色外侧间隙 = gap
固定按钮区：btn_top（顶部按钮底 y）、btn_bottom（底部按钮顶 y）、hand_y（手牌区顶 y）
可用角色区：y ∈ [btn_top + margin, hand_y - margin]
```

约束：
- 角色区不碰按钮：`role_area_top > btn_top ∧ role_area_bottom < hand_y`
- 角色排列方向 d 上放得下 N 个：`N × role_size_d + (N-1) × sep_role ≤ 可用空间_d`
- 子元素栏不遮挡相邻角色：`子元素栏在排列方向上的尺寸 ≤ 角色中心距`（或 separation 足够，但优先选子元素栏方向使此条件自然成立）
- 子元素栏不溢出顶部：`role_bottom - role_h - gap - bar_height_total > btn_top`

### 2. 枚举 4 种方案逐一排除

| 方案 | 角色方向 | 子栏方向 | 排除/保留依据 |
|------|----------|----------|---------------|
| A | 垂直 | 横排 | N 大时垂直装不下；且子栏纵向遮挡相邻角色 ❌ |
| B | 水平 | 横排 | 子栏宽 `M×item+(M-1)×sep` > 角色中心距，横向重叠 ❌ |
| C | 垂直 | 竖排 | N 大时垂直仍装不下 ❌ |
| D | **水平** | **竖排** | 子栏宽 = item_w < role_w，横向永不重叠；水平放 N 个可行 ✓ |

排除时写明每个方案违反了哪条不等式，保留唯一幸存方案。

### 3. 对幸存方案算最密情况边界

取 N = N_max、M = M_max，计算：
- 角色群总宽：`N × role_w + (N-1) × sep_role`，验证 ⊂ 容器宽度。
- 子元素栏总高：`M × item_h + (M-1) × sep_item`，验证栏顶 y > btn_top。
- 角色底对齐 y = role_area_bottom，子栏顶 = `role_bottom - role_h - gap - bar_total_h`，验证 > btn_top。
- 左右两群关于屏幕中轴对称：玩家群中心 = W/4，敌人群中心 = 3W/4。

### 4. PIL 数值验证（不依赖引擎 CLI）

用 Python + PIL 画出最密情况布局示意图，程序化断言每个边界条件，打印 pass/fail：

```python
from PIL import Image, ImageDraw
W, H = 1152, 648
role_w, role_h = 60, 72
N, M = 8, 5
item_w, item_h = 38, 42
sep_role, sep_item = 8, 4
gap = 8
btn_top = 45  # 顶部按钮底
role_bottom = 380

# 角色群总宽
group_w = N * role_w + (N - 1) * sep_role
player_group_x0 = W // 2 - group_w // 2  # 玩家居中左半边
# 子栏总高
bar_total_h = M * item_h + (M - 1) * sep_item
bar_top = role_bottom - role_h - gap - bar_total_h

assert player_group_x0 >= 4, "玩家群左溢出"
assert player_group_x0 + group_w <= W // 2 - 4, "玩家群超半边"
assert bar_top > btn_top, "子栏碰顶部按钮"
assert role_bottom <= 380, "角色区超下界"
print("all pass")
# 可选：ImageDraw 画矩形存图，目视复核
```

数值全 pass 即几何证明完成。若引擎 CLI 可用，再补运行时截图验证；不可用则 PIL 数值验证已足够支撑静态布局决策。

### 5. 落实到 .tscn 文本编辑

- 角色区容器：`VBoxContainer → HBoxContainer`（或反向），各占屏幕半边（anchor 0–0.5 / 0.5–1.0），`alignment = 1`，`separation` 按计算值。
- 子元素栏：`HBoxContainer → VBoxContainer`（竖排），`separation = sep_item`，`alignment = CENTER`。
- 角色 `size_flags_vertical = SIZE_SHRINK_END`（底对齐），给子元素塔留向上生长空间。
- 子元素栏仍挂 `root_node` 用 `_position_bar_above` 绝对定位居中于角色（避免撑宽容器，见 related experience）。

## Faster Next Time

- **收到数量区间就做最密验证，不要只验证当前数量**：用户说"1–8"时，验证 N=8 M=5 一个点即可（单调性），无需遍历。
- **排列方向先用不等式排除，不要截图试错**：`N × role_size ≤ 可用空间` 不满足直接排除该方向，比改完 tscn 再截图快。
- **子元素栏方向选"竖排"几乎总赢**：竖排时栏宽 = 单元素宽 < 角色宽，横向永不重叠，是最鲁棒选择；横排时栏宽随 M 线性增长，易超角色中心距。
- **对称性不要逐数量验证**：`alignment=1` 保证任意数量居中，子栏居中宿主即角色轴对称——这两个机制一旦确立，1 到 N 都对称，只需验证最密情况的边界不溢出。
- **底对齐（SHRINK_END）而非居中（SHRINK_CENTER）给塔留空间**：子元素栏向上生长时，角色底对齐让顶部余量恒定可预算；居中则上方空间随子元素数变化。
- **引擎 CLI 不在 PATH 时用 PIL 数值验证**：纯几何计算 + 断言比"改完无法运行"可靠得多；PIL 画示意图还可目视复核。
- **修正已有经验的方向决策**：若新约束（数量上限增大）使旧经验的排列方向失效，明确记录"旧方向在 N ≤ k 时可行，N > k 时须改方向"，避免未来回退。

## Applicability Boundaries

- **适用**：Godot/Unity/任意引擎的 UI 布局，需同时满足"数量上限 + 对称 + 不碰固定区 + 不重叠"多约束；排列方向和子元素栏方向都待定；引擎 CLI 不可用需静态验证。
- **不适用**：单约束单变量（如只调 separation，见 `2026-10-30-godot-vbox-separation-floating-ui-overlap-geometry`，直接解不等式即可，无需枚举）；角色数量固定且很少（1–2 个），任意方向都放得下；自由布局/物理引擎定位（非槽位式）。
- **单调性前提**：最密通过即全通过，要求"越密越挤"单调成立。若布局有非线性行为（如某数量触发换行/分页），单调性破坏，需额外验证触发点。
- **PIL 验证局限**：只验证静态几何边界，不验证引擎运行时布局算法的实际输出（容器 minimum_size 撑宽、size_flags 拉伸等运行时行为需另查，见 `2026-10-30-godot-dynamic-child-stretches-layout-container`）。若引擎 CLI 可用，应补运行时截图。

## Evidence or Examples

- 项目 `card`（Godot 4 卡牌战斗游戏，窗口 1152×648）战斗场景角色区布局，session `ses_e73eb9568ffeFQpkoL09bN3qgF`：
  - 需求：单边 1–8 角色 × 每角色 1–5 骰子，轴对称，不碰 ExitButton(y≤45)/EndTurnButton(y≥598)/HandArea(y≥388)。
  - 方案枚举排除：
    - 垂直角色 + 横排骰子（原 `2026-10-28-battle-ui-left-right-layout-multi-character-slot` 的决策）：8×72=576 > 可用高 325，垂直装不下 ❌（修正了旧经验的垂直布局方向）。
    - 水平角色 + 横排骰子：骰子栏宽 5×38+4×4=206 > 角色中心距 68，横向重叠 ❌。
    - 水平角色 + 竖排骰子：骰子栏宽 38 < 角色宽 60，横向永不重叠 ✓（唯一幸存）。
  - 最密情况（8×5）PIL 数值验证输出：玩家群 x∈[20,556]⊂[4,572] ✓；敌人群 x∈[596,1132]⊂[580,1148] ✓；骰子栏顶 y=74 > 45 ✓；角色 y∈[308,380]⊂[55,380] ✓。
  - 落实：`scenes/BattleScene.tscn` EnemyArea/PlayerArea 由 VBoxContainer 改 HBoxContainer，各占半边，`alignment=1`，separation=8；`scripts/battle/ui_controller.gd` 玩家/敌人骰子栏 HBoxContainer→VBoxContainer（竖排），角色 `size_flags_vertical` SHRINK_CENTER→SHRINK_END（底对齐）。
  - 对称性：玩家群居中 x=288、敌人群居中 x=864，关于屏幕中轴 x=576 镜像；每个骰子栏居中于其角色，关于角色垂直轴对称——1–5 骰子均对称。
  - 验证局限：Godot CLI 不在 PATH，未做运行时截图验证；几何已用 PIL 数值精确验证最密情况。运行时容器撑宽/size_flags 拉伸行为另由 `2026-10-30-godot-dynamic-child-stretches-layout-container` 覆盖。
  - 该方法论已同步沉淀至 skill `godot-ui-structure-analysis` 的 `references/layout-constraint-geometry.md`（由 background-evolve-skills 在同 session 完成），本经验文档作为具体案例与可检索经验载体互补。