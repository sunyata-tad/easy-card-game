## 统一角色槽位 UI：玩家与敌人共用同一组件。
## 简略显示：立绘 + 血条 + 能量圆点 + buff 栏。点击立绘弹出详细信息框。
class_name ActorSlot
extends Control

signal actor_clicked(actor)

var sprite: TextureRect = null
var shadow: ColorRect = null
var hp_bar: ProgressBar = null
var block_label: Label = null
var hp_label: Label = null
var energy_dots: HBoxContainer = null
var buff_bar: HBoxContainer = null

var actor = null
var is_player: bool = false
var original_scale: Vector2 = Vector2.ONE

const NORMAL_COLOR := Color.WHITE
const DEAD_COLOR := Color(0.5, 0.5, 0.5, 0.5)
const NO_STACK_BUFFS: Array = ["skip_attack", "ignore_block", "no_discard"]
const HP_FILL_COLOR := Color(0.85, 0.25, 0.25, 1)       ## 血条填充色（无盾，红）
const BLOCK_FILL_COLOR := Color(1.0, 1.0, 1.0, 1)       ## 血条填充色（有盾，白）
const BLOCK_BORDER_COLOR := Color(1.0, 1.0, 1.0, 1)     ## 血条外框色（有盾，白）
const BLOCK_LABEL_COLOR := Color(0.45, 0.75, 1.0, 1)    ## 护盾数字色（蓝）
const SHADOW_W_RATIO := 0.7                             ## 影子宽 = 角色宽 × 0.7（口径见 assets/bg/README.md）
const PENDING_ALPHA := 0.55                             ## 「下回合生效」标记的透明度（半透明 = 排队中）
## 立绘缺失时的纯色占位（外部贴图被删的兜底，见 doc/assets-layout.md；不是新美术）
const PLACEHOLDER_PLAYER_COLOR := Color(0.38, 0.46, 0.62, 0.9)
const PLACEHOLDER_ENEMY_COLOR := Color(0.52, 0.36, 0.5, 0.9)

var _hp_fill_style: StyleBoxFlat = null
var _battle_controller = null                           ## 延迟队列读取用（沿父节点找 BattleScene 根）

static var _buff_db: Dictionary = {}
var _buff_tooltip_panel: PanelContainer = null

func _ready():
	original_scale = scale
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)

func _resolve_nodes() -> void:
	sprite = get_node_or_null("Sprite")
	shadow = get_node_or_null("Shadow")
	hp_bar = get_node_or_null("HPBar")
	block_label = get_node_or_null("BlockLabel")
	hp_label = get_node_or_null("HPLabel")
	energy_dots = get_node_or_null("EnergyDots")
	buff_bar = get_node_or_null("BuffBar")

func setup(p_actor, p_is_player: bool = false) -> void:
	_resolve_nodes()
	actor = p_actor
	is_player = p_is_player
	if hp_bar:
		hp_bar.max_value = actor.max_hp
		hp_bar.value = actor.current_hp
		# per-instance 复制 fill stylebox，运行时改色/边框不串到其他 ActorSlot
		var base_style = hp_bar.get_theme_stylebox("fill")
		if base_style is StyleBoxFlat:
			_hp_fill_style = (base_style as StyleBoxFlat).duplicate()
			hp_bar.add_theme_stylebox_override("fill", _hp_fill_style)
	if hp_label:
		hp_label.add_theme_font_size_override("font_size", PixelStyle.FONT_BODY)
	if block_label:
		block_label.add_theme_font_size_override("font_size", PixelStyle.FONT_BODY)
		block_label.add_theme_color_override("font_color", BLOCK_LABEL_COLOR)
	_load_sprite()
	_layout_shadow.call_deferred()
	_connect_actor_signals()
	_update_energy_display()
	_update_buff_bar()
	_update_hp_display()


func _load_sprite() -> void:
	if sprite == null:
		return
	if is_player:
		var tex_path = "res://assets/pixel/player_fighter.png"
		if ResourceLoader.exists(tex_path):
			sprite.texture = load(tex_path)
			sprite.visible = true
		else:
			_use_placeholder(PLACEHOLDER_PLAYER_COLOR)
	else:
		if actor and actor.data and actor.data.art != "" and ResourceLoader.exists(actor.data.art):
			var tex = load(actor.data.art)
			if tex:
				sprite.texture = tex
				sprite.visible = true
				return
		_use_placeholder(PLACEHOLDER_ENEMY_COLOR)

## 美术缺失时用纯色块占位：不报错、不崩、不加载不存在的资源（外部贴图被删的兜底）
func _use_placeholder(color: Color) -> void:
	sprite.texture = _make_placeholder_texture(color)
	sprite.visible = true

## 现场生成一张纯色纹理（不落盘、不新增素材文件）
func _make_placeholder_texture(color: Color) -> Texture2D:
	var img := Image.create(28, 30, false, Image.FORMAT_RGBA8)
	img.fill(color)
	return ImageTexture.create_from_image(img)

## 影子：一块 2px 纯色暗条（颜色/高度写在 ActorSlot.tscn 的 Shadow 节点上）。
## 宽 = 角色宽 × 0.7，居中并落到 2px 网格；贴在槽底边
## （= 背景带子的脚底线，见 tools/art/gen_bg.py 的 LAYOUT.slot_feet_screen）。
func _layout_shadow() -> void:
	if shadow == null or sprite == null or not is_inside_tree():
		return
	if sprite.texture == null or not sprite.visible:
		shadow.visible = false
		return
	var slot_w: int = int(size.x)
	if slot_w < 8:
		shadow.visible = false
		return
	var w: int = int(float(slot_w) * SHADOW_W_RATIO)    # 60 -> 42
	w -= w % 2                                          # 宽取偶
	if int((slot_w - w) * 0.5) % 2 != 0:
		w -= 2                                          # 居中后起点也要是偶数，再退 2px（42 -> 40）
	var x: int = int((slot_w - w) * 0.5)                # 60,40 -> 10
	shadow.visible = true
	shadow.position = Vector2(x, size.y)
	shadow.size = Vector2(w, shadow.size.y)             # 高度不动，仍是场景里的 2px

func _connect_actor_signals() -> void:
	if actor == null:
		return
	if actor.has_signal("hp_changed"):
		actor.hp_changed.connect(_on_hp_changed)
	if actor.has_signal("block_changed"):
		actor.block_changed.connect(_on_block_changed)
	if actor.has_signal("energy_changed"):
		actor.energy_changed.connect(_on_energy_changed)
	if not is_player and actor.has_signal("enemy_died"):
		actor.enemy_died.connect(_animate_death)
	if actor.buff_manager:
		actor.buff_manager.buffs_changed.connect(_update_buff_bar)

func _on_hp_changed(_current: int, _maximum: int) -> void:
	_update_hp_display()
	_animate_damage()

func _on_block_changed(_amount: int) -> void:
	_update_hp_display()

func _on_energy_changed(_current: int, _maximum: int) -> void:
	_update_energy_display()

func _update_hp_display() -> void:
	if actor == null or hp_bar == null:
		return
	hp_bar.max_value = actor.max_hp
	hp_bar.value = actor.current_hp
	var has_block: bool = actor.block > 0
	# 血量数字：只显示「35/50」
	if hp_label:
		hp_label.text = "%d/%d" % [actor.current_hp, actor.max_hp]
	# 护盾数字：血量数字上方蓝色「+X」，有盾才显示
	if block_label:
		block_label.text = "+%d" % actor.block if has_block else ""
		block_label.visible = has_block
	# 像素血条：颜色直接传给它（有盾=白，无盾=红）
	if hp_bar and hp_bar.has_method("set_fill_color"):
		hp_bar.set_fill_color(BLOCK_FILL_COLOR if has_block else HP_FILL_COLOR, has_block)
	# 血条：有盾→白色填充+白色外框；无盾→红色填充无外框
	if _hp_fill_style:
		if has_block:
			_hp_fill_style.bg_color = BLOCK_FILL_COLOR
			_hp_fill_style.border_color = BLOCK_BORDER_COLOR
			_hp_fill_style.set_border_width_all(1)
		else:
			_hp_fill_style.bg_color = HP_FILL_COLOR
			_hp_fill_style.set_border_width_all(0)

## 外部调用：更新能量圆点（亮=可用, 灰=已用, 暗=未满）
func update_energy(available: int, maximum: int, used: int = 0) -> void:
	if energy_dots == null:
		return
	# 立即释放旧圆点（free 而非 queue_free），避免同帧内新圆点 add 后旧圆点仍可见占位导致残影
	for child in energy_dots.get_children():
		child.free()
	var unavailable = maxi(maximum - available - used, 0)
	for i in available:
		energy_dots.add_child(_create_energy_dot("lit"))
	for i in used:
		energy_dots.add_child(_create_energy_dot("used"))
	for i in unavailable:
		energy_dots.add_child(_create_energy_dot("dark"))

func _update_energy_display() -> void:
	if actor == null:
		return
	var bc = _get_battle_controller() if is_player else null
	var available := maxi(bc.turn_plan.available_energy(), 0) if bc else int(actor.energy)
	update_energy(available, actor.max_energy, actor.energy - available)

func _create_energy_dot(state: String) -> Control:
	var dot = Panel.new()
	var style = StyleBoxFlat.new()
	match state:
		"lit":
			style.bg_color = Color(0.95, 0.8, 0.3, 1.0)
			style.border_color = Color(1.0, 0.9, 0.5, 0.8)
		"used":
			style.bg_color = Color(0.4, 0.4, 0.45, 1.0)
		"dark":
			style.bg_color = Color(0.15, 0.15, 0.2, 1.0)
	style.set_corner_radius_all(3)
	style.border_width_top = 1
	style.border_width_bottom = 1
	style.border_width_left = 1
	style.border_width_right = 1
	dot.add_theme_stylebox_override("panel", style)
	dot.custom_minimum_size = Vector2(7, 7)
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return dot

func _update_buff_bar() -> void:
	if buff_bar == null or actor == null:
		return
	for child in buff_bar.get_children():
		child.free()
	if not actor.buff_manager:
		return
	for buff in actor.buff_manager.buffs:
		var info = _extract_buff_info(buff)
		if info.is_empty():
			continue
		buff_bar.add_child(_create_buff_label(info))
	# 待生效（下回合结算队列）：同样的图标/文字，半透明 + 「下回合」标注
	# 队列在下一回合开始结算时这些条目消失、变成上面的实 buff，自然"变实"
	for pending in _get_pending_buffs():
		var info = _extract_pending_buff_info(pending)
		if info.is_empty():
			continue
		buff_bar.add_child(_create_buff_label(info, true))

## 读「下回合结算队列」里该单位待生效的 buff（拿不到 battle_controller 时返回空）
func _get_pending_buffs() -> Array:
	var bc = _get_battle_controller()
	if bc == null or actor == null or not bc.has_method("get_pending_next_turn_buffs"):
		return []
	return bc.get_pending_next_turn_buffs(actor)

## 沿父节点向上找带 battle_controller 的节点（BattleScene 根）
func _get_battle_controller():
	if _battle_controller != null and is_instance_valid(_battle_controller):
		return _battle_controller
	var node = self
	while node != null:
		var bc = node.get("battle_controller")
		if bc != null:
			_battle_controller = bc
			return bc
		node = node.get_parent()
	return null

## 队列条目 {buff_id, stacks, duration} → 和 _extract_buff_info 同形的数据（名字/类型从 buffs.json 补）
func _extract_pending_buff_info(pending) -> Dictionary:
	if not (pending is Dictionary):
		return {}
	var buff_id: String = str(pending.get("buff_id", pending.get("id", "")))
	if buff_id.is_empty():
		return {}
	var data = _get_buff_data(buff_id)
	return {
		"id": buff_id,
		"name": str(data.get("name", buff_id)),
		"stacks": int(pending.get("stacks", 1)),
		"duration": int(pending.get("duration", 1)),
		"buff_type": str(data.get("buff_type", "buff")),
	}

func _extract_buff_info(buff) -> Dictionary:
	var stacks: int = 1
	var duration: int = 0
	var buff_id: String = ""
	var buff_name: String = ""
	var buff_type: String = "buff"
	if buff is BuffData:
		stacks = buff.stacks
		duration = buff.duration
		buff_id = buff.id
		buff_name = buff.name
		buff_type = buff.buff_type
	elif buff is Dictionary:
		stacks = buff.get("stacks", 1)
		duration = buff.get("duration", 0)
		buff_id = buff.get("id", buff.get("buff_id", ""))
		buff_name = buff.get("name", "")
		buff_type = buff.get("buff_type", "buff")
	else:
		return {}
	return {"id": buff_id, "name": buff_name, "stacks": stacks, "duration": duration, "buff_type": buff_type}

func _create_buff_label(info: Dictionary, pending: bool = false) -> Control:
	var buff_id: String = info.get("id", "")
	var stacks: int = info.get("stacks", 1)
	var duration: int = info.get("duration", 0)
	var symbol = _get_buff_symbol(buff_id)
	var color = _get_buff_color(buff_id)
	var show_stacks = not NO_STACK_BUFFS.has(buff_id)
	var btn = Button.new()
	if show_stacks:
		btn.text = "%s%d" % [symbol, stacks]
	else:
		btn.text = symbol
	if duration > 0:
		btn.text += "(%d)" % duration
	# 待生效：同一个标记加「下回合」小标注 + 半透明，提示"排队中，还没生效"
	if pending:
		btn.text += "·下回合"
		btn.modulate = Color(1, 1, 1, PENDING_ALPHA)
	btn.add_theme_font_size_override("font_size", PixelStyle.FONT_BODY)
	btn.add_theme_color_override("font_color", color)
	btn.add_theme_color_override("font_hover_color", color)
	btn.flat = true
	if UIStyle:
		UIStyle.strip_button_box(btn)
	btn.custom_minimum_size = Vector2(0, 10)
	btn.focus_mode = Control.FOCUS_NONE
	var tooltip_text: String
	if pending:
		var pending_desc = _get_buff_description(buff_id, stacks)
		if pending_desc.is_empty():
			pending_desc = _get_buff_symbol(buff_id)
		tooltip_text = "%s\n下回合开始生效（持续 %d 回合）" % [pending_desc, maxi(duration, 1)]
	else:
		tooltip_text = _get_buff_tooltip(buff_id, stacks, duration)
	if not tooltip_text.is_empty():
		btn.mouse_entered.connect(_on_buff_label_hovered.bind(tooltip_text, btn))
		btn.mouse_exited.connect(_on_buff_label_unhovered)
	return btn

func _on_buff_label_hovered(text: String, source: Control) -> void:
	_hide_buff_tooltip()
	_buff_tooltip_panel = PanelContainer.new()
	var style = StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.06, 0.1, 0.95)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(10)
	style.border_color = Color(0.5, 0.5, 0.6, 1.0)
	style.border_width_top = 1
	style.border_width_bottom = 1
	style.border_width_left = 1
	style.border_width_right = 1
	_buff_tooltip_panel.add_theme_stylebox_override("panel", style)
	var vbox = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	var lines = text.split("\n")
	for line in lines:
		var lbl = Label.new()
		lbl.text = line
		lbl.add_theme_font_size_override("font_size", PixelStyle.FONT_BODY)
		if line == lines[0]:
			lbl.add_theme_color_override("font_color", Color(1.0, 0.9, 0.5))
		else:
			lbl.add_theme_color_override("font_color", PixelStyle.TEXT_SECONDARY)
		vbox.add_child(lbl)
	_buff_tooltip_panel.add_child(vbox)
	var canvas = get_tree().root
	canvas.add_child(_buff_tooltip_panel)
	var gp = source.global_position
	var ts = _buff_tooltip_panel.get_combined_minimum_size()
	var vp_size = source.get_viewport_rect().size
	var px = gp.x + source.size.x + 6
	if px + ts.x > vp_size.x:
		px = gp.x - ts.x - 6
	var py = gp.y - 5
	if py + ts.y > vp_size.y:
		py = vp_size.y - ts.y - 5
	_buff_tooltip_panel.position = Vector2(px, py)
	_buff_tooltip_panel.z_index = 100

func _on_buff_label_unhovered() -> void:
	_hide_buff_tooltip()

func _hide_buff_tooltip() -> void:
	if _buff_tooltip_panel and is_instance_valid(_buff_tooltip_panel):
		_buff_tooltip_panel.queue_free()
	_buff_tooltip_panel = null

func _get_buff_tooltip(buff_id: String, stacks: int, duration: int) -> String:
	var desc = _get_buff_description(buff_id, stacks)
	if desc.is_empty():
		return ""
	var result = desc
	if duration > 0:
		result += "\n剩余 %d 回合" % duration
	elif duration == -1:
		result += "\n永久"
	return result

func _load_buff_db() -> void:
	if not _buff_db.is_empty():
		return
	var file = FileAccess.open("res://data/buffs.json", FileAccess.READ)
	if file:
		var json = JSON.parse_string(file.get_as_text())
		if json and json.has("buffs"):
			_buff_db = json["buffs"]
		file.close()

func _get_buff_data(buff_id: String) -> Dictionary:
	_load_buff_db()
	return _buff_db.get(buff_id, {})

func _get_buff_description(buff_id: String, stacks: int) -> String:
	var data = _get_buff_data(buff_id)
	if data.is_empty():
		return ""
	var bname = data.get("name", buff_id)
	var desc_template = data.get("description", "")
	var desc = desc_template.replace("{stacks}", str(stacks))
	var buff_type = data.get("buff_type", "buff")
	var type_label = "[增益]" if buff_type == "buff" else "[减益]" if buff_type == "debuff" else ""
	return "%s %s\n%s" % [type_label, bname, desc] if type_label != "" else "%s\n%s" % [bname, desc]

func _get_buff_symbol(buff_id: String) -> String:
	var data = _get_buff_data(buff_id)
	return data.get("symbol", "●")

func _get_buff_color(buff_id: String) -> Color:
	var data = _get_buff_data(buff_id)
	var hex = data.get("color", "#B3B3B3")
	return Color(hex)

func _on_mouse_entered():
	if actor and _is_alive():
		_animate_hover(true)

func _on_mouse_exited():
	if actor and _is_alive():
		_animate_hover(false)

func _is_alive() -> bool:
	if is_player:
		return not actor.is_dead
	return actor.is_alive()

func _animate_hover(hover: bool):
	var target_scale = Vector2(1.08, 1.08) if hover else original_scale
	var target_modulate = Color(1.1, 1.1, 1.0, 1.0) if hover else NORMAL_COLOR
	var tween = create_tween()
	tween.set_parallel(true)
	tween.tween_property(self, "scale", target_scale, 0.1)
	tween.tween_property(self, "modulate", target_modulate, 0.1)

func _animate_damage():
	var tween = create_tween()
	tween.tween_property(self, "modulate", Color(1.5, 0.3, 0.3, 1.0), 0.05)
	tween.tween_property(self, "modulate", NORMAL_COLOR, 0.15)

func _animate_death():
	var tween = create_tween()
	tween.set_parallel(true)
	tween.tween_property(self, "modulate", DEAD_COLOR, 0.5)
	tween.tween_property(self, "scale", Vector2(0.8, 0.8), 0.5)

func _gui_input(event: InputEvent):
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if actor and _is_alive():
			actor_clicked.emit(actor)
		accept_event()

func set_highlight_for_target(valid: bool):
	if valid:
		modulate = Color(1.2, 1.0, 0.8, 1.0)
		z_index = 10
	else:
		modulate = NORMAL_COLOR
		z_index = 0



## 飘字：伤害(红)/治疗(绿)/护甲(蓝)
func show_damage_number(amount: int, kind: String = "damage"):
	if amount <= 0:
		return
	var text: String
	var color: Color
	match kind:
		"heal":
			text = "+%d" % amount
			color = Color(0.35, 0.9, 0.45)
		"block":
			text = "+%d" % amount
			color = Color(0.45, 0.75, 1.0)
		_:
			text = "-%d" % amount
			color = Color.RED
	var damage_label = Label.new()
	damage_label.text = text
	damage_label.add_theme_color_override("font_color", color)
	damage_label.add_theme_font_size_override("font_size", PixelStyle.FONT_TITLE)
	damage_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	damage_label.position = Vector2(32, 0)
	add_child(damage_label)
	ImpactConfig.apply_text_effect(damage_label, amount, self)
	var tween = create_tween()
	tween.tween_property(damage_label, "position:y", -20, 1.8)
	tween.parallel().tween_property(damage_label, "modulate:a", 0.0, 0.3).set_delay(1.5)
	tween.tween_callback(damage_label.queue_free)