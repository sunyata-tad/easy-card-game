## 对拼连线：一整条抛物线，前半段蓝色（玩家方），后半段红色（敌方方），中间两个对指箭头。
## 统一控制点保证两半段是同一条抛物线的两半，视觉连贯。
class_name ClashArrow
extends Control

var start_pos: Vector2 = Vector2.ZERO     ## 玩家方端点（蓝色端）
var end_pos: Vector2 = Vector2.ZERO       ## 敌方方端点（红色端）
var is_visible: bool = false
var arc_ratio: float = 0.18               ## 弧度比例（控制点偏移量/距离），始终向上凸

## 美术参数——玩家半段蓝色
var player_glow: Color = Color(0.3, 0.6, 1.0, 0.25)
var player_line: Color = Color(0.4, 0.7, 1.0, 0.9)
var player_head: Color = Color(0.6, 0.85, 1.0, 1.0)

## 敌方半段红色
var enemy_glow: Color = Color(1.0, 0.35, 0.35, 0.25)
var enemy_line: Color = Color(1.0, 0.45, 0.45, 0.9)
var enemy_head: Color = Color(1.0, 0.55, 0.55, 1.0)

var glow_width: float = 10.0
var line_width: float = 3.5
var head_size: float = 18.0

const CURVE_SEGMENTS := 28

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

## 计算抛物线控制点：中点 + 垂直方向向上偏移（始终向上凸）
func _compute_control() -> Vector2:
	var mid := (start_pos + end_pos) * 0.5
	var diff := end_pos - start_pos
	var distance := diff.length()
	if distance < 0.001:
		return mid
	return mid + Vector2(0, -distance * arc_ratio)

func _sample_curve(p0: Vector2, p1: Vector2, p2: Vector2) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(CURVE_SEGMENTS + 1):
		var t := float(i) / float(CURVE_SEGMENTS)
		pts.append(_bezier_point(t, p0, p1, p2))
	return pts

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
	var half := CURVE_SEGMENTS / 2

	# 前半段（玩家蓝色）：t=0 到 t=0.5
	for i in range(half):
		draw_line(pts[i], pts[i + 1], player_glow, glow_width, true)
	for i in range(half):
		draw_line(pts[i], pts[i + 1], player_line, line_width, true)

	# 后半段（敌方红色）：t=0.5 到 t=1.0
	for i in range(half, CURVE_SEGMENTS):
		draw_line(pts[i], pts[i + 1], enemy_glow, glow_width, true)
	for i in range(half, CURVE_SEGMENTS):
		draw_line(pts[i], pts[i + 1], enemy_line, line_width, true)

	# 中间两个对指箭头
	var mid_point := pts[half]
	var tang_mid := _bezier_tangent(0.5, p0, p1, p2)
	if tang_mid == Vector2.ZERO:
		tang_mid = diff / distance
	# 玩家方向箭头：指向玩家（切线反方向），蓝色
	_draw_head(mid_point, -tang_mid, player_head, player_glow)
	# 敌方方向箭头：指向敌方（切线正方向），红色
	_draw_head(mid_point, tang_mid, enemy_head, enemy_glow)

func _draw_head(tip: Vector2, direction: Vector2, head_color: Color, glow_color: Color):
	var head_base := tip - direction * head_size
	var perp := Vector2(-direction.y, direction.x)
	var head_w := head_size * 0.6
	var head_indent := head_size * 0.25
	var p_tip := tip
	var p_left := head_base + perp * head_w
	var p_right := head_base - perp * head_w
	var p_indent := head_base - direction * head_indent
	# 发光
	var glow_pts := PackedVector2Array([p_tip, p_left + perp * 3, p_right - perp * 3])
	var glow_cols := PackedColorArray([glow_color, glow_color, glow_color])
	draw_polygon(glow_pts, glow_cols)
	# 主体（凹底四边形）
	var head_pts := PackedVector2Array([p_tip, p_left, p_indent, p_right])
	var head_cols := PackedColorArray([head_color, head_color, head_color, head_color])
	draw_polygon(head_pts, head_cols)
	# 描边
	draw_polyline(head_pts + PackedVector2Array([p_tip]), Color(1, 1, 1, 0.4), 1.0, true)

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