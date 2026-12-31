---
id: 2026-10-06-godot-impact-feedback-tiered-by-damage-amount
title: Godot 打击感按伤害数值分档配置：ImpactConfig 集中参数 + 飘字跳动扭曲特效
category: coding-pattern
nature: technique
created_at: 2026-10-06T19:14:33
updated_at: 2026-10-06T19:19:32
tags: [godot, 打击感, 分档配置, 飘字特效, tween, impact-feedback]
keywords: [godot, impact feedback, hit feedback, damage tier, ImpactConfig, scale pulse, rotation shake, tween, screen shake amplitude, floating text effect, 打击感分档, 伤害分档, 跳动扭曲特效]
problem_patterns: [打击感参数分散难调, 飘字特效缺乏冲击力, 屏幕震动强度不区分伤害大小]
source_sessions: [ses_eef1963e7ffe0V48Ykmsaie07T]
project: card
severity: medium
quality_score: 84
hit_count: 2
last_hit_at: 2026-10-06T21:34:36
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-06-godot-floating-damage-number-tween-pattern, 2026-10-06-godot-control-scene-screen-shake-approach]
---

# Godot 打击感按伤害数值分档配置：ImpactConfig 集中参数 + 飘字跳动扭曲特效

## Scenario

回合制/卡牌/RPG 战斗中需要增强打击感：受击时画面晃动、伤害飘字有冲击力。打击感强度应与伤害数值正相关——大伤害应有更强烈的震动和更夸张的飘字特效，小伤害则轻微反馈。若所有伤害用同一组参数，要么小伤害震动过猛干扰体验，要么大伤害反馈不足缺乏爽快感。

本模式解决：如何将打击感参数（飘字缩放、扭曲弧度、震动幅度/时长）按伤害数值分档集中管理，并给飘字叠加跳动+扭曲特效。

## Key Signals

- 用户需求："血量数值关联打击感强度，增强交互感"
- 现有飘字只有上浮+淡出（参见 `2026-10-06-godot-floating-damage-number-tween-pattern`），缺乏冲击力
- 现有屏幕震动方案已选定（参见 `2026-10-06-godot-control-scene-screen-shake-approach`），但震动强度未与伤害数值关联
- 打击感参数（缩放峰值、扭曲弧度、震动幅度、震动时长）若散落在各调用处，调参时需逐处修改，难以统一调整

## Essence

**核心模式：用一个静态配置类（`ImpactConfig`）按伤害数值分档返回打击感参数字典，所有特效（飘字跳动、扭曲、屏幕震动）从该字典取参数。**

分档设计（三档足够覆盖大多数回合制战斗）：
- **轻档**（伤害 < 10）：scale_peak=1.2, rotation=0.05rad, shake_amp=2.0, shake_dur=0.1s
- **中档**（10 ≤ 伤害 ≤ 20）：scale_peak=1.4, rotation=0.1rad, shake_amp=5.0, shake_dur=0.2s
- **重档**（伤害 > 20）：scale_peak=1.6, rotation=0.15rad, shake_amp=10.0, shake_dur=0.3s

**飘字跳动+扭曲特效**（叠加在基础上浮+淡出之上）：
- **跳动**：`scale` 从 1.0 脉冲到 `scale_peak` 再回弹到 1.0，用 `TRANS_SINE` 上升 + `TRANS_ELASTIC` 回弹，营造"弹出"感
- **扭曲**：`rotation` 先偏 `±rotation`，再反向偏 `∓rotation*0.5`，最后归 0，模拟"被打歪再回正"

两个特效用**独立 tween 并行运行**（不互相阻塞），时序短促（跳动 0.08+0.12s，扭曲 0.04+0.04+0.08s），不干扰基础飘字的上浮+淡出。

## Approach

### 1. 创建 ImpactConfig 静态配置类

```gdscript
class_name ImpactConfig

const LIGHT_THRESHOLD := 10
const HEAVY_THRESHOLD := 20

## 按伤害数值分档返回打击感参数
static func get_params(amount: int) -> Dictionary:
    if amount < LIGHT_THRESHOLD:
        return {"scale_peak": 1.2, "rotation": 0.05, "shake_amp": 2.0, "shake_dur": 0.1}
    elif amount <= HEAVY_THRESHOLD:
        return {"scale_peak": 1.4, "rotation": 0.1, "shake_amp": 5.0, "shake_dur": 0.2}
    else:
        return {"scale_peak": 1.6, "rotation": 0.15, "shake_amp": 10.0, "shake_dur": 0.3}
```

### 2. 飘字跳动+扭曲特效函数

```gdscript
## 给飘字 Label 施加跳动(scale 脉冲)+扭曲(rotation 抖动)特效，按 amount 分档强度
static func apply_text_effect(label: Label, amount: int, tween_owner: Node) -> void:
    var params := get_params(amount)
    var peak := float(params.scale_peak)
    var rot := float(params.rotation)
    var rot_dir := 1.0 if randf() > 0.5 else -1.0
    # 跳动：scale 脉冲（SINE 上升 + ELASTIC 回弹）
    var scale_tween := tween_owner.create_tween()
    scale_tween.tween_property(label, "scale", Vector2(peak, peak), 0.08).set_trans(Tween.TRANS_SINE)
    scale_tween.tween_property(label, "scale", Vector2.ONE, 0.12).set_trans(Tween.TRANS_ELASTIC)
    # 扭曲：rotation 抖动（偏正 → 偏反 → 归零）
    var rot_tween := tween_owner.create_tween()
    rot_tween.tween_property(label, "rotation", rot_dir * rot, 0.04)
    rot_tween.tween_property(label, "rotation", -rot_dir * rot * 0.5, 0.04)
    rot_tween.tween_property(label, "rotation", 0.0, 0.08)
```

### 3. 在飘字创建后调用特效

```gdscript
# 在 show_damage_number 中，创建 Label 并启动上浮 tween 后：
ImpactConfig.apply_text_effect(damage_label, amount, root_node)
```

### 4. 屏幕震动按分档触发

```gdscript
# 在 show_damage_number 开头（仅伤害类型）：
if kind == "damage" and screen_shake:
    var params := ImpactConfig.get_params(amount)
    screen_shake.shake(float(params.shake_amp), float(params.shake_dur))
```

## Faster Next Time

- **分档阈值用常量**（`LIGHT_THRESHOLD`/`HEAVY_THRESHOLD`），方便全局调整，不要硬编码在 if 条件里
- **参数集中在 `get_params` 返回 Dictionary**，新增特效参数（如粒子数量、音效音量）只需扩字段，调用方无需改签名
- **跳动用 `TRANS_SINE` + `TRANS_ELASTIC` 组合**：SINE 上升平滑、ELASTIC 回弹有"弹性"感，比线性更有冲击力
- **扭曲方向随机**（`randf() > 0.5 ? 1 : -1`）：避免所有飘字都往同一方向歪，视觉更自然
- **两个特效用独立 tween**：不要串到一个同一个 tween 里，否则跳动会等扭曲完成才开始，失去并行冲击感
- **特效时序要短**：总时长 0.16-0.2s，长于 0.3s 会显得拖沓，打击感反而削弱
- **`scale` 初始值必须为 `Vector2.ONE`**：若 Label 之前被改过 scale，脉冲峰值会叠加错误，调用前先 `label.scale = Vector2.ONE`
- **震动只对伤害类型触发**（`kind == "damage"`），治疗/护甲不震动，避免正向反馈也晃屏

## Applicability Boundaries

- **适用**：Godot 4.x 回合制/卡牌/RPG 战斗，伤害数值离散且可按阈值分档
- **适用**：需要打击感强度与伤害数值正相关的场景
- **不适用**：实时动作游戏（如 ARPG/ACT）——连续高频受击时分档切换会抖动不连贯，应用连续函数（如 `intensity = amount * factor`）而非分档
- **不适用**：伤害数值范围极小（如只有 1-5）——分档无意义，直接用固定参数
- **不适用**：伤害数值范围极大且分布不均（如 1-9999）——三档不够，需改为对数分档或更多档位
- **边界**：`TRANS_ELASTIC` 在 Godot 4.x 中回弹会略超目标值（overshoot），若飘字 scale 过大可能短暂超出容器边界，`scale_peak ≤ 1.6` 通常安全
- **边界**：分档阈值（10/20）针对基础伤害 5-30 的卡牌战斗设计；若项目伤害量级不同，需重新标定阈值

## Evidence or Examples

- 项目 `card`（Godot 4.7 卡牌 Roguelike）的实现：
  - `scripts/battle/impact_config.gd`：`class_name ImpactConfig`，`get_params(amount)` 返回三档参数，`apply_text_effect(label, amount, tween_owner)` 施加跳动+扭曲
  - `scripts/battle/ui_controller.gd` 的 `show_damage_number`：创建飘字后调 `ImpactConfig.apply_text_effect`，开头按 `kind == "damage"` 触发 `screen_shake.shake(amp, dur)`
  - `scripts/ui/enemy_ui.gd` 的 `show_damage_number`：同样接入 `ImpactConfig.apply_text_effect`
- 用户决策：分档方式选"按伤害数值分档"（<10 轻 / 10-20 中 / >20 重），阈值可调
- 用户决策：全屏切换不做快捷键，默认窗口模式（与打击感无关，同 session 其他决策）
- 参数调优依据：基础伤害 5-15、暴击 20-30、Boss 技能 30+，阈值 10/20 使普攻多落轻/中档、暴击落重档