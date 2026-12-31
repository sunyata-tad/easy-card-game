## 像素屏通用件（静态函数，不继承节点）。
## 把地图屏这一轮做出来的部件收在这里，其它屏直接调，不再各写一份样式。
## 颜色/字号全部读 PixelStyle，本文件不写死任何颜色。
class_name PixelScreenKit
extends RefCounted

const ICON := 16           ## 图标位边长（屏幕 px）
const PLAQUE_W := 56
const PLAQUE_H := 28
const ACTION_W := 96
const ACTION_H := 32
const TOPBAR_H := 40


## 统一的面：深底 + 2dw 边（颜色只从 PixelStyle 取）
static func frame(border: Color = PixelStyle.GOLD_D, fill: Color = PixelStyle.PANEL) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.set_border_width_all(PixelStyle.BORDER)
	sb.border_color = border
	sb.set_corner_radius_all(PixelStyle.CORNER)
	return sb


## 16×16 图标位（没有图标素材时的占位：空心金框）
static func icon_slot(color: Color = PixelStyle.GOLD) -> Panel:
	var slot := Panel.new()
	slot.name = "IconSlot"
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0)
	sb.set_border_width_all(1)
	sb.border_color = color
	slot.add_theme_stylebox_override("panel", sb)
	slot.size = Vector2(ICON, ICON)
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return slot


## 把 16×16 图标挂到按钮左侧 / 贴到 x,y
static func attach_icon(btn: Control, icon: String, x: float, y: float) -> void:
	var holder: Control = null
	if not icon.is_empty() and ResourceLoader.exists(icon):
		var tr := TextureRect.new()
		tr.texture = load(icon)
		tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		tr.size = Vector2(ICON, ICON)
		holder = tr
	else:
		holder = icon_slot()
	holder.position = Vector2(x, y)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(holder)


## 顶栏牌匾：56×28，2dw 边 + 内 1dw 高光条
static func make_plaque_button(text: String, icon := "") -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(PLAQUE_W, PLAQUE_H)
	btn.add_theme_font_size_override("font_size", PixelStyle.FONT_BODY)
	btn.add_theme_color_override("font_color", PixelStyle.TEXT_BUTTON)
	var sb := frame()
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	for st in ["normal", "hover", "pressed", "focus", "disabled"]:
		btn.add_theme_stylebox_override(st, sb)
	# 内高光条：贴在边框内侧的 1px 亮线
	var line := ColorRect.new()
	line.color = PixelStyle.FACE
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.set_anchors_preset(Control.PRESET_TOP_WIDE)
	line.offset_left = 4
	line.offset_right = -4
	line.offset_top = 4
	line.offset_bottom = 5
	btn.add_child(line)
	if not icon.is_empty():
		attach_icon(btn, icon, 4, 6)
	return btn


## 内容区按钮：2dw 金边 + 深底 + 左 16×16 图标位 + 12 号字（宽高可传，如 160×40）
## with_icon=false：不画空的图标位（"这里有："这种没有图标的按钮不该带一个空方框）
static func make_action_button(text: String, icon := "", w := ACTION_W, h := ACTION_H,
		with_icon := true) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(w, h)
	btn.add_theme_font_size_override("font_size", PixelStyle.FONT_BODY)
	btn.add_theme_color_override("font_color", PixelStyle.TEXT_BUTTON)
	var pad_left := 30 if with_icon else 10
	var sb := frame()
	sb.content_margin_left = pad_left
	sb.content_margin_right = 6
	# hover：边框提亮一档；pressed：底色暗一档 + 内容下移 1px
	var sb_hover := frame(PixelStyle.GOLD, PixelStyle.PANEL)
	sb_hover.content_margin_left = pad_left
	sb_hover.content_margin_right = 6
	var sb_pressed := frame(PixelStyle.GOLD_L, PixelStyle.INK)
	sb_pressed.content_margin_left = pad_left
	sb_pressed.content_margin_right = 6
	sb_pressed.content_margin_top = 1
	sb_pressed.content_margin_bottom = -1
	btn.add_theme_stylebox_override("normal", sb)
	btn.add_theme_stylebox_override("focus", sb)
	btn.add_theme_stylebox_override("hover", sb_hover)
	btn.add_theme_stylebox_override("pressed", sb_pressed)
	if with_icon:
		var slot := icon_slot()
		slot.position = Vector2(8, (h - ICON) / 2.0)
		btn.add_child(slot)
	return btn


## 面板：深底 + 2dw 金边（信息区 / 日志区都用它）
static func make_panel() -> Panel:
	var panel := Panel.new()
	panel.add_theme_stylebox_override("panel", frame())
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return panel


## 顶栏：左两块牌匾 + 中间 24 号标题 + 右两块牌匾，高 40
static func make_topbar(center_text: String, left: Array = ["状态", "遗物"],
		right: Array = ["设置", "地图"]) -> HBoxContainer:
	var bar := HBoxContainer.new()
	bar.name = "TopBar"
	bar.custom_minimum_size = Vector2(0, TOPBAR_H)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_theme_constant_override("separation", 10)
	var x := 12.0
	for t in left:
		var b := make_plaque_button(str(t))
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.add_child(b)
	var spacer_l := Control.new()
	spacer_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer_l)
	var title := Label.new()
	title.text = center_text
	title.add_theme_font_size_override("font_size", PixelStyle.FONT_TITLE)
	title.add_theme_color_override("font_color", PixelStyle.GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_child(title)
	var spacer_r := Control.new()
	spacer_r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer_r)
	for t in right:
		var b := make_plaque_button(str(t))
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.add_child(b)
	return bar


## 日志框：480×140 可滚 + 最多 100 行 + 新日志自动到底
static func style_log_box(scroll: ScrollContainer, w := 480, h := 140) -> void:
	if scroll == null:
		return
	scroll.custom_minimum_size = Vector2(w, h)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO


## 裁剪日志行数（超出丢最旧的）
static func trim_log(container: Node, max_lines := 100) -> void:
	if container == null:
		return
	while container.get_child_count() > max_lines:
		var oldest := container.get_child(0)
		container.remove_child(oldest)
		oldest.queue_free()

## 屏级背景：把 path 的像素图铺满（最近邻、STRETCH_SCALE，插到最底层）
static func apply_pixel_bg(screen: Control, path: String) -> TextureRect:
	if screen == null or not ResourceLoader.exists(path):
		return null
	# 场景自带的背景 TextureRect 优先替换，否则新建一层垫底
	for ch in screen.get_children():
		if ch is TextureRect:
			var tr := ch as TextureRect
			tr.texture = load(path)
			tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_SCALE
			return tr
	var old := screen.get_node_or_null("PxBg")
	if old != null:
		old.queue_free()
	var tex := TextureRect.new()
	tex.name = "PxBg"
	tex.texture = load(path)
	tex.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode = TextureRect.STRETCH_SCALE
	tex.set_anchors_preset(Control.PRESET_FULL_RECT)
	tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(tex)
	screen.move_child(tex, 0)
	return tex


## 屏级换皮：遍历 root 下所有按钮，套统一像素牌（同宽同底、不区分主次、不透明、无图标位）。
## 只改样式，不碰信号与逻辑。
## resize=false 时**不改按钮尺寸**（custom_minimum_size / size_flags）——给已经排好版、
## 需要按钮大小不一的屏幕用（卡组配置、战斗准备）；默认 true 保持旧行为。
static func skin_tree(root: Node, btn_w := 0.0, btn_h := 0.0, resize := true) -> int:
	if root == null:
		return 0
	var n := 0
	var stack: Array = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		for ch in node.get_children():
			stack.append(ch)
		if node is Button and not (node is CheckBox):
			var btn := node as Button
			if btn.get_meta("px_styled", false):
				continue
			btn.set_meta("px_styled", true)
			if resize:
				var w := btn_w if btn_w > 0.0 else maxf(btn.custom_minimum_size.x, 200.0)
				var h := btn_h if btn_h > 0.0 else maxf(btn.custom_minimum_size.y, 40.0)
				btn.custom_minimum_size = Vector2(w, h)
				btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN   # 别被容器拉满
			var sb := frame(PixelStyle.GOLD_D, Color(PixelStyle.PANEL, 1.0))
			sb.bg_color = Color(PixelStyle.PANEL, 1.0)
			sb.content_margin_left = 12
			sb.content_margin_right = 12
			var sb_hover := frame(PixelStyle.GOLD, Color(PixelStyle.PANEL, 1.0))
			sb_hover.content_margin_left = 12
			sb_hover.content_margin_right = 12
			var sb_pressed := frame(PixelStyle.GOLD_L, Color(PixelStyle.INK, 1.0))
			sb_pressed.content_margin_left = 12
			sb_pressed.content_margin_right = 12
			sb_pressed.content_margin_top = 1
			sb_pressed.content_margin_bottom = -1
			for st in ["normal", "focus", "disabled"]:
				btn.add_theme_stylebox_override(st, sb)
			btn.add_theme_stylebox_override("hover", sb_hover)
			btn.add_theme_stylebox_override("pressed", sb_pressed)
			btn.add_theme_font_size_override("font_size", PixelStyle.FONT_BODY)
			btn.add_theme_color_override("font_color", PixelStyle.GOLD)
			btn.add_theme_color_override("font_hover_color", PixelStyle.GOLD_L)
			btn.add_theme_color_override("font_pressed_color", PixelStyle.GOLD_L)
			btn.add_theme_color_override("font_focus_color", PixelStyle.GOLD)
			btn.add_theme_color_override("font_disabled_color", PixelStyle.GOLD_D)
			n += 1
		elif node is Label and node.name.to_lower().contains("title"):
			(node as Label).add_theme_font_size_override("font_size", PixelStyle.FONT_TITLE)
			(node as Label).add_theme_color_override("font_color", PixelStyle.GOLD)
	return n
