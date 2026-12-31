## 角色悬浮窗（雏形，2026-12-04）：半透明暗底 + 居中面板，一个入口两种内容。
## - 形态：**悬浮窗口**（不是独立全屏场景），可随时关：右上「关闭」按钮 或 点暗底空白
## - 顶部一行 = 页签「属性」「背包」+ 金币 + 背包格数 + 关闭；**没有大标题**（和页签重复）
## - 属性页：Lv/经验 + 生命 / 能量上限 / 每回合回能 / 速度区间 / 槽位 / 金币（一行一项，左名右值）
## - 背包页：`物品名 ×数量`（纯文本、整行可点、颜色取物品 JSON 的 `color`）→ 第二层详情
## - 升级不弹提示：属性页只显示当前 Lv/经验；**不执行** level_rewards.json 的奖励
## - 样式：PixelStyle / PixelScreenKit；面板是三层 StyleBoxFlat（2px 暗描边 + 1px 暗金 + 1px 亮金内线）
## 由地图屏顶栏「角色」按钮实例化（map_screen._on_character_pressed）。
extends Control

const DIM_COLOR := Color(0, 0, 0, 0.6)
const TAB_ATTR := 0
const TAB_BACKPACK := 1

## 颜色（只在这里定义，别散落）：暗底上要一眼看得清
const DEFAULT_ITEM_COLOR := Color.WHITE             ## 物品没写 color 时的默认色：**白**（别改成主题金色）
const ATTR_NAME_COLOR := PixelStyle.TEXT_DIM        ## 属性页左列标签：灰紫 #8A8298（不用 FACE_L，太暗）
const ATTR_VALUE_COLOR := PixelStyle.GOLD_L         ## 属性页右列数值：亮金 #FFE18C，和标签拉开
const TAB_ACTIVE_COLOR := PixelStyle.GOLD            ## 当前页签
const TAB_IDLE_COLOR := Color(0.62, 0.60, 0.70)      ## 非当前页签
const META_COLOR := Color(0.78, 0.74, 0.62)          ## 金币 / 格数这类小字

var panel: PanelContainer = null
var middle_panel: PanelContainer = null
var inner_panel: PanelContainer = null
var gold_label: Label = null
var count_label: Label = null
var tab_attr_btn: Button = null
var tab_backpack_btn: Button = null
var close_button: Button = null
var list_view: VBoxContainer = null
var attr_view: VBoxContainer = null
var detail_view: VBoxContainer = null
var rows_box: VBoxContainer = null
var detail_title: Label = null
var detail_desc: Label = null
var actions_box: VBoxContainer = null
var attr_value_labels: Dictionary = {}   ## 属性行 key → 值 Label（刷新时改文本，不重建）
var passives_box: VBoxContainer = null   ## 属性页「被动」栏（在属性列表下面，动态重建）
var current_tab: int = TAB_ATTR

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	fit_to_parent()
	var parent := get_parent()
	if parent is Control and not (parent as Control).resized.is_connected(fit_to_parent):
		(parent as Control).resized.connect(fit_to_parent)
	refresh()

## 贴合父节点尺寸：刚 add_child 的那一帧父尺寸可能还没结算，所以显式设一次；
## 父节点尺寸变化时也跟着变（否则暗底铺不满、面板不居中——截图验证时踩到过）
func fit_to_parent() -> void:
	var parent := get_parent()
	if parent is Control:
		size = (parent as Control).size
	else:
		size = get_viewport_rect().size
	position = Vector2.ZERO

## 打开（外部实例化后调用；已在树上时也会刷新内容）
func open() -> void:
	fit_to_parent()
	visible = true
	refresh()

## 关闭：直接释放（调用方不持有引用）
func close() -> void:
	queue_free()

func _build() -> void:
	# 暗底：点空白关窗
	var dim := ColorRect.new()
	dim.color = DIM_COLOR
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.gui_input.connect(_on_dim_input)
	add_child(dim)

	# 居中：外层面板 → 中层 → 内层（三层边框做层次，纯 StyleBoxFlat）
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	panel = PanelContainer.new()
	panel.custom_minimum_size = Vector2(520, 440)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP    # 面板吃掉点击，不触发暗底关窗
	var outer_sb := _make_frame(PixelStyle.INK, PixelStyle.INK, 2)
	outer_sb.set_content_margin_all(2)
	panel.add_theme_stylebox_override("panel", outer_sb)
	center.add_child(panel)

	middle_panel = PanelContainer.new()
	var mid_sb := _make_frame(PixelStyle.GOLD_D, PixelStyle.PANEL, 1)
	mid_sb.set_content_margin_all(1)
	middle_panel.add_theme_stylebox_override("panel", mid_sb)
	panel.add_child(middle_panel)

	inner_panel = PanelContainer.new()
	var inner_sb := _make_frame(PixelStyle.GOLD, PixelStyle.PANEL, 1)
	inner_sb.set_content_margin_all(14)               # 内边距：别让文字贴边
	inner_panel.add_theme_stylebox_override("panel", inner_sb)
	middle_panel.add_child(inner_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	inner_panel.add_child(vbox)

	# 第一行：页签（属性 / 背包）+ 金币 + 格数 + 关闭（没有大标题）
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	tab_attr_btn = _make_tab("属性")
	tab_attr_btn.pressed.connect(_switch_tab.bind(TAB_ATTR))
	header.add_child(tab_attr_btn)
	tab_backpack_btn = _make_tab("背包")
	tab_backpack_btn.pressed.connect(_switch_tab.bind(TAB_BACKPACK))
	header.add_child(tab_backpack_btn)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	gold_label = _make_meta_label()
	header.add_child(gold_label)
	count_label = _make_meta_label()
	header.add_child(count_label)
	var close_btn := _make_close_button()
	close_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	close_btn.pressed.connect(close)
	header.add_child(close_btn)
	close_button = close_btn
	vbox.add_child(header)
	vbox.add_child(HSeparator.new())

	# 属性页
	attr_view = VBoxContainer.new()
	attr_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	attr_view.add_theme_constant_override("separation", 8)
	attr_view.visible = false
	vbox.add_child(attr_view)
	_add_attr_row(attr_view, "等级", "level")
	_add_attr_row(attr_view, "经验", "exp")
	_add_attr_row(attr_view, "生命", "hp")
	_add_attr_row(attr_view, "能量上限", "energy")
	_add_attr_row(attr_view, "每回合回能", "regen")
	_add_attr_row(attr_view, "速度区间", "speed")
	_add_attr_row(attr_view, "槽位", "slots")
	_add_attr_row(attr_view, "金币", "gold")

	# 被动栏：属性列表下面空一行，小标题「被动」，每条一行「名字 + 描述」（纯文本，不放图标）
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 8)           # 空一行（= 属性页行距）
	attr_view.add_child(gap)
	var passive_title := Label.new()
	passive_title.text = "被动"
	passive_title.add_theme_font_size_override("font_size", PixelStyle.FONT_BODY)
	passive_title.add_theme_color_override("font_color", ATTR_NAME_COLOR)
	attr_view.add_child(passive_title)
	passives_box = VBoxContainer.new()
	passives_box.add_theme_constant_override("separation", 6)
	attr_view.add_child(passives_box)

	# 背包第一层：物品列表
	list_view = VBoxContainer.new()
	list_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list_view.visible = false
	vbox.add_child(list_view)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list_view.add_child(scroll)
	rows_box = VBoxContainer.new()
	rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows_box.add_theme_constant_override("separation", 6)   # 行间留空隙，别挤成一片
	scroll.add_child(rows_box)

	# 背包第二层：物品详情（默认隐藏）
	detail_view = VBoxContainer.new()
	detail_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	detail_view.add_theme_constant_override("separation", 10)
	detail_view.visible = false
	vbox.add_child(detail_view)
	var back_btn := PixelScreenKit.make_plaque_button("← 返回")
	back_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	back_btn.pressed.connect(_show_list)
	detail_view.add_child(back_btn)
	detail_title = Label.new()
	detail_title.add_theme_font_size_override("font_size", PixelStyle.FONT_TITLE)
	detail_title.add_theme_color_override("font_color", PixelStyle.GOLD)
	detail_view.add_child(detail_title)
	detail_desc = Label.new()
	detail_desc.add_theme_font_size_override("font_size", PixelStyle.FONT_BODY)
	detail_desc.add_theme_color_override("font_color", ATTR_NAME_COLOR)
	detail_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail_desc.custom_minimum_size = Vector2(460, 0)
	detail_view.add_child(detail_desc)
	actions_box = VBoxContainer.new()
	actions_box.add_theme_constant_override("separation", 8)
	detail_view.add_child(actions_box)

## 单层边框（内容留白由调用方设）
func _make_frame(border: Color, fill: Color, width: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.set_border_width_all(width)
	sb.border_color = border
	sb.set_corner_radius_all(PixelStyle.CORNER)
	return sb

func _make_tab(text: String) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.flat = true
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(72, 26)
	btn.add_theme_font_size_override("font_size", PixelStyle.FONT_BODY)
	if UIStyle:
		UIStyle.strip_button_box(btn)
	return btn

## 关闭按钮：边框 GOLD 起步（不是 GOLD_D），文字 GOLD_L，hover 提亮边框+文字
func _make_close_button() -> Button:
	var btn := Button.new()
	btn.text = "关闭"
	btn.custom_minimum_size = Vector2(56, 26)
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", PixelStyle.FONT_BODY)
	var normal := _make_frame(PixelStyle.GOLD, PixelStyle.PANEL, 1)
	normal.content_margin_left = 6
	normal.content_margin_right = 6
	var hover := _make_frame(PixelStyle.GOLD_L, PixelStyle.PANEL, 1)
	hover.content_margin_left = 6
	hover.content_margin_right = 6
	var pressed := _make_frame(PixelStyle.GOLD_L, PixelStyle.INK, 1)
	pressed.content_margin_left = 6
	pressed.content_margin_right = 6
	for st in ["normal", "focus"]:
		btn.add_theme_stylebox_override(st, normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_color_override("font_color", PixelStyle.GOLD_L)
	btn.add_theme_color_override("font_hover_color", Color(1, 1, 1))
	btn.add_theme_color_override("font_pressed_color", PixelStyle.GOLD_L)
	btn.add_theme_color_override("font_focus_color", PixelStyle.GOLD_L)
	btn.add_theme_color_override("font_disabled_color", PixelStyle.TEXT_HINT)
	return btn

func _make_meta_label() -> Label:
	var lbl := Label.new()
	lbl.add_theme_font_size_override("font_size", PixelStyle.FONT_BODY)
	lbl.add_theme_color_override("font_color", META_COLOR)
	lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return lbl

## 属性行：左名（中性色）右值（亮色）
func _add_attr_row(parent: VBoxContainer, label_text: String, key: String) -> void:
	var row := HBoxContainer.new()
	var name_label := Label.new()
	name_label.text = label_text
	name_label.add_theme_font_size_override("font_size", PixelStyle.FONT_BODY)
	name_label.add_theme_color_override("font_color", ATTR_NAME_COLOR)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)
	var value_label := Label.new()
	value_label.text = "-"
	value_label.add_theme_font_size_override("font_size", PixelStyle.FONT_BODY)
	value_label.add_theme_color_override("font_color", ATTR_VALUE_COLOR)
	value_label.size_flags_horizontal = Control.SIZE_SHRINK_END
	row.add_child(value_label)
	parent.add_child(row)
	attr_value_labels[key] = value_label

func _on_dim_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		close()

## 刷新：金币/格数 + 当前页内容
func refresh() -> void:
	if GameData == null:
		return
	_switch_tab(current_tab)
	if gold_label:
		gold_label.text = "金币 %d" % GameData.gold
	if count_label:
		count_label.text = "%d/%d" % [GameData.get_inventory().size(), GameData.inventory_slots]

## 切页签：属性 / 背包（切页时收起详情，重新算内容）
func _switch_tab(page: int) -> void:
	if GameData == null:
		return
	current_tab = page
	var is_bag := page == TAB_BACKPACK
	if list_view:
		list_view.visible = is_bag
	if attr_view:
		attr_view.visible = not is_bag
	if detail_view:
		detail_view.visible = false
	# 金币 / 格数只属于背包页（属性页自己有一行金币）
	if gold_label:
		gold_label.visible = is_bag
	if count_label:
		count_label.visible = is_bag
	if is_bag:
		refresh_backpack()
	else:
		refresh_attributes()
	_update_tab_styles()

func _update_tab_styles() -> void:
	if tab_attr_btn:
		tab_attr_btn.add_theme_color_override("font_color",
			TAB_ACTIVE_COLOR if current_tab == TAB_ATTR else TAB_IDLE_COLOR)
		tab_attr_btn.add_theme_color_override("font_hover_color", PixelStyle.GOLD_L)
	if tab_backpack_btn:
		tab_backpack_btn.add_theme_color_override("font_color",
			TAB_ACTIVE_COLOR if current_tab == TAB_BACKPACK else TAB_IDLE_COLOR)
		tab_backpack_btn.add_theme_color_override("font_hover_color", PixelStyle.GOLD_L)

## 背包页：重建物品行（纯文本、可点、颜色取物品 JSON 的 color）
func refresh_backpack() -> void:
	if rows_box == null or GameData == null:
		return
	for child in rows_box.get_children():
		child.free()
	var inventory: Array = GameData.get_inventory()
	if inventory.is_empty():
		rows_box.add_child(_make_hint("（背包是空的）"))
		return
	for entry in inventory:
		rows_box.add_child(_make_row_button(entry))

## 属性页：改值不重建（key 见 attr_value_labels）
func refresh_attributes() -> void:
	if GameData == null:
		return
	_set_attr("level", "Lv.%d" % GameData.player_level)
	_set_attr("exp", "%d/%d" % [GameData.player_exp, GameData.get_exp_for_next_level()])
	_set_attr("hp", "%d/%d" % [GameData.player_current_hp, GameData.player_max_hp])
	_set_attr("energy", str(GameData.player_max_energy))
	_set_attr("regen", str(GameData.player_energy_regen))
	_set_attr("speed", "%d~%d" % [GameData.player_speed_min, GameData.player_speed_max])
	_set_attr("slots", str(GameData.player_slots))
	_set_attr("gold", str(GameData.gold))
	refresh_passives()

## 被动栏：重建每一行（名字亮、描述灰）；没有被动时显示「无」
## 数据来源：GameData.player_passives → PassiveDatabase.get_passive(id)（见 doc/passives.md §8.6 / §9）
func refresh_passives() -> void:
	if passives_box == null or GameData == null:
		return
	for child in passives_box.get_children():
		child.free()
	var ids: Array = GameData.get_passive_ids()
	if ids.is_empty():
		passives_box.add_child(_make_hint("无"))
		return
	for passive_id in ids:
		var passive = null
		if GameData.passive_database != null:
			passive = GameData.passive_database.get_passive(str(passive_id))
		var passive_name := str(passive_id)
		var desc := ""
		if passive != null:
			var n := str(passive.name)
			if not n.is_empty():
				passive_name = n
			desc = str(passive.description)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var name_label := Label.new()
		name_label.text = passive_name
		name_label.add_theme_font_size_override("font_size", PixelStyle.FONT_BODY)
		name_label.add_theme_color_override("font_color", ATTR_VALUE_COLOR)   # 名字用亮的
		row.add_child(name_label)
		var desc_label := Label.new()
		desc_label.text = desc if not desc.is_empty() else "（没有描述）"
		desc_label.add_theme_font_size_override("font_size", PixelStyle.FONT_BODY)
		desc_label.add_theme_color_override("font_color", ATTR_NAME_COLOR)   # 描述用暗的
		desc_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(desc_label)
		passives_box.add_child(row)

func _set_attr(key: String, text: String) -> void:
	if attr_value_labels.has(key):
		attr_value_labels[key].text = text

## 回列表层（详情 → 列表）
func _show_list() -> void:
	if list_view:
		list_view.visible = true
	if detail_view:
		detail_view.visible = false

## 点一行 → 详情层：名字 + 描述 + 该物品自己的按钮（按 actions 的 enabled 渲染）
func show_detail(item_id: String) -> void:
	if GameData == null or detail_view == null:
		return
	var data: Dictionary = _item_data(item_id)
	detail_title.text = str(data.get("name", item_id))
	detail_title.add_theme_color_override("font_color", _item_color(item_id))
	var desc := str(data.get("description", ""))
	detail_desc.text = desc if not desc.is_empty() else "（没有描述）"
	for child in actions_box.get_children():
		child.free()
	var actions = data.get("actions", [])
	var rendered := 0
	if actions is Array:
		for action in actions:
			if not (action is Dictionary):
				continue
			var label := str(action.get("label", action.get("id", "")))
			if label.is_empty():
				continue
			var btn := Button.new()
			btn.text = label
			btn.custom_minimum_size = Vector2(140, 32)
			btn.focus_mode = Control.FOCUS_NONE
			btn.add_theme_font_size_override("font_size", PixelStyle.FONT_BODY)
			var sb := PixelScreenKit.frame()
			sb.content_margin_left = 8
			sb.content_margin_right = 8
			for st in ["normal", "hover", "pressed", "focus", "disabled"]:
				btn.add_theme_stylebox_override(st, sb)
			btn.add_theme_color_override("font_color", PixelStyle.TEXT_BUTTON)
			btn.add_theme_color_override("font_disabled_color", PixelStyle.TEXT_HINT)
			btn.disabled = not bool(action.get("enabled", false))
			if btn.disabled:
				btn.modulate = Color(1, 1, 1, 0.5)   # 禁用态整体压暗，别看起来像能点
			actions_box.add_child(btn)
			rendered += 1
	if rendered == 0:
		actions_box.add_child(_make_hint("（没有可用操作）"))
	list_view.visible = false
	detail_view.visible = true

func _make_row_button(entry: Dictionary) -> Button:
	var item_id := str(entry.get("id", ""))
	var color := _item_color(item_id)
	var btn := Button.new()
	btn.text = "%s×%d" % [_item_name(item_id), int(entry.get("qty", 0))]
	btn.flat = true
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(0, 26)
	btn.add_theme_font_size_override("font_size", PixelStyle.FONT_BODY)
	btn.add_theme_color_override("font_color", color)
	btn.add_theme_color_override("font_hover_color", color.lightened(0.3))
	btn.add_theme_color_override("font_focus_color", color)
	if UIStyle:
		UIStyle.strip_button_box(btn)
	btn.pressed.connect(show_detail.bind(item_id))
	return btn

func _make_hint(text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", PixelStyle.FONT_BODY)
	lbl.add_theme_color_override("font_color", ATTR_NAME_COLOR)
	return lbl

func _item_data(item_id: String) -> Dictionary:
	if GameData == null or GameData.item_database == null:
		return {}
	return GameData.item_database.get_item(item_id)

func _item_name(item_id: String) -> String:
	var data := _item_data(item_id)
	var n := str(data.get("name", ""))
	return n if not n.is_empty() else item_id

## 物品行的颜色：物品 JSON 的 `color`（#RRGGBB），没写就用默认亮色
func _item_color(item_id: String) -> Color:
	var hex := str(_item_data(item_id).get("color", ""))
	if hex.is_empty() or not Color.html_is_valid(hex):
		return DEFAULT_ITEM_COLOR
	return Color(hex)
