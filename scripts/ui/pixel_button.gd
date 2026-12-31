## 像素按钮：extends Button，全部用 _draw() 自绘（不走贴图、不改 theme.tres）。
## 对外仍然是 Button，所以 connect("pressed") / text / disabled 全部照旧可用。
## 尺寸任意：所有坐标都取整、按 PixelStyle.GRID 对齐，不会像固定贴图那样变形。
class_name PixelButton
extends Button

var _hovered: bool = false

func _ready() -> void:
	if not PixelStyle.ENABLED:
		return
	flat = true
	focus_mode = Control.FOCUS_NONE
	add_theme_font_size_override("font_size", PixelStyle.FONT_BODY)
	_ensure_empty_styles()
	mouse_entered.connect(_on_hover.bind(true))
	mouse_exited.connect(_on_hover.bind(false))

func _on_hover(h: bool) -> void:
	_hovered = h
	queue_redraw()

## 用空 StyleBox 顶掉主题底，避免默认圆角框和像素框叠在一起。
## 只作用在这个实例上（override），不影响 theme.tres。
func _ensure_empty_styles() -> void:
	var empty := StyleBoxEmpty.new()
	for slot in ["normal", "hover", "pressed", "disabled", "focus"]:
		add_theme_stylebox_override(slot, empty)

func _draw() -> void:
	if not PixelStyle.ENABLED:
		return
	var w := int(size.x)
	var h := int(size.y)
	if w < 8 or h < 8:
		return

	var is_dis := disabled
	var pressed := button_pressed and not is_dis
	var hover := _hovered and not is_dis and not pressed

	var dy := PixelStyle.THICKNESS if pressed else 0
	var thick := 0 if pressed else PixelStyle.THICKNESS
	var b := PixelStyle.BORDER

	# 1. 槽：比按钮大 1 dw 的深色底（按下时落进去）
	draw_rect(Rect2(-2, -2, w + 4, h + 4), PixelStyle.INK, true)

	# 2. 本体底（= 外描边 + 底部厚度）
	draw_rect(Rect2(0, dy, w, h - dy), PixelStyle.INK, true)

	# 3. 面（三阶）：上亮阶 / 主体 / 下暗阶
	var face_top := dy + b
	var face_h := h - dy - b - thick
	if face_h < 4:
		return
	var face_light := PixelStyle.FACE_L
	var face_body := PixelStyle.FACE
	var face_dark := PixelStyle.PANEL
	if is_dis:
		face_light = PixelStyle.PANEL
		face_body = PixelStyle.INK
		face_dark = PixelStyle.INK
	elif pressed:
		face_light = PixelStyle.PANEL

	draw_rect(Rect2(b, face_top, w - 2 * b, face_h), face_body, true)
	var light_h := 4 if hover else 2
	draw_rect(Rect2(b, face_top, w - 2 * b, mini(light_h, face_h)), face_light, true)
	draw_rect(Rect2(b, face_top + face_h - 2, w - 2 * b, 2), face_dark, true)

	# 4. 边框：顶部亮、底部暗、左右中性（按下时顶部压成 INK）
	var top_col := PixelStyle.GOLD_L
	var side_col := PixelStyle.GOLD_D
	if is_dis:
		top_col = PixelStyle.GOLD_D
	elif hover:
		side_col = PixelStyle.GOLD
	if pressed:
		top_col = PixelStyle.INK
	draw_rect(Rect2(0, dy, w, b), top_col, true)
	draw_rect(Rect2(0, dy, b, h - dy), side_col, true)
	draw_rect(Rect2(w - b, dy, b, h - dy), side_col, true)
	# 底部收口（不然框在厚度处断开，看着像没闭合）
	draw_rect(Rect2(0, h - thick - b, w, b), (PixelStyle.INK if pressed else side_col), true)

	# 5. 文字：脚本 _draw 在原生文字之后跑，实心矩形会盖掉原文字，所以自己补一层
	_draw_label(w, h, hover, pressed, is_dis)

func _draw_label(w: int, h: int, hover: bool, pressed: bool, is_dis: bool) -> void:
	if text == String():
		return
	var f: Font = get_theme_font("font")
	if f == null:
		return
	var fs: int = get_theme_font_size("font_size")
	var col: Color = PixelStyle.GOLD_L
	if is_dis:
		col = PixelStyle.GOLD_D
	elif pressed:
		col = PixelStyle.GOLD
	elif hover:
		col = Color(1, 0.96, 0.82)
	var tw: float = f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var x: float = round((w - tw) * 0.5)
	var y: float = round((h - fs) * 0.5) + f.get_ascent(fs) - 1
	draw_string(f, Vector2(x, y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
