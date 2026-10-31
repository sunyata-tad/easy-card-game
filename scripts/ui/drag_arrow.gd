## 拖拽箭头：抛物线连线，用于骰子对拼指向、敌人意图显示、卡牌拖拽瞄准。
## 绘制二次贝塞尔曲线（抛物线），支持虚线（范围攻击次要目标）和实线（主要目标）。
## 颜色：友方蓝色（默认），敌方红色（通过 set_color 设置）。
class_name DragArrow
extends Control

var start_pos: Vector2 = Vector2.ZERO     ## 箭头起始位置
var end_pos: Vector2 = Vector2.ZERO       ## 箭头终点位置
var is_visible: bool = false             ## 是否显示
var is_dashed: bool = false              ## 虚线模式（范围攻击次要目标）
var arc_ratio: float = 0.18              ## 弧度比例（控制点偏移量/距离）

## 美术参数——默认蓝色（友方）
var glow_color: Color = Color(0.3, 0.6, 1.0, 0.25)    ## 发光颜色（外层光晕）
var line_color: Color = Color(0.4, 0.7, 1.0, 0.9)     ## 主线颜色
var head_color: Color = Color(0.6, 0.85, 1.0, 1.0)    ## 箭头颜色
var glow_width: float = 10.0          ## 发光线宽
var line_width: float = 3.5           ## 主线线宽
var head_size: float = 18.0           ## 箭头尺寸
var start_radius: float = 6.0         ## 起点圆圈半径

const CURVE_SEGMENTS := 28            ## 曲线采样段数

func _ready():
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 100

## 二次贝塞尔曲线上的点：P(t) = (1-t)²·P0 + 2(1-t)t·P1 + t²·P2
static func _bezier_point(t: float, p0: Vector2, p1: Vector2, p2: Vector2) -> Vector2:
	var u := 1.0 - t
	return u * u * p0 + 2.0 * u * t * p1 + t * t * p2

## 二次贝塞尔曲线在 t 处的切线方向（归一化）
static func _bezier_tangent(t: float, p0: Vector2, p1: Vector2, p2: Vector2) -> Vector2:
	var u := 1.0 - t
	var tang := 2.0 * u * (p1 - p0) + 2.0 * t * (p2 - p1)
	if tang.length() < 0.001:
		return Vector2.ZERO
	return tang.normalized()

## 计算抛物线控制点：中点 + 垂直方向偏移
func _compute_control() -> Vector2:
	var mid := (start_pos + end_pos) * 0.5
	var diff := end_pos - start_pos
	var distance := diff.length()
	if distance < 0.001:
		return mid
	var direction := diff / distance
	var perp := Vector2(-direction.y, direction.x)
	return mid + perp * distance * arc_ratio

## 采样曲线上所有点
func _sample_curve(p0: Vector2, p1: Vector2, p2: Vector2) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(CURVE_SEGMENTS + 1):
		var t := float(i) / float(CURVE_SEGMENTS)
		pts.append(_bezier_point(t, p0, p1, p2))
	return pts

## 自定义绘制：发光抛物线 + 主线 + 起点圆圈 + 箭头
func _draw():
	if not is_visible:
		return

	var diff := end_pos - start_pos
	var distance := diff.length()
	if distance < 10:
		return

	var p0 := start_pos
	var p2 := end_pos
	var p1 := _compute_control()
	var pts := _sample_curve(p0, p1, p2)

	# 1. 发光层 + 主线（按段绘制，虚线模式跳过奇数段）
	for i in range(CURVE_SEGMENTS):
		if is_dashed and i % 2 == 1:
			continue
		draw_line(pts[i], pts[i + 1], glow_color, glow_width, true)
	for i in range(CURVE_SEGMENTS):
		if is_dashed and i % 2 == 1:
			continue
		draw_line(pts[i], pts[i + 1], line_color, line_width, true)

	# 2. 起点圆圈（双层发光）
	draw_circle(start_pos, start_radius + 3, Color(glow_color.r, glow_color.g, glow_color.b, 0.2))
	draw_circle(start_pos, start_radius, line_color)
	draw_circle(start_pos, start_radius - 2, Color(0.05, 0.05, 0.08, 0.9))

	# 3. 箭头：沿曲线终点切线方向，凹底三角
	var direction := _bezier_tangent(1.0, p0, p1, p2)
	if direction == Vector2.ZERO:
		direction = diff / distance

	var head_base := end_pos - direction * head_size
	var perp := Vector2(-direction.y, direction.x)
	var head_w := head_size * 0.6
	var head_indent := head_size * 0.25

	var p_tip := end_pos
	var p_left := head_base + perp * head_w
	var p_right := head_base - perp * head_w
	var p_indent := head_base - direction * head_indent

	# 箭头发光
	var glow_pts := PackedVector2Array([p_tip, p_left + perp * 3, p_right - perp * 3])
	var glow_cols := PackedColorArray([glow_color, glow_color, glow_color])
	draw_polygon(glow_pts, glow_cols)

	# 箭头主体（凹底四边形）
	var head_pts := PackedVector2Array([p_tip, p_left, p_indent, p_right])
	var head_cols := PackedColorArray([head_color, head_color, head_color, head_color])
	draw_polygon(head_pts, head_cols)

	# 箭头描边
	draw_polyline(head_pts + PackedVector2Array([p_tip]), Color(1, 1, 1, 0.4), 1.0, true)

## 设置箭头的首尾位置并立即重绘
func set_points(from_pos: Vector2, to_pos: Vector2):
	start_pos = from_pos
	end_pos = to_pos
	is_visible = true
	queue_redraw()

var _fade_tween: Tween = null

func show_arrow():
	is_visible = true
	if _fade_tween and _fade_tween.is_valid():
		_fade_tween.kill()
	modulate.a = 0.0
	_fade_tween = create_tween()
	_fade_tween.tween_property(self, "modulate:a", 1.0, 0.15)
	queue_redraw()

func hide_arrow():
	is_visible = false
	if _fade_tween and _fade_tween.is_valid():
		_fade_tween.kill()
	modulate.a = 1.0
	queue_redraw()

## 设置箭头颜色（友方蓝色/敌方红色等）
func set_color(color: Color):
	line_color = color
	head_color = Color(color.r, color.g, color.b, 1.0)
	glow_color = Color(color.r, color.g, color.b, 0.25)
	if is_visible:
		queue_redraw()
