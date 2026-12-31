---
id: 2026-11-03-godot-stylebox-shared-resource-per-instance-duplicate
title: Godot StyleBox 在 .tscn 中是共享 sub_resource——多实例引用同一资源时修改一个会污染所有实例，需 duplicate() 出 per-instance 副本
category: coding-pattern
nature: pitfall
created_at: 2026-11-03T13:40:07
updated_at: 2026-11-03T13:40:07
tags: [godot, StyleBox, sub_resource, shared-resource, per-instance, duplicate, ui-theme, state-pollution]
keywords: [godot, StyleBoxFlat, StyleBoxTexture, sub_resource, shared-resource, per-instance, duplicate, theme_override_styles, bg_color, 共享串色, 状态污染, ProgressBar, fill, 血条变色, instance-isolation, resource-reference-semantics]
problem_patterns: [multiple-instances-share-one-stylebox-subresource, modify-one-instance-stylebox-pollutes-all, theme-override-points-to-shared-resource]
source_sessions: [ses_e602ca596ffe2yZTyVLSBNrlEg]
project: card
severity: medium
quality_score: 82
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-29-energy-dots-three-state-display
  - 2026-10-30-database-getter-return-shared-reference
  - 2026-11-02-ui-semantic-color-palette-progressive-migration
---

# Godot StyleBox 在 .tscn 中是共享 sub_resource——多实例引用同一资源时修改一个会污染所有实例，需 duplicate() 出 per-instance 副本

## Scenario

在 `.tscn` 场景文件中，`StyleBoxFlat` / `StyleBoxTexture` 等样式资源以 `[sub_resource]` 形式定义，节点通过 `theme_override_styles/fill = SubResource("StyleBoxFlat_hp")` 引用。当该场景被**多次实例化**（如 `actor_slot_scene.instantiate()` 为每个敌人/玩家创建槽位），所有实例的 `theme_override_styles/fill` **指向同一个 sub_resource 对象**（Godot 资源是引用语义）。

此时若在某个实例的代码中修改 StyleBox 属性（如 `stylebox.bg_color = Color.BLUE` 让血条变盾色），**所有实例的同名样式都会一起变色**——因为它们共享同一个资源对象。表现为"改了一个槽位血条颜色，全场所有槽位血条都变色"。

典型触发条件：需要 per-instance 视觉状态（如某个敌人有盾时血条染蓝、其他敌人无盾保持红色），通过 `theme_override_styles` 修改 StyleBox 属性实现。

## Key Signals

1. **批量串色**：修改一个 UI 实例的样式属性后，其他实例的同部位也变了色，且无法通过"只改这一个实例"避免。
2. **.tscn 中样式是 sub_resource 而非 ext_resource**：`[sub_resource type="StyleBoxFlat" id="StyleBoxFlat_hp"]` 在场景文件内定义，被多个节点引用。
3. **代码里直接拿到样式引用并改属性**：`var stylebox = hp_bar.get_theme_stylebox("fill"); stylebox.bg_color = Color.BLUE`——这里 `stylebox` 是共享引用。
4. **现象与实例数量相关**：只有一个实例时看不出问题（没有其他实例被污染）；多实例时才暴露。

**误导线索**：会怀疑"是不是信号连错对象了""是不是 update 函数遍历了所有槽位"，实际是资源引用语义导致的状态共享。

## Essence

**Godot 资源（Resource）是引用语义，不是值语义**。`.tscn` 中的 `[sub_resource]` 在场景加载时创建一个 Resource 对象，所有引用该 sub_resource 的节点共享同一个对象。`get_theme_stylebox("fill")` 返回的是这个共享对象的引用，修改其属性会反映到所有引用者。

这与"节点属性是 per-instance 的"不同：节点的 `position`、`modulate` 等是实例属性，每个节点独立；但 `theme_override_styles` 指向的 Resource 是共享的。

**解决方法**：修改前先 `duplicate()` 出 per-instance 副本，再设置回该实例：

```gdscript
var shared_stylebox = hp_bar.get_theme_stylebox("fill")
var instance_stylebox = shared_stylebox.duplicate()  # per-instance 副本
instance_stylebox.bg_color = Color.BLUE
hp_bar.add_theme_stylebox_override("fill", instance_stylebox)
```

这样每个实例有独立的 StyleBox 对象，互不污染。

## Approach

### 1. 判断是否需要 duplicate()

```
需要 duplicate() 的条件：
- 该场景会被多次实例化（instantiate() 调用多次）
- 实例间需要独立的样式状态（不同颜色/边框/圆角）
- 代码里动态修改 StyleBox 属性

不需要 duplicate() 的条件：
- 场景只实例化一次（全局唯一 UI）
- 所有实例样式永远一致（静态样式，不动态改）
- 只改节点的非资源属性（position/modulate/visible 等）
```

### 2. per-instance 样式修改模板

```gdscript
# ❌ 直接改共享资源，污染所有实例
func _update_hp_color():
    var stylebox = hp_bar.get_theme_stylebox("fill") as StyleBoxFlat
    stylebox.bg_color = Color.BLUE if has_block() else Color.RED

# ✅ duplicate 出 per-instance 副本再改
func _update_hp_color():
    var base_stylebox = hp_bar.get_theme_stylebox("fill") as StyleBoxFlat
    var instance_stylebox = base_stylebox.duplicate() as StyleBoxFlat
    instance_stylebox.bg_color = Color.BLUE if has_block() else Color.RED
    hp_bar.add_theme_stylebox_override("fill", instance_stylebox)
```

### 3. 缓存 per-instance 副本避免每次重建

若样式频繁更新（如血条每帧变色），每次 `duplicate()` 有开销。可在 `setup()` 时为每个实例创建一次副本并缓存：

```gdscript
var _hp_stylebox: StyleBoxFlat  # per-instance 缓存

func setup():
    var base = hp_bar.get_theme_stylebox("fill") as StyleBoxFlat
    _hp_stylebox = base.duplicate() as StyleBoxFlat
    hp_bar.add_theme_stylebox_override("fill", _hp_stylebox)

func _update_hp_color():
    _hp_stylebox.bg_color = Color.BLUE if has_block() else Color.RED
    # 无需再次 add_theme_stylebox_override，已设置过引用
```

### 4. 静态检查

```
1. grep "get_theme_stylebox\|theme_override_styles" scripts/ 找到所有动态样式修改点
2. 对每个修改点，确认其所在场景是否被多次实例化
3. 若多次实例化且修改 StyleBox 属性 → 必须有 duplicate()
4. 若无 duplicate() → 标记为共享串色风险
```

## Faster Next Time

- **看到 `get_theme_stylebox()` 返回值被改属性直接警觉**：返回的是共享引用，改前必须 `duplicate()`。
- **区分节点属性 vs 资源属性**：节点属性（position/modulate/scale）per-instance 独立，改了不影响其他实例；资源属性（StyleBox.bg_color / Texture 等）共享，改了污染所有引用者。
- **.tscn 里 sub_resource vs ext_resource 都是共享引用**：sub_resource 在场景内定义，ext_resource 从外部文件加载，两者都是引用语义。多个节点引用同一个 ext_resource 的 StyleBox 也有同样问题。
- **设计原则：per-instance 视觉状态用 duplicate() 或独立资源**：不要指望"只改这一个实例"能自动隔离，资源引用语义不会自动复制。
- **与 `2026-10-30-database-getter-return-shared-reference` 同构**：那是 getter 返回内部引用导致调用方污染数据库状态，本条是 get_theme_stylebox 返回共享引用导致修改污染其他实例——根因都是"引用语义未做防御性复制"。
- **只在 setup 时 duplicate 一次并缓存**：避免每次样式更新都 duplicate 的开销。

## Applicability Boundaries

**适用**：
- Godot 4.x（3.x 同理）；.tscn 中 StyleBox 以 sub_resource 定义并被多节点引用。
- 场景被多次实例化，实例间需要独立样式状态。
- 代码动态修改 StyleBox 属性（颜色/边框/圆角/纹理等）。

**不适用**：
- 场景只实例化一次（全局唯一 UI）——共享无污染对象。
- 样式静态不变，所有实例永远一致——无需 duplicate，直接用共享资源。
- 只改节点非资源属性（position/modulate/visible）——这些是 per-instance 的，无共享问题。
- 用 `theme_override_colors/font_color` 等非资源 override——这些是值类型，per-instance 独立。

**边界**：
- `duplicate()` 默认是浅复制；StyleBox 的属性都是值类型（Color/float/int），浅复制足够。若 StyleBox 引用了其他 Resource（如 StyleBoxTexture 引用 Texture），浅复制后 Texture 仍共享——但 Texture 通常只读不改，共享无妨。
- `add_theme_stylebox_override` 会替换该实例的样式引用，不影响其他实例的引用——这是隔离的关键。
- 若在 `_ready()` 之前（如 `setup()` 中）duplicate，需确认 `hp_bar` 节点已就绪（`get_theme_stylebox` 能取到值）。

## Evidence or Examples

项目 `card`（Godot 4.x 卡牌战斗游戏）血条有盾变色（2026-11-03）：

- **场景定义**：`scenes/ActorSlot.tscn:17-22` 定义 `[sub_resource type="StyleBoxFlat" id="StyleBoxFlat_hp"]`，`bg_color = Color(0.85, 0.25, 0.25, 1)`（红色）。
- **节点引用**：`scenes/ActorSlot.tscn:61` `HPBar` 节点 `theme_override_styles/fill = SubResource("StyleBoxFlat_hp")`。
- **多次实例化**：`scripts/battle/ui_controller.gd` 中 `actor_slot_scene.instantiate()` 为每个敌人+玩家创建 ActorSlot 实例，所有实例的 HPBar.fill 指向同一个 StyleBoxFlat_hp 对象。
- **需求**：有盾时血条染蓝 `Color(0.45, 0.75, 1.0)`，盾归零恢复红。若直接改 `get_theme_stylebox("fill").bg_color`，所有槽位血条会一起变蓝/红。
- **修复**：`scripts/ui/actor_slot.gd` 的 `_update_hp_display()` 中 `var stylebox = hp_bar.get_theme_stylebox("fill").duplicate() as StyleBoxFlat; stylebox.bg_color = ...; hp_bar.add_theme_stylebox_override("fill", stylebox)`，每个实例独立 StyleBox。
- **同类经验**：`2026-10-30-database-getter-return-shared-reference` 是同一"引用语义未防御性复制"模式在数据库 getter 上的体现。