## 地图交互弹窗：点"这里有"的单位后弹出，列出它的描述与可选动作。
## 形态跟战斗结算窗一致（C-27）：半透明暗底 + 屏幕正中的面板；点空白 / 「关闭」收起。
## 信息区的地点介绍**不再被覆盖**——弹窗关掉后信息区还是原样。
extends Control

const DIM_COLOR := Color(0, 0, 0, 0.35)

var _panel: PanelContainer = null
var _title: Label = null
var _desc: Label = null
var _actions: HBoxContainer = null
var _on_action := Callable()
var _on_close := Callable()
var _data: Dictionary = {}

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()

func open(data: Dictionary, on_action: Callable, on_close: Callable) -> void:
	_data = data
	_on_action = on_action
	_on_close = on_close
	_refresh()

func _build() -> void:
	var dim := ColorRect.new()
	dim.color = DIM_COLOR
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.gui_input.connect(_on_dim_input)
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(460, 0)
	var sb := PixelScreenKit.frame()
	sb.bg_color = Color(PixelStyle.PANEL, 0.95)
	sb.set_content_margin_all(14)
	_panel.add_theme_stylebox_override("panel", sb)
	center.add_child(_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	_panel.add_child(vbox)

	var header := HBoxContainer.new()
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", PixelStyle.FONT_TITLE)
	_title.add_theme_color_override("font_color", PixelStyle.GOLD)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	var close_btn := PixelScreenKit.make_plaque_button("关闭")
	close_btn.pressed.connect(_close)
	header.add_child(close_btn)
	vbox.add_child(header)
	vbox.add_child(HSeparator.new())

	_desc = Label.new()
	_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_desc.add_theme_font_size_override("font_size", PixelStyle.FONT_BODY)
	_desc.add_theme_color_override("font_color", PixelStyle.TEXT_BODY)
	_desc.custom_minimum_size = Vector2(430, 0)
	vbox.add_child(_desc)

	_actions = HBoxContainer.new()
	_actions.add_theme_constant_override("separation", 10)
	vbox.add_child(_actions)

func _refresh() -> void:
	if _title == null:
		return
	_title.text = str(_data.get("name", "交互"))
	_desc.text = str(_data.get("description", ""))
	for c in _actions.get_children():
		_actions.remove_child(c)
		c.queue_free()
	for action in _data.get("interactions", []):
		var btn := PixelScreenKit.make_action_button(str(action), "", 96, 32, false)
		var act := str(action)
		btn.pressed.connect(func(): _emit_action(act))
		UIStyle.attach_button_anim(btn)
		_actions.add_child(btn)

func _emit_action(action: String) -> void:
	if _on_action.is_valid():
		_on_action.call(str(_data.get("id", "")), action)

func _on_dim_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_close()

func _close() -> void:
	if _on_close.is_valid():
		_on_close.call()
	queue_free()
