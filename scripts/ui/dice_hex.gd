## 六边形骰子节点：像素阶梯正六边形格子+速度数字，支持空/装填/激活三种状态配色。
## 像素风：所有坐标落在 2px 网格（1 dw = 2 屏幕像素）上，只用矩形铺块，硬边、零抗锯齿；
## 公开接口、配色与数值显示逻辑不变（改的只是"怎么画"，不是"画什么"）。
class_name DiceHex
extends Control

## 1 设计像素 = 2 屏幕像素（与 ui/pixel_style.gd 的 PixelStyle.GRID 同口径）
## 描边固定 1 dw（= 2 屏幕像素），符合像素 UI「只用偶数线宽」的规则
const GRID := 2

var dice_value: String = "?" : set = set_value
var bg_color: Color = Color(0.16, 0.17, 0.21)      ## 背景色
var border_color: Color = Color(0.4, 0.42, 0.48)   ## 边框色
var text_color: Color = Color(0.5, 0.5, 0.55)      ## 文字色
var _value_font_size: int = PixelStyle.FONT_BODY

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	# 位置变了要重画：绘制原点按全局 2px 格对齐，位置一动旧对齐就作废
	set_notify_transform(true)
	queue_redraw()

func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED:
		queue_redraw()

func set_value(v: String) -> void:
	dice_value = v
	queue_redraw()

## 设置三种状态配色 (is_filled=已装填, is_active=激活待装填)
func set_state_colors(is_filled: bool, is_active: bool) -> void:
	if is_active:
		# 激活：金色高亮
		bg_color = Color(0.24, 0.19, 0.06)
		border_color = Color(1.0, 0.85, 0.3)
		text_color = Color(1.0, 0.85, 0.3)
	elif is_filled:
		# 已装填：正常色（蓝底黄字）
		bg_color = Color(0.13, 0.16, 0.24)
		border_color = Color(0.45, 0.6, 0.9)
		text_color = Color(1.0, 0.92, 0.5)
	else:
		# 空：灰色
		bg_color = Color(0.16, 0.17, 0.21)
		border_color = Color(0.4, 0.42, 0.48)
		text_color = Color(0.5, 0.5, 0.55)
	queue_redraw()

## 缩放反馈（悬浮/点击）
func set_hover_scale(scale_factor: float) -> void:
	pivot_offset = size / 2
	var tw = create_tween()
	tw.tween_property(self, "scale", Vector2.ONE * scale_factor, 0.12).set_ease(Tween.EASE_OUT)

func _draw() -> void:
	# 只按整 dw 算：宽高取 GRID 的整数倍，余数留给外框，保证左右/上下对称且不踩半像素
	var dw: int = int(size.x) / GRID
	var dh: int = int(size.y) / GRID
	if dw < 4 or dh < 4:
		return
	var inside := _hex_mask(dw, dh)
	var origin := _lattice_origin()
	# 先铺满六边形，再把外圈 1dw 刷成描边色 —— 阶梯轮廓天然 4 连通，不会断角
	_paint_runs(inside, origin, bg_color, dw, dh)
	_paint_runs(_border_mask(inside, dw, dh), origin, border_color, dw, dh)
	# 文字（显示逻辑不变，位置吸附到 2px 格）
	# 字体取主题的像素字体（zpix，12px = 0% 抗锯齿，见 doc/ui_kit_spec.md §2.1/§9.4）；
	# 原来写死 ThemeDB.fallback_font（平滑字体），数字会糊成灰边，和像素六边形不是一套
	var font := get_theme_font("font")
	if font == null:
		font = ThemeDB.fallback_font
	if font:
		var fs := _value_font_size
		var text_size := font.get_string_size(dice_value, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		var pos := Vector2((size.x - text_size.x) / 2.0, (size.y + text_size.y * 0.72) / 2.0)
		pos = Vector2(round(pos.x / GRID), round(pos.y / GRID)) * GRID + origin
		draw_string(font, pos, dice_value, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, text_color)

## 逐行算六边形遮罩（尖顶朝上，比例沿用旧矢量版：宽 = √3·r、高 = 2r 的整数化）。
## 用像素中心判定每行的左右边界，所以结果左右对称、边界落在整 dw 上。
func _hex_mask(dw: int, dh: int) -> Array:
	var hw := dw * 0.5
	var hh := dh * 0.5
	var taper := hh * 0.5          # 上下各 r/2 行内收到顶点，中间 r 行是满宽
	var mask: Array = []
	for y in dh:
		var dy := absf(y + 0.5 - hh)
		var half := hw
		if dy > taper:
			half = hw * maxf(hh - dy, 0.0) / taper
		var x0 := int(ceil(hw - half - 0.5))
		var x1 := int(floor(hw + half - 0.5))
		var row: Array = []
		row.resize(dw)
		for x in dw:
			row[x] = x >= x0 and x <= x1
		mask.append(row)
	return mask

## 外圈遮罩：属于六边形、且 4 邻里有外部 → 1dw 厚、随阶梯走的硬边
func _border_mask(inside: Array, dw: int, dh: int) -> Array:
	var border: Array = []
	border.resize(dh)
	for y in dh:
		var row: Array = []
		row.resize(dw)
		for x in dw:
			row[x] = inside[y][x] and (
				x == 0 or y == 0 or x == dw - 1 or y == dh - 1
				or not inside[y][x - 1] or not inside[y][x + 1]
				or not inside[y - 1][x] or not inside[y + 1][x])
		border[y] = row
	return border

## 把遮罩按行合并成连续段画实心矩形（每段 1 dw 高，坐标全是 GRID 的整数倍）
func _paint_runs(sel: Array, origin: Vector2, col: Color, dw: int, dh: int) -> void:
	for y in dh:
		var x := 0
		while x < dw:
			if not sel[y][x]:
				x += 1
				continue
			var start := x
			while x < dw and sel[y][x]:
				x += 1
			draw_rect(Rect2(
				origin.x + start * GRID, origin.y + y * GRID,
				(x - start) * GRID, GRID), col, true)

## 绘制原点：把 2×2 块的边界钉在屏幕偶数像素上，和背景（576×324 最近邻 2x）的块对齐
func _lattice_origin() -> Vector2:
	var gp := global_position
	return Vector2(-fposmod(gp.x, float(GRID)), -fposmod(gp.y, float(GRID)))
