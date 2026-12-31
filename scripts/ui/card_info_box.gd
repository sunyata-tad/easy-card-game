class_name CardInfoBox

const KEYWORD_TAGS := ["Exhaust", "Retain", "Innate", "Ethereal", "Unplayable", "PermanentExhaust", "Constant", "UniqueNoDup", "Derived"]

const TAG_CN := {
	"Exhaust": "消耗",
	"Retain": "保留",
	"Innate": "固有",
	"Ethereal": "虚无",
	"Unplayable": "不可打出",
	"PermanentExhaust": "永久消耗",
	"Constant": "恒常",
	"UniqueNoDup": "独一",
	"Derived": "衍生",
	"NoClash": "不参与对拼",
	"NoDice": "不占骰位",
}

static var _tag_descs: Dictionary = {}
static var _buff_data: Dictionary = {}
static var _loaded: bool = false

static func _load_data() -> void:
	if _loaded:
		return
	var tf = load("res://data/tags.json")
	if tf:
		var td: Dictionary = tf.data if tf is JSON else tf
		_tag_descs = td.get("tag_properties", {})
	var bf = load("res://data/buffs.json")
	if bf:
		var bd: Dictionary = bf.data if bf is JSON else bf
		_buff_data = bd.get("buffs", {})
	_loaded = true

static func _get_tag_desc(tag: String) -> String:
	_load_data()
	var desc: String = _tag_descs.get(tag, {}).get("description", "")
	if tag == "Derived" and desc == "":
		desc = "衍生卡，非牌库原生卡牌"
	var cn = TAG_CN.get(tag, tag)
	if desc.begins_with(cn + "："):
		desc = desc.substr(cn.length() + 1)
	elif desc.begins_with(cn + ":"):
		desc = desc.substr(cn.length() + 1)
	return desc

static func _get_buff_info(buff_id: String) -> Dictionary:
	_load_data()
	return _buff_data.get(buff_id, {})

static func has_info(card: CardData) -> bool:
	for tag in card.tags:
		if KEYWORD_TAGS.has(tag):
			return true
	for effect in card.effects:
		var et = effect.get("effect_type", "")
		if et in ["apply_debuff", "apply_buff"] and effect.has("buff_id"):
			return true
	return false

static func get_keyword_infos(card: CardData) -> Array:
	var infos: Array = []
	for tag in card.tags:
		if not KEYWORD_TAGS.has(tag):
			continue
		var cn_name = TAG_CN.get(tag, tag)
		var desc = _get_tag_desc(tag)
		infos.append({"name": cn_name, "desc": desc})
	var seen_buffs: Dictionary = {}
	for effect in card.effects:
		var et = effect.get("effect_type", "")
		if et not in ["apply_debuff", "apply_buff"]:
			continue
		var bid = effect.get("buff_id", "")
		if bid == "" or seen_buffs.has(bid):
			continue
		seen_buffs[bid] = true
		var binfo = _get_buff_info(bid)
		if binfo.is_empty():
			continue
		var bname: String = binfo.get("name", bid)
		var bdesc: String = binfo.get("description", "")
		bdesc = bdesc.replace("{stacks}", str(effect.get("value", effect.get("stacks", 1))))
		infos.append({"name": bname, "desc": bdesc})
	return infos

static func fill_info_container(vbox: VBoxContainer, card: CardData, font_size: int = 12) -> bool:
	var has_content := false

	for tag in card.tags:
		if not KEYWORD_TAGS.has(tag):
			continue
		has_content = true
		var cn_name = TAG_CN.get(tag, tag)
		var desc = _get_tag_desc(tag)
		var rtl := RichTextLabel.new()
		rtl.bbcode_enabled = true
		rtl.fit_content = true
		rtl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		rtl.text = "[b]%s[/b]：%s" % [cn_name, desc]
		rtl.add_theme_color_override("default_color", Color(0.75, 0.8, 0.85))
		rtl.add_theme_font_size_override("normal_font_size", font_size)
		rtl.add_theme_font_size_override("bold_font_size", font_size)
		rtl.custom_minimum_size = Vector2(180, 0)
		vbox.add_child(rtl)

	var seen_buffs: Dictionary = {}
	for effect in card.effects:
		var et = effect.get("effect_type", "")
		if et not in ["apply_debuff", "apply_buff"]:
			continue
		var bid = effect.get("buff_id", "")
		if bid == "" or seen_buffs.has(bid):
			continue
		seen_buffs[bid] = true
		var binfo = _get_buff_info(bid)
		if binfo.is_empty():
			continue
		has_content = true
		var bname: String = binfo.get("name", bid)
		var bdesc: String = binfo.get("description", "")
		bdesc = bdesc.replace("{stacks}", str(effect.get("value", effect.get("stacks", 1))))
		var rtl := RichTextLabel.new()
		rtl.bbcode_enabled = true
		rtl.fit_content = true
		rtl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		rtl.text = "[b]%s[/b]：%s" % [bname, bdesc]
		rtl.add_theme_color_override("default_color", Color(0.75, 0.8, 0.85))
		rtl.add_theme_font_size_override("normal_font_size", font_size)
		rtl.add_theme_font_size_override("bold_font_size", font_size)
		rtl.custom_minimum_size = Vector2(180, 0)
		vbox.add_child(rtl)

	return has_content

static func build_info_box(card: CardData, max_width: float = 200.0) -> PanelContainer:
	var box := PanelContainer.new()
	box.custom_minimum_size = Vector2(max_width, 0)

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.07, 0.1, 0.95)
	style.border_width_left = 1
	style.border_width_top = 1
	style.border_width_right = 1
	style.border_width_bottom = 1
	style.border_color = Color(0.4, 0.5, 0.6, 0.7)
	style.set_corner_radius_all(4)
	style.content_margin_left = 6
	style.content_margin_top = 5
	style.content_margin_right = 6
	style.content_margin_bottom = 5
	box.add_theme_stylebox_override("panel", style)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	box.add_child(vbox)

	var has_content := false

	for tag in card.tags:
		if not KEYWORD_TAGS.has(tag):
			continue
		has_content = true
		var cn_name = TAG_CN.get(tag, tag)
		var desc = _get_tag_desc(tag)
		var rtl := RichTextLabel.new()
		rtl.bbcode_enabled = true
		rtl.fit_content = true
		rtl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		rtl.text = "[b]%s[/b]：%s" % [cn_name, desc]
		rtl.add_theme_color_override("default_color", Color(0.75, 0.8, 0.85))
		rtl.add_theme_font_size_override("normal_font_size", 11)
		rtl.add_theme_font_size_override("bold_font_size", 11)
		vbox.add_child(rtl)

	var seen_buffs: Dictionary = {}
	for effect in card.effects:
		var et = effect.get("effect_type", "")
		if et not in ["apply_debuff", "apply_buff"]:
			continue
		var bid = effect.get("buff_id", "")
		if bid == "" or seen_buffs.has(bid):
			continue
		seen_buffs[bid] = true
		var binfo = _get_buff_info(bid)
		if binfo.is_empty():
			continue
		has_content = true
		var bname: String = binfo.get("name", bid)
		var bdesc: String = binfo.get("description", "")
		bdesc = bdesc.replace("{stacks}", str(effect.get("value", effect.get("stacks", 1))))
		var rtl := RichTextLabel.new()
		rtl.bbcode_enabled = true
		rtl.fit_content = true
		rtl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		rtl.text = "[b]%s[/b]：%s" % [bname, bdesc]
		rtl.add_theme_color_override("default_color", Color(0.75, 0.8, 0.85))
		rtl.add_theme_font_size_override("normal_font_size", 11)
		rtl.add_theme_font_size_override("bold_font_size", 11)
		vbox.add_child(rtl)

	if not has_content:
		box.queue_free()
		return null
	return box
## 为卡牌创建独立关键词解释小框数组（每个关键词/buff 一个 PanelContainer）
## 已设置好 position 和 custom_minimum_size，未 add_child——调用方负责 add_child 到 canvas、设置 z_index、释放
## anchor_global_pos: 卡牌全局位置；anchor_size: 卡牌尺寸；viewport_size: 视口尺寸
static func create_tooltip_panels(card: CardData, anchor_global_pos: Vector2, anchor_size: Vector2, viewport_size: Vector2, panel_width: int = 170) -> Array:
	var infos = get_keyword_infos(card)
	if infos.is_empty():
		return []
	var panels: Array = []
	var px := anchor_global_pos.x + anchor_size.x * 1.4 + 8
	var py := anchor_global_pos.y + anchor_size.y * 0.2
	for info in infos:
		var full_text := "%s：%s" % [info.name, info.desc]
		var chars_per_line := int((panel_width - 16) / 12.0)
		var line_count := maxi(1, ceili(float(full_text.length()) / chars_per_line))
		var panel_height := line_count * 16 + 16

		var panel := PanelContainer.new()
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.06, 0.06, 0.1, 0.96)
		style.set_corner_radius_all(6)
		style.set_content_margin_all(8)
		style.border_color = Color(0.5, 0.5, 0.6, 1.0)
		style.border_width_top = 1
		style.border_width_bottom = 1
		style.border_width_left = 1
		style.border_width_right = 1
		style.shadow_color = Color(0, 0, 0, 0.4)
		style.shadow_size = 4
		style.shadow_offset = Vector2(0, 2)
		panel.add_theme_stylebox_override("panel", style)
		panel.custom_minimum_size = Vector2(panel_width, panel_height)

		var rtl := RichTextLabel.new()
		rtl.bbcode_enabled = true
		rtl.fit_content = true
		rtl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		rtl.text = "[b]%s[/b]：%s" % [info.name, info.desc]
		rtl.add_theme_color_override("default_color", Color(0.85, 0.88, 0.92))
		rtl.add_theme_font_size_override("normal_font_size", 12)
		rtl.add_theme_font_size_override("bold_font_size", 12)
		panel.add_child(rtl)

		if px + panel_width > viewport_size.x:
			panel.position = Vector2(anchor_global_pos.x - panel_width - 14, py)
		else:
			panel.position = Vector2(px, py)
		if panel.position.y + panel_height > viewport_size.y:
			panel.position.y = viewport_size.y - panel_height - 6
		panels.append(panel)
		py += panel_height + 4
	return panels

## 释放 create_tooltip_panels 创建的小框数组
static func free_tooltip_panels(panels: Array) -> void:
	for panel in panels:
		if panel and is_instance_valid(panel):
			panel.queue_free()
	panels.clear()
