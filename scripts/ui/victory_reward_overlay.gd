## 战斗结算悬浮窗：显示本次胜利的「经验 +X / 金币 +Y / 获得 Y ×N」。
## - 数据来源：GameData.last_victory_rewards（由 GameData.grant_victory_rewards 写入）
## - 金币不占背包格，这里单独一行
## - 形态和背包窗一致：**屏幕正中**的半透明面板 + 半透明暗底，关掉按钮 / 点空白关掉
## - 2026-12-06：用户实测"跑到左上角、看不见后面"——改成显式全屏 anchors+offsets（不靠 build 当帧的
##   父节点尺寸），并把暗底压到 0.35、面板底色留一点透明度，能看到后面的地图。
## 样式全部走 PixelStyle / PixelScreenKit。
extends Control

const DIM_COLOR := Color(0, 0, 0, 0.35)

var title_label: Label = null
var lines_box: VBoxContainer = null
var _rewards: Dictionary = {}
var _panel: PanelContainer = null

func _ready() -> void:
	_full_rect(self)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()

## 打开并显示一份结算数据：{"exp": int, "items": [{"id": String, "qty": int}, ...]}
func open(rewards: Dictionary) -> void:
	_rewards = rewards.duplicate(true)
	_full_rect(self)
	refresh()
	# 父场景可能还在首帧布局里：等一帧再居中一次，避免面板落在 (0,0)
	await get_tree().process_frame
	_full_rect(self)
	if _panel and is_instance_valid(_panel):
		_panel.queue_sort()

## 显式铺满父级：只设 anchors 不够，offsets 也清零，父节点之后改尺寸时子节点跟着铺满
func _full_rect(c: Control) -> void:
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func close() -> void:
	queue_free()

func _build() -> void:
	var dim := ColorRect.new()
	dim.color = DIM_COLOR
	_full_rect(dim)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.gui_input.connect(_on_dim_input)
	add_child(dim)

	var center := CenterContainer.new()
	_full_rect(center)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var panel := PanelContainer.new()
	_panel = panel
	panel.custom_minimum_size = Vector2(420, 220)
	var sb := PixelScreenKit.frame()
	sb.bg_color = Color(PixelStyle.PANEL, 0.92)      # 留一点透明度：能看见后面的地图
	sb.set_content_margin_all(12)
	panel.add_theme_stylebox_override("panel", sb)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var header := HBoxContainer.new()
	title_label = Label.new()
	title_label.text = "战斗胜利"
	title_label.add_theme_font_size_override("font_size", PixelStyle.FONT_TITLE)
	title_label.add_theme_color_override("font_color", PixelStyle.GOLD)
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title_label)
	var close_btn := PixelScreenKit.make_plaque_button("关闭")
	close_btn.pressed.connect(close)
	header.add_child(close_btn)
	vbox.add_child(header)
	vbox.add_child(HSeparator.new())

	lines_box = VBoxContainer.new()
	lines_box.add_theme_constant_override("separation", 4)
	vbox.add_child(lines_box)
	# 淡入：0.15s，不改变位置
	modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 1.0, 0.15)

func _on_dim_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		close()

## 刷新文案：`经验 +X` + `金币 +Y` + 每件 `获得 名字 ×N`
func refresh() -> void:
	if lines_box == null:
		return
	for child in lines_box.get_children():
		child.free()
	var exp_gain := int(_rewards.get("exp", 0))
	if exp_gain != 0:
		lines_box.add_child(_make_line("经验 +%d" % exp_gain, PixelStyle.GOLD_L))
	var gold_gain := int(_rewards.get("gold", 0))
	if gold_gain != 0:
		lines_box.add_child(_make_line("金币 +%d" % gold_gain, PixelStyle.GOLD))
	var level_up := int(_rewards.get("level_up", 0))
	if level_up > 0:
		lines_box.add_child(_make_line("升级了！Lv.%d（升级奖励暂未启用）" % level_up, PixelStyle.GOLD_L))
	var items = _rewards.get("items", [])
	if items is Array and items.is_empty():
		lines_box.add_child(_make_line("（没有获得物品）", PixelStyle.FACE_L))
	elif items is Array:
		for entry in items:
			if not (entry is Dictionary):
				continue
			var item_id := str(entry.get("id", ""))
			lines_box.add_child(_make_line("获得 %s ×%d" % [_item_name(item_id), int(entry.get("qty", 0))], PixelStyle.FACE_L))

func _make_line(text: String, color: Color = PixelStyle.GOLD_L) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", PixelStyle.FONT_BODY)
	lbl.add_theme_color_override("font_color", color)
	return lbl

func _item_name(item_id: String) -> String:
	if GameData == null or GameData.item_database == null:
		return item_id
	var data: Dictionary = GameData.item_database.get_item(item_id)
	var n := str(data.get("name", ""))
	return n if not n.is_empty() else item_id
