## 像素血条：extends ProgressBar，用 _draw() 自绘分段血条。
## 节点类型保持 ProgressBar，所以 ActorSlot.tscn 和 actor_slot.gd 的 max_value/value 用法不动。
## 颜色由 actor_slot 通过 set_fill_color() 传进来（红=血 / 白=有盾）。
class_name PixelBar
extends ProgressBar

var _fill_color: Color = PixelStyle.BLOOD
var _is_block: bool = false

func _ready() -> void:
	if not PixelStyle.ENABLED:
		return
	# 顶掉主题底（只影响本实例），否则会和自绘的分段叠在一起
	var empty := StyleBoxEmpty.new()
	add_theme_stylebox_override("background", empty)
	add_theme_stylebox_override("fill", empty)
	value_changed.connect(func(_v): queue_redraw())
	changed.connect(queue_redraw)

func set_fill_color(c: Color, is_block: bool = false) -> void:
	_fill_color = c
	_is_block = is_block
	queue_redraw()

func _draw() -> void:
	if not PixelStyle.ENABLED:
		return
	var w := int(size.x)
	var h := int(size.y)
	if w < 6 or h < 3:
		return

	# 外框（暗）
	draw_rect(Rect2(0, 0, w, h), PixelStyle.INK, true)

	var iw := w - 2
	var ih := h - 2
	var ratio := 0.0
	if max_value > 0.0:
		ratio = clampf(value / max_value, 0.0, 1.0)
	var fw := int(round(iw * ratio))

	# 空槽
	draw_rect(Rect2(1, 1, iw, ih), PixelStyle.PANEL, true)

	# 填充 + 每 4px 一道 1px 暗刻痕
	if fw > 0:
		var col := Color(1, 1, 1) if _is_block else _fill_color
		draw_rect(Rect2(1, 1, fw, ih), col, true)
		var x := 4
		while x < fw:
			draw_rect(Rect2(1 + x, 1, 1, ih), PixelStyle.INK, true)
			x += 4
		# 顶部 1px 亮边（受光）
		if ih >= 3:
			draw_rect(Rect2(1, 1, fw, 1), Color(col.r * 1.25, col.g * 1.25, col.b * 1.25, 1), true)
