## UIStyle —— 全局 UI 样式助手（Autoload）
## 提供统一的配色、星云背景、面板/按钮/标题等样式助手，供纯代码构建的界面复用。
## 主题本身由 res://ui/theme.tres 提供（project.godot 的 gui/theme/custom 全局应用）。
extends Node

# ============================ 配色 ============================
const COLOR_PANEL := Color(0.06, 0.07, 0.13, 0.94)
const COLOR_PANEL_BORDER := Color(0.32, 0.32, 0.52, 0.7)
const COLOR_GOLD_BRIGHT := Color(1.0, 0.85, 0.5)
const COLOR_TEXT := Color(0.9, 0.88, 0.85)

# ====================== 稀有度分级（统一来源） ======================
## 稀有度边框/角标/宝石颜色。所有 UI（卡牌、牌组配置、战前选择、遗物）统一引用此字典，
## 避免此前 3 处定义互不一致的问题。
const RARITY_COLORS := {
	"basic": Color(0.6, 0.6, 0.6),
	"common": Color(0.8, 0.8, 0.8),
	"uncommon": Color(0.3, 0.8, 0.5),
	"rare": Color(0.35, 0.6, 1.0),
	"epic": Color(0.7, 0.4, 0.95),
}

## 稀有度中文名（角标/筛选显示）
const RARITY_CN := {
	"basic": "基础",
	"common": "普通",
	"uncommon": "罕见",
	"rare": "稀有",
	"epic": "史诗",
}

## 稀有度排序权重（用于牌组排序/筛选）
const RARITY_ORDER := {
	"basic": 0,
	"common": 1,
	"uncommon": 2,
	"rare": 3,
	"epic": 4,
}

## 卡牌类型中文名
const CARD_TYPE_CN := {
	"attack": "攻击",
	"skill": "技能",
	"power": "能力",
}

# ====================== 通用语义文本色板 ======================
## 语义化文本颜色，用于数值浮动、buff 描述、UI 提示等场景。
## 引用方式：UIStyle.text_color("positive") 等。
const TEXT_COLORS := {
	"default": Color(0.9, 0.88, 0.85),    ## 默认正文
	"positive": Color(0.3, 0.85, 0.45),   ## 增益/治疗/护甲 — 绿
	"negative": Color(1.0, 0.35, 0.35),   ## 减益/伤害/扣血 — 红
	"info": Color(0.4, 0.7, 1.0),         ## 提示/能量 — 蓝
	"warn": Color(1.0, 0.75, 0.3),        ## 警告/注意 — 橙
	"gold": Color(1.0, 0.85, 0.5),        ## 强调/金币 — 金
	"muted": Color(0.62, 0.62, 0.7),      ## 次要/禁用 — 灰
}


## 取稀有度颜色，未知 rarity 回退到 basic 灰。
static func rarity_color(rarity: String) -> Color:
	return RARITY_COLORS.get(rarity, RARITY_COLORS["basic"])


## 取稀有度中文名，未知 rarity 原样返回。
static func rarity_cn(rarity: String) -> String:
	return RARITY_CN.get(rarity, rarity)


## 取适合做标题（卡牌/遗物名称）的颜色：
## uncommon 及以上用稀有度色突出，basic/common 用默认亮文本色保证可读。
static func rarity_name_color(rarity: String) -> Color:
	match rarity:
		"uncommon", "rare", "epic":
			return RARITY_COLORS[rarity]
		_:
			return COLOR_TEXT


## 取语义文本颜色，未知 key 回退到 default。
static func text_color(key: String) -> Color:
	return TEXT_COLORS.get(key, COLOR_TEXT)

# ====================== 星云背景资源 ======================
const NEBULA_BLUE: Array[String] = [
	"res://assets/Large 1024x1024/Blue Nebula/Blue_Nebula_01-1024x1024.png",
	"res://assets/Large 1024x1024/Blue Nebula/Blue_Nebula_02-1024x1024.png",
	"res://assets/Large 1024x1024/Blue Nebula/Blue_Nebula_03-1024x1024.png",
	"res://assets/Large 1024x1024/Blue Nebula/Blue_Nebula_04-1024x1024.png",
	"res://assets/Large 1024x1024/Blue Nebula/Blue_Nebula_05-1024x1024.png",
	"res://assets/Large 1024x1024/Blue Nebula/Blue_Nebula_06-1024x1024.png",
	"res://assets/Large 1024x1024/Blue Nebula/Blue_Nebula_07-1024x1024.png",
	"res://assets/Large 1024x1024/Blue Nebula/Blue_Nebula_08-1024x1024.png",
]

const NEBULA_GREEN: Array[String] = [
	"res://assets/Large 1024x1024/Green Nebula/Green_Nebula_01-1024x1024.png",
	"res://assets/Large 1024x1024/Green Nebula/Green_Nebula_02-1024x1024.png",
	"res://assets/Large 1024x1024/Green Nebula/Green_Nebula_03-1024x1024.png",
	"res://assets/Large 1024x1024/Green Nebula/Green_Nebula_04-1024x1024.png",
	"res://assets/Large 1024x1024/Green Nebula/Green_Nebula_05-1024x1024.png",
	"res://assets/Large 1024x1024/Green Nebula/Green_Nebula_06-1024x1024.png",
	"res://assets/Large 1024x1024/Green Nebula/Green_Nebula_07-1024x1024.png",
	"res://assets/Large 1024x1024/Green Nebula/Green_Nebula_08-1024x1024.png",
]

const NEBULA_PURPLE: Array[String] = [
	"res://assets/Large 1024x1024/Purple Nebula/Purple_Nebula_01-1024x1024.png",
	"res://assets/Large 1024x1024/Purple Nebula/Purple_Nebula_02-1024x1024.png",
	"res://assets/Large 1024x1024/Purple Nebula/Purple_Nebula_03-1024x1024.png",
	"res://assets/Large 1024x1024/Purple Nebula/Purple_Nebula_04-1024x1024.png",
	"res://assets/Large 1024x1024/Purple Nebula/Purple_Nebula_05-1024x1024.png",
	"res://assets/Large 1024x1024/Purple Nebula/Purple_Nebula_06-1024x1024.png",
	"res://assets/Large 1024x1024/Purple Nebula/Purple_Nebula_07-1024x1024.png",
	"res://assets/Large 1024x1024/Purple Nebula/Purple_Nebula_08-1024x1024.png",
]

const STARFIELDS: Array[String] = [
	"res://assets/Large 1024x1024/Starfields/Starfield_01-1024x1024.png",
	"res://assets/Large 1024x1024/Starfields/Starfield_02-1024x1024.png",
	"res://assets/Large 1024x1024/Starfields/Starfield_03-1024x1024.png",
	"res://assets/Large 1024x1024/Starfields/Starfield_04-1024x1024.png",
	"res://assets/Large 1024x1024/Starfields/Starfield_05-1024x1024.png",
	"res://assets/Large 1024x1024/Starfields/Starfield_06-1024x1024.png",
	"res://assets/Large 1024x1024/Starfields/Starfield_07-1024x1024.png",
	"res://assets/Large 1024x1024/Starfields/Starfield_08-1024x1024.png",
]

## 每个屏幕固定使用的背景（保证不同界面有不同的星云观感）
const SCREEN_BG: Dictionary = {
	"menu": "res://art_assets/backgrounds/menu_bg.png",
	"battle": "res://art_assets/backgrounds/battle_bg.png",
	"map": "res://art_assets/backgrounds/battle_bg.png",
	"character_select": "res://art_assets/backgrounds/menu_bg.png",
	"character_creation": "res://art_assets/backgrounds/menu_bg.png",
	"reward": "res://art_assets/backgrounds/battle_bg.png",
	"relic_reward": "res://art_assets/backgrounds/battle_bg.png",
	"game_over": "res://art_assets/backgrounds/gameover_bg.png",
}

var _texture_cache: Dictionary = {}

# ====================== 背景 ======================

func background_for(screen: String) -> Texture2D:
	var path: String = SCREEN_BG.get(screen, SCREEN_BG["menu"])
	return _load_texture(path)



func _paths_for_kind(kind: String) -> Array:
	match kind:
		"blue": return NEBULA_BLUE
		"green": return NEBULA_GREEN
		"purple": return NEBULA_PURPLE
		"starfield", "star": return STARFIELDS
		"any":
			var all: Array = []
			all.append_array(NEBULA_BLUE)
			all.append_array(NEBULA_GREEN)
			all.append_array(NEBULA_PURPLE)
			all.append_array(STARFIELDS)
			return all
	return []


func _load_texture(path: String) -> Texture2D:
	if _texture_cache.has(path):
		return _texture_cache[path]
	var tex: Texture2D = load(path) as Texture2D
	if tex == null:
		push_warning("UIStyle: 无法加载背景纹理 " + path)
		return null
	_texture_cache[path] = tex
	return tex


## 给一个 Control 添加星云背景 + 暗色蒙版（插入到最底层，保证上层内容可读）。
## 返回背景 TextureRect（上层蒙版为 overlay）。
func add_background(parent: Control, screen: String, dim: float = 0.2) -> TextureRect:
	var tex := background_for(screen)
	var bg := TextureRect.new()
	bg.name = "NebulaBackground"
	if tex:
		bg.texture = tex
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(bg)
	parent.move_child(bg, 0)

	var overlay := ColorRect.new()
	overlay.name = "NebulaOverlay"
	overlay.color = Color(0.02, 0.025, 0.05, dim)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(overlay)
	parent.move_child(overlay, 1)

	return bg

# ====================== 面板 / 按钮 / 标题 ======================

func panel_style(bg: Color = COLOR_PANEL, border: Color = COLOR_PANEL_BORDER, radius: int = 12, border_w: int = 1) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_corner_radius_all(radius)
	s.border_width_left = border_w
	s.border_width_top = border_w
	s.border_width_right = border_w
	s.border_width_bottom = border_w
	s.set_content_margin_all(12)
	return s



## 主行动按钮（金色实心 CTA）：返回 normal / hover / pressed 三态样式
func primary_styles() -> Dictionary:
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.85, 0.66, 0.28, 0.95)
	normal.border_color = Color(1.0, 0.85, 0.5, 1.0)
	normal.border_width_left = 1
	normal.border_width_top = 1
	normal.border_width_right = 1
	normal.border_width_bottom = 1
	normal.set_corner_radius_all(10)
	normal.content_margin_left = 20
	normal.content_margin_right = 20
	normal.content_margin_top = 12
	normal.content_margin_bottom = 12
	normal.shadow_color = Color(0, 0, 0, 0.4)
	normal.shadow_size = 6
	normal.shadow_offset = Vector2(0, 3)

	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(1.0, 0.8, 0.4, 1.0)

	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(0.6, 0.45, 0.16, 1.0)

	return {"normal": normal, "hover": hover, "pressed": pressed}


func style_primary_button(btn: Button) -> Button:
	var st := primary_styles()
	btn.add_theme_stylebox_override("normal", st["normal"])
	btn.add_theme_stylebox_override("hover", st["hover"])
	btn.add_theme_stylebox_override("pressed", st["pressed"])
	btn.add_theme_stylebox_override("focus", st["normal"])
	btn.add_theme_color_override("font_color", Color(0.1, 0.08, 0.04, 1))
	btn.add_theme_color_override("font_hover_color", Color(0.1, 0.08, 0.04, 1))
	btn.add_theme_color_override("font_pressed_color", Color(1, 0.95, 0.85, 1))
	btn.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.3))
	btn.add_theme_constant_override("outline_size", 1)
	btn.add_theme_font_size_override("font_size", 18)
	return btn


## 移除按钮的盒式背景与内边距（用于扁平小徽章，如 buff 图标），
## 避免被全局按钮样式撑大、破坏小尺寸布局。
func strip_button_box(btn: Button) -> void:
	btn.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	btn.add_theme_stylebox_override("hover", StyleBoxEmpty.new())
	btn.add_theme_stylebox_override("pressed", StyleBoxEmpty.new())
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())


# ====================== 4.7 Offset Transform 动画 ======================
## 给按钮注入悬停放大/点击挤压动画（基于 4.7 Control.offset_transform_*）。
## 纯视觉（offset_transform_visual_only 默认 true），Container 内缩放不挤动兄弟节点。
## 可重复调用，已注入则跳过。
func attach_button_anim(btn: Button, hover_scale: Vector2 = Vector2(1.08, 1.08),
		press_scale: Vector2 = Vector2(0.94, 0.94),
		hover_time: float = 0.12, press_time: float = 0.05) -> Button:
	if btn.get_meta("anim_attached", false):
		return btn
	btn.set_meta("anim_attached", true)
	btn.offset_transform_enabled = true
	btn.set_meta("anim_hover_scale", hover_scale)
	btn.set_meta("anim_press_scale", press_scale)
	btn.set_meta("anim_hover_time", hover_time)
	btn.set_meta("anim_press_time", press_time)
	btn.set_meta("anim_hovered", false)
	btn.mouse_entered.connect(_on_anim_mouse_entered.bind(btn))
	btn.mouse_exited.connect(_on_anim_mouse_exited.bind(btn))
	btn.button_down.connect(_on_anim_button_down.bind(btn))
	btn.button_up.connect(_on_anim_button_up.bind(btn))
	return btn


func _on_anim_mouse_entered(btn: Button) -> void:
	btn.set_meta("anim_hovered", true)
	_anim_tween_scale(btn, btn.get_meta("anim_hover_scale", Vector2(1.08, 1.08)),
		btn.get_meta("anim_hover_time", 0.12))


func _on_anim_mouse_exited(btn: Button) -> void:
	btn.set_meta("anim_hovered", false)
	_anim_tween_scale(btn, Vector2.ONE, btn.get_meta("anim_hover_time", 0.12))


func _on_anim_button_down(btn: Button) -> void:
	_anim_tween_scale(btn, btn.get_meta("anim_press_scale", Vector2(0.94, 0.94)),
		btn.get_meta("anim_press_time", 0.05))
	play_press_ripple(btn)


func _on_anim_button_up(btn: Button) -> void:
	var target: Vector2 = btn.get_meta("anim_hover_scale", Vector2(1.08, 1.08)) if btn.get_meta("anim_hovered", false) else Vector2.ONE
	_anim_tween_scale(btn, target, btn.get_meta("anim_press_time", 0.08))


func _anim_tween_scale(btn: Button, target: Vector2, duration: float) -> void:
	if btn.has_meta("anim_tween"):
		var old: Variant = btn.get_meta("anim_tween")
		if old is Tween and old.is_valid():
			old.kill()
	var tw: Tween = btn.create_tween()
	tw.tween_property(btn, "offset_transform_scale", target, duration) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	btn.set_meta("anim_tween", tw)


## 滑入：从 from_offset 偏移位置 + 淡入（offset_transform_position → 0, modulate:a → 1）。返回 Tween。
func slide_in(control: Control, from_offset: Vector2 = Vector2(0, 80),
		duration: float = 0.3, delay: float = 0.0) -> Tween:
	control.offset_transform_enabled = true
	control.offset_transform_position = from_offset
	control.modulate.a = 0.0
	control.visible = true
	var tw: Tween = control.create_tween()
	if delay > 0.0:
		tw.tween_interval(delay)
	tw.tween_property(control, "offset_transform_position", Vector2.ZERO, duration) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.parallel().tween_property(control, "modulate:a", 1.0, duration)
	return tw


## 错峰滑入：多个控件依次出现，第 i 个延迟 i*stagger。返回 Tween 数组。
func stagger_in(controls: Array, from_offset: Vector2 = Vector2(0, 80),
		duration: float = 0.3, stagger: float = 0.06) -> Array:
	var tweens: Array = []
	for i in controls.size():
		tweens.append(slide_in(controls[i], from_offset, duration, float(i) * stagger))
	return tweens


## 滑出：到 to_offset + 淡出，结束后 visible=false。返回 Tween。
func slide_out(control: Control, to_offset: Vector2 = Vector2(0, 80),
		duration: float = 0.3) -> Tween:
	control.offset_transform_enabled = true
	control.visible = true
	var tw: Tween = control.create_tween()
	tw.tween_property(control, "offset_transform_position", to_offset, duration) \
		.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_CUBIC)
	tw.parallel().tween_property(control, "modulate:a", 0.0, duration)
	tw.tween_callback(func(): control.visible = false)
	return tw


## 按钮消失动画：向下压扁（pivot 底部）+ 横向拉伸 + 淡出。用于场景切换/一次性按钮消失。
func play_button_vanish(btn: Control, duration: float = 0.2) -> void:
	if not is_instance_valid(btn):
		return
	btn.offset_transform_enabled = true
	btn.offset_transform_pivot_ratio = Vector2(0.5, 1.0)
	if btn.has_meta("vanish_tween"):
		var oldv: Variant = btn.get_meta("vanish_tween")
		if oldv is Tween and oldv.is_valid():
			oldv.kill()
	var tw: Tween = btn.create_tween()
	tw.tween_property(btn, "offset_transform_scale", Vector2(1.15, 0.0), duration) \
		.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_CUBIC)
	tw.parallel().tween_property(btn, "modulate:a", 0.0, duration)
	btn.set_meta("vanish_tween", tw)


## 一次性按钮消失：禁用按钮 + 播放消失动画（压缩+粒子），动画完成后调用 on_done。
## 用于按一次即消失的按钮（如宝箱打开、营地休息），可复用。
func play_one_shot_disappear(btn: Control, on_done: Callable = Callable()) -> void:
	if not is_instance_valid(btn):
		if on_done.is_valid():
			on_done.call()
		return
	if btn.has_meta("oneshot_done") and btn.get_meta("oneshot_done", false):
		return
	btn.set_meta("oneshot_done", true)
	play_button_vanish(btn, 0.2)
	spawn_shards(btn)
	var tw: Tween = get_tree().create_tween()
	tw.tween_interval(0.2)
	if on_done.is_valid():
		tw.tween_callback(on_done)


## 碎片飞散：从按钮中心向随机方向飞出小色块，淡出+旋转，无素材依赖。
func spawn_shards(btn: Control, count: int = 12) -> void:
	if not is_instance_valid(btn):
		return
	var layer: CanvasLayer = CanvasLayer.new()
	layer.layer = 99
	get_tree().root.add_child(layer)
	var center: Vector2 = get_viewport().get_mouse_position()
	var color: Color = _sample_button_color(btn)
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var duration := 0.45
	for i in count:
		var shard: ColorRect = ColorRect.new()
		var s := rng.randf_range(4.0, 9.0)
		shard.color = color
		shard.size = Vector2(s, s)
		shard.position = center - Vector2(s / 2.0, s / 2.0)
		shard.modulate.a = 1.0
		shard.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(shard)
		var angle := rng.randf_range(0.0, TAU)
		var dist := rng.randf_range(40.0, 110.0)
		var tw: Tween = shard.create_tween()
		tw.tween_property(shard, "position", center + Vector2.from_angle(angle) * dist - Vector2(s / 2.0, s / 2.0), duration) \
			.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
		tw.parallel().tween_property(shard, "modulate:a", 0.0, duration)
		tw.parallel().tween_property(shard, "rotation", rng.randf_range(-PI, PI), duration)
	var cleanup: Tween = get_tree().create_tween()
	cleanup.tween_interval(duration + 0.05)
	cleanup.tween_callback(layer.queue_free)


## 按下涟漪：从按钮中心扩散一个圆环 + 淡出。所有按钮按下时触发。
func play_press_ripple(btn: Control) -> void:
	if not is_instance_valid(btn):
		return
	var layer: CanvasLayer = CanvasLayer.new()
	layer.layer = 98
	get_tree().root.add_child(layer)
	var center: Vector2 = get_viewport().get_mouse_position()
	var size: float = minf(btn.size.x, btn.size.y)
	if size < 1.0:
		size = 20.0
	var ring: Panel = Panel.new()
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.5)
	sb.set_corner_radius_all(int(size))
	sb.set_content_margin_all(0)
	ring.add_theme_stylebox_override("panel", sb)
	ring.size = Vector2(size, size)
	ring.pivot_offset = Vector2(size / 2.0, size / 2.0)
	ring.position = center - Vector2(size / 2.0, size / 2.0)
	ring.modulate.a = 1.0
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(ring)
	var duration := 0.35
	var tw: Tween = ring.create_tween()
	tw.tween_property(ring, "scale", Vector2(2.2, 2.2), duration) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.parallel().tween_property(ring, "modulate:a", 0.0, duration)
	var cleanup: Tween = get_tree().create_tween()
	cleanup.tween_interval(duration + 0.05)
	cleanup.tween_callback(layer.queue_free)


func _sample_button_color(btn: Control) -> Color:
	var c: Color = btn.get_theme_color("font_color") if btn.has_theme_color("font_color") else Color(0.9, 0.85, 0.5)
	if c.a < 0.1:
		c = Color(0.9, 0.85, 0.5)
	return c

