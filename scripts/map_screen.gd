## 地图场景脚本：挂载到 MapScreen.tscn 的根 Control 节点上。
## 纯代码构建整个地图 UI（位置节点、交互物列表、探索日志、状态面板等），不依赖场景模板。
## Godot 特色：
## - 此脚本演示了完全用代码构建复杂 UI 的方式（创建节点→设置属性→添加到父容器）
## - ScrollContainer 是可滚动的容器（类似 HTML 的 overflow: scroll）
## - HFlowContainer 是自动换行的水平布局（类似 CSS 的 flex-wrap）
## - create_tween() 用于节点移动/淡入淡出的动画效果
## - await get_tree().create_timer(x).timeout 实现延迟等待
## - is_instance_valid(node) 检查节点是否仍有效
extends Control

const SettingsPanel = preload("res://scripts/ui/settings_panel.gd")

var map_controller: MapController

## ===== 固定层节点（2026-12-06 重排：任何一层的内容变化都不许推挤其它层） =====
@onready var location_label: Label = $Header/LocationLabel                       ## 顶栏中间 = 地图名
@onready var location_name_label: Label = $InfoPanel/InfoVBox/NameRow/LocationNameLabel  ## 信息区第一行 = 当前地点名
@onready var description_label: Label = $InfoPanel/InfoVBox/DescScroll/DescriptionLabel
@onready var status_button: Button = $Header/StatusButton
@onready var relic_button: Button = $Header/RelicButton
@onready var settings_button: Button = $Header/SettingsButton
@onready var overview_button: Button = $Header/OverviewButton
@onready var links_header: Label = $InfoPanel/InfoVBox/LinksRow/LinksHeader
@onready var interactables_container: HBoxContainer = $InfoPanel/InfoVBox/LinksRow/InteractablesContainer
@onready var log_container: VBoxContainer = $LogPanel/LogScroll/LogContainer
@onready var log_panel: Panel = $LogPanel

@onready var map_stage: Control = $MapStage
@onready var node_container: Control = $MapStage/NodeContainer
var active_nodes: Dictionary = {}
var is_animating: bool = false
var _pending_location_data: Dictionary = {}
var _action_popup: Control = null   ## 交互弹窗（点"这里有"的单位后弹出；不覆盖地点介绍）

@onready var status_panel: PanelContainer = $StatusPanel
@onready var status_panel_content: VBoxContainer = $StatusPanel/StatusPanelContent
var status_panel_open: bool = false
var status_panel_tween: Tween = null
var _scroll_pending: bool = false

const STATUS_PANEL_HEIGHT := 420

const RELIC_LIST_PANEL := preload("res://scenes/RelicListPanel.tscn")
## 背包悬浮窗 / 战斗结算悬浮窗（雏形，见 doc/items-and-progression.md §2/§4）
## headless 下 class_name 类缓存可能没刷新，按项目惯例用 preload 引用
const INVENTORY_OVERLAY := preload("res://scripts/ui/inventory_overlay.gd")
const VICTORY_REWARD_OVERLAY := preload("res://scripts/ui/victory_reward_overlay.gd")
const INTERACTABLE_POPUP := preload("res://scripts/ui/interactable_popup.gd")

var character_button: Button = null   ## 顶栏「角色」入口（运行时加进 Header，不改场景布局）；打开角色悬浮窗

const BTN_W := 100
const BTN_H := 34
const GAP_X := 40
const GAP_Y := 30

signal battle_requested(enemy_id: String)

func _ready():
	map_controller = MapController.new()
	map_controller.location_changed.connect(_on_location_changed)
	map_controller.interactable_selected.connect(_on_interactable_selected)
	map_controller.interactable_deselected.connect(_on_interactable_deselected)
	map_controller.log_message.connect(_on_log_message)
	map_controller.battle_requested.connect(_on_battle_requested)
	
	battle_requested.connect(_on_battle_request_internal)
	
	_setup_ui()
	_maybe_show_victory_rewards()
	# 舞台尺寸变化时按新坐标重排（固定层之后基本只在窗口尺寸变化时触发）
	map_stage.resized.connect(_on_nodes_area_resized)


## 舞台尺寸变化：九宫格按当前容器重排（动画中不动，结束后自己会对齐）
func _on_nodes_area_resized() -> void:
	if is_animating:
		return
	if active_nodes.is_empty():
		return
	_reposition_nodes()


## 地点名：直接用九宫格上这个地点的显示名（见 _display_location_name），不再用"塔门"占位。


## 顶栏标题 = 地图名（数据里的 name；无尽模式没有固定地图名，就固定"试炼之塔"）
func _map_title() -> String:
	if map_controller == null:
		return "试炼之塔"
	var d: Dictionary = map_controller.current_map_data
	var n: String = str(d.get("name", "")) if not d.is_empty() else ""
	if n.is_empty() or n == "无尽挑战" or n == "endless":
		return "试炼之塔"
	return n


func _process(_delta: float) -> void:
	if _scroll_pending:
		_scroll_pending = false
		var scroll = log_container.get_parent()
		if scroll and scroll is ScrollContainer:
			scroll.scroll_vertical = scroll.get_v_scroll_bar().max_value

func _setup_ui():
	_create_character_button()
	_add_map_background()
	_style_header_buttons()

	# 文字层级（C-29）：地图名=金、地点名=近白、描述=正文暖灰、小节标签=次要灰
	location_label.add_theme_color_override("font_color", PixelStyle.GOLD_L)
	location_name_label.add_theme_color_override("font_color", PixelStyle.TEXT_PRIMARY)
	description_label.add_theme_color_override("font_color", PixelStyle.TEXT_BODY)
	links_header.add_theme_color_override("font_color", PixelStyle.TEXT_SECONDARY)
	
	status_button.pressed.connect(_on_status_pressed)
	UIStyle.attach_button_anim(status_button)
	
	relic_button.pressed.connect(_on_relic_pressed)
	UIStyle.attach_button_anim(relic_button)
	
	settings_button.pressed.connect(_on_settings_pressed)
	UIStyle.attach_button_anim(settings_button)
	
	var overview_btn = overview_button
	overview_btn.pressed.connect(_on_map_overview_pressed)
	UIStyle.attach_button_anim(overview_btn)

	# 升级显示：只打日志（升级奖励暂不生效，见 doc/items-and-progression.md §3）
	if GameData and not GameData.leveled_up.is_connected(_on_leveled_up):
		GameData.leveled_up.connect(_on_leveled_up)

	_style_log_panel()


## 升级了：在地图日志里打一行（奖励表待启用）
func _on_leveled_up(level: int) -> void:
	_on_log_message("升级了！Lv.%d（升级奖励暂未启用）" % level)


## 背景：map_bg_v1.png 原尺寸居中铺放（1152×648 与屏幕同尺寸 → 不拉伸、不裁切）
func _add_map_background() -> void:
	var path := "res://assets/backgrounds/map_bg_v3.png"
	if not ResourceLoader.exists(path):
		UIStyle.add_background(self, "map", 0.6)
		return
	var tex := TextureRect.new()
	tex.name = "MapBgArt"
	tex.texture = load(path)
	tex.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode = TextureRect.STRETCH_SCALE      # 原图与屏幕同尺寸 → 1:1，等效"原尺寸居中"
	tex.set_anchors_preset(Control.PRESET_FULL_RECT)
	tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(tex)
	move_child(tex, 0)


## 顶栏按钮：d 方案小牌匾（2dw 边 + 内 1dw 高光条）
func _style_header_buttons() -> void:
	for btn in [status_button, relic_button, character_button, settings_button, overview_button]:
		if btn == null:
			continue
		var sb := PixelScreenKit.frame()
		sb.content_margin_left = 6
		sb.content_margin_right = 6
		for st in ["normal", "hover", "pressed", "focus"]:
			btn.add_theme_stylebox_override(st, sb)
		btn.add_theme_color_override("font_color", PixelStyle.TEXT_PRIMARY)
		btn.add_theme_font_size_override("font_size", PixelStyle.FONT_BODY)
		var line := ColorRect.new()          # 内高光条
		line.color = PixelStyle.FACE
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.set_anchors_preset(Control.PRESET_TOP_WIDE)
		line.offset_left = 4
		line.offset_right = -4
		line.offset_top = 4
		line.offset_bottom = 5
		btn.add_child(line)


## 日志框像素边框：面板位置/尺寸固定写在场景里，这里只套样式（不再等 10 帧量 rect）
func _style_log_panel() -> void:
	if log_panel == null:
		return
	var sb := PixelScreenKit.frame()
	sb.bg_color = Color(PixelStyle.INK, 0.86)
	log_panel.add_theme_stylebox_override("panel", sb)



func _get_direction_offset(dir_name: String) -> Vector2:
	match dir_name:
		"north": return Vector2(0, -(BTN_H + GAP_Y))
		"south": return Vector2(0, BTN_H + GAP_Y)
		"east": return Vector2(BTN_W + GAP_X, 0)
		"west": return Vector2(-(BTN_W + GAP_X), 0)
		"north_east": return Vector2(BTN_W + GAP_X, -(BTN_H + GAP_Y))
		"north_west": return Vector2(-(BTN_W + GAP_X), -(BTN_H + GAP_Y))
		"south_east": return Vector2(BTN_W + GAP_X, BTN_H + GAP_Y)
		"south_west": return Vector2(-(BTN_W + GAP_X), BTN_H + GAP_Y)
		_: return Vector2.ZERO

const MAP_ICON_DIR := "res://assets/map/"

## 节点按钮：像素皮（深底 + 2dw 金边 + 12 号字居中）+ 右侧 16x16 类型图标
## reachable=false（被敌人挡住）→ 变灰且不可点（旧版是亮着能点、点了才在日志里报错）
func _create_node(location_id: String, location_data: Dictionary, pos: Vector2, is_current: bool) -> Button:
	var btn = Button.new()
	btn.size = Vector2(BTN_W, BTN_H)
	btn.position = pos
	btn.modulate.a = 0.0
	btn.text = location_data.get("name", location_id)
	btn.add_theme_font_size_override("font_size", PixelStyle.FONT_BODY)

	var reachable: bool = location_data.get("reachable", true)
	var box := PixelScreenKit.frame(PixelStyle.GOLD_D if reachable else PixelStyle.INK)
	box.content_margin_left = 8
	box.content_margin_right = 24
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		btn.add_theme_stylebox_override(state, box)

	# 文字色决定图标色：图标统一 modulate 成和文字同色（不改 PNG 本身）
	var text_color: Color = PixelStyle.TEXT_BUTTON
	if is_current:
		text_color = PixelStyle.GOLD_L
	elif not reachable:
		text_color = PixelStyle.TEXT_SECONDARY
	if is_current:
		btn.disabled = true
		btn.add_theme_color_override("font_color", text_color)
		btn.add_theme_color_override("font_disabled_color", text_color)
	elif not reachable:
		btn.disabled = true
		btn.add_theme_color_override("font_color", text_color)
		btn.add_theme_color_override("font_disabled_color", text_color)
	else:
		btn.disabled = false
		btn.add_theme_color_override("font_color", text_color)
		btn.pressed.connect(_on_node_pressed.bind(location_id))

	var kind: String = str(location_data.get("type", ""))
	var icon_path := MAP_ICON_DIR + "icon_%s.png" % kind
	if not kind.is_empty() and ResourceLoader.exists(icon_path):
		var icon := TextureRect.new()
		icon.texture = load(icon_path)
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		icon.modulate = text_color
		icon.position = Vector2(BTN_W - 22, (BTN_H - 16) / 2.0)
		icon.size = Vector2(16, 16)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(icon)

	node_container.add_child(btn)
	UIStyle.attach_button_anim(btn)
	return btn

func _on_node_pressed(location_id: String):
	request_select_node(location_id)

## 语义入口：选择地图楼层节点（harness act 与 UI 点击同一条链）
func request_select_node(location_id: String) -> Dictionary:
	if is_animating:
		return {"ok": false, "code": "disabled"}
	
	var grid = map_controller.get_location_grid()
	for i in grid.size():
		if grid[i].get("id", "") == location_id:
			var direction_map := {
				0: MapController.Direction.NORTH_WEST,
				1: MapController.Direction.NORTH,
				2: MapController.Direction.NORTH_EAST,
				3: MapController.Direction.WEST,
				5: MapController.Direction.EAST,
				6: MapController.Direction.SOUTH_WEST,
				7: MapController.Direction.SOUTH,
				8: MapController.Direction.SOUTH_EAST
			}
			if direction_map.has(i):
				_do_move_animation(direction_map[i])
			return {"ok": true, "code": "ok"}
	return {"ok": false, "code": "not_found"}

const GRID_CENTER := Vector2(576, 297)   ## v8/v9 口径：九宫格中心固定在屏幕 (576, 297)

## 九宫格连线层：NodeContainer 的第一个子节点（垫在按钮下面），硬边像素路
var _road_layer: Control = null


func _ensure_road_layer() -> void:
	if _road_layer != null and is_instance_valid(_road_layer):
		return
	_road_layer = Control.new()
	_road_layer.name = "RoadLayer"
	_road_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_road_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_road_layer.draw.connect(_on_road_draw)
	node_container.add_child(_road_layer)
	node_container.move_child(_road_layer, 0)


## 九宫格连线：数据只来自 MapController.get_link_pairs()（真实连接），
## 绘制在动画期间逐帧重画（端点读按钮当前 position）→ 线永远跟着节点走。
var _link_pairs: Array = []        ## [{a: String, b: String, reachable: bool}]


func _refresh_roads() -> void:
	_link_pairs.clear()
	if map_controller != null:
		for pair in map_controller.get_link_pairs():
			_link_pairs.append({"a": pair[0], "b": pair[1], "reachable": _link_is_reachable(pair[0], pair[1])})
	if _road_layer != null and is_instance_valid(_road_layer):
		_road_layer.queue_redraw()


## 这条连线是否通向"可到达"（能走）的地点：两端任一端 reachable 就算亮
func _link_is_reachable(a: String, b: String) -> bool:
	for cell in map_controller.get_location_grid():
		var cid := str(cell.get("id", ""))
		if (cid == a or cid == b) and bool(cell.get("reachable", false)):
			return true
	return false


## 画路：只画真实连接；节点中心到中心（节点不透明，会盖住线头，平移时不会断）
func _on_road_draw() -> void:
	if _road_layer == null or not is_instance_valid(_road_layer):
		return
	for link in _link_pairs:
		var na = active_nodes.get(link["a"])
		var nb = active_nodes.get(link["b"])
		if na == null or nb == null:
			continue
		if not is_instance_valid(na.btn) or not is_instance_valid(nb.btn):
			continue
		var pa: Vector2 = na.btn.position + Vector2(BTN_W, BTN_H) * 0.5
		var pb: Vector2 = nb.btn.position + Vector2(BTN_W, BTN_H) * 0.5
		var col: Color = PixelStyle.GOLD_D if bool(link["reachable"]) else Color8(58, 58, 68)
		_draw_pixel_road(pa, pb, col)


## 硬边像素路：8 方位都走中心到中心；正交直走，斜向 2px 阶梯（每 2px 一段，y 对齐 2px）
func _draw_pixel_road(a: Vector2, b: Vector2, color: Color) -> void:
	var dx := b.x - a.x
	var dy := b.y - a.y
	var w := 4.0
	if absf(dy) < 2.0:
		var x0 := roundf(minf(a.x, b.x) / 2.0) * 2.0
		var x1 := roundf(maxf(a.x, b.x) / 2.0) * 2.0
		var y0 := roundf(a.y / 2.0) * 2.0
		_road_layer.draw_rect(Rect2(x0, y0 - w * 0.5, x1 - x0, w), color)
		return
	if absf(dx) < 2.0:
		var ya := roundf(minf(a.y, b.y) / 2.0) * 2.0
		var yb := roundf(maxf(a.y, b.y) / 2.0) * 2.0
		var xc := roundf(a.x / 2.0) * 2.0
		_road_layer.draw_rect(Rect2(xc - w * 0.5, ya, w, yb - ya), color)
		return
	var steps := maxi(int(absf(dx) / 2.0), 1)
	var step_y := dy / float(steps)
	var prev_y := roundf(a.y / 2.0) * 2.0
	var y := a.y
	for i in steps:
		var x0 := a.x + signf(dx) * 2.0 * i
		y += step_y
		var yq := roundf(y / 2.0) * 2.0
		var top := minf(prev_y, yq) - w * 0.5
		var seg_h := absf(yq - prev_y) + w
		_road_layer.draw_rect(Rect2(roundf(x0 / 2.0) * 2.0, top, 2.0, seg_h), color)
		prev_y = yq


## 九宫格中心：固定布局之后容器不再随内容浮动，直接用常量反算（不再读 global_position）
## GRID_CENTER 是屏幕坐标；MapStage 从屏幕 y = MAP_STAGE_TOP 开始，NodeContainer 铺满舞台。
const MAP_STAGE_TOP := 196.0

func _get_center_pos() -> Vector2:
	return GRID_CENTER - Vector2(0, MAP_STAGE_TOP) - Vector2(BTN_W, BTN_H) / 2

func _get_grid_position(grid_index: int, center_pos: Vector2) -> Vector2:
	if grid_index == 4:
		return center_pos
	var dir_name = ""
	match grid_index:
		0: dir_name = "north_west"
		1: dir_name = "north"
		2: dir_name = "north_east"
		3: dir_name = "west"
		5: dir_name = "east"
		6: dir_name = "south_west"
		7: dir_name = "south"
		8: dir_name = "south_east"
	if dir_name.is_empty():
		return center_pos
	return center_pos + _get_direction_offset(dir_name)

func _refresh_nodes() -> void:
	for node_id in active_nodes:
		var node = active_nodes[node_id]
		if node.btn and is_instance_valid(node.btn):
			node.btn.queue_free()
	active_nodes.clear()

	var grid = map_controller.get_location_grid()
	var center_pos = _get_center_pos()
	_ensure_road_layer()

	for i in grid.size():
		var cell = grid[i]
		var loc_id = cell.get("id", "")
		if loc_id.is_empty():
			continue

		var pos = _get_grid_position(i, center_pos)
		var is_current = cell.get("is_current", false)
		# 直接把格子数据交给 _create_node：里面有 name / type / reachable
		var btn = _create_node(loc_id, cell, pos, is_current)
		btn.modulate.a = 0.0
		var tween = create_tween()
		tween.tween_property(btn, "modulate:a", 1.0, 0.2).set_ease(Tween.EASE_OUT)

		active_nodes[loc_id] = {"btn": btn, "base_pos": pos}

	_refresh_roads()
	_deferred_relayout()


## 布局稳定后按最终坐标再对齐一次（窗口尺寸变化 / 首帧）
func _deferred_relayout() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if is_animating:
		return
	_reposition_nodes()


func _reposition_nodes() -> void:
	if map_controller == null:
		return
	var grid = map_controller.get_location_grid()
	var center_pos = _get_center_pos()
	for i in grid.size():
		var cell = grid[i]
		var lid := str(cell.get("id", ""))
		if lid.is_empty() or not active_nodes.has(lid):
			continue
		var nd: Dictionary = active_nodes[lid]
		var p := _get_grid_position(i, center_pos)
		nd["base_pos"] = p
		if nd["btn"] and is_instance_valid(nd["btn"]):
			nd["btn"].position = p
	_refresh_roads()

func _update_location_grid():
	_refresh_nodes()


func receive_data(data: Dictionary) -> void:
	var map_id = data.get("map_id", "test_map")
	var map_state = data.get("map_state", {})
	if data.get("test_mode", false):
		map_controller.test_mode = true
	if data.get("endless_mode", false):
		map_controller.endless_mode = true
	if not map_state.is_empty():
		# 处理战斗存活的敌人和胜利后的楼层清除
		var survived = map_state.get("survived_battle", false)
		var alive_list = map_state.get("alive_enemy_ids", [])
		var cleared_layer = map_state.get("endless_layer_cleared", 0)
		map_controller.deserialize_state(map_state)
		if survived:
			map_controller.remove_dead_enemies(alive_list)
		if cleared_layer > 0 and (map_controller.endless_mode or map_controller.test_mode):
			map_controller.mark_layer_cleared(cleared_layer)
		var location_data = map_controller.get_current_location_data()
		if not location_data.is_empty():
			_apply_location_data(location_data)
			_update_location_grid()
			_update_interactables()
	else:
		if not map_controller.load_map(map_id):
			push_error("Failed to load map")
	_refresh_logs()
	if not map_controller.test_mode:
		SaveManager.save_map_state()
	# 连接 GameData 信号实现状态栏实时刷新
	_refresh_status_on_signal()

## 地点内容 → 信息区（名称 + 描述）；高度固定
func _apply_location_data(location_data: Dictionary) -> void:
	location_label.text = _map_title()
	location_name_label.text = _display_location_name(location_data)
	description_label.text = str(location_data.get("description", ""))

## 信息区第一行的地点名：直接显示这个地点在九宫格上的名字（无尽模式是"第 N 层·类型"、正常地图是真实地名）。
## 旧版对所有节点都写"塔门"，所有地点同名——已废弃。
func _display_location_name(location_data: Dictionary) -> String:
	if map_controller != null:
		var grid: Array = map_controller.get_location_grid()
		if grid.size() > 4:
			var center_name := str(grid[4].get("name", "")).strip_edges()
			if not center_name.is_empty():
				return center_name
	var raw := str(location_data.get("name", "")).strip_edges()
	return raw if not raw.is_empty() else "未知地点"

func _on_location_changed(location_data: Dictionary):
	_pending_location_data = location_data
	if not map_controller.test_mode:
		SaveManager.save_map_state()
	# 动画中先不动 UI 内容（高度虽然固定，文字在平移中途换掉也会闪）；动画结束再贴上去
	if is_animating:
		return
	_apply_location_data(location_data)
	_update_location_grid()
	_update_interactables()

## 交互物状态 → 中文（UI 里不出现英文）
func _state_cn(state: String) -> String:
	match state:
		"closed": return "未开"
		"opened": return "已开"
		"used": return "已用"
		"cleared": return "已清"
		"default": return "默认"
		_: return state


func _update_interactables():
	for child in interactables_container.get_children():
		child.queue_free()
	
	var interactables = map_controller.get_interactables()
	
	if interactables.is_empty():
		var label = Label.new()
		label.text = "这里没有可交互的东西"
		interactables_container.add_child(label)
		return
	
	for interactable in interactables:
		var hbox = HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 10)
		
		var btn := PixelScreenKit.make_action_button(str(interactable.name), "", 96, 32, false)
		var state = interactable.get("state", "default")
		if state != "default":
			btn.text += "（%s）" % _state_cn(state)
		
		var interactable_id = interactable.id
		btn.pressed.connect(_on_interactable_pressed.bind(interactable_id))
		hbox.add_child(btn)
		UIStyle.attach_button_anim(btn)
		
		interactables_container.add_child(hbox)

func _on_interactable_pressed(interactable_id: String):
	request_select_interactable(interactable_id)

## 语义入口：选中交互物（显示它的动作按钮）
func request_select_interactable(interactable_id: String) -> Dictionary:
	var found := false
	for interactable in map_controller.get_interactables():
		if interactable is Dictionary and str(interactable.get("id", "")) == interactable_id:
			found = true
			break
	if not found:
		return {"ok": false, "code": "not_found"}
	map_controller.select_interactable(interactable_id)
	return {"ok": true, "code": "ok"}

func _on_interactable_selected(interactable_data: Dictionary):
	# 点"这里有"的单位 → 弹窗（不覆盖信息区的地点介绍）
	_close_action_popup()
	_action_popup = INTERACTABLE_POPUP.new()
	add_child(_action_popup)
	_action_popup.open(interactable_data, _on_popup_action, func(): map_controller.deselect_interactable())

## 弹窗里选了一个动作：先收弹窗，再走统一的 request_interact（状态变了会重新弹）
func _on_popup_action(interactable_id: String, action: String) -> void:
	_close_action_popup()
	request_interact(interactable_id, action)

func _close_action_popup() -> void:
	if _action_popup != null and is_instance_valid(_action_popup):
		_action_popup.queue_free()
	_action_popup = null

func _on_interactable_deselected():
	_close_action_popup()
	# 每次移动时 map_controller 会先发 interactable_deselected 再发 location_changed；
	# 动画期间内容等动画结束由 _do_move_animation 统一贴。
	if is_animating:
		return
	var loc := map_controller.get_current_location_data()
	if not loc.is_empty():
		_apply_location_data(loc)

## 语义入口：执行交互物动作（战斗/打开/休息…）
func request_interact(interactable_id: String, action: String) -> Dictionary:
	var selected: Dictionary = map_controller.get_selected_interactable()
	if selected.is_empty() or str(selected.get("id", "")) != interactable_id:
		# 与 UI 一致：必须先选中交互物，动作按钮才会出现
		return {"ok": false, "code": "wrong_state"}
	if not (action in selected.get("interactions", [])):
		return {"ok": false, "code": "not_found"}
	_execute_interaction(interactable_id, action)
	return {"ok": true, "code": "ok"}

func _execute_interaction(interactable_id: String, action: String):
	var result = map_controller.execute_interaction(interactable_id, action)
	
	if result.get("success", false):
		if result.get("trigger_battle", false):
			var enemy_ids = result.get("enemy_ids", [])
			if enemy_ids.is_empty():
				# 兼容旧的单敌人格式
				var single_id = result.get("enemy_id", "")
				if single_id != "":
					enemy_ids = [single_id]
			var layer = result.get("layer", 0)
			_start_group_battle(enemy_ids, layer)
		elif result.get("open_chest", false):
			_open_chest_reward(result.get("layer", 0))
		elif result.get("heal_amount", 0) > 0:
			var heal_amount = result.heal_amount
			if GameData:
				GameData.heal(heal_amount)

		if result.get("state_changed", false):
			_update_interactables()
			map_controller.select_interactable(interactable_id)


## 点空白收起交互弹窗：弹窗自己铺满全屏、暗底吞点击（见 interactable_popup.gd），这里不再处理。

func _update_node_appearance(btn: Button, is_current: bool, location_id: String) -> void:
	if is_current:
		btn.disabled = true
		btn.add_theme_color_override("font_color", PixelStyle.GOLD_L)
		btn.add_theme_color_override("font_disabled_color", PixelStyle.GOLD_L)
		for conn in btn.pressed.get_connections():
			btn.pressed.disconnect(conn.callable)
	else:
		btn.disabled = false
		btn.add_theme_color_override("font_color", PixelStyle.TEXT_BODY)
		if btn.pressed.get_connections().size() == 0:
			btn.pressed.connect(_on_node_pressed.bind(location_id))

const MOVE_DURATION := 0.45

## 移动到相邻格：3×3 窗口平移一格 = 所有内容同一位移量。
## 所有节点（含中心）从 final - pan 平移到 final；进入的从屏外滑入、离开的滑出并淡出；
## 连线每帧按节点当前位置重画 → 线和节点永远一起动。
## 只要 can_move_to 为真就一定有动画（旧实现用 has_movement 门控，才会"有时直接切过去"）。
func _do_move_animation(direction: int) -> void:
	if is_animating:
		return
	if not map_controller.can_move_to(direction):
		if map_controller.endless_mode and direction == MapController.Direction.NORTH:
			map_controller.map_state.add_log("move", "敌人阻拦了你，无法前进！")
		return
	is_animating = true

	var pan := _pan_for_direction(direction)
	var old_ids: Array = active_nodes.keys()
	var old_pos: Dictionary = {}
	for id in old_ids:
		var nd: Dictionary = active_nodes[id]
		if nd.btn and is_instance_valid(nd.btn):
			old_pos[id] = nd.btn.position

	map_controller.move_to_direction(direction)

	var new_grid := map_controller.get_location_grid()
	var idx_of := {}
	for i in new_grid.size():
		var lid := str(new_grid[i].get("id", ""))
		if not lid.is_empty():
			idx_of[lid] = i

	var center_pos := _get_center_pos()
	var moves: Array = []
	for i in new_grid.size():
		var cell: Dictionary = new_grid[i]
		var lid := str(cell.get("id", ""))
		if lid.is_empty():
			continue
		var target := _get_grid_position(i, center_pos)
		var from := target - pan
		var is_current := bool(cell.get("is_current", false))
		if active_nodes.has(lid) and active_nodes[lid].btn and is_instance_valid(active_nodes[lid].btn):
			var btn: Control = active_nodes[lid].btn
			btn.position = from
			_update_node_appearance(btn, is_current, lid)
			active_nodes[lid].base_pos = target
			moves.append({"btn": btn, "from": from, "to": target, "fade": 0.0})
		else:
			var new_btn := _create_node(lid, cell, from, is_current)
			new_btn.modulate.a = 0.0
			active_nodes[lid] = {"btn": new_btn, "base_pos": target}
			moves.append({"btn": new_btn, "from": from, "to": target, "fade": 1.0})

	var leaving: Array = []
	for lid in old_ids:
		if idx_of.has(lid):
			continue
		var nd: Dictionary = active_nodes.get(lid, {})
		var btn: Control = nd.get("btn")
		if btn == null or not is_instance_valid(btn):
			continue
		var p: Vector2 = old_pos.get(lid, btn.position)
		leaving.append({"btn": btn, "from": p, "to": p + pan})

	# 连线按新拓扑重算；动画期间逐帧重画
	_refresh_roads()

	var tw := create_tween()
	tw.tween_method(_apply_pan_frame.bind(moves, leaving), 0.0, 1.0, MOVE_DURATION) \
		.set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_QUAD)
	await tw.finished

	for entry in leaving:
		if is_instance_valid(entry.btn):
			entry.btn.queue_free()
	for lid in old_ids:
		if not idx_of.has(lid):
			active_nodes.erase(lid)
	for m in moves:
		if is_instance_valid(m.btn):
			m.btn.position = m.to
			m.btn.modulate.a = 1.0

	is_animating = false
	# 动画结束后再贴信息区内容（新地点的名称/描述/交互物）
	var loc := _pending_location_data if not _pending_location_data.is_empty() else map_controller.get_current_location_data()
	_apply_location_data(loc)
	_update_interactables()
	_refresh_roads()


## 逐帧：节点从 from 平移到 to；离开的节点滑出并淡出；连线跟着节点位置重画
func _apply_pan_frame(t: float, moves: Array, leaving: Array) -> void:
	for m in moves:
		if is_instance_valid(m.btn):
			m.btn.position = m.from.lerp(m.to, t)
			if float(m.fade) > 0.0:
				m.btn.modulate.a = t
	for m in leaving:
		if is_instance_valid(m.btn):
			m.btn.position = m.from.lerp(m.to, t)
			m.btn.modulate.a = 1.0 - t
	if _road_layer != null and is_instance_valid(_road_layer):
		_road_layer.queue_redraw()


## 移动到某方向时内容的位移量：北 = 内容下移一格，东 = 内容左移一格…
func _pan_for_direction(direction: int) -> Vector2:
	match direction:
		MapController.Direction.NORTH: return Vector2(0, BTN_H + GAP_Y)
		MapController.Direction.SOUTH: return Vector2(0, -(BTN_H + GAP_Y))
		MapController.Direction.EAST: return Vector2(-(BTN_W + GAP_X), 0)
		MapController.Direction.WEST: return Vector2(BTN_W + GAP_X, 0)
		MapController.Direction.NORTH_EAST: return Vector2(-(BTN_W + GAP_X), BTN_H + GAP_Y)
		MapController.Direction.NORTH_WEST: return Vector2(BTN_W + GAP_X, BTN_H + GAP_Y)
		MapController.Direction.SOUTH_EAST: return Vector2(-(BTN_W + GAP_X), -(BTN_H + GAP_Y))
		MapController.Direction.SOUTH_WEST: return Vector2(BTN_W + GAP_X, -(BTN_H + GAP_Y))
		_: return Vector2.ZERO


func _on_log_message(text: String):
	var label = Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 12)
	log_container.add_child(label)
	
	PixelScreenKit.trim_log(log_container, 100)
	
	_scroll_pending = true

func _rebuild_logs():
	var children = log_container.get_children()
	for child in children:
		log_container.remove_child(child)
		child.queue_free()
	
	var logs = map_controller.get_log_history(100)
	for entry in logs:
		var label = Label.new()
		label.text = entry.get("text", "")
		label.add_theme_font_size_override("font_size", 12)
		log_container.add_child(label)
	
	_scroll_pending = true

func _refresh_logs():
	_rebuild_logs()

func _on_status_pressed():
	if status_panel_open:
		_close_status_panel()
	else:
		_open_status_panel()

func _on_settings_pressed():
	_show_settings_dialog()

## 查看持有遗物：弹出可滚动的遗物列表（悬浮查看效果）
func _on_relic_pressed():
	if GameData == null:
		return
	var popup := PopupPanel.new()
	popup.name = "RelicPopup"
	var panel: Control = RELIC_LIST_PANEL.instantiate()
	popup.add_child(panel)
	add_child(popup)
	panel.setup(GameData.get_relics())
	popup.popup_hide.connect(popup.queue_free)
	popup.popup_centered()

## 角色入口：运行时塞进顶栏「遗物」右边（不改 MapScreen.tscn 布局），样式沿用顶栏牌匾
## 点开 = 角色悬浮窗（属性页在前、背包页在后，见 doc/items-and-progression.md §2）
func _create_character_button() -> void:
	if character_button != null and is_instance_valid(character_button):
		return
	var header := $Header
	character_button = Button.new()
	character_button.name = "CharacterButton"
	character_button.text = "角色"
	character_button.custom_minimum_size = Vector2(56, 28)
	character_button.focus_mode = Control.FOCUS_NONE
	header.add_child(character_button)
	if relic_button != null:
		header.move_child(character_button, relic_button.get_index() + 1)
	character_button.pressed.connect(_on_character_pressed)
	UIStyle.attach_button_anim(character_button)

## 打开角色悬浮窗（默认属性页）
func _on_character_pressed() -> void:
	if GameData == null:
		return
	var overlay: Control = INVENTORY_OVERLAY.new()
	add_child(overlay)
	if overlay.has_method("open"):
		overlay.open()

## 战斗胜利后回地图：把本次结算弹一次（替代已删除的独立奖励屏；数据来自 GameData.last_victory_rewards）
func _maybe_show_victory_rewards() -> void:
	if GameData == null:
		return
	var rewards: Dictionary = GameData.take_victory_rewards()
	if rewards.is_empty():
		return
	var overlay: Control = VICTORY_REWARD_OVERLAY.new()
	add_child(overlay)
	if overlay.has_method("open"):
		overlay.open(rewards)

## 连接 GameData 信号，状态栏打开时实时刷新（静默重建，无动画）
func _refresh_status_on_signal() -> void:
	if not GameData:
		return
	# 断开旧连接防止重复
	if GameData.hp_changed.is_connected(_on_game_data_changed):
		GameData.hp_changed.disconnect(_on_game_data_changed)
	if GameData.exp_changed.is_connected(_on_game_data_changed):
		GameData.exp_changed.disconnect(_on_game_data_changed)
	if GameData.level_changed.is_connected(_on_game_data_changed):
		GameData.level_changed.disconnect(_on_game_data_changed)
	if GameData.attribute_points_changed.is_connected(_on_game_data_changed):
		GameData.attribute_points_changed.disconnect(_on_game_data_changed)
	if GameData.gold_changed.is_connected(_on_game_data_changed):
		GameData.gold_changed.disconnect(_on_game_data_changed)
	
	# 监听所有相关信号
	GameData.hp_changed.connect(_on_game_data_changed)
	GameData.exp_changed.connect(_on_game_data_changed)
	GameData.level_changed.connect(_on_game_data_changed)
	GameData.attribute_points_changed.connect(_on_game_data_changed)
	GameData.gold_changed.connect(_on_game_data_changed)

## 状态数据变化时静默刷新（无动画重建）
func _on_game_data_changed(_a = null, _b = null) -> void:
	if not status_panel_open:
		return
	for child in status_panel_content.get_children():
		child.queue_free()
	_build_status_panel_content()


func _open_status_panel() -> void:
	for child in status_panel_content.get_children():
		child.queue_free()
	
	_build_status_panel_content()
	
	status_panel_open = true
	status_panel.offset_top = 0
	status_panel.offset_bottom = STATUS_PANEL_HEIGHT
	
	if status_panel_tween and status_panel_tween.is_running():
		status_panel_tween.kill()
	status_panel_tween = create_tween()
	status_panel_tween.tween_property(status_panel, "offset_top", -STATUS_PANEL_HEIGHT, 0.3).set_ease(Tween.EASE_OUT)

func _close_status_panel() -> void:
	if not status_panel_open:
		return
	
	if status_panel_tween and status_panel_tween.is_running():
		status_panel_tween.kill()
	status_panel_tween = create_tween()
	status_panel_tween.tween_property(status_panel, "offset_top", 0, 0.25).set_ease(Tween.EASE_IN)
	status_panel_tween.tween_callback(func(): status_panel_open = false)

func _build_status_panel_content() -> void:
	var header = HBoxContainer.new()
	var title = Label.new()
	title.text = "角色状态"
	title.add_theme_font_size_override("font_size", 20)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	
	var close_btn = Button.new()
	close_btn.text = "收起"
	close_btn.custom_minimum_size = Vector2(60, 28)
	close_btn.pressed.connect(_close_status_panel)
	header.add_child(close_btn)
	UIStyle.attach_button_anim(close_btn)
	status_panel_content.add_child(header)
	
	_add_panel_separator()
	
	if GameData:
		# 等级和经验条
		var level_row = HBoxContainer.new()
		level_row.add_theme_constant_override("separation", 10)
		
		var level_label = Label.new()
		level_label.text = "等级 %d" % GameData.player_level
		level_label.add_theme_font_size_override("font_size", 16)
		level_label.add_theme_color_override("font_color", PixelStyle.GOLD_L)
		level_row.add_child(level_label)
		
		var exp_text = Label.new()
		var exp_needed = GameData.get_exp_for_next_level()
		exp_text.text = "经验 %d/%d" % [GameData.player_exp, exp_needed]
		exp_text.add_theme_font_size_override("font_size", 13)
		level_row.add_child(exp_text)
		
		status_panel_content.add_child(level_row)
		
		# 经验条
		var exp_bar_bg = ColorRect.new()
		exp_bar_bg.color = Color(0.15, 0.15, 0.2)
		exp_bar_bg.custom_minimum_size = Vector2(0, 10)
		status_panel_content.add_child(exp_bar_bg)
		
		var exp_bar_fill = ColorRect.new()
		exp_bar_fill.color = Color(0.3, 0.6, 1.0)
		exp_bar_fill.custom_minimum_size = Vector2(0, 10)
		exp_bar_fill.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		var ratio = float(GameData.player_exp) / float(exp_needed) if exp_needed > 0 else 0.0
		exp_bar_bg.add_child(exp_bar_fill)
		exp_bar_fill.anchor_right = ratio
		exp_bar_fill.anchor_bottom = 1.0
		exp_bar_fill.grow_horizontal = Control.GROW_DIRECTION_BOTH
		exp_bar_fill.grow_vertical = Control.GROW_DIRECTION_BOTH
		
		# 属性点显示
		var points_row = HBoxContainer.new()
		points_row.add_theme_constant_override("separation", 8)
		var points_label = Label.new()
		points_label.text = "可用属性点：%d" % GameData.player_attribute_points
		points_label.add_theme_font_size_override("font_size", 14)
		if GameData.player_attribute_points > 0:
			points_label.add_theme_color_override("font_color", PixelStyle.TEXT_SUCCESS)
		points_row.add_child(points_label)
		status_panel_content.add_child(points_row)
	
	_add_panel_separator()
	
	var info_grid = GridContainer.new()
	info_grid.columns = 6
	info_grid.add_theme_constant_override("h_separation", 8)
	info_grid.add_theme_constant_override("v_separation", 6)
	
	if GameData:
		# 生命 + 加点按钮（静默刷新，无动画）
		_add_stat_label(info_grid, "生命")
		_add_stat_value_with_btn(info_grid, "%d/%d" % [GameData.player_current_hp, GameData.player_max_hp], func():
			if GameData.use_attribute_point_hp():
				for child in status_panel_content.get_children():
					child.queue_free()
				_build_status_panel_content()
		)
		
		# 其他只读属性
		_add_stat_cell(info_grid, "金币", "%d" % GameData.gold)
		_add_stat_cell(info_grid, "胜场", "%d" % GameData.battles_won)
		_add_stat_cell(info_grid, "卡组", "%d张" % GameData.player_deck.size())
	status_panel_content.add_child(info_grid)
	
	_add_panel_separator()
	
	if GameData:
		var deck_label = Label.new()
		deck_label.text = "卡组"
		deck_label.add_theme_font_size_override("font_size", 15)
		status_panel_content.add_child(deck_label)
		
		var deck_scroll = ScrollContainer.new()
		deck_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		deck_scroll.custom_minimum_size = Vector2(0, 100)
		
		var deck_flow = HFlowContainer.new()
		deck_flow.add_theme_constant_override("h_separation", 8)
		deck_flow.add_theme_constant_override("v_separation", 6)
		deck_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		
		for card in GameData.player_deck:
			var card_bg = PanelContainer.new()
			var card_style = StyleBoxFlat.new()
			card_style.bg_color = Color(0.12, 0.12, 0.2, 0.8)
			card_style.set_corner_radius_all(4)
			card_style.set_content_margin_all(6)
			card_bg.add_theme_stylebox_override("panel", card_style)
			card_bg.custom_minimum_size = Vector2(80, 32)
			
			var card_label = Label.new()
			card_label.text = card.name
			card_label.add_theme_font_size_override("font_size", 12)
			if card.is_upgraded:
				card_label.add_theme_color_override("font_color", PixelStyle.TEXT_SUCCESS)
			card_bg.add_child(card_label)
			
			deck_flow.add_child(card_bg)
		
		deck_scroll.add_child(deck_flow)
		status_panel_content.add_child(deck_scroll)

func _add_stat_cell(grid: GridContainer, stat_name: String, value: String) -> void:
	var name_label = Label.new()
	name_label.text = stat_name
	name_label.add_theme_color_override("font_color", PixelStyle.TEXT_SECONDARY)
	name_label.add_theme_font_size_override("font_size", 13)
	grid.add_child(name_label)
	
	var value_label = Label.new()
	value_label.text = value
	value_label.add_theme_font_size_override("font_size", 15)
	grid.add_child(value_label)

## 添加属性标签（只读）
func _add_stat_label(grid: GridContainer, text: String) -> void:
	var label = Label.new()
	label.text = text
	label.add_theme_color_override("font_color", PixelStyle.TEXT_SECONDARY)
	label.add_theme_font_size_override("font_size", 13)
	grid.add_child(label)

## 添加属性值 + 加点按钮（在 GridContainer 中占一列）
func _add_stat_value_with_btn(grid: GridContainer, value_text: String, on_pressed: Callable) -> void:
	var hbox = HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 6)
	
	var value_label = Label.new()
	value_label.text = value_text
	value_label.add_theme_font_size_override("font_size", 15)
	hbox.add_child(value_label)
	
	if GameData and GameData.player_attribute_points > 0:
		var add_btn = Button.new()
		add_btn.text = "+"
		add_btn.custom_minimum_size = Vector2(24, 24)
		add_btn.add_theme_font_size_override("font_size", 14)
		add_btn.pressed.connect(on_pressed)
		hbox.add_child(add_btn)
		UIStyle.attach_button_anim(add_btn)
	
	grid.add_child(hbox)

func _open_chest_reward(layer: int) -> void:
	if not GameData:
		return
	# 宝箱只给金币奖励，卡牌需通过战斗胜利等途径获取
	var gold = randi() % 20 + 5 + layer * 2  ## 基础5-24金币，随层数递增
	GameData.add_gold(gold)
	map_controller.map_state.add_log("chest", "宝箱中获得了%d金币。" % gold)

func _add_panel_separator() -> void:
	var sep = HSeparator.new()
	status_panel_content.add_child(sep)

func _show_settings_dialog() -> void:
	var panel = SettingsPanel.new()
	panel.return_main_requested.connect(func():
		SaveManager.save_map_state()
		TransitionManager.transition(GameManager.go_to_main_menu)
	)
	panel.quit_game_requested.connect(func():
		SaveManager.save_map_state()
		TransitionManager.transition(func(): get_tree().quit())
	)
	add_child(panel)
	panel.popup_centered()

func _on_battle_requested(enemy_id: String):
	battle_requested.emit(enemy_id)

func _on_battle_request_internal(enemy_id: String):
	if enemy_id.is_empty():
		return
	
	var enemy_db = GameData.enemy_database
	var enemy = enemy_db.get_enemy(enemy_id)
	if enemy:
		SaveManager.save_before_battle(enemy_id, map_controller.map_state.current_map_id)
		TransitionManager.transition(GameManager.go_to_pre_battle_select.bind([enemy], map_controller.test_mode), null)

## 启动群体战斗（支持多个敌人ID）
func _start_group_battle(enemy_ids: Array, layer: int) -> void:
	if enemy_ids.is_empty():
		return
	var enemy_db = GameData.enemy_database
	var enemies: Array = []
	for entry in enemy_ids:
		if entry is String:
			var enemy = enemy_db.get_enemy(entry)
			if enemy:
				enemies.append(enemy)
		elif entry is Dictionary:
			enemies.append(entry)
	if enemies.is_empty():
		return
	
	# 保存战斗前存档（使用第一个敌人ID作为标识）
	var primary_id = ""
	if enemy_ids.size() > 0:
		var first = enemy_ids[0]
		if first is String:
			primary_id = first
		elif first is Dictionary:
			primary_id = first.get("id", "")
	var save_map_id = "test" if map_controller.test_mode else "endless"
	if map_controller.endless_mode:
		SaveManager.save_before_battle(primary_id, save_map_id, layer, map_controller.test_mode, map_controller.is_boss_layer(layer))
	else:
		SaveManager.save_before_battle(primary_id, map_controller.map_state.current_map_id, 0)
	
	TransitionManager.transition(GameManager.go_to_pre_battle_select.bind(enemies, map_controller.test_mode), null)

func get_map_state() -> Dictionary:
	return map_controller.serialize_state()

## [未调用] 加载地图状态。若已实现调用方，请删除此标记注释。
func load_map_state(state_data: Dictionary) -> void:
	map_controller.deserialize_state(state_data)


func _on_map_overview_pressed():
	var layout = _compute_overview_layout()
	var regions = _get_regions()

	if regions.is_empty():
		return

	var popup = PopupPanel.new()
	var panel_style = StyleBoxFlat.new()
	panel_style.bg_color = Color(0.08, 0.08, 0.14, 0.98)
	panel_style.set_corner_radius_all(8)
	panel_style.set_content_margin_all(12)
	popup.add_theme_stylebox_override("panel", panel_style)

	var vbox = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	popup.add_child(vbox)

	var title_bar = HBoxContainer.new()
	var back_btn = Button.new()
	back_btn.text = "<- 返回"
	back_btn.custom_minimum_size = Vector2(60, 28)
	back_btn.visible = false
	title_bar.add_child(back_btn)
	UIStyle.attach_button_anim(back_btn)

	var title_lbl = Label.new()
	title_lbl.text = "世界地图"
	title_lbl.add_theme_font_size_override("font_size", 20)
	title_lbl.add_theme_color_override("font_color", PixelStyle.GOLD_L)
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_bar.add_child(title_lbl)

	var close_btn = Button.new()
	close_btn.text = "关闭"
	close_btn.pressed.connect(func(): popup.hide())
	title_bar.add_child(close_btn)
	UIStyle.attach_button_anim(close_btn)
	vbox.add_child(title_bar)
	vbox.add_child(HSeparator.new())

	var scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	vbox.add_child(scroll)

	var canvas: Control = null
	var region_layout: Dictionary = {}
	var scale_factor = 1.0
	var panning = false
	var pan_start_mouse = Vector2.ZERO
	var pan_start_canvas_pos = Vector2.ZERO
	var in_region = false



	var show_region = func(region_id: String):
		var region_name = region_id
		var region_ids: Array = []
		for r in regions:
			if r.id == region_id:
				region_name = r.name
				region_ids = r.locations.duplicate()
				break

		var new_layout = _compute_overview_layout(region_ids)
		region_layout.clear()
		region_layout.merge(new_layout)

		for c in scroll.get_children():
			scroll.remove_child(c)
			c.queue_free()
		canvas = null

		back_btn.visible = true
		title_lbl.text = region_name
		in_region = true

		if region_layout.positions.is_empty():
			var empty_lbl = Label.new()
			empty_lbl.text = "该区域没有可显示的地点"
			scroll.add_child(empty_lbl)
			return

		var base_zoom = _compute_fit_zoom(region_layout, 660, 460)
		canvas = _build_overview_map(region_layout, base_zoom)
		canvas.position = Vector2.ZERO
		canvas.scale = Vector2(1, 1)
		scale_factor = 1.0
		canvas.mouse_filter = Control.MOUSE_FILTER_STOP
		canvas.gui_input.connect(func(event: InputEvent):
			if event is InputEventMouseButton:
				var pressed = event.is_pressed()
				if event.button_index == MOUSE_BUTTON_WHEEL_UP and pressed:
					var old_scale = scale_factor
					scale_factor = clampf(scale_factor * 1.08, 0.2, 4.0)
					var vp_size = scroll.size
					var center = vp_size / 2.0
					var map_local = (center - canvas.position) / old_scale
					canvas.scale = Vector2(scale_factor, scale_factor)
					canvas.position = center - map_local * scale_factor
					canvas.accept_event()
				elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and pressed:
					var old_scale = scale_factor
					scale_factor = clampf(scale_factor / 1.08, 0.2, 4.0)
					var vp_size = scroll.size
					var center = vp_size / 2.0
					var map_local = (center - canvas.position) / old_scale
					canvas.scale = Vector2(scale_factor, scale_factor)
					canvas.position = center - map_local * scale_factor
					canvas.accept_event()
				elif event.button_index == MOUSE_BUTTON_LEFT:
					if pressed:
						panning = true
						pan_start_mouse = Vector2(event.position.x, event.position.y)
						pan_start_canvas_pos = canvas.position
					else:
						panning = false
					canvas.accept_event()
			if event is InputEventMouseMotion and panning:
				var delta = Vector2(event.position.x, event.position.y) - pan_start_mouse
				canvas.position = pan_start_canvas_pos + delta * scale_factor
		)
		scroll.add_child(canvas)

	var show_world = func():
		for c in scroll.get_children():
			scroll.remove_child(c)
			c.queue_free()
		canvas = null

		back_btn.visible = false
		title_lbl.text = "世界地图"
		in_region = false

		var world_vbox = VBoxContainer.new()
		world_vbox.add_theme_constant_override("separation", 10)
		world_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL

		for r in regions:
			var entry = PanelContainer.new()
			var entry_style = StyleBoxFlat.new()
			entry_style.bg_color = Color(0.12, 0.12, 0.2, 0.8)
			entry_style.set_corner_radius_all(4)
			entry_style.set_content_margin_all(12)
			entry.add_theme_stylebox_override("panel", entry_style)
			entry.custom_minimum_size = Vector2(0, 50)
			entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL

			var entry_hbox = HBoxContainer.new()
			var name_lbl = Label.new()
			name_lbl.text = r.name
			name_lbl.add_theme_font_size_override("font_size", 16)
			name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			entry_hbox.add_child(name_lbl)

			var enter_btn = Button.new()
			enter_btn.text = "进入"
			enter_btn.pressed.connect(show_region.bind(r.id))
			entry_hbox.add_child(enter_btn)
			UIStyle.attach_button_anim(enter_btn)

			entry.add_child(entry_hbox)
			world_vbox.add_child(entry)

		scroll.add_child(world_vbox)

	back_btn.pressed.connect(show_world)
	show_world.call()

	add_child(popup)
	popup.popup_centered(Vector2i(700, 520))

func _get_regions() -> Array:
	var map_data = map_controller.current_map_data
	return map_data.get("regions", [])


func _build_overview_map(layout: Dictionary, zoom: float) -> Control:
	var positions = layout.positions
	var connections = layout.connections
	var locations = layout.locations
	var map_state_data = map_controller.map_state

	if positions.is_empty():
		var empty_lbl = Label.new()
		empty_lbl.text = "地图数据不可用"
		return empty_lbl

	var min_x = 0
	var max_x = 0
	var min_y = 0
	var max_y = 0
	for grid_pos in positions.values():
		min_x = mini(min_x, grid_pos.x)
		max_x = maxi(max_x, grid_pos.x)
		min_y = mini(min_y, grid_pos.y)
		max_y = maxi(max_y, grid_pos.y)

	var ov_btn_w := int(120 * zoom)
	var ov_btn_h := int(40 * zoom)
	var ov_gap_x := int(80 * zoom)
	var ov_gap_y := int(60 * zoom)
	var font_size := maxi(int(13 * zoom), 8)

	var grid_w = max_x - min_x + 1
	var grid_h = max_y - min_y + 1
	var canvas_w = grid_w * (ov_btn_w + ov_gap_x) + ov_gap_x
	var canvas_h = grid_h * (ov_btn_h + ov_gap_y) + ov_gap_y

	var canvas = Control.new()
	canvas.custom_minimum_size = Vector2(canvas_w, canvas_h)

	var grid_offset = Vector2(
		-min_x * (ov_btn_w + ov_gap_x) + ov_gap_x / 2.0,
		-min_y * (ov_btn_h + ov_gap_y) + ov_gap_y / 2.0
	)

	var current_id = map_state_data.current_location_id
	var visited_ids = map_state_data.visited_locations

	var drawn_pairs := []
	for conn in connections:
		var from_grid = positions.get(conn.from)
		var to_grid = positions.get(conn.to)
		if from_grid == null or to_grid == null:
			continue
		var pkey = conn.from + ":" + conn.to
		var rkey = conn.to + ":" + conn.from
		if drawn_pairs.has(pkey) or drawn_pairs.has(rkey):
			continue
		drawn_pairs.append(pkey)

		var from_pixel = Vector2(from_grid) * Vector2(ov_btn_w + ov_gap_x, ov_btn_h + ov_gap_y) + grid_offset + Vector2(ov_btn_w / 2.0, ov_btn_h / 2.0)
		var to_pixel = Vector2(to_grid) * Vector2(ov_btn_w + ov_gap_x, ov_btn_h + ov_gap_y) + grid_offset + Vector2(ov_btn_w / 2.0, ov_btn_h / 2.0)

		var line = Line2D.new()
		line.points = [from_pixel, to_pixel]
		line.width = maxf(1.0, 2.0 * zoom)
		line.default_color = Color(0.35, 0.35, 0.45, 0.5)
		canvas.add_child(line)

	for loc_id in positions:
		var grid_pos = positions[loc_id]
		var pixel_pos = Vector2(grid_pos) * Vector2(ov_btn_w + ov_gap_x, ov_btn_h + ov_gap_y) + grid_offset

		var loc_data = locations.get(loc_id, {})
		var is_visited = visited_ids.has(loc_id)
		var is_current = loc_id == current_id

		var bg = ColorRect.new()
		bg.size = Vector2(ov_btn_w, ov_btn_h)
		bg.position = pixel_pos
		if is_current:
			bg.color = Color(0.3, 0.25, 0.1, 0.9)
		elif is_visited:
			bg.color = Color(0.12, 0.12, 0.2, 0.85)
		else:
			bg.color = Color(0.08, 0.08, 0.12, 0.6)
		canvas.add_child(bg)

		var border = ColorRect.new()
		border.size = Vector2(ov_btn_w, ov_btn_h)
		border.position = pixel_pos
		border.color = Color.TRANSPARENT
		if is_current:
			border.color = Color(1, 0.8, 0.2, 0.8)
		elif is_visited:
			border.color = Color(0.4, 0.4, 0.5, 0.3)
		else:
			border.color = Color(0.2, 0.2, 0.25, 0.2)
		canvas.add_child(border)

		var lbl = Label.new()
		if is_visited:
			lbl.text = loc_data.get("name", loc_id)
		else:
			lbl.text = "???"
		lbl.position = pixel_pos + Vector2(6, (ov_btn_h - font_size) / 2.0)
		lbl.add_theme_font_size_override("font_size", font_size)
		if is_current:
			lbl.add_theme_color_override("font_color", PixelStyle.GOLD_L)
		elif is_visited:
			lbl.add_theme_color_override("font_color", PixelStyle.TEXT_SECONDARY)
		else:
			lbl.add_theme_color_override("font_color", PixelStyle.TEXT_DIM)
		canvas.add_child(lbl)

	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in canvas.get_children():
		if child is Control:
			child.mouse_filter = Control.MOUSE_FILTER_IGNORE

	return canvas


func _compute_fit_zoom(layout: Dictionary, avail_w: int, avail_h: int) -> float:
	var positions = layout.positions
	if positions.is_empty():
		return 1.0
	var min_x = 0
	var max_x = 0
	var min_y = 0
	var max_y = 0
	for grid_pos in positions.values():
		if grid_pos.x < 900:
			min_x = mini(min_x, grid_pos.x)
			max_x = maxi(max_x, grid_pos.x)
			min_y = mini(min_y, grid_pos.y)
			max_y = maxi(max_y, grid_pos.y)
	var grid_w = max_x - min_x + 1
	var grid_h = max_y - min_y + 1
	if grid_w <= 0 or grid_h <= 0:
		return 1.0
	var zoom_w = float(avail_w - 40) / float(grid_w * 200)
	var zoom_h = float(avail_h - 40) / float(grid_h * 100)
	return clampf(min(zoom_w, zoom_h), 0.25, 2.0)


func _compute_overview_layout(valid_ids: Array = []) -> Dictionary:
	var map_data = map_controller.current_map_data
	var all_locations = map_data.get("locations", {})
	var current_id = map_controller.map_state.current_location_id
	var use_filter = not valid_ids.is_empty()

	if use_filter and not valid_ids.has(current_id):
		if valid_ids.is_empty():
			return {"positions": {}, "connections": [], "locations": {}}
		current_id = valid_ids[0]

	var positions := {}
	var connections := []
	var enqueued := []
	var queue := []

	if all_locations.has(current_id):
		queue.push_back([current_id, Vector2i(0, 0)])
		enqueued.append(current_id)

	var dir_grid := {
		"north": Vector2i(0, -1),
		"south": Vector2i(0, 1),
		"east": Vector2i(1, 0),
		"west": Vector2i(-1, 0),
		"north_east": Vector2i(1, -1),
		"north_west": Vector2i(-1, -1),
		"south_east": Vector2i(1, 1),
		"south_west": Vector2i(-1, 1)
	}

	while queue.size() > 0:
		var entry = queue.pop_front()
		var lid = entry[0]
		var gpos = entry[1]

		if positions.has(lid):
			continue
		positions[lid] = gpos

		var loc_data = all_locations.get(lid, {})
		var conns = loc_data.get("connections", {})

		for dname in conns:
			var tid = conns[dname]
			if use_filter and not valid_ids.has(tid):
				continue
			var goff = dir_grid.get(dname, Vector2i(0, 0))
			var tpos = gpos + goff

			connections.append({"from": lid, "to": tid})
			if not enqueued.has(tid):
				enqueued.append(tid)
				queue.push_back([tid, tpos])

	var all_location_ids = valid_ids if use_filter else all_locations.keys()
	for lid in all_location_ids:
		if not positions.has(lid):
			positions[lid] = Vector2i(999, 999)

	return {"positions": positions, "connections": connections, "locations": all_locations}
