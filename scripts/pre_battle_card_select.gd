## 战斗前信息显示场景：左侧敌人信息 + 右侧我方卡组。
## 流程：地图请求战斗 → 本场景 → 编辑卡组/直接出战 → 进入战斗
##
## 布局口径（2026-12-06 重排，见 .dsh/work/T-20261206-ux-polish/design.md §2.2）：
##   顶栏 20,10 (1112×40)：标题 + 返回地图 + 出战
##   左栏 20,56  (400×586)：敌方信息（内部滚动，不撑破面板）
##   右栏 432,56 (700×586)：卡组标题行 30 + 3×3 九宫格 522（130×170 原尺寸，不缩放）
##   → 9 张一页显示完，不需要滚轮；卡组区只查看，编辑走「编辑卡组」。
extends Control

const DeckManager := preload("res://scripts/deck_manager.gd")
var _pending_enemies: Array = []     ## 待战斗的敌人列表
var _test_mode: bool = false

## UI节点
var _enemy_list: VBoxContainer
var _deck_grid: GridContainer
var _deck_count_label: Label
var _deck_hint_label: Label
var _confirm_btn: Button
var _back_btn: Button
var _tooltip_panels: Array = []               ## 悬浮时显示的独立关键词解释小框列表

## 版面常量（1152×648）
const TOPBAR := Rect2(20, 10, 1112, 40)
const LEFT_RECT := Rect2(20, 56, 400, 586)
const RIGHT_RECT := Rect2(432, 56, 700, 586)
const DECK_COLUMNS := 3
const DECK_V_SEP := 6
const DECK_H_SEP := 6
const E_DECK_SIZE := DeckManager.DECK_SIZE

func _ready() -> void:
	PixelScreenKit.apply_pixel_bg(self, "res://assets/draft/reward_bg_px.png")
	_build_ui()
	_refresh_all()
	_apply_pixel_skin()

## 接收数据（从GameManager.change_scene传入）
func receive_data(data: Dictionary) -> void:
	_pending_enemies = data.get("enemies", [])
	_test_mode = data.get("test_mode", false)
	call_deferred("_refresh_all")

## 构建UI
func _build_ui() -> void:
	# 背景
	var bg = ColorRect.new()
	bg.color = Color(0.04, 0.05, 0.08, 1.0)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	# ===== 顶栏：标题 + 返回 + 出战 =====
	var topbar = HBoxContainer.new()
	topbar.position = TOPBAR.position
	topbar.size = TOPBAR.size
	topbar.add_theme_constant_override("separation", 10)
	add_child(topbar)

	var title = Label.new()
	title.text = "战斗准备"
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", PixelStyle.GOLD_L)
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	topbar.add_child(title)

	var spacer = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	topbar.add_child(spacer)

	_back_btn = _make_button("返回地图", Vector2(96, 36))
	_back_btn.pressed.connect(_on_back)
	topbar.add_child(_back_btn)

	_confirm_btn = _make_button("出战", Vector2(120, 36))
	_confirm_btn.add_theme_font_size_override("font_size", 20)
	_confirm_btn.pressed.connect(_on_confirm)
	topbar.add_child(_confirm_btn)

	# ===== 左侧：敌人信息（内部滚动） =====
	var left_panel = PanelContainer.new()
	left_panel.position = LEFT_RECT.position
	left_panel.size = LEFT_RECT.size
	_apply_panel_style(left_panel, Color(0.5, 0.3, 0.3, 0.6))
	add_child(left_panel)
	var left_vbox = VBoxContainer.new()
	left_vbox.add_theme_constant_override("separation", 8)
	left_panel.add_child(left_vbox)
	var enemy_title = Label.new()
	enemy_title.text = "敌方信息"
	enemy_title.add_theme_font_size_override("font_size", 18)
	enemy_title.add_theme_color_override("font_color", PixelStyle.TEXT_DANGER)
	left_vbox.add_child(enemy_title)
	var enemy_scroll = ScrollContainer.new()
	enemy_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	enemy_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	enemy_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	left_vbox.add_child(enemy_scroll)
	_enemy_list = VBoxContainer.new()
	_enemy_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_enemy_list.add_theme_constant_override("separation", 10)
	enemy_scroll.add_child(_enemy_list)

	# ===== 右侧：我方卡组（3×3，一页显示完） =====
	var right_panel = PanelContainer.new()
	right_panel.position = RIGHT_RECT.position
	right_panel.size = RIGHT_RECT.size
	_apply_panel_style(right_panel, Color(0.3, 0.4, 0.5, 0.6))
	add_child(right_panel)
	var right_vbox = VBoxContainer.new()
	right_vbox.add_theme_constant_override("separation", 6)
	right_panel.add_child(right_vbox)

	var head_row = HBoxContainer.new()
	head_row.custom_minimum_size = Vector2(0, 30)
	head_row.add_theme_constant_override("separation", 10)
	right_vbox.add_child(head_row)

	var deck_title = Label.new()
	deck_title.text = "我方卡组"
	deck_title.add_theme_font_size_override("font_size", 18)
	deck_title.add_theme_color_override("font_color", PixelStyle.TEXT_INFO)
	deck_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head_row.add_child(deck_title)

	_deck_count_label = Label.new()
	_deck_count_label.text = "0/%d" % E_DECK_SIZE
	_deck_count_label.add_theme_font_size_override("font_size", 14)
	_deck_count_label.add_theme_color_override("font_color", PixelStyle.GOLD_L)
	_deck_count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head_row.add_child(_deck_count_label)

	_deck_hint_label = Label.new()
	_deck_hint_label.text = ""
	_deck_hint_label.add_theme_font_size_override("font_size", 12)
	_deck_hint_label.add_theme_color_override("font_color", PixelStyle.TEXT_DANGER)
	_deck_hint_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head_row.add_child(_deck_hint_label)

	var head_spacer = Control.new()
	head_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head_row.add_child(head_spacer)

	var edit_btn = _make_button("编辑卡组", Vector2(96, 30))
	edit_btn.pressed.connect(_on_edit_deck)
	head_row.add_child(edit_btn)

	# 3×3 网格：整体居中（网格本身 402 宽，右栏内宽 680）
	var grid_center = CenterContainer.new()
	grid_center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid_center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_vbox.add_child(grid_center)
	_deck_grid = GridContainer.new()
	_deck_grid.columns = DECK_COLUMNS
	_deck_grid.add_theme_constant_override("h_separation", DECK_H_SEP)
	_deck_grid.add_theme_constant_override("v_separation", DECK_V_SEP)
	grid_center.add_child(_deck_grid)

## 统一按钮：显式尺寸，交给 skin_tree(resize=false) 只换皮
func _make_button(text: String, min_size: Vector2) -> Button:
	var btn = Button.new()
	btn.text = text
	btn.custom_minimum_size = min_size
	btn.add_theme_font_size_override("font_size", PixelStyle.FONT_BODY)
	UIStyle.attach_button_anim(btn)
	return btn

func _apply_panel_style(panel: PanelContainer, border_color: Color) -> void:
	var style = StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.07, 0.1, 0.9)
	style.border_width_left = 2
	style.border_width_top = 2
	style.border_width_right = 2
	style.border_width_bottom = 2
	style.border_color = border_color
	style.set_corner_radius_all(8)
	style.content_margin_left = 10
	style.content_margin_top = 8
	style.content_margin_right = 10
	style.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", style)

## 刷新所有显示
func _refresh_all() -> void:
	_refresh_enemy_info()
	_refresh_my_deck()

## 刷新敌人信息（不含卡组）
func _refresh_enemy_info() -> void:
	if _enemy_list == null:
		return
	for child in _enemy_list.get_children():
		child.queue_free()
	if _pending_enemies.is_empty():
		var empty = Label.new()
		empty.text = "（无敌人）"
		empty.add_theme_color_override("font_color", PixelStyle.TEXT_SECONDARY)
		_enemy_list.add_child(empty)
		return
	for entry in _pending_enemies:
		# 地图编组战斗传的是 Dictionary（id + x/y），先解析成 EnemyData；纯 EnemyData 原样用
		var enemy_data = entry
		if entry is Dictionary:
			enemy_data = GameData.enemy_database.get_enemy(str(entry.get("id", "")))
			if enemy_data == null:
				continue
		var card = PanelContainer.new()
		_apply_enemy_card_style(card)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var vbox = VBoxContainer.new()
		vbox.add_theme_constant_override("separation", 3)
		card.add_child(vbox)
		# 敌人名称
		var name_label = Label.new()
		name_label.text = enemy_data.name
		name_label.add_theme_font_size_override("font_size", 16)
		name_label.add_theme_color_override("font_color", PixelStyle.TEXT_DANGER)
		vbox.add_child(name_label)
		# 血量
		var hp_label = Label.new()
		hp_label.text = "生命值: %d" % enemy_data.max_hp
		hp_label.add_theme_font_size_override("font_size", 13)
		hp_label.add_theme_color_override("font_color", PixelStyle.TEXT_DANGER)
		vbox.add_child(hp_label)

		# 描述/被动
		if enemy_data.description != "":
			var desc_label = Label.new()
			desc_label.text = enemy_data.description
			desc_label.add_theme_font_size_override("font_size", 12)
			desc_label.add_theme_color_override("font_color", PixelStyle.TEXT_SECONDARY)
			desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			desc_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			vbox.add_child(desc_label)
		_enemy_list.add_child(card)

func _apply_enemy_card_style(card: PanelContainer) -> void:
	var style = StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.06, 0.08, 0.85)
	style.border_width_left = 1
	style.border_width_top = 1
	style.border_width_right = 1
	style.border_width_bottom = 1
	style.border_color = Color(0.6, 0.3, 0.3, 0.7)
	style.set_corner_radius_all(6)
	style.content_margin_left = 10
	style.content_margin_top = 8
	style.content_margin_right = 10
	style.content_margin_bottom = 8
	card.add_theme_stylebox_override("panel", style)


## 刷新我方卡组：固定 9 格（3×3），有卡放卡、没卡放空槽
func _refresh_my_deck() -> void:
	if _deck_grid == null:
		return
	for child in _deck_grid.get_children():
		_deck_grid.remove_child(child)
		child.queue_free()
	var deck := GameData.get_deck()
	var check := DeckManager.validate_battle_deck(deck)
	var total := deck.size()
	for i in E_DECK_SIZE:
		if i < total and deck[i] is CardData:
			_deck_grid.add_child(_create_deck_card_preview(deck[i]))
		else:
			_deck_grid.add_child(_create_empty_slot())
	if _deck_count_label:
		_deck_count_label.text = "%d/%d" % [total, E_DECK_SIZE]
		_deck_count_label.add_theme_color_override("font_color",
			Color(1.0, 0.85, 0.4) if check.valid else Color(1.0, 0.45, 0.4))
	if _deck_hint_label:
		_deck_hint_label.text = check.error
	if _confirm_btn:
		_confirm_btn.disabled = not check.valid
		_confirm_btn.tooltip_text = check.error

## 空槽：和卡同尺寸（130×170），九宫格形状不变
func _create_empty_slot() -> Control:
	var panel := Panel.new()
	panel.custom_minimum_size = Vector2(HandLayoutPresets.CARD_WIDTH, HandLayoutPresets.CARD_HEIGHT)
	panel.size = panel.custom_minimum_size
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.05, 0.07, 0.55)
	style.border_width_left = 1
	style.border_width_top = 1
	style.border_width_right = 1
	style.border_width_bottom = 1
	style.border_color = Color(0.28, 0.28, 0.34, 0.5)
	style.set_corner_radius_all(4)
	panel.add_theme_stylebox_override("panel", style)
	var label := Label.new()
	label.text = "空"
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", PixelStyle.TEXT_DIM)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.set_anchors_preset(Control.PRESET_FULL_RECT)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(label)
	return panel

## 创建卡组卡牌预览：直接复用 Card.tscn（1.0 倍 = 130×170），和手牌同一套渲染
func _create_deck_card_preview(card: CardData) -> Control:
	var holder := CardUI.make_preview(card)
	holder.set_meta("card_data", card)
	holder.mouse_entered.connect(_on_deck_card_hover_entered.bind(holder))
	holder.mouse_exited.connect(_on_deck_card_hover_exited)
	return holder

## 悬浮时显示卡牌关键词独立解释小框（每个关键词/buff 一个，与手牌/卡组配置一致）
func _on_deck_card_hover_entered(panel: Control) -> void:
	_hide_card_tooltip()
	var card: Variant = panel.get_meta("card_data") if panel.has_meta("card_data") else null
	if card == null or not (card is CardData):
		return
	var panels = CardInfoBox.create_tooltip_panels(card, panel.global_position, panel.size, get_viewport_rect().size)
	for p in panels:
		get_tree().root.add_child(p)
		p.z_index = 120
	_tooltip_panels = panels

func _on_deck_card_hover_exited() -> void:
	_hide_card_tooltip()

func _hide_card_tooltip() -> void:
	CardInfoBox.free_tooltip_panels(_tooltip_panels)

## 编辑卡组：进入卡组编辑界面（返回时回到本界面）
func _on_edit_deck() -> void:
	TransitionManager.transition(GameManager.go_to_deck_config_from_prebattle.bind(_pending_enemies, _test_mode), null)

## 确认出战
func _on_confirm() -> void:
	request_battle_deploy()

## 语义入口：出战（harness act 与 UI 点击同一条链）
func request_battle_deploy() -> Dictionary:
	if _confirm_btn == null or not is_instance_valid(_confirm_btn):
		return {"ok": false, "code": "wrong_state"}
	var check := DeckManager.validate_battle_deck(GameData.get_deck())
	if not check.valid:
		_refresh_my_deck()
		return {"ok": false, "code": "disabled", "error": check.error}
	TransitionManager.transition(GameManager.start_battle.bind(_pending_enemies, _test_mode), _confirm_btn)
	return {"ok": true, "code": "ok"}

## 返回地图
func _on_back() -> void:
	var cached = SaveManager.get_cached_map_state()
	var map_id = cached.get("map_id", "endless")
	if map_id == "test_map" or map_id == "test":
		map_id = "endless"
	TransitionManager.transition(GameManager.go_to_map.bind(map_id, cached), null)


## 换皮（只改样式，不改布局：resize=false 保住按钮尺寸）
func _apply_pixel_skin() -> void:
	await get_tree().process_frame
	PixelScreenKit.skin_tree(self, 0.0, 0.0, false)
