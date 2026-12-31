## 本次结算的钩子调用面板（一对：玩家来源在左、敌方来源在右；无边框）。
## ============================================================================
## 每行：图标占位 + `来源名称：生效效果`，按触发顺序从上到下。
## 左右按"这条效果属于谁"分（entry.owner_side），不按卡牌位置分：
##   player / 空阵营 → 左；enemy → 右。
## 无边框：只有极淡的底色 + 左上/右下两个 2px 角标；目标是"浮在画面上的一段字"。
## 图标只用占位（不画美术）：
##   passive → 蓝（玩家）/ 红（敌人）像素小人（头 5×5 + 身 8×8）
##   buff    → 紫色块；other → 灰色块
## 每侧最多 10 行，第 8 行起 alpha 0.8/0.6/0.4；行高固定 20，换图标不影响布局。
##
## 生命周期由调用方控制（面板内容一律"先算后播"：调用方用 settle_preview.gd 预演好再传进来，
## 面板本身从不写占位行，也不等结算完再改内容）：
##   对拼（ClashShow）：setup() 时 set_entries() → 段1 随卡淡入
##   单张结算（battle_controller）：set_entries() → begin_single() 淡入 → finish_single() 淡出
##   条目为空 = 不显示（调用方直接不建面板，面板自己也不占位）
extends Control

## 单侧面板（左/右各一个）
class SidePanel extends Control:
	const WIDTH := 320.0
	const MARGIN := 16.0
	const TOP_RATIO := 0.46
	const ROW_H := 20.0
	const ROW_GAP := 2
	const ICON_SLOT := 16.0
	const PAD := 6.0
	const MAX_ROWS := 10

	const COLOR_PASSIVE_PLAYER := Color(0.35, 0.55, 1.0)
	const COLOR_PASSIVE_ENEMY := Color(1.0, 0.35, 0.35)
	const COLOR_BUFF := Color(0.65, 0.45, 0.85)
	const COLOR_OTHER := Color(0.5, 0.5, 0.5)

	var _bg: ColorRect = null
	var _deco: Control = null
	var _rows: VBoxContainer = null
	## 本次内容算出的面板宽（上限 WIDTH=320）；在 set_rows 里算一次，显示期间不变
	var _width: float = WIDTH

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		visible = false
		# 极淡底色：只把字从背景里托出来，不做成"框"
		_bg = ColorRect.new()
		_bg.color = Color(PixelStyle.PANEL.r, PixelStyle.PANEL.g, PixelStyle.PANEL.b, 0.28)
		_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_bg)
		# 角标装饰：左上 / 右下各一个 2px L
		_deco = CornerMarks.new()
		_deco.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_deco)
		_rows = VBoxContainer.new()
		_rows.add_theme_constant_override("separation", ROW_GAP)
		_rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_rows)

	## 按原顺序填行；空数组 = 隐藏这一侧
	func set_rows(entries: Array) -> void:
		for child in _rows.get_children():
			_rows.remove_child(child)
			child.queue_free()
		if entries.is_empty():
			visible = false
			return
		var count: int = mini(entries.size(), MAX_ROWS)
		var rows: Array = []
		for i in count:
			var row: HBoxContainer = _make_row(entries[i], i)
			_rows.add_child(row)
			rows.append(row)
		# 面板宽度 = 本次最长一行的文字宽 + 图标位 + 间距 + 内边距 + 4px 余量；上限 320
		var max_text: float = 0.0
		for row in rows:
			var lbl = row.get_child(1) as Label
			if lbl == null:
				continue
			var font: Font = lbl.get_theme_font("font")
			if font == null:
				continue
			var font_size: int = lbl.get_theme_font_size("font_size")
			var text_w: float = font.get_string_size(lbl.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
			max_text = maxf(max_text, text_w)
		_width = minf(WIDTH, ceilf(max_text + ICON_SLOT + 6.0 + PAD * 2.0 + 4.0))
		# 行高按本次面板宽度下的换行结果算；本次显示期间不再变
		var total_h: float = 0.0
		for row in rows:
			var row_h: float = _row_height(row)
			row.custom_minimum_size.y = row_h
			total_h += row_h
		var h: float = total_h + maxi(0, count - 1) * ROW_GAP + PAD * 2.0
		size = Vector2(_width, h)
		_bg.size = size
		_deco.size = size
		_deco.queue_redraw()
		_rows.position = Vector2(PAD, PAD)
		_rows.size = Vector2(_width - PAD * 2.0, h - PAD * 2.0)
		visible = true

	func row_count() -> int:
		return _rows.get_child_count() if _rows != null else 0

	func width() -> float:
		return _width

	## 行高 = 本次面板宽度下换行后的文字高度（不低于 ROW_H）
	func _row_height(row: HBoxContainer) -> float:
		if row.get_child_count() < 2:
			return ROW_H
		var lbl = row.get_child(1) as Label
		if lbl == null:
			return ROW_H
		var font: Font = lbl.get_theme_font("font")
		if font == null:
			return ROW_H
		var font_size: int = lbl.get_theme_font_size("font_size")
		var avail: float = _width - PAD * 2.0 - ICON_SLOT - 6.0
		var sz: Vector2 = font.get_multiline_string_size(lbl.text, HORIZONTAL_ALIGNMENT_LEFT, avail, font_size)
		return maxf(ROW_H, ceilf(sz.y) + 2.0)

	func _make_row(entry: Dictionary, index: int) -> HBoxContainer:
		var row := HBoxContainer.new()
		row.custom_minimum_size = Vector2(0, ROW_H)   # 行高下限；实际高度由换行后的文字撑开
		row.add_theme_constant_override("separation", 6)
		row.modulate.a = _row_alpha(index)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var slot := Control.new()
		slot.custom_minimum_size = Vector2(ICON_SLOT, ICON_SLOT)
		slot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.add_child(_make_icon(entry))
		var lbl := Label.new()
		lbl.text = _row_text(entry)
		lbl.add_theme_font_size_override("font_size", PixelStyle.FONT_BODY)
		lbl.add_theme_color_override("font_color", PixelStyle.GOLD_L)
		lbl.clip_text = false
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# 两侧都是 [图标][文字]；内容普通左对齐，不按卡做特殊对齐
		row.add_child(slot)
		row.add_child(lbl)
		return row

	## 图标占位：被动 → 玩家蓝/敌人红像素小人；buff/其它 → 色块 + 阵营色签（蓝/红）
	## 阵营色签保证"一眼看出这条来自玩家还是敌方"，不只靠左右面板位置。
	func _make_icon(entry: Dictionary) -> Control:
		var side_enemy := str(entry.get("owner_side", "")) == "enemy"
		var side_color: Color = COLOR_PASSIVE_ENEMY if side_enemy else COLOR_PASSIVE_PLAYER
		var kind := str(entry.get("owner_kind", "other"))
		if kind == "passive":
			return PersonIcon.new(side_color, ICON_SLOT)
		return SideBlock.new(side_color, COLOR_BUFF if kind == "buff" else COLOR_OTHER, ICON_SLOT)

	## 第 8 行起渐隐：0.8 / 0.6 / 0.4
	func _row_alpha(index: int) -> float:
		if index < 7:
			return 1.0
		return maxf(1.0 - 0.2 * float(index - 6), 0.3)

	func _row_text(entry: Dictionary) -> String:
		var owner_label := str(entry.get("owner_label", ""))
		if owner_label.is_empty():
			owner_label = "未知来源"
		var effect := str(entry.get("effect", ""))
		if effect.is_empty():
			effect = _format_value_change(entry.get("before"), entry.get("after"))
		return "%s：%s" % [owner_label, effect]

	func _format_value_change(before, after) -> String:
		var numeric := (before is int or before is float) and (after is int or after is float)
		if numeric:
			if int(before) == int(after):
				return "触发（%s）" % str(before)
			return "%s → %s" % [str(before), str(after)]
		return "触发"

## 像素小人占位：头 5×5 + 身体 8×8，两段色块（不是美术）
class PersonIcon extends Control:
	var color: Color

	func _init(c: Color, slot: float = 16.0) -> void:
		color = c
		custom_minimum_size = Vector2(slot, slot)
		size = Vector2(slot, slot)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		# 头 6×6 + 身体 10×8（两段像素块，能看出是人形占位；不是美术）
		var head := Vector2(6, 6)
		var body := Vector2(10, 8)
		draw_rect(Rect2(Vector2((size.x - head.x) * 0.5, 0), head), color)
		draw_rect(Rect2(Vector2((size.x - body.x) * 0.5, 7), body), color)

## 色块占位（buff/其它）：2px 阵营色签（蓝/红）+ 12×12 类型色块（紫/灰）
class SideBlock extends Control:
	var side_color: Color
	var block_color: Color

	func _init(sc: Color, bc: Color, slot: float = 16.0) -> void:
		side_color = sc
		block_color = bc
		custom_minimum_size = Vector2(slot, slot)
		size = Vector2(slot, slot)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		draw_rect(Rect2(0, 2, 2, 12), side_color)
		draw_rect(Rect2(4, 2, 12, 12), block_color)

## 无边框装饰：左上 / 右下各一个 2px L 角标
class CornerMarks extends Control:
	func _draw() -> void:
		var c := Color(PixelStyle.GOLD_D.r, PixelStyle.GOLD_D.g, PixelStyle.GOLD_D.b, 0.8)
		var arm := 12.0
		var w := 2.0
		draw_rect(Rect2(0, 0, arm, w), c)
		draw_rect(Rect2(0, 0, w, arm), c)
		draw_rect(Rect2(size.x - arm, size.y - w, arm, w), c)
		draw_rect(Rect2(size.x - w, size.y - arm, w, arm), c)

var _ui
var _left: SidePanel = null
var _right: SidePanel = null
## 卡牌锚点：面板跟着卡走（左面板右缘 = 左卡左缘 − PANEL_GAP；右面板左缘 = 右卡右缘 + PANEL_GAP）
var _left_card: Rect2 = Rect2()
var _right_card: Rect2 = Rect2()
var _has_bounds: bool = false

## 面板与卡牌之间的间距
const PANEL_GAP := 24.0

## 左右各占的宽度（面板宽 + 边距）：ClashShow 布局卡牌时两边都要避让
static func reserved_side_width() -> float:
	return SidePanel.WIDTH + SidePanel.MARGIN

func _init(ui) -> void:
	_ui = ui
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 510
	visible = false
	modulate.a = 0.0
	_left = SidePanel.new()
	_right = SidePanel.new()
	add_child(_left)
	add_child(_right)

## 按"这条效果属于谁"分左右；触发顺序不变
func set_entries(entries: Array) -> void:
	var player_rows: Array = []
	var enemy_rows: Array = []
	for e in entries:
		if str(e.get("owner_side", "")) == "enemy":
			enemy_rows.append(e)
		else:
			player_rows.append(e)   # 没有阵营的（流程/临时）归玩家侧
	# 每侧固定 320 宽；面板位置以卡牌为锚点，左文字右对齐 / 右文字左对齐
	_left.set_rows(player_rows)
	_right.set_rows(enemy_rows)
	visible = _left.row_count() > 0 or _right.row_count() > 0
	if visible:
		place()

func row_count() -> int:
	return _left.row_count() + _right.row_count()

## 设置卡牌锚点（对拼传两张卡；单张传同一个 rect）。面板位置会跟着卡走。
func set_card_bounds(left_rect: Rect2, right_rect: Rect2) -> void:
	_left_card = left_rect
	_right_card = right_rect
	_has_bounds = true
	if visible:
		place()

func place() -> void:
	var vp: Vector2 = _ui.root_node.get_viewport_rect().size
	size = vp
	if not _has_bounds:
		# 没有卡牌锚点（取证/调试）：退回屏幕两侧的默认位置
		var top: float = round(vp.y * SidePanel.TOP_RATIO)
		_left.position = Vector2(SidePanel.MARGIN, top)
		_right.position = Vector2(vp.x - _right.width() - SidePanel.MARGIN, top)
		return
	var min_x: float = SidePanel.MARGIN
	var left_w: float = _left.width()
	var right_w: float = _right.width()
	# 左面板右缘贴左卡左缘 − 24；右面板左缘贴右卡右缘 + 24；宽度按本次内容（上限 320）
	var left_x: float = clampf(round(_left_card.position.x - PANEL_GAP - left_w), min_x, vp.x - min_x - left_w)
	var right_x: float = clampf(round(_right_card.end.x + PANEL_GAP), min_x, vp.x - min_x - right_w)
	# 垂直：整体居中于卡牌（两张卡取共同上下界的中心）
	var card_top: float = minf(_left_card.position.y, _right_card.position.y)
	var card_bottom: float = maxf(_left_card.end.y, _right_card.end.y)
	var center_y: float = (card_top + card_bottom) * 0.5
	_left.position = Vector2(left_x, _top_for(_left, center_y, vp))
	_right.position = Vector2(right_x, _top_for(_right, center_y, vp))

func _top_for(panel: Control, center_y: float, vp: Vector2) -> float:
	var h: float = panel.size.y
	var top: float = round(center_y - h * 0.5)
	return clampf(top, SidePanel.MARGIN, maxf(SidePanel.MARGIN, vp.y - h - SidePanel.MARGIN))

## 单张结算：内容由调用方先 set_entries() 填好，这里只做淡入（没有占位行）
func begin_single(fade_in: float = 0.12) -> void:
	visible = row_count() > 0
	modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 1.0, fade_in)
	await tw.finished

## 单张结算收尾：与卡/伤害演出一起淡出（不再额外停留）
func finish_single(fade_out: float = 0.15) -> void:
	if not is_inside_tree():
		return
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, fade_out)
	await tw.finished
	queue_free()
