extends SceneTree

## 独立测试脚本：验证 B 任务（对拼防重叠）的几何布局
## 用占位数据渲染对拼场景（卡A左+卡B右+各自来源面板组），截图保存
## 运行: godot --path . --script res://test_scene/test_clash_layout.gd

func _init():
	call_deferred("_run_test")

func _run_test():
	var root_win = root
	var control = Control.new()
	control.size = Vector2(1152, 648)
	control.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_win.add_child(control)

	var bg = ColorRect.new()
	bg.color = Color(0.04, 0.05, 0.08, 1.0)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	control.add_child(bg)

	var vp := Vector2(1152, 648)
	var card_scale := 0.68
	var card_size := Vector2(160, 210) * card_scale
	var gap := 24.0
	var total_w: float = card_size.x * 2 + gap
	var left_x: float = vp.x * 0.5 - total_w * 0.5
	var target_a := Vector2(left_x, vp.y * 0.5 - card_size.y * 0.5)
	var target_b := Vector2(left_x + card_size.x + gap, vp.y * 0.5 - card_size.y * 0.5)

	# 占位卡牌 A（玩家，左，蓝色）
	var card_a = ColorRect.new()
	card_a.color = Color(0.2, 0.3, 0.5, 1.0)
	card_a.position = target_a
	card_a.size = card_size
	control.add_child(card_a)
	_add_label(control, "卡A(玩家)", target_a + Vector2(20, 60), Color(1, 1, 1))

	# 占位卡牌 B（敌方，右，红色）
	var card_b = ColorRect.new()
	card_b.color = Color(0.5, 0.2, 0.2, 1.0)
	card_b.position = target_b
	card_b.size = card_size
	control.add_child(card_b)
	_add_label(control, "卡B(敌方)", target_b + Vector2(20, 60), Color(1, 1, 1))

	# 中间区域标记（显示 gap=24px 的中间无面板区）
	var mid_marker = ColorRect.new()
	mid_marker.color = Color(0.8, 0.8, 0.2, 0.3)
	mid_marker.position = Vector2(target_a.x + card_size.x, target_a.y)
	mid_marker.size = Vector2(gap, card_size.y)
	control.add_child(mid_marker)
	_add_label(control, "gap", Vector2(target_a.x + card_size.x + 2, target_a.y + card_size.y + 4), Color(0.8, 0.8, 0.2))

	# 卡 A 面板（左侧，合并 player+enemy sources）：3 个占位来源
	var panels_a := _create_test_panels(["力量：伤害+2", "易伤：受到伤害×1.5", "破甲：无视格挡"])
	for p in panels_a:
		control.add_child(p)
	_layout_panels(panels_a, target_a.x, target_a.y + card_size.y / 2, true)
	_add_label(control, "卡A面板组(左)", Vector2(target_a.x - 180, target_a.y - 20), Color(0.9, 0.8, 0.5))

	# 卡 B 面板（右侧，合并 player+enemy sources）：2 个占位来源
	var panels_b := _create_test_panels(["虚弱：伤害×0.75", "薄葬"])
	for p in panels_b:
		control.add_child(p)
	_layout_panels(panels_b, target_b.x + card_size.x, target_b.y + card_size.y / 2, false)
	_add_label(control, "卡B面板组(右)", Vector2(target_b.x + card_size.x + 12, target_b.y - 20), Color(0.9, 0.8, 0.5))

	# 几何检查：验证卡A面板组与卡B面板组不重叠
	var a_right_edge := target_a.x  # 卡A面板在卡A左侧，右边缘 = 卡A左边缘 - 12
	var b_left_edge := target_b.x + card_size.x  # 卡B面板在卡B右侧，左边缘 = 卡B右边缘 + 12
	var panel_a_max_x: float = 0.0
	for p in panels_a:
		panel_a_max_x = max(panel_a_max_x, p.global_position.x + p.size.x)
	var panel_b_min_x: float = 9999.0
	for p in panels_b:
		panel_b_min_x = min(panel_b_min_x, p.global_position.x)
	var overlap := panel_b_min_x - panel_a_max_x
	print("几何检查: 卡A面板最右 x=%.1f, 卡B面板最左 x=%.1f, 间距=%.1f px (%s)" % [panel_a_max_x, panel_b_min_x, overlap, "不重叠✓" if overlap > 0 else "重叠✗"])
	print("中间区域: 卡A右边缘=%.1f, 卡B左边缘=%.1f, gap=%.1f px" % [target_a.x + card_size.x, target_b.x, gap])

	await process_frame
	await process_frame
	await process_frame
	var img = root_win.get_viewport().get_texture().get_image()
	var path := "test_scene/clash_layout_test.png"
	img.save_png(path)
	print("截图已保存: " + path)
	quit()

func _add_label(parent: Control, text: String, pos: Vector2, color: Color):
	var lbl = Label.new()
	lbl.text = text
	lbl.position = pos
	lbl.add_theme_color_override("font_color", color)
	lbl.add_theme_font_size_override("font_size", 12)
	parent.add_child(lbl)

func _create_test_panels(texts: Array) -> Array:
	var panels: Array = []
	for text in texts:
		var panel = PanelContainer.new()
		var style = StyleBoxFlat.new()
		style.bg_color = Color(0.08, 0.09, 0.13, 0.95)
		style.border_width_left = 2
		style.border_width_top = 2
		style.border_width_right = 2
		style.border_width_bottom = 2
		style.border_color = Color(0.7, 0.6, 0.3, 0.9)
		style.set_corner_radius_all(6)
		style.content_margin_left = 8
		style.content_margin_top = 6
		style.content_margin_right = 8
		style.content_margin_bottom = 6
		panel.add_theme_stylebox_override("panel", style)
		var lbl = Label.new()
		lbl.text = text
		lbl.add_theme_font_size_override("font_size", 13)
		lbl.add_theme_color_override("font_color", Color(0.9, 0.8, 0.5))
		panel.add_child(lbl)
		panels.append(panel)
	return panels

func _layout_panels(panels: Array, card_edge_x: float, center_y: float, is_left: bool) -> float:
	if panels.is_empty():
		return 0.0
	var gap := 4.0
	var margin := 12.0
	var total_h := 0.0
	var sizes: Array = []
	for p in panels:
		var s = p.get_combined_minimum_size()
		sizes.append(s)
		total_h += s.y
	total_h += gap * maxi(0, panels.size() - 1)
	var y := center_y - total_h * 0.5
	for i in panels.size():
		var p = panels[i]
		var s: Vector2 = sizes[i]
		if is_left:
			p.global_position = Vector2(card_edge_x - margin - s.x, y)
		else:
			p.global_position = Vector2(card_edge_x + margin, y)
		p.size = s
		y += s.y + gap
	return total_h