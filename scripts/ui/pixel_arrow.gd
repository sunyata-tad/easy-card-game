## 像素箭头：继承 DragArrow（接口一致），只替换 _draw()。
## 画法（2026-12-06 重做，见 .dsh/work/T-20261206-ux-polish/design.md §2.4）：
## - 链路 = 沿二次贝塞尔每 2px 采样、落 2px 网格、画 4×4 方块 → 连续的像素路径，
##   不再使用"48px 一块旋转瓦片"（那种画法在浅弧上相邻块角度来回跳，看起来歪歪扭扭）。
## - 箭头尖 = 2px 网格扫描实心三角（16 档方向吸附），不再只按 dir.x 做左右镜像。
## - 线型 = 实线（我方）/ 虚线（敌方，8px 实 / 6px 空，按弧长）。**没有脉动/抖动**：
##   旧实现每 120ms 把整条箭头挪 1px，观感是"无意义地闪"，已删。
## - 对拼 = 同一条曲线前半 A 色、后半 B 色，中点两个尖端相向抵住（语义不变）。
class_name PixelArrow
extends DragArrow

## 线宽 / 台阶（屏幕 px，偶数，落在 2px 网格上）
const LINE_W := 4.0
const STEP := 2.0
## 敌方虚线节奏（按弧长）
const DASH_ON := 8.0
const DASH_OFF := 6.0
## 箭头尖
const HEAD_LEN := 16.0
const HEAD_HALF := 8.0
const ANGLE_SNAP := PI / 8.0
## 对拼中点两个尖端的间隙（各偏 1px）
const CLASH_TIP_GAP := 1.0

## 连线上有第三颗骰子挡路时，把弧抬到它上方需要的 arc_ratio（纯计算，UI 与画廊共用同一份）。
## blockers 是其它骰子的中心点数组；a_center/b_center 是两端骰子中心（要排除掉）。
static func arc_ratio_clearing(start_pos: Vector2, end_pos: Vector2, a_center: Vector2,
		b_center: Vector2, blockers: Array) -> float:
	var base := 0.30
	var seg := end_pos - start_pos
	var seg_len := seg.length()
	if seg_len < 1.0:
		return base
	var dir := seg / seg_len
	var need := base
	for c in blockers:
		if c.distance_to(a_center) < 1.0 or c.distance_to(b_center) < 1.0:
			continue
		var t: float = (c - start_pos).dot(dir)
		if t < 0.0 or t > seg_len:
			continue
		var closest := start_pos + dir * t
		var d: float = absf(c.y - closest.y)
		# 弧顶（t=0.5）高度 = seg_len * ratio * 0.5，要求高过挡路骰子中心 + 半径 24 + 间隙 4
		var want: float = (d + 28.0) * 2.0 / seg_len
		if want > need:
			need = want
	return clampf(need, base, 0.6)


## 目标六边形（画锁定框用）。end_center 为 INF 时不画框。
## 锁定框画在六边形外缘 + BRACKET_GAP（实现在 PixelStyle，对拼箭头共用）。
var end_center: Vector2 = Vector2.INF
var end_size: Vector2 = Vector2.ZERO

## 对拼模式：同一条曲线，前半段 A 色、后半段 B 色，中点两个尖端抵在一起的像素箭头。
var _clash := false
var _clash_a: Color = PixelStyle.ARROW_BLUE
var _clash_b: Color = PixelStyle.ARROW_BLUE

# ---- 中点迸发（对拼）----
const SPARK_FRAMES := 3            ## 2~3 帧
const SPARK_FRAME_TIME := 0.1      ## 100ms/帧
const SPARK_SEED := 20261128       ## 固定种子：每帧位置可复现
const SPARK_MIN := 4               ## 4~6 个粒子
const SPARK_MAX := 6
const SPARK_SIZE := 2              ## 2x2 亮点
var _spark_frame := -1             ## -1 = 不播
var _spark_t := 0.0
var _sparks: Array = []            ## [{dir: Vector2, dist: float}]

## 切到对拼模式（颜色参数保留，现在两边传同一个暖白）
func set_clash(enabled: bool, color_a: Color = PixelStyle.ARROW_BLUE,
		color_b: Color = PixelStyle.ARROW_BLUE) -> void:
	_clash = enabled
	_clash_a = color_a
	_clash_b = color_b
	if enabled:
		_start_sparks()
	if is_visible:
		queue_redraw()

## 设置锁定框目标（对拼与单向指向都用它）
func set_target(center: Vector2, hex_size: Vector2) -> void:
	end_center = center
	end_size = hex_size
	queue_redraw()

func _ready() -> void:
	super._ready()
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

func _draw() -> void:
	if not PixelStyle.ENABLED:
		# 开关关掉 = 退回原来的矢量箭头画法（新旧并存）
		super._draw()
		return
	if not is_visible:
		return
	var diff := end_pos - start_pos
	var dist := diff.length()
	if dist < 10.0:
		return

	var p0 := start_pos
	var p2 := end_pos
	var p1 := _compute_control()

	var tint := line_color
	var chain := _pixel_chain(p0, p1, p2)
	var pts: PackedVector2Array = chain["points"]
	var cum: Array = chain["cum"]
	var total: float = chain["total"]
	if total < 1.0:
		return

	# 链路：连续的 4px 像素路径（2px 网格去重，重叠处不会反复填）
	var cells := {}
	var mid_s := total * 0.5
	for i in range(1, pts.size()):
		var s: float = cum[i]
		if is_dashed and fmod(s, DASH_ON + DASH_OFF) >= DASH_ON:
			continue
		var b := pts[i]
		var bx := roundf(b.x / STEP) * STEP
		var by := roundf(b.y / STEP) * STEP
		var key := int(bx / STEP) * 100000 + int(by / STEP)
		if cells.has(key):
			continue
		cells[key] = true
		var col := tint
		if _clash:
			col = _clash_b if s > mid_s else _clash_a
		draw_rect(Rect2(bx - LINE_W * 0.5, by - LINE_W * 0.5, LINE_W, LINE_W), col, true)

	if _clash:
		# 对拼：两个像素箭头的**尖端抵在中点**（各偏 1px，间隙 2px）。
		var mid := _bezier_point(0.5, p0, p1, p2)
		var t_mid := _bezier_tangent(0.5, p0, p1, p2)
		if t_mid == Vector2.ZERO:
			t_mid = diff.normalized()
		var gap := t_mid.normalized() * CLASH_TIP_GAP
		_draw_head(mid - gap, t_mid, _clash_a)      # 前半段：尖在 mid-1，指向 B
		_draw_head(mid + gap, -t_mid, _clash_b)     # 后半段：尖在 mid+1，指向 A
		_draw_sparks(mid)
	else:
		var dir := diff.normalized()
		if pts.size() >= 3:
			var t := pts[pts.size() - 1] - pts[pts.size() - 3]
			if t.length() > 0.001:
				dir = t.normalized()
		if head_dir != Vector2.ZERO:
			dir = head_dir
		_draw_head(end_pos, dir, tint)
	_draw_target_bracket(tint)


## 沿贝塞尔按 2px 采样，返回 {points, cum（累计弧长）, total}
func _pixel_chain(p0: Vector2, p1: Vector2, p2: Vector2) -> Dictionary:
	var seg := maxi(8, int(ceil(p0.distance_to(p2) / STEP)))
	var pts := PackedVector2Array()
	for i in seg + 1:
		pts.append(_bezier_point(float(i) / float(seg), p0, p1, p2))
	var cum: Array = [0.0]
	for i in range(1, pts.size()):
		cum.append(float(cum[i - 1]) + pts[i].distance_to(pts[i - 1]))
	return {"points": pts, "cum": cum, "total": float(cum[cum.size() - 1])}


## 2px 网格扫描的实心三角箭头尖：尖端在 tip，方向 16 档吸附
func _draw_head(tip: Vector2, dir: Vector2, col: Color) -> void:
	var ang := atan2(dir.y, dir.x)
	ang = roundf(ang / ANGLE_SNAP) * ANGLE_SNAP
	var d := Vector2(cos(ang), sin(ang))
	var n := Vector2(-d.y, d.x)
	var base := tip - d * HEAD_LEN
	var a := base + n * HEAD_HALF
	var b := base - n * HEAD_HALF
	var min_x := minf(tip.x, minf(a.x, b.x))
	var max_x := maxf(tip.x, maxf(a.x, b.x))
	var min_y := minf(tip.y, minf(a.y, b.y))
	var max_y := maxf(tip.y, maxf(a.y, b.y))
	var x := floorf(min_x / STEP) * STEP
	while x <= max_x:
		var y := floorf(min_y / STEP) * STEP
		while y <= max_y:
			if _point_in_tri(Vector2(x + STEP * 0.5, y + STEP * 0.5), tip, a, b):
				draw_rect(Rect2(x, y, STEP, STEP), col, true)
			y += STEP
		x += STEP


static func _point_in_tri(p: Vector2, a: Vector2, b: Vector2, c: Vector2) -> bool:
	var d1 := (p - b).cross(a - b)
	var d2 := (p - c).cross(b - c)
	var d3 := (p - a).cross(c - a)
	var has_neg := d1 < 0.0 or d2 < 0.0 or d3 < 0.0
	var has_pos := d1 > 0.0 or d2 > 0.0 or d3 > 0.0
	return not (has_neg and has_pos)


## 中点迸发：固定种子的 4~6 个 2x2 亮点，向四周散开 4~8px，2~3 帧后消失
func _draw_sparks(mid: Vector2) -> void:
	if _spark_frame < 0 or _sparks.is_empty():
		return
	for sp in _sparks:
		var d: float = sp["dist"] + float(_spark_frame) * 2.0
		var p: Vector2 = mid + sp["dir"] * d
		var r := Rect2(round(p.x) - SPARK_SIZE * 0.5, round(p.y) - SPARK_SIZE * 0.5,
				SPARK_SIZE, SPARK_SIZE)
		draw_rect(r, PixelStyle.ARROW_SPARK_CORE if _spark_frame == 0 else PixelStyle.ARROW_SPARK, true)


## 固定种子生成粒子方向/距离（每帧位置可复现，不用真随机）
func _start_sparks() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = SPARK_SEED
	_sparks.clear()
	var n := rng.randi_range(SPARK_MIN, SPARK_MAX)
	for i in n:
		var a := rng.randf() * TAU
		var dir := Vector2(cos(a), sin(a)).round()
		if dir == Vector2.ZERO:
			dir = Vector2.RIGHT
		_sparks.append({"dir": dir.normalized(), "dist": float(rng.randi_range(4, 8))})
	_spark_frame = 0
	_spark_t = 0.0
	set_process(true)


func _process(delta: float) -> void:
	if _spark_frame < 0:
		set_process(false)
		return
	_spark_t += delta
	if _spark_t >= SPARK_FRAME_TIME:
		_spark_t -= SPARK_FRAME_TIME
		_spark_frame += 1
		if _spark_frame >= SPARK_FRAMES:
			_spark_frame = -1
			set_process(false)
		queue_redraw()


## 目标处的四角锁定框：实现只有一份，在 PixelStyle.draw_target_bracket（对拼箭头共用）
func _draw_target_bracket(_tint: Color) -> void:
	if end_center == Vector2.INF:
		return
	PixelStyle.draw_target_bracket(self, end_center, end_size)
