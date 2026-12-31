---
id: 2026-10-07-godot-card-fan-hand-layout-algorithm
title: 卡牌游戏扇形手牌布局算法：二次曲线弧形 + 动态间距 clamp + 归一化旋转
category: coding-pattern
nature: technique
created_at: 2026-10-07T03:24:35
updated_at: 2026-10-29T18:47:11
tags: [Godot, 卡牌游戏, 手牌布局, 扇形排列, 布局算法]
keywords: [Godot, hand layout, fan layout, arc layout, card position, card rotation, quadratic curve, dynamic spacing, clamp step, normalized offset, HandLayoutPresets, get_card_position, 手牌排列, 扇形手牌, 弧形布局, 旋转轴]
problem_patterns: [手牌需要扇形排列模拟手持牌视觉, 卡牌多时重叠少时拉开需动态间距, 中间卡牌突出两侧下沉并轻微倾斜]
source_sessions: [ses_eedbd1fd9ffekKVSHLFRgVhPPn]
project: card
severity: low
quality_score: 78
hit_count: 12
last_hit_at: 2026-11-05T00:59:07
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-07-godot-play-card-animation-timeline-hand-relayout, 2026-10-07-hand-relayout-tween-skip-interacting, 2026-10-07-hand-zone-drag-scroll-overflow, 2026-10-29-card-pivot-bottom-center-fan-layout-math]
---

# 卡牌游戏扇形手牌布局算法：二次曲线弧形 + 动态间距 clamp + 归一化旋转

## Scenario

卡牌游戏中手牌需要呈现"手持牌"的扇形视觉效果：中间卡牌最靠上（突出），向两侧逐渐下沉并轻微旋转倾斜。同时手牌数量动态变化（1～10+张），卡牌多时需要重叠拥挤、卡牌少时需要拉开间距，且不能超出容器宽度。需要一个纯函数算法：给定槽位索引、可见数量、容器宽度，返回每张卡牌的 `{position, rotation}`。

该算法是手牌重排动画的数据源——重排 tween 把卡牌从当前位置过渡到本算法算出的目标位置（重排动画本身见 `2026-10-07-hand-relayout-tween-skip-interacting`，打出时序见 `2026-10-07-godot-play-card-animation-timeline-hand-relayout`）。

## Key Signals

- 手牌排成一条直线，没有"手持牌"的弧形感 → 缺少二次曲线 Y 偏移
- 卡牌少时挤在一起、卡牌多时溢出容器 → 缺少动态间距 clamp
- 两侧卡牌没有倾斜，视觉呆板 → 缺少归一化旋转
- 旋转后卡牌视觉位置与预期偏移 → `pivot_offset` 设置不当（旋转轴不在底边中点）
- 中间卡牌没有突出 → `BASE_Y` 设得太大或 `ARC_DROP` 设得太小

## Essence

**三个正交的归一化变换**叠加在水平居中布局上：

1. **水平：动态间距 + 居中**。间距 `step` 由容器宽度和卡牌数动态计算，并 clamp 到 `[MIN_STEP, MAX_STEP]` 防止过疏或过密。卡牌多时 step 触底为 MIN_STEP（重叠），卡牌少时 step 触顶为 MAX_STEP（拉开）。
2. **垂直：二次曲线弧形**。用归一化偏移 `norm = offset / half`（∈[-1,1]）的平方做 Y 偏移：`y = BASE_Y + ARC_DROP * norm²`。二次曲线让中间卡牌最靠上（norm=0 时 y=BASE_Y），两侧对称下沉（norm=±1 时 y=BASE_Y+ARC_DROP）。用平方而非绝对值是为了平滑过渡（一阶导连续）。
3. **旋转：线性归一化**。`rotation = MAX_ROTATION * norm`，左负右正，中间为 0。线性而非二次是因为旋转角度小（±9°），线性足够且手感自然。

**归一化是关键**：所有变换都以 `norm ∈ [-1, 1]` 为输入，与卡牌数量解耦。无论 3 张还是 9 张牌，中间牌永远 norm=0（最靠上、不旋转），最外侧牌永远 norm=±1（最下沉、最大旋转）。这使得调参（ARC_DROP、MAX_ROTATION）与手牌数量无关，一套参数适用所有数量。

**旋转轴必须设在底边中点**：`pivot_offset = Vector2(size.x/2, size.y)`。这样卡牌旋转时以底边中点为轴，模拟"手指捏住牌底翻转"的视觉。若用默认的左上角为轴，旋转后卡牌会向斜上方飞出，破坏扇形排列。

## Approach

完整算法（Godot 4.x GDScript，纯静态函数，项目无关）：

```gdscript
class_name HandLayoutPresets

const CARD_WIDTH := 140.0      # 卡牌宽度（与卡牌场景尺寸一致）
const MAX_VISIBLE := 9         # 扇形同时显示的最大卡牌数（超过则滚动窗口，见 hand-zone-drag-scroll-overflow）
const BASE_Y := 6.0            # 中间卡牌的 Y（越小越靠上，相对手牌容器顶部）
const ARC_DROP := 30.0         # 边缘卡牌相对中间的下沉量（弧度深度）
const MAX_ROTATION := 9.0      # 边缘卡牌最大旋转角度（度）
const MIN_STEP := 78.0         # 卡牌最小间距（重叠更多，< CARD_WIDTH 才会重叠）
const MAX_STEP := 150.0        # 卡牌最大间距（拉开，> CARD_WIDTH 才有间隙）

## 计算可见窗口内第 slot_index 张卡牌的位置与旋转。
## slot_index ∈ [0, visible_count)，0 为最左，visible_count-1 为最右。
static func get_card_position(slot_index: int, visible_count: int, container_width: float) -> Dictionary:
    var n := maxi(visible_count, 1)
    var center := container_width / 2.0
    var half := (n - 1) / 2.0

    # 水平间距：卡牌多时更挤（重叠），限制在 [MIN_STEP, MAX_STEP]
    var step := MAX_STEP
    if n > 1:
        step = (container_width - CARD_WIDTH) / float(n - 1)
    step = clampf(step, MIN_STEP, MAX_STEP)

    var offset := float(slot_index) - half     # 负数=左，0=中间，正数=右
    var x := center + offset * step - CARD_WIDTH / 2.0

    # 弧形：中间最靠上，向两侧逐渐下沉（二次曲线，轻微弧度）
    var norm := offset / maxf(half, 0.5)       # 归一化到 [-1, 1]，maxf 防 n=1 除零
    var y := BASE_Y + ARC_DROP * norm * norm   # 二次曲线

    # 旋转：左负右正，轻微倾斜
    var rotation := MAX_ROTATION * norm

    return {"position": Vector2(x, y), "rotation": rotation}
```

调用方（重排逻辑）遍历手牌，对每张牌调用本函数并 tween 过渡：

```gdscript
var visible_count := mini(hand.size(), HandLayoutPresets.MAX_VISIBLE)
var container_width := _get_hand_container_width()
for i in visible_count:
    var layout := HandLayoutPresets.get_card_position(i, visible_count, container_width)
    var card_node := current_hand_cards[hand[i]]
    # 用 tween 过渡到 layout.position / layout.rotation（见 hand-relayout-tween-skip-interacting）
    # 同时更新 card_node.original_position / original_rotation 供悬停复位使用
```

**调参甜区**（经实际调参验证，一套参数适用 1～9 张牌）：

| 参数 | 甜区值 | 调参方向 |
|------|--------|----------|
| ARC_DROP | 25～35 | 调大→弧度更深更"手持"，调小→趋近直线 |
| MAX_ROTATION | 7～12 | 调大→两侧倾斜更明显，调小→趋近平铺 |
| MIN_STEP | CARD_WIDTH*0.5～0.7 | 调小→重叠更严重，调大→拥挤时溢出 |
| MAX_STEP | CARD_WIDTH*1.0～1.2 | 调大→少牌时拉开更宽，调小→少牌时也紧凑 |
| BASE_Y | 0～10 | 调大→整体下移，调小→中间牌更靠上 |

## Faster Next Time

- **第一反应**：手牌要"手持感"，直接套 `y = BASE_Y + ARC_DROP * norm²` + `rotation = MAX_ROTATION * norm`，不要用线性 Y 偏移（V 形折线不自然）也不要用三次曲线（过度工程）
- **归一化先行**：先算 `norm = offset / half ∈ [-1,1]`，所有变换都基于 norm，与卡牌数量解耦——这样调参一次适用所有数量，不用为"3 张牌"和"7 张牌"分别调参
- **间距必须 clamp**：`step = (container_width - CARD_WIDTH) / (n-1)` 算出的间距必须 clamp 到 `[MIN_STEP, MAX_STEP]`，否则 2 张牌时 step 会超大（拉开太远），10 张牌时 step 会超小（重叠过度）
- **旋转轴设底边中点**：`pivot_offset = Vector2(size.x/2, size.y)`，否则旋转后卡牌飞出扇形排列。这是最容易漏的一步——默认 pivot 在左上角
- **n=1 边界**：`half = (n-1)/2 = 0`，`norm = offset / maxf(half, 0.5)` 必须用 maxf 防 0 除，否则单张牌时 norm 为 inf
- **返回 Dictionary 而非多返回值**：GDScript 多返回值用 `return [a, b]` 调用方需解包，Dictionary `{"position": ..., "rotation": ...}` 字段名自文档化，调用方 `layout.position` 更清晰
- **纯函数 + 静态方法**：`static func get_card_position` 不依赖实例状态，可被任意 UIController 调用，便于单元测试和复用到其他卡牌项目

## Applicability Boundaries

- **适用**：Godot 4.x 卡牌游戏，手牌呈扇形排列，卡牌数量动态变化
- **适用**：手牌区容器是 `Control`（手动定位），非 HBoxContainer/VBoxContainer（自动布局无法实现弧形 Y 偏移和旋转）
- **适用**：卡牌数量有上限（MAX_VISIBLE），超过则用滚动窗口（见 `2026-10-07-hand-zone-drag-scroll-overflow`）
- **不适用**：直线手牌（无弧形、无旋转）——直接用 HBoxContainer 即可，无需本算法
- **不适用**：3D 手牌（透视投影下扇形参数需重新调）
- **边界**：本算法只产出 `{position, rotation}`，不产出 `scale`——scale 由交互状态（悬停放大/选中放大）独立管理，重排时单独恢复（见 `2026-10-07-hand-relayout-tween-skip-interacting`）
- **边界**：`container_width` 必须是手牌容器的实际可用宽度（扣除边距），若传入视口宽度会导致卡牌超出容器
- **边界**：`CARD_WIDTH` 必须与卡牌场景的实际宽度一致，否则间距计算偏差。若卡牌有动态缩放（如默认 0.72x），间距应基于缩放后的视觉宽度
- **边界**：旋转轴 `pivot_offset` 必须在卡牌节点的 `_ready` 中设置一次，若卡牌 size 变化后未重设 pivot 会偏移
- **触发重评估的条件**：若需要非对称扇形（如右手玩家倾向右侧弧度更深），需把 `norm` 拆为 `norm_left`/`norm_right` 分别调参；若需要卡牌按费用排序的螺旋排列，本算法不适用

## Evidence or Examples

项目 `card`（Godot 4.x 卡牌 Roguelike）本地证据（2026-10-07 explore 分析）：

- 算法实现：`scripts/ui/hand_layout_presets.gd:1-38`（完整 38 行，class_name HandLayoutPresets）
- 调用方：`scripts/battle/ui_controller.gd:410`（`var layout := HandLayoutPresets.get_card_position(slot, visible_count, container_width)`）
- 容器宽度计算：`scripts/battle/ui_controller.gd:289-294`（`_get_hand_container_width` 返回 `parent_width - hand_container.position.x - 40.0`，clamp 到 ≥200）
- 可见数量计算：`scripts/battle/ui_controller.gd:371`（`var visible_count := mini(hand_size, HandLayoutPresets.MAX_VISIBLE)`）
- original_position/original_rotation 更新：`scripts/battle/ui_controller.gd:419-422`（`set_original_position(layout.position)` + `original_rotation = layout.rotation`，但漏更新 `original_scale`——见 `2026-10-07-hand-relayout-tween-skip-interacting`）
- 旋转轴设置：`scripts/ui/card_ui.gd:132`（`pivot_offset = Vector2(size.x / 2.0, size.y)` 底边中点）
- 手牌区节点：`scenes/BattleScene.tscn:145`（`[node name="HandArea" type="Control" parent="Background"]`，Control 而非 HBoxContainer）

**调参验证**：当前参数（ARC_DROP=30, MAX_ROTATION=9, MIN_STEP=78, MAX_STEP=150, CARD_WIDTH=140）在 1～9 张牌下视觉均自然：1 张牌居中无旋转，5 张牌轻微弧形，9 张牌重叠拥挤但仍在容器内。超过 9 张由滚动窗口处理（`MAX_VISIBLE=9`）。

**与重排动画的关系**：本算法是重排的"目标计算"，重排 tween 是"过渡执行"——两者解耦。修改算法参数只影响目标位置，不影响过渡动画时长/缓动；修改 tween 参数只影响过渡手感，不影响最终布局。这种解耦使得调参时可独立验证算法正确性（一次性设 position 看静态布局）和动画手感（tween 过渡）。