---
id: 2026-10-30-slide-in-out-tween-replace-fade-modulate
title: UI 面板显隐用滑入滑出 position tween 替代淡入淡出 modulate.a——方向感 + 非对称缓动 + 保存原始位置
category: coding-pattern
nature: technique
created_at: 2026-10-30T17:52:24
updated_at: 2026-10-30T17:52:24
tags: [Godot, Tween, UI-animation, slide-in-out, fade, position-vs-modulate]
keywords: [Godot, Tween, 滑入滑出, 淡入淡出, position tween, modulate.a, TRANS_BACK, TRANS_CUBIC, EASE_OUT, EASE_IN, 非对称缓动, 方向感, UI面板显隐, 原始位置保存, slide offset, queue_free after tween]
problem_patterns: [UI面板淡入淡出缺乏方向感, 面板显隐动效用modulate.a无空间线索, 面板从哪侧滑入滑出方向不明确]
source_sessions: [ses_e79428ec2ffegMdm1nM23nlaxS]
project: card
severity: low
quality_score: 83
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-07-hand-relayout-tween-skip-interacting
  - 2026-10-28-battle-ui-left-right-layout-multi-character-slot
---

# UI 面板显隐用滑入滑出 position tween 替代淡入淡出 modulate.a——方向感 + 非对称缓动 + 保存原始位置

## Scenario

游戏 UI 中面板/区域（如手牌区、详细信息框、弹出面板）需要显隐动效。常见实现用 `modulate.a`（alpha 透明度）做淡入淡出：显示时 a 从 0→1，隐藏时 a 从 1→0。这种方式功能上可用，但有两个不足：

1. **缺乏方向感**：淡入淡出是"原地出现/消失"，用户无法感知面板"从哪里来"。对于从屏幕边缘弹出的面板（如详细信息框从左侧滑入、手牌区从底部滑入），方向感能帮助用户理解面板的空间关系。
2. **无空间线索**：面板淡入后用户需重新定位它在屏幕上的位置；滑入则让用户追踪到面板的运动轨迹，视觉连续性更好。

当面板有明确的"来源方向"（从屏幕边缘、从某个按钮位置、从对应角色侧）时，滑入滑出（position tween）比淡入淡出（modulate.a）体验更好。

## Key Signals

1. **面板从屏幕边缘弹出**：详细信息框定位在左侧（玩家）或右侧（敌人），有明确的"从哪侧来"语义。
2. **手牌区从底部出现**：手牌区锚定在屏幕底部，点击骰子后才显示，有"从下方冒出"的语义。
3. **当前用 `modulate.a` 做显隐**：grep `modulate.a` 或 `modulate:a` 在显隐函数中，说明用的是淡入淡出。
4. **用户反馈"面板出现突兀"**：淡入淡出无运动轨迹，面板突然出现在屏幕上，用户需时间定位。

## Essence

滑入滑出动效的核心是 **position tween + 保存原始位置 + 非对称缓动**：

- **position tween**：对 `position`（或 `global_position`）做 tween，而非 `modulate.a`。面板从偏移位置（屏幕外/屏幕边缘）滑入到目标位置，隐藏时滑回偏移位置。
- **保存原始位置**：面板的 `position` 会被 tween 修改，隐藏后需恢复到原始位置才能正确显示。在初始化时保存 `_original_pos = panel.position`，显示时从 `_original_pos + offset` 滑入到 `_original_pos`。
- **非对称缓动**：滑入和滑出用不同缓动类型，匹配物理直觉：
  - **滑入用 `TRANS_BACK`**：BACK 缓动有轻微回弹（超出目标再弹回），模拟"冒出"的弹性感，配合 `EASE_OUT`（开始快、结束慢）。
  - **滑出用 `TRANS_CUBIC`**：CUBIC 缓动平滑收敛，无回弹，模拟"滑走"的平滑感，配合 `EASE_IN`（开始慢、结束快）。
- **滑出方向有语义**：从哪侧滑入就向哪侧滑出。玩家面板从左侧滑入→向左滑出；敌人面板从右侧滑入→向右滑出；手牌区从下方滑入→向下滑出。

## Approach

### 1. 保存原始位置（初始化时）

```gdscript
var _hand_original_pos: Vector2 = Vector2.ZERO

func _find_ui_nodes() -> void:
    # ...
    _hand_original_pos = hand_container.position  # 保存原始位置
```

### 2. 滑入（显示）

```gdscript
var slide_offset := 280.0  # 滑入距离，根据面板高度/宽度设定

func set_hand_visible(vis: bool) -> void:
    if _hand_visible == vis:
        return
    _hand_visible = vis
    if _hand_tween and _hand_tween.is_valid():
        _hand_tween.kill()

    if vis:
        hand_container.visible = true
        hand_container.position = _hand_original_pos + Vector2(0, slide_offset)  # 从下方偏移
        _hand_tween = hand_container.create_tween()
        _hand_tween.tween_property(hand_container, "position", _hand_original_pos, 0.4) \
            .set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)  # BACK 带回弹
    else:
        _hand_tween = hand_container.create_tween()
        _hand_tween.tween_property(hand_container, "position", _hand_original_pos + Vector2(0, slide_offset), 0.35) \
            .set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_CUBIC)  # CUBIC 平滑滑出
        _hand_tween.tween_callback(func(): hand_container.visible = false)  # 滑出完成后隐藏
```

### 3. 从屏幕边缘滑入（动态计算方向）

对于从屏幕左/右侧弹出的面板，根据 `side` 计算滑入起点和滑出终点：

```gdscript
var _detail_panel_side: String = ""  # 记录当前面板方向

func _position_detail_panel(target: Control, side: String = "player") -> void:
    _detail_panel_side = side
    await root_node.get_tree().process_frame  # 等一帧让布局完成获取 size
    var ps = _detail_panel.size
    var vp = root_node.get_viewport_rect().size
    var px: float = 10.0 if side == "player" else vp.x - ps.x - 10.0  # 目标 x
    var py: float = (vp.y - ps.y) / 2.0
    # 滑入起点：从屏幕外
    var start_x: float = -ps.x - 20.0 if side == "player" else vp.x + 20.0
    _detail_panel.global_position = Vector2(start_x, py)
    _detail_tween = _detail_panel.create_tween()
    _detail_tween.tween_property(_detail_panel, "global_position:x", px, 0.35) \
        .set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)

func _close_detail_panel() -> void:
    var side = _detail_panel_side
    var vp = root_node.get_viewport_rect().size
    # 滑出终点：向对应侧屏幕外
    var slide_x: float = -panel.size.x - 20.0 if side == "player" else vp.x + 20.0
    _detail_tween = panel.create_tween()
    _detail_tween.tween_property(panel, "global_position:x", slide_x, 0.3) \
        .set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_CUBIC)
    _detail_tween.tween_callback(panel.queue_free)  # 滑出后释放
```

### 4. 缓动类型选择

| 方向 | 缓动类型 | Ease | 时长 | 效果 |
|------|----------|------|------|------|
| 滑入 | `TRANS_BACK` | `EASE_OUT` | 0.35-0.4s | 轻微回弹，"冒出"弹性感 |
| 滑出 | `TRANS_CUBIC` | `EASE_IN` | 0.3-0.35s | 平滑收敛，"滑走"平滑感 |

滑入比滑出稍长（0.35-0.4s vs 0.3-0.35s），因为滑入需让用户看清面板内容，滑出只需快速消失。

## Faster Next Time

- **grep `modulate:a` 或 `modulate.a` 在显隐函数中**：任何用 alpha 做显隐的面板都可考虑改为 position tween，尤其是从屏幕边缘弹出的面板。
- **初始化时保存 `_original_pos`**：position 会被 tween 修改，不保存原始位置则隐藏后无法正确恢复。
- **滑入用 BACK + EASE_OUT，滑出用 CUBIC + EASE_IN**：非对称缓动匹配物理直觉——冒出有弹性，滑走平滑。不要两个方向都用同一种缓动。
- **滑出方向跟滑入方向一致**：从左滑入就向左滑出，从下滑入就向下滑出。用 `_panel_side` 变量记录方向。
- **滑出完成后才 `visible = false` 或 `queue_free`**：用 `tween_callback` 在 tween 结束后执行，不要在 tween 开始时就隐藏。
- **`slide_offset` 按面板尺寸设定**：手牌区从下方滑入用 280px（大于面板高度），侧边面板用 `panel.size.x + 20`（刚好滑出屏幕外）。

## Applicability Boundaries

- **适用**：面板从屏幕边缘弹出（左/右/上/下）；面板有明确的"来源方向"语义；手牌区/工具栏/详细信息框等需显隐的区域。
- **不适用**：面板在屏幕中央出现（无方向感，淡入淡出更自然）；面板内容本身在变化（position tween 会让内容滑动，可能干扰阅读）；移动端小屏幕（滑入距离受限，可能不够明显）；性能敏感场景（position tween 触发布局更新，比 modulate.a 稍重）。
- **`TRANS_BACK` 注意**：BACK 缓动会超出目标位置再弹回，若面板紧贴屏幕边缘，回弹可能超出屏幕。可改用 `TRANS_QUART` + `EASE_OUT` 作为无回弹替代。

## Evidence or Examples

本项目（Godot 4.7.1 卡牌游戏 `card`）的两个滑入滑出实现：

**手牌区域**（commit `81a58611`，`scripts/battle/ui_controller.gd`）：
- 原：`modulate.a` 从 0→1（淡入 0.25s）/ 1→0（淡出 0.2s）。
- 改：`position` 从 `_hand_original_pos + Vector2(0, 280)` 滑入到 `_hand_original_pos`（TRANS_BACK 0.4s EASE_OUT）；滑出反向（TRANS_CUBIC 0.35s EASE_IN），完成后 `visible = false`。
- 初始化时保存 `_hand_original_pos = hand_container.position`。

**详细信息面板**（commit `4f859c0c`，`scripts/battle/ui_controller.gd`）：
- 原：`_detail_panel.global_position = Vector2(px, py)` 直接定位，无动效。
- 改：从屏幕外侧滑入（玩家=左侧 `start_x = -ps.x - 20`，敌人=右侧 `start_x = vp.x + 20`），TRANS_BACK 0.35s EASE_OUT；关闭时向对应侧滑出，TRANS_CUBIC 0.3s EASE_IN，完成后 `queue_free`。
- 新增 `_detail_panel_side` 记录当前面板方向，`_detail_tween` 管理动画。