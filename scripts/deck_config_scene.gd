## 卡组配置：管理（新建/保存/删除/切换）+ 编辑（右键加卡/去卡）。
##
## 口径（2026-12-06 重排，见 .dsh/work/T-20261206-ux-polish/design.md §2.1）：
## - 卡组名 = 文件名；已选卡组时**直接点保存就保存**，不需要重新输入名字；
## - 新建不输入名字时自动取「卡组 N」；
## - 保存 / 出战同一条校验：正好 9 张；
## - 删除二次确认；带未保存改动离开、切换、新建都会先问；
## - 顶栏一行动作，左栏只放 3×3 九宫格，右栏筛选 + 卡库（4 列）。
extends Control

var card_database: CardDatabase
var deck_manager: Node

## ===== 卡组状态 =====
var _deck_id: String = ""            ## 已保存卡组的文件名；"" = 还没落盘的新卡组
var _cards: Dictionary = {}          ## card_id -> count（当前编辑内容）
var _saved_name: String = ""         ## 最近一次保存/载入的名字
var _saved_cards: Dictionary = {}    ## 最近一次保存/载入的内容
var _return_ctx: Dictionary = {}     ## 从战斗前进来的上下文（from_prebattle/enemies/test_mode）
var _dialog: ConfirmationDialog = null

@onready var name_input: LineEdit = $TopBar/NameInput
@onready var deck_name_dropdown: OptionButton = $TopBar/DeckNameDropdown
@onready var deck_grid: GridContainer = $MainArea/LeftPanel/LeftVBox/DeckScroll/DeckGrid
@onready var library_grid: GridContainer = $MainArea/RightPanel/RightVBox/LibScroll/LibraryGrid
@onready var search_input: LineEdit = $MainArea/RightPanel/RightVBox/FilterRow/SearchInput
@onready var filter_type: OptionButton = $MainArea/RightPanel/RightVBox/FilterRow/FilterType
@onready var filter_rarity: OptionButton = $MainArea/RightPanel/RightVBox/FilterRow/FilterRarity
@onready var filter_tag: OptionButton = $MainArea/RightPanel/RightVBox/FilterRow/FilterTag
@onready var deck_count_label: Label = $MainArea/LeftPanel/LeftVBox/DeckHeader/DeckCountLabel
@onready var dirty_label: Label = $MainArea/LeftPanel/LeftVBox/DeckHeader/DirtyLabel
@onready var status_label: Label = $StatusLabel
@onready var filter_unlocked_only: CheckBox = $MainArea/RightPanel/RightVBox/FilterRow/FilterUnlockedOnly

var all_card_ids: Array = []

var _detail_panel: Panel = null
var _detail_big_card: Control = null
var _detail_tags: Label = null
var _detail_info_box: PanelContainer = null
var _tooltip_panels: Array = []               ## 悬浮时显示的独立关键词解释小框列表

const DECK_SIZE := 9
const LIBRARY_COLUMNS := 4
## 引擎用的声明标签，不当作"词条"显示给玩家（主人：不做分类显示，靠卡面设计）
const HIDDEN_TAGS := ["NoClash", "NoDice"]

const TAG_CN := {
	"Attack": "攻击",
	"Basic": "基础",
	"Skill": "技能",
	"Common": "普通",
	"Rare": "稀有",
	"Epic": "史诗",
	"Unique": "唯一",
	"Debuff": "减益",
	"Innate": "固有",
	"Retain": "保留",
	"Exhaust": "消耗",
	"PermanentExhaust": "永久消耗",
	"Constant": "恒常",
	"UniqueNoDup": "独一",
	"Derived": "衍生",
	"NoClash": "不参与对拼",
	"NoDice": "不占骰位",
}


func _ready():
	PixelScreenKit.apply_pixel_bg(self, "res://assets/draft/deck_bg_px.png")
	card_database = GameData.card_database
	var dm_script = load("res://scripts/deck_manager.gd")
	deck_manager = dm_script.new()
	add_child(deck_manager)
	CardPoolManager.unlock_all_cards()
	_build_all_card_ids()
	_build_ui()
	_build_detail_panel()
	_refresh_dropdown()
	_refresh_library()
	_load_initial_deck()
	call_deferred("_apply_pixel_skin")

## 打开时直接载入最近保存的卡组（没有才开新卡组）：已选卡组时点「保存」就能存，不用再输名字
func _load_initial_deck() -> void:
	var names: Array = deck_manager.get_all_deck_names()
	if not names.is_empty():
		_do_load_deck(str(names[0]))
	else:
		_do_start_new_deck()

## 从 GameManager.change_scene 传入（战斗前进入时带着敌人列表，返回时回到战斗准备）
func receive_data(data: Dictionary) -> void:
	_return_ctx = data
	if data.get("from_prebattle", false):
		_load_battle_deck()


func _build_all_card_ids() -> void:
	all_card_ids = card_database.get_all_card_ids()
	all_card_ids.erase("_模板_卡牌名")
	all_card_ids.erase("模板示例")
	var filtered: Array = []
	for cid in all_card_ids:
		var c = card_database.get_card(cid)
		if c and not c.has_tag("Derived") and c.type in ["attack", "skill", "power"]:
			filtered.append(cid)
	all_card_ids = filtered


func _build_ui():
	if UIStyle:
		UIStyle.add_background(self, "menu", 0.35)
		var bg = get_node_or_null("Background")
		if bg:
			bg.visible = false

	var back_btn = $TopBar/BackButton
	back_btn.pressed.connect(_on_back)
	if UIStyle:
		UIStyle.attach_button_anim(back_btn)

	var new_btn = $TopBar/NewButton
	new_btn.pressed.connect(func(): _start_new_deck(true))
	if UIStyle:
		UIStyle.attach_button_anim(new_btn)

	var save_btn = $TopBar/SaveButton
	save_btn.pressed.connect(_on_save)
	if UIStyle:
		UIStyle.attach_button_anim(save_btn)

	var delete_btn = $TopBar/DeleteButton
	delete_btn.pressed.connect(_on_delete)
	if UIStyle:
		UIStyle.attach_button_anim(delete_btn)

	name_input.text_changed.connect(func(_t): _update_dirty_ui())
	name_input.text_submitted.connect(func(_t): _on_save())
	deck_name_dropdown.item_selected.connect(_on_deck_selected)
	filter_type.item_selected.connect(_on_filter_changed)
	filter_rarity.item_selected.connect(_on_filter_changed)
	filter_tag.item_selected.connect(_on_filter_changed)
	search_input.text_changed.connect(_on_search_changed)
	filter_unlocked_only.toggled.connect(_on_filter_changed)
	_fix_checkbox_style(filter_unlocked_only)
	library_grid.columns = LIBRARY_COLUMNS


func _fix_checkbox_style(cb: CheckBox) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.12, 0.13, 0.18, 0.9)
	style.set_corner_radius_all(4)
	style.set_content_margin_all(4)
	style.border_color = Color(0.5, 0.5, 0.6, 0.6)
	style.border_width_top = 1
	style.border_width_bottom = 1
	style.border_width_left = 1
	style.border_width_right = 1
	cb.add_theme_stylebox_override("normal", style)
	cb.add_theme_stylebox_override("hover", style)
	cb.add_theme_stylebox_override("pressed", style)
	cb.add_theme_stylebox_override("hover_pressed", style)
	cb.add_theme_color_override("font_color", PixelStyle.TEXT_SECONDARY)
	cb.add_theme_color_override("font_hover_color", Color(0.95, 0.95, 1.0))


# ============================================================================
# 卡组状态
# ============================================================================

## 从战斗前进入：把当前战斗卡组读进编辑区（还没落盘，_deck_id 为空）
func _load_battle_deck() -> void:
	_cards.clear()
	for card in GameData.get_deck():
		_cards[card.id] = _cards.get(card.id, 0) + 1
	_deck_id = ""
	name_input.text = "战斗卡组"
	_saved_name = name_input.text          # 刚载入 = 无改动，不能一进来就显示「未保存」
	_saved_cards = _cards.duplicate()
	_refresh_deck_display()
	_refresh_library()
	_update_dirty_ui()
	_refresh_dropdown()
	_show_status("")

## 新建；有未保存改动时先问
func _start_new_deck(prompt: bool) -> void:
	if prompt and _is_dirty():
		_confirm("当前卡组有未保存的改动，新建会丢失。继续？", _do_start_new_deck, _restore_dropdown)
	else:
		_do_start_new_deck()

func _do_start_new_deck() -> void:
	_cards.clear()
	_deck_id = ""
	_saved_name = ""
	_saved_cards = {}
	name_input.text = deck_manager.next_default_name()
	_refresh_deck_display()
	_refresh_library()
	_update_dirty_ui()
	_refresh_dropdown()
	_show_status("")

## 是否和最近一次保存/载入不一致（名字或内容）
func _is_dirty() -> bool:
	if name_input.text.strip_edges() != _saved_name:
		return true
	return not _dict_equal(_cards, _saved_cards)

func _dict_equal(a: Dictionary, b: Dictionary) -> bool:
	if a.size() != b.size():
		return false
	for k in a.keys():
		if not b.has(k) or int(b[k]) != int(a[k]):
			return false
	return true

func _update_dirty_ui() -> void:
	if dirty_label:
		dirty_label.visible = _is_dirty()
	var total := 0
	for v in _cards.values():
		total += int(v)
	if deck_count_label:
		deck_count_label.text = "卡组 %d/%d" % [total, DECK_SIZE]
		var col := Color(0.4, 1.0, 0.45) if total == DECK_SIZE else Color(1.0, 0.45, 0.4)
		deck_count_label.add_theme_color_override("font_color", col)


# ============================================================================
# 卡组动作：保存 / 删除 / 切换
# ============================================================================

func _on_save() -> void:
	var deck_name := name_input.text.strip_edges()
	if deck_name == "":
		deck_name = deck_manager.next_default_name()
		name_input.text = deck_name
	var name_err: String = deck_manager.name_error(deck_name)
	if name_err != "":
		_show_status(name_err, true)
		return
	var validation: Dictionary = deck_manager.validate_deck(_cards_to_array())
	if not validation.get("valid", false):
		_show_status(str(validation.get("error", "卡组不合法")), true)
		return
	if deck_name != _deck_id and deck_manager.deck_exists(deck_name):
		_confirm("已存在同名卡组「%s」，覆盖？" % deck_name, _do_save.bind(deck_name), _restore_dropdown)
		return
	_do_save(deck_name)

func _do_save(deck_name: String) -> void:
	var res: Dictionary = deck_manager.save_deck(deck_name, _cards_to_array())
	if not res.get("ok", false):
		_show_status(str(res.get("error", "保存失败")), true)
		return
	_deck_id = deck_name
	_saved_name = deck_name
	_saved_cards = _cards.duplicate()
	_refresh_dropdown()
	_update_dirty_ui()
	_show_status("卡组「%s」已保存" % deck_name)

func _on_delete() -> void:
	if _deck_id == "":
		_show_status("请先选择一个已保存的卡组", true)
		return
	_confirm("删除卡组「%s」？此操作不可撤销。" % _deck_id, _do_delete)

func _do_delete() -> void:
	var deck_name := _deck_id
	if deck_manager.delete_deck(deck_name):
		_show_status("卡组「%s」已删除" % deck_name)
		_do_start_new_deck()
		_refresh_dropdown()
	else:
		_show_status("删除失败", true)

func _on_deck_selected(index: int) -> void:
	if index <= 0:
		return
	var deck_name := deck_name_dropdown.get_item_text(index)
	if deck_name == _deck_id and not _is_dirty():
		return
	if _is_dirty():
		_confirm("当前卡组有未保存的改动，切换会丢失。继续？", _do_load_deck.bind(deck_name), _restore_dropdown)
	else:
		_do_load_deck(deck_name)

func _do_load_deck(deck_name: String) -> void:
	var data: Dictionary = deck_manager.load_deck(deck_name)
	if data.is_empty():
		_show_status("卡组「%s」读取失败" % deck_name, true)
		_refresh_dropdown()
		return
	_deck_id = deck_name
	_cards.clear()
	for entry in data.get("cards", []):
		var cid := str(entry.get("card_id", ""))
		var cnt := int(entry.get("count", 0))
		if cid != "" and cnt > 0:
			_cards[cid] = cnt
	_saved_name = deck_name
	_saved_cards = _cards.duplicate()
	name_input.text = deck_name
	_refresh_deck_display()
	_refresh_library()
	_update_dirty_ui()
	_refresh_dropdown()
	_show_status("已载入「%s」" % deck_name)

func _refresh_dropdown() -> void:
	deck_name_dropdown.clear()
	deck_name_dropdown.add_item("（未选择）", 0)
	var idx := 1
	var selected_idx := 0
	for n in deck_manager.get_all_deck_names():
		deck_name_dropdown.add_item(n, idx)
		if n == _deck_id:
			selected_idx = idx
		idx += 1
	deck_name_dropdown.select(selected_idx)

func _restore_dropdown() -> void:
	_refresh_dropdown()


# ============================================================================
# 返回
# ============================================================================

func _on_back() -> void:
	if _is_dirty():
		_confirm("有未保存的改动，仍要返回吗？", _do_back)
	else:
		_do_back()

func _do_back() -> void:
	# 从战斗前进入时，把编辑结果写回战斗卡组
	if _return_ctx.get("from_prebattle", false):
		_apply_deck_to_battle()
	TransitionManager.transition(GameManager.back_from_deck_config)

## 把当前编辑的卡组写回 GameData.player_deck（供战斗前→战斗使用）
func _apply_deck_to_battle() -> void:
	var card_db = GameData.card_database
	var deck_list: Array = []
	var card_ids = _cards.keys()
	_sort_card_ids(card_ids)
	for card_id in card_ids:
		var count = _cards[card_id]
		for _i in range(count):
			var card = card_db.get_card(card_id)
			if card:
				deck_list.append(card)
	GameData.player_deck = deck_list


# ============================================================================
# 卡牌数据 / 九宫格显示
# ============================================================================

func _cards_to_array() -> Array:
	var ids := _cards.keys()
	_sort_card_ids(ids)
	var out: Array = []
	for cid in ids:
		var cnt := int(_cards[cid])
		if cnt > 0:
			out.append({"card_id": cid, "count": cnt})
	return out

func _sort_card_ids(ids: Array) -> Array:
	ids.sort_custom(func(a, b):
		var ca = card_database.get_card(a)
		var cb = card_database.get_card(b)
		if ca == null or cb == null:
			return false
		var ra = UIStyle.RARITY_ORDER.get(ca.rarity, 99)
		var rb = UIStyle.RARITY_ORDER.get(cb.rarity, 99)
		if ra != rb:
			return ra < rb
		var ta = UIStyle.CARD_TYPE_CN.get(ca.type, ca.type)
		var tb = UIStyle.CARD_TYPE_CN.get(cb.type, cb.type)
		if ta != tb:
			return ta < tb
		return ca.name < cb.name
	)
	return ids

func _refresh_deck_display() -> void:
	for child in deck_grid.get_children():
		deck_grid.remove_child(child)
		child.queue_free()
	var all_cards: Array = []
	var card_ids = _cards.keys()
	_sort_card_ids(card_ids)
	for card_id in card_ids:
		var count = _cards[card_id]
		if count <= 0:
			continue
		var card = card_database.get_card(card_id)
		if card == null:
			continue
		for _i in range(count):
			all_cards.append(card)
	for i in DECK_SIZE:
		if i < all_cards.size():
			deck_grid.add_child(_create_small_card_widget(all_cards[i], 0, false, false))
		else:
			deck_grid.add_child(_create_empty_deck_slot())
	_update_dirty_ui()

## 创建空的卡组槽位（九宫格占位，和卡同尺寸 130×170）
func _create_empty_deck_slot() -> Control:
	var panel = Panel.new()
	panel.custom_minimum_size = Vector2(HandLayoutPresets.CARD_WIDTH, HandLayoutPresets.CARD_HEIGHT)
	var style = StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.05, 0.07, 0.6)
	style.border_width_left = 1
	style.border_width_top = 1
	style.border_width_right = 1
	style.border_width_bottom = 1
	style.border_color = Color(0.3, 0.3, 0.35, 0.5)
	style.set_corner_radius_all(4)
	panel.add_theme_stylebox_override("panel", style)
	var label = Label.new()
	label.text = "空"
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", PixelStyle.TEXT_DIM)
	label.horizontal_alignment = 1
	label.vertical_alignment = 1
	label.set_anchors_preset(Control.PRESET_FULL_RECT)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(label)
	return panel

func _create_small_card_widget(card: CardData, _count: int, is_library: bool = false, is_locked: bool = false) -> Control:
	# 网格卡：直接复用 Card.tscn（1.0 = 130×170），和手牌同一套渲染
	var holder := CardUI.make_preview(card)
	holder.set_meta("card_data", card)
	holder.set_meta("card_id", card.id)
	holder.gui_input.connect(_on_card_widget_input.bind(card.id, is_library, is_locked))
	if not is_locked:
		holder.mouse_entered.connect(_on_card_hover_entered.bind(holder))
		holder.mouse_exited.connect(_on_card_hover_exited.bind(holder))
	return holder


# ============================================================================
# 卡库
# ============================================================================

func _get_filtered_card_ids() -> Array:
	var result: Array = []
	var type_filter = filter_type.get_selected_id()
	var rarity_filter = filter_rarity.get_selected_id()
	var tag_filter = filter_tag.get_selected_id()
	var search_text = search_input.text.to_lower()
	var unlocked_only = filter_unlocked_only.button_pressed

	for card_id in all_card_ids:
		var card = card_database.get_card(card_id)
		if card == null:
			continue
		if unlocked_only and not CardPoolManager.has_card(card_id):
			continue
		if type_filter > 0:
			var type_cn = filter_type.get_item_text(type_filter)
			if UIStyle.CARD_TYPE_CN.get(card.type, card.type) != type_cn:
				continue
		if rarity_filter > 0:
			var rarity_cn = filter_rarity.get_item_text(rarity_filter)
			if UIStyle.RARITY_CN.get(card.rarity, card.rarity) != rarity_cn:
				continue
		if tag_filter > 0:
			var tag_cn = filter_tag.get_item_text(tag_filter)
			var matched = false
			for t in card.tags:
				if TAG_CN.get(t, t) == tag_cn:
					matched = true
					break
			if not matched:
				continue
		if search_text != "":
			var name_match = card.name.to_lower().find(search_text) >= 0
			var desc_match = card.description.to_lower().find(search_text) >= 0
			if not name_match and not desc_match:
				continue
		result.append(card_id)
	return result

func _on_filter_changed(_arg: Variant = null) -> void:
	_refresh_library()

func _on_search_changed(_text: String) -> void:
	_refresh_library()

func _refresh_library() -> void:
	_populate_filter_options()
	for child in library_grid.get_children():
		library_grid.remove_child(child)
		child.queue_free()
	library_grid.columns = LIBRARY_COLUMNS
	var ids = _get_filtered_card_ids()
	_sort_card_ids(ids)
	for card_id in ids:
		var card = card_database.get_card(card_id)
		if card == null:
			continue
		var is_locked = not CardPoolManager.has_card(card_id)
		var widget = _create_small_card_widget(card, _cards.get(card_id, 0), true, is_locked)
		library_grid.add_child(widget)

func _populate_filter_options() -> void:
	var types: Array = []
	var rarities: Array = []
	var tags: Array = []
	for card_id in all_card_ids:
		var card = card_database.get_card(card_id)
		if card == null:
			continue
		var type_cn = UIStyle.CARD_TYPE_CN.get(card.type, card.type)
		if not types.has(type_cn):
			types.append(type_cn)
		var rarity_cn = UIStyle.RARITY_CN.get(card.rarity, card.rarity)
		if not rarities.has(rarity_cn):
			rarities.append(rarity_cn)
		for t in card.tags:
			var tag_cn = TAG_CN.get(t, t)
			if HIDDEN_TAGS.has(t):
				continue
			if not tags.has(tag_cn):
				tags.append(tag_cn)
	types.sort()
	rarities.sort_custom(func(a, b): return UIStyle.RARITY_ORDER.get(a, 99) < UIStyle.RARITY_ORDER.get(b, 99))
	tags.sort()
	_rebuild_option_button(filter_type, "全部类型", types)
	_rebuild_option_button(filter_rarity, "全部稀有度", rarities)
	_rebuild_option_button(filter_tag, "全部词条", tags)

func _rebuild_option_button(btn: OptionButton, all_text: String, options: Array) -> void:
	var selected_idx = btn.get_selected_id()
	var selected_text = btn.get_item_text(selected_idx) if selected_idx > 0 else ""
	btn.clear()
	btn.add_item(all_text, 0)
	var idx = 1
	for opt in options:
		btn.add_item(opt, idx)
		if opt == selected_text:
			btn.select(idx)
		idx += 1
	if selected_idx == 0 or selected_text == "":
		btn.select(0)


# ============================================================================
# 加卡 / 去卡 / 悬浮 / 详情
# ============================================================================

func _on_card_hover_entered(panel: Control):
	panel.offset_transform_enabled = true
	panel.z_index = 10
	if panel.has_meta("hover_tween"):
		var old: Variant = panel.get_meta("hover_tween")
		if old is Tween and old.is_valid():
			old.kill()
	var tw: Tween = panel.create_tween()
	tw.tween_property(panel, "offset_transform_scale", Vector2(1.08, 1.08), 0.1) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	panel.set_meta("hover_tween", tw)
	_show_card_tooltip(panel)

func _on_card_hover_exited(panel: Control):
	_hide_card_tooltip()
	panel.z_index = 0
	if panel.has_meta("hover_tween"):
		var old: Variant = panel.get_meta("hover_tween")
		if old is Tween and old.is_valid():
			old.kill()
	var tw: Tween = panel.create_tween()
	tw.tween_property(panel, "offset_transform_scale", Vector2.ONE, 0.1) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	panel.set_meta("hover_tween", tw)

## 悬浮时显示卡牌关键词独立解释小框（每个关键词/buff 一个，与手牌/骰子一致）
func _show_card_tooltip(panel: Control) -> void:
	_hide_card_tooltip()
	var card: Variant = panel.get_meta("card_data") if panel.has_meta("card_data") else null
	if card == null or not (card is CardData):
		return
	var panels = CardInfoBox.create_tooltip_panels(card, panel.global_position, panel.size, get_viewport_rect().size)
	for p in panels:
		get_tree().root.add_child(p)
		p.z_index = 120
	_tooltip_panels = panels

func _hide_card_tooltip() -> void:
	CardInfoBox.free_tooltip_panels(_tooltip_panels)

func _on_card_widget_input(event: InputEvent, card_id: String, is_library: bool, is_locked: bool = false):
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_show_card_detail(card_id)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			if _detail_panel and _detail_panel.visible:
				_detail_panel.visible = false
			if is_locked:
				return
			if is_library:
				_add_card_to_deck(card_id)
			else:
				_remove_card_from_deck(card_id)

func _add_card_to_deck(card_id: String):
	var current_count = _cards.get(card_id, 0)
	var card = card_database.get_card(card_id)
	if card and card.rarity == "epic" and current_count >= 1:
		_show_status("唯一卡牌「%s」只能放入1张" % card.name, true)
		return
	if current_count >= deck_manager.MAX_CARD_COPIES:
		_show_status("每张卡至多放入%d张" % deck_manager.MAX_CARD_COPIES, true)
		return
	var total := 0
	for c in _cards.values():
		total += int(c)
	if total >= DECK_SIZE:
		_show_status("战斗卡组最多%d张" % DECK_SIZE, true)
		return
	_cards[card_id] = current_count + 1
	_refresh_deck_display()
	_refresh_library()
	_show_status("")

func _remove_card_from_deck(card_id: String):
	var current_count = _cards.get(card_id, 0)
	if current_count <= 0:
		return
	current_count -= 1
	if current_count == 0:
		_cards.erase(card_id)
	else:
		_cards[card_id] = current_count
	_refresh_deck_display()
	_refresh_library()
	_show_status("")


# ============================================================================
# 详情面板
# ============================================================================

func _build_detail_panel():
	_detail_panel = Panel.new()
	_detail_panel.position = Vector2(20, 60)
	_detail_panel.size = Vector2(size.x * 0.25, size.y - 100)
	_detail_panel.visible = false
	var style = StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.11, 0.15, 0.72)
	style.border_width_left = 2
	style.border_width_top = 2
	style.border_width_right = 2
	style.border_width_bottom = 2
	style.border_color = Color(0.4, 0.5, 0.6, 0.9)
	style.set_corner_radius_all(6)
	_detail_panel.add_theme_stylebox_override("panel", style)

	_detail_tags = Label.new()
	_detail_tags.offset_left = 10
	_detail_tags.offset_right = -10
	_detail_tags.anchor_right = 1.0
	_detail_tags.add_theme_color_override("font_color", PixelStyle.TEXT_INFO)
	_detail_tags.add_theme_font_size_override("font_size", 11)
	_detail_tags.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_panel.add_child(_detail_tags)

	add_child(_detail_panel)

func _show_card_detail(card_id: String):
	var card = card_database.get_card(card_id)
	if card == null:
		return
	if _detail_big_card and is_instance_valid(_detail_big_card):
		_detail_big_card.queue_free()
	if _detail_info_box and is_instance_valid(_detail_info_box):
		_detail_info_box.queue_free()
	var card_h := HandLayoutPresets.CARD_HEIGHT
	_detail_big_card = CardUI.make_preview(card)
	_detail_big_card.scale = Vector2(2, 2)          # 详情：整倍放大到 2.0，字清晰
	_detail_big_card.position = Vector2(4, 8)
	_detail_panel.add_child(_detail_big_card)
	_detail_tags.offset_top = 10 + card_h * 2 + 8
	_detail_tags.offset_bottom = _detail_panel.size.y - 10
	var tag_texts: Array = []
	for t in card.tags:
		if HIDDEN_TAGS.has(t):
			continue
		tag_texts.append(TAG_CN.get(t, t))
	_detail_tags.text = "词条: " + ", ".join(tag_texts)
	_detail_info_box = CardInfoBox.build_info_box(card, _detail_panel.size.x - 20)
	if _detail_info_box:
		_detail_info_box.position = Vector2(10, _detail_tags.offset_top + 20)
		_detail_info_box.size = Vector2(_detail_panel.size.x - 20, 0)
		_detail_panel.add_child(_detail_info_box)
	_detail_panel.visible = true

func _input(event):
	if event is InputEventMouseButton and event.pressed:
		if _detail_panel and _detail_panel.visible:
			var panel_rect = Rect2(_detail_panel.global_position, _detail_panel.size)
			if not panel_rect.has_point(event.global_position):
				_detail_panel.visible = false


# ============================================================================
# 状态 / 确认框 / 换皮
# ============================================================================

func _show_status(text: String, is_error: bool = false) -> void:
	if status_label == null:
		return
	status_label.text = text
	status_label.add_theme_color_override("font_color",
		Color(1.0, 0.55, 0.45) if is_error else Color(0.75, 0.85, 0.75))

## 二次确认；on_cancel 可选（默认什么都不做）
func _confirm(text: String, on_ok: Callable, on_cancel: Callable = Callable()) -> void:
	if _dialog and is_instance_valid(_dialog):
		_dialog.queue_free()
	_dialog = ConfirmationDialog.new()
	_dialog.title = "请确认"
	_dialog.dialog_text = text
	_dialog.ok_button_text = "确定"
	_dialog.cancel_button_text = "取消"
	_dialog.confirmed.connect(on_ok)
	if on_cancel.is_valid():
		_dialog.canceled.connect(on_cancel)
	add_child(_dialog)
	_dialog.popup_centered()

## 换皮（只改样式，不改布局：resize=false 保住按钮尺寸）
func _apply_pixel_skin() -> void:
	await get_tree().process_frame
	PixelScreenKit.skin_tree(self, 0.0, 0.0, false)
