---
id: 2026-10-06-godot-floating-damage-number-tween-pattern
title: Godot 飘字（伤害/治疗/护甲数字）的动态 Label + Tween 实现模式
category: coding-pattern
nature: technique
created_at: 2026-10-06T18:59:33
updated_at: 2026-10-06T19:19:32
tags: [godot, floating-text, damage-number, tween, label, ui-feedback]
keywords: [godot, floating-text, damage-number, floating-damage, tween, label, queue-free, show-damage-number, ui-feedback, hit-feedback]
problem_patterns: [display-floating-damage-number, dynamic-label-tween-fade-out]
source_sessions: [ses_eef289181ffemOcODZI2LIBO82]
project: card
severity: low
quality_score: 83
hit_count: 1
last_hit_at: 2026-10-06T20:59:27
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-06-godot-impact-feedback-tiered-by-damage-amount, 2026-10-06-godot-control-scene-screen-shake-approach]
---

# Godot 飘字（伤害/治疗/护甲数字）的动态 Label + Tween 实现模式

## Scenario

战斗中需要对玩家/敌人弹出伤害数字、治疗数字、护甲获得数字，并按类型用不同颜色区分（红=伤害、绿=治疗、蓝=护甲）。数字需从目标位置上浮一段距离后淡出消失，不残留节点。这是回合制/RPG/卡牌战斗的标配打击感反馈。

## Key Signals

- 需要在任意目标（敌人单位、玩家区域）上临时弹出文字，弹完即销毁。
- 文字内容与颜色由"伤害类型"决定：`damage` → 红色 `-N`，`heal` → 绿色 `+N`，`block` → 蓝色 `+N`。
- 弹出位置应跟随目标节点，而非全局固定坐标。
- 多次受击会同时存在多个飘字，不能互相覆盖或共用同一个 Label。

## Essence

**动态创建 `Label` 节点 → `add_child` 到目标节点 → `create_tween()` 做上浮 + 延迟淡出 → `queue_free()` 销毁**。每个飘字是独立 Label 实例，天然支持并发显示。颜色与正负号通过 `match kind` 分支设定，字号用 `add_theme_font_size_override`。

关键时序：上浮耗时 1.8 秒，淡出 0.3 秒但 `set_delay(1.5)` 延迟启动——即飘字先上浮 1.5 秒保持不透明，最后 0.3 秒边浮边淡出，总寿命约 1.8 秒。

## Approach

### 标准飘字函数模板

```gdscript
## 弹出飘字：kind = "damage"(红) / "heal"(绿) / "block"(蓝)
func show_damage_number(target_node: Node, amount: int, kind: String = "damage") -> void:
    if amount <= 0:
        return

    # 1. 按类型决定文本与颜色
    var text: String
    var color: Color
    match kind:
        "heal":
            text = "+%d" % amount
            color = Color(0.35, 0.9, 0.45)   # 绿
        "block":
            text = "+%d" % amount
            color = Color(0.45, 0.75, 1.0)   # 蓝
        _:
            text = "-%d" % amount
            color = Color.RED                # 红

    # 2. 动态创建 Label
    var damage_label = Label.new()
    damage_label.text = text
    damage_label.add_theme_color_override("font_color", color)
    damage_label.add_theme_font_size_override("font_size", 24)
    damage_label.position = Vector2(50, 0)   # 目标节点局部坐标偏移

    # 3. 挂到目标节点下
    target_node.add_child(damage_label)

    # 4. Tween 上浮 + 延迟淡出 + 销毁
    var tween = target_node.create_tween()
    tween.tween_property(damage_label, "position:y", -20, 1.8)
    tween.parallel().tween_property(damage_label, "modulate:a", 0.0, 0.3).set_delay(1.5)
    tween.tween_callback(damage_label.queue_free)
```

### 委托优化：优先调用目标节点自身的方法

当目标节点（如 `EnemyUI`）自身实现了 `show_damage_number` 方法时，上层控制器应优先委托，避免重复实现：

```gdscript
func show_damage_number(target, amount: int, kind: String = "damage") -> void:
    if target is EnemyUnit and current_enemy_nodes.has(target):
        var target_node = current_enemy_nodes[target]
        if target_node.has_method("show_damage_number"):
            target_node.show_damage_number(amount, kind)  # 委托
            return
    # ... 否则走上面的通用逻辑
```

这样敌人飘字字号（28）可以与玩家飘字字号（24）不同，由各节点自行定制。

## Faster Next Time

- 飘字寿命参数化：把 `1.8`（上浮时长）、`1.5`（淡出延迟）、`0.3`（淡出时长）、`-20`（上浮像素）提取为常量或参数，方便统一调打击感节奏。
- `amount <= 0` 提前 return 是必须的守卫，否则 0 伤害也会弹出一个 `-0` 飘字，视觉噪声。
- `tween.parallel()` 让上浮与淡出并行；若忘记 `.parallel()`，淡出会等上浮完全结束才开始，飘字会在原地停 1.8 秒后才淡出，体感很差。
- `set_delay(1.5)` 是让飘字"先浮 1.5 秒不透明，再边浮边淡出"的关键；去掉 delay 会让飘字一出现就开始变透明，打击感削弱。
- `tween_callback(damage_label.queue_free)` 必须在最后，否则 tween 还没跑完节点就销毁了。
- 颜色用 `Color(r, g, b)` 而非 `Color.from_string`，避免字符串解析开销（每帧多次受击时有意义）。

## Applicability Boundaries

- **适用**：Godot 4.x（`create_tween()` 是 4.x API；3.x 需改用 `Tween.new()` + `interpolate_property`）。
- **适用**：`Control` 节点体系下的 UI 飘字（Label 是 Control 子类，`position` 是局部坐标）。
- **适用**：需要并发显示多个飘字的场景（每次 `Label.new()` 独立实例，互不干扰）。
- **不适用**：需要飘字带复杂特效（描边、阴影、粒子拖尾）——此时应用 `Label3D`/`RichTextLabel` 或自定义场景实例化，而非纯 `Label`。
- **不适用**：高频伤害（每秒数十次，如持续伤害 DOT）——大量 `Label.new()` + `queue_free` 会产生节点创建开销，应改用对象池。
- **边界**：`target_node.add_child` 要求 `target_node` 当前在场景树中；若目标正在死亡淡出中被 `queue_free`，飘字会随父节点一起销毁，可能提前消失。

## Evidence or Examples

- 探索来源项目：`D:\游戏开发\项目文件\card`（Godot 4.x 卡牌 Roguelike）。
- 通用实现：`scripts/battle/ui_controller.gd:841-882`，`show_damage_number(target, amount, kind)`，字号 24，上浮 -20px，寿命 1.8s。
- 敌人专用实现：`scripts/ui/enemy_ui.gd:209-238`，字号 28，水平居中 `HORIZONTAL_ALIGNMENT_CENTER`，局部偏移 `Vector2(60, 0)`。
- 调用方：`scripts/battle/battle_controller.gd` 行 346/361/365/482/487/492/525，分别在普攻命中、钩子链命中、基础伤害、敌人受伤信号、治疗结算、护甲结算、招架反击时调用。
- 委托模式：`ui_controller.gd:847-851` 检测 `target_node.has_method("show_damage_number")` 后委托给 `EnemyUI` 自身实现。