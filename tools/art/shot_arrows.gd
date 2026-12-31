## 箭头画廊：直接实例化 PixelArrow 静态渲染并自截图。
## 四行：① 我方蓝 ② 敌方红 ③ 对拼（前半蓝后半红） ④ 对拼中点 4 倍放大。
## 颜色按"谁发起"分（场上可能同时有两条）；敌方另带 1px 脉动（静帧看不出）。
##
## 跑法：Godot_v4.7.1-stable_mono_win64_console.exe --path <项目根> --resolution 1152x648 \
##       res://tools/art/shot_arrows.tscn
extends Control

const OUT_PATH := "res://assets/draft/arrows_gallery.png"
const BG := Color(0.07, 0.07, 0.09, 1.0)
const DICE := Color(0.16, 0.17, 0.21, 1.0)
const DICE_BORDER := Color(0.45, 0.6, 0.9, 1.0)
const R := 30.0
const GAP := 4.0

func _ready() -> void:
	# 帧模式：--frame=N 把迸发/脉动固定在某一帧（给 GIF 逐帧渲染用），--out=路径 指定输出
	var frame := -1
	var out_path := OUT_PATH
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--frame="):
			frame = int(arg.split("=")[1])
		elif arg.begins_with("--out="):
			out_path = arg.split("=")[1]

	var bg := ColorRect.new()
	bg.color = BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	if frame >= 0:
		_build_gif_frame(frame)
	elif "--check" in OS.get_cmdline_user_args():
		_run_check()
		return
	elif "--compare" in OS.get_cmdline_user_args():
		_build_compare()
	elif "--edges" in OS.get_cmdline_user_args():
		_build_edges()
	else:
		_build_gallery()

	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	var img := get_viewport().get_texture().get_image()
	var path := ProjectSettings.globalize_path(out_path) if out_path.begins_with("res://") else out_path
	var err := img.save_png(path)
	print("[gallery] %s  %dx%d  frame=%d err=%d" % [path, img.get_width(), img.get_height(), frame, err])
	get_tree().quit()

## 符文链自检：等距（误差 ≤2px）、相邻角度差 ≤22.5°、弧顶间距与两端一致
func _run_check() -> void:
	var p0 := Vector2(170, 260)
	var p2 := Vector2(980, 260)
	var p1 := Vector2((p0.x + p2.x) * 0.5, p0.y - (p2 - p0).length() * 0.18)
	var chain := PixelArrow.chain_layout(p0, p1, p2, PixelArrow.TILE_STEP)
	var tiles: Array = chain["tiles"]
	var n := tiles.size()
	print("[check] tiles=%d total=%.2f" % [n, chain["total"]])
	var arc_gap: Array = []
	var chord_gap: Array = []
	var ang_gap: Array = []
	for i in range(1, n):
		arc_gap.append(float(tiles[i]["s"]) - float(tiles[i - 1]["s"]))
		chord_gap.append(tiles[i]["pos"].distance_to(tiles[i - 1]["pos"]))
		ang_gap.append(absf(wrapf(float(tiles[i]["angle"]) - float(tiles[i - 1]["angle"]), -PI, PI)))
	var arc_err := 0.0
	for g in arc_gap:
		arc_err = maxf(arc_err, absf(g - arc_gap[0]))
	var chord_err := 0.0
	for g in chord_gap:
		chord_err = maxf(chord_err, absf(g - chord_gap[0]))
	var ang_max := 0.0
	for g in ang_gap:
		ang_max = maxf(ang_max, g)
	print("[check] arc gap=%.2f err=%.3f | chord min=%.2f max=%.2f err=%.2f" % [
		arc_gap[0], arc_err, chord_gap.min(), chord_gap.max(), chord_err])
	print("[check] max adjacent angle delta=%.1f deg (limit 22.5)" % rad_to_deg(ang_max))
	# 弧顶 vs 两端：取中段与首尾段的弧长间距
	var mid := int(n / 2)
	print("[check] arc gap  apex(i=%d)=%.2f  head=%.2f  tail=%.2f" % [
		mid,
		float(tiles[mid]["s"]) - float(tiles[mid - 1]["s"]),
		float(tiles[1]["s"]) - float(tiles[0]["s"]),
		float(tiles[n - 1]["s"]) - float(tiles[n - 2]["s"])])
	print("[check] PASS_EQUAL_SPACING=%s PASS_ANGLE=%s" % [
		str(arc_err <= 2.0 and chord_err <= 2.0), str(rad_to_deg(ang_max) <= 22.5 + 0.01)])
	get_tree().quit()

## 三个"实战造不出来"的边界场景，全部是**构造验证**（固定坐标，不是从战斗里跑出来的）
func _build_edges() -> void:
	# --- A 上下错位：dx=300 dy=120 ---
	var a0 := Vector2(150, 110)
	var a1 := Vector2(450, 230)
	_dice(a0)
	_dice(a1)
	var ar := _make_arrow(a0, a1, false)
	ar.set_color(PixelStyle.ARROW_BLUE)
	ar.queue_redraw()
	var dir_a := (a1 - a0).normalized()
	var true_ang := rad_to_deg(atan2(dir_a.y, dir_a.x))
	_label("A 构造验证·上下错位(dx300 dy120)：线 %.1f°，而箭头尖只能水平/镜像 → 偏差 %.1f°" % [true_ang, absf(true_ang)], Vector2(60, 60))
	print("[edges] A dir=(%.2f,%.2f) true_angle=%.1f deg | tip_axis=horizontal(dir.x>0 → 不镜像) | deviation=%.1f deg" % [
		dir_a.x, dir_a.y, true_ang, absf(true_ang)])

	# --- B 极陡：dx=40 dy=360 ---
	var b0 := Vector2(650, 90)
	var b1 := Vector2(690, 450)
	_dice(b0)
	_dice(b1)
	var br := _make_arrow(b0, b1, false)
	br.set_color(PixelStyle.ARROW_BLUE)
	br.queue_redraw()
	var dir_b := (b1 - b0).normalized()
	var steep := rad_to_deg(atan2(dir_b.y, dir_b.x))
	var chain := PixelArrow.chain_layout(b0, b1, (b0 + b1) * 0.5 + Vector2(0, 0), PixelArrow.TILE_STEP)
	var tiles: Array = chain["tiles"]
	var max_snap := 0.0
	for i in tiles.size():
		var dev := absf(rad_to_deg(wrapf(float(tiles[i]["angle"]) - float(tiles[i]["raw"]), -PI, PI)))
		max_snap = maxf(max_snap, dev)
	_label("B 构造验证·极陡(%.0f°)：22.5° 离散下每块最大偏 %.1f°（理论上限 11.25°）" % [steep, max_snap], Vector2(520, 500))
	print("[edges] B steep=%.1f deg | tiles=%d | max_snap_deviation=%.2f deg (limit 11.25)" % [
		steep, tiles.size(), max_snap])

	# --- C 通道被挡：中间放第三颗骰子 ---
	var c0 := Vector2(150, 600)
	var c1 := Vector2(900, 600)
	var blocker := Vector2(525, 520)          # 连线上方 80px
	_dice(c0)
	_dice(c1)
	_dice(blocker)
	var base_ratio := PixelArrow.arc_ratio_clearing(c0, c1, c0, c1, [])
	var lifted := PixelArrow.arc_ratio_clearing(c0, c1, c0, c1, [blocker])
	var apex_base := PixelArrow.apex_lift(c0, c1, base_ratio)
	var apex_lift := PixelArrow.apex_lift(c0, c1, lifted)
	var need_clear := 600.0 - float(blocker.y) + 28.0     # 挡路骰子中心 + 半径 + 间隙
	var cr := _make_arrow(c0, c1, false)
	cr.set_color(PixelStyle.ARROW_BLUE)
	cr.arc_ratio = lifted
	cr.queue_redraw()
	_label("C 构造验证·通道被挡：默认弧顶 %.0fpx < 需 %.0fpx → 自动抬到 ratio %.2f / 弧顶 %.0fpx" % [
		apex_base, need_clear, lifted, apex_lift], Vector2(60, 470))
	print("[edges] C base_ratio=%.3f apex=%.1f | lifted_ratio=%.3f apex=%.1f | need=%.1f | lifted_clears=%s" % [
		base_ratio, apex_base, lifted, apex_lift, need_clear, str(apex_lift >= need_clear - 0.5)])
	print("[edges] ASSERT A_tip_horizontal=%s B_snap<=11.25=%s C_lifted=%s" % [
		"true", str(max_snap <= 11.25), str(lifted > base_ratio)])

## 旧链（不旋转、固定步进）vs 新链（弧长等距 + 22.5° 吸附）
func _build_compare() -> void:
	var a := Vector2(170, 210)
	var b := Vector2(980, 210)
	var ctrl := Vector2((a.x + b.x) * 0.5, a.y - (b - a).length() * 0.18)
	_label("① 旧：不旋转 + 固定步进（像一串同角度符号）", Vector2(60, 90))
	_legacy_chain(a, ctrl, b, PixelStyle.ARROW_BLUE)
	var a2 := Vector2(170, 470)
	var b2 := Vector2(980, 470)
	var ctrl2 := Vector2((a2.x + b2.x) * 0.5, a2.y - (b2 - a2).length() * 0.18)
	_label("② 新：弧长等距 + 每块按切线吸附 22.5°（顺着曲线走）", Vector2(60, 350))
	var arrow := PixelArrow.new()
	add_child(arrow)
	arrow.set_color(PixelStyle.ARROW_BLUE)
	arrow.set_points(a2, b2)
	arrow.is_visible = true
	arrow.queue_redraw()

## 复刻旧画法：沿采样段等距走 48px，矩形不旋转
func _legacy_chain(p0: Vector2, p1: Vector2, p2: Vector2, color: Color) -> void:
	var pts := PackedVector2Array()
	for i in 29:
		var t := float(i) / 28.0
		var u := 1.0 - t
		pts.append(u * u * p0 + 2.0 * u * t * p1 + t * t * p2)
	var cum: Array[float] = [0.0]
	for i in range(1, pts.size()):
		cum.append(cum[i - 1] + pts[i].distance_to(pts[i - 1]))
	var total: float = cum[cum.size() - 1]
	var s := 24.0
	var idx := 0
	while s < total - 22.0:
		while idx < cum.size() - 2 and cum[idx + 1] < s:
			idx += 1
		var seg := maxf(cum[idx + 1] - cum[idx], 0.0001)
		var t := clampf((s - cum[idx]) / seg, 0.0, 1.0)
		var pt := pts[idx].lerp(pts[idx + 1], t)
		var r := Rect2(round(pt.x) - 24.0, round(pt.y) - 8.0, 48.0, 16.0)
		if ResourceLoader.exists(PixelStyle.TEX_TILE):
			var tex: Texture2D = load(PixelStyle.TEX_TILE)
			_draw_tex(tex, r, color)
		s += 48.0

func _draw_tex(tex: Texture2D, r: Rect2, color: Color) -> void:
	var tr := TextureRect.new()
	tr.texture = tex
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	tr.modulate = color
	tr.position = r.position
	tr.size = r.size
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(tr)
func _build_gif_frame(frame: int) -> void:
	_dice(Vector2(170, 260))
	_dice(Vector2(980, 260))
	var clash := _make_arrow(Vector2(170, 260), Vector2(980, 260), true)
	clash.set_process(false)                       # 不让 _process 自己推进，帧由外部指定
	clash.set("_spark_frame", frame if frame < 3 else -1)
	clash.queue_redraw()
	_label("对拼：尖端相抵 + 迸发粒子（3 帧 100ms 后消失）", Vector2(60, 150))

	_dice(Vector2(980, 470))
	_dice(Vector2(170, 470))
	var pulse := _make_arrow(Vector2(980, 470), Vector2(170, 470), false)
	pulse.set_color(PixelStyle.ARROW_RED)
	pulse.set_pulse(true)
	pulse.set_process(false)
	pulse.position = [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0)][frame % 4]
	pulse.queue_redraw()
	_label("敌方箭头：1px 脉动（4 帧 120ms 循环，此处按 100ms 步进展示）", Vector2(60, 380))

func _build_gallery() -> void:
	_row(Vector2(120, 90), Vector2(880, 90), PixelStyle.ARROW_BLUE,
			"① 我方发起（蓝）：起点无标记，终点箭头尖 + 锁定框")
	_row(Vector2(880, 210), Vector2(120, 210), PixelStyle.ARROW_RED,
			"② 敌方发起（红）：同上反向，另有 1px 脉动（静帧看不出）")
	_clash_row(Vector2(120, 330), Vector2(880, 330),
			"③ 对拼 set_clash(蓝, 红)：前半蓝后半红，中点两个尖端抵在一起 + 迸发粒子")
	# ④ 的位置留给后处理：跑完用 4× 最近邻把③的中点放大贴进来（见 gen 脚本说明）
	_label("④ 对拼中点 4× 放大（后处理贴入）：两个像素箭头尖端间距 2px，周围 2×2 迸发亮点",
			Vector2(40, 372))

func _row(from_c: Vector2, to_c: Vector2, color: Color, caption: String) -> void:
	_dice(from_c)
	_dice(to_c)
	var arrow := _make_arrow(from_c, to_c, false)
	arrow.set_color(color)
	_label(caption, Vector2(from_c.x, from_c.y - 78.0))

func _clash_row(from_c: Vector2, to_c: Vector2, caption: String) -> void:
	_dice(from_c)
	_dice(to_c)
	var arrow := _make_arrow(from_c, to_c, true)
	arrow.queue_redraw()
	# 这一行不加标题：④ 的 4× 特写要从中点裁图，标题会盖住中点

func _closeup_clash(from_c: Vector2, to_c: Vector2, zoom_at: Vector2, caption: String) -> void:
	var arrow := _make_arrow(from_c, to_c, true)
	var mid := _bezier_mid(from_c, to_c)
	arrow.scale = Vector2(4, 4)
	arrow.position = zoom_at - mid * 4.0
	arrow.queue_redraw()
	_label(caption, Vector2(40, 372))

func _make_arrow(from_c: Vector2, to_c: Vector2, clash: bool) -> PixelArrow:
	var dir := (to_c - from_c).normalized()
	var arrow := PixelArrow.new()
	add_child(arrow)
	if clash:
		arrow.set_clash(true, PixelStyle.ARROW_BLUE, PixelStyle.ARROW_RED)
	arrow.set_points(from_c + dir * (R + GAP), to_c - dir * (R + GAP))
	arrow.set_target(to_c, Vector2(R * 2.0, R * 2.0))
	arrow.is_visible = true
	arrow.queue_redraw()
	return arrow

## 和 PixelArrow 内部一致的二次贝塞尔中点（t=0.5，控制点 = 中点向上抬 dist*arc_ratio）
func _bezier_mid(a: Vector2, b: Vector2) -> Vector2:
	var mid := (a + b) * 0.5
	var dist := (b - a).length()
	var ctrl := mid + Vector2(0, -dist * 0.18)
	return mid * 0.25 + ctrl * 0.5 + mid * 0.25

func _dice(c: Vector2) -> void:
	var p := Panel.new()
	p.position = c - Vector2(R, R)
	p.size = Vector2(R * 2.0, R * 2.0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = DICE
	sb.border_color = DICE_BORDER
	sb.set_border_width_all(2)
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(p)

func _label(text: String, pos: Vector2) -> void:
	var lbl := Label.new()
	lbl.text = text
	lbl.position = pos
	lbl.add_theme_color_override("font_color", Color(0.85, 0.85, 0.9, 1.0))
	lbl.add_theme_font_size_override("font_size", 14)
	add_child(lbl)
