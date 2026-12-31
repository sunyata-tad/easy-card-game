## 长文本换行验证（固定 320 宽 / 普通左对齐 / autowrap 不截断）——取证脚本，test_scene 不入库。
## 运行：<godot> --fixed-fps 60 --log-file <tmp> --path <root> res://test_scene/hook_long_text_probe.tscn
## 产出：%TEMP%/hook-long-text/04-long-text.png
extends Control

class _LightUI extends UIController:
	func _init(root: Control):
		root_node = root

func _ready() -> void:
	size = Vector2(1152, 648)
	var bg := ColorRect.new()
	bg.color = Color(0.04, 0.05, 0.08, 1.0)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var ui := _LightUI.new(self)
	var panel = preload("res://scripts/ui/hook_log_panel.gd").new(ui)
	panel.name = "LongTextPanel"
	add_child(panel)
	# 单张卡的锚点：屏幕中心、0.5 缩放（65×85）
	var card_rect := Rect2(Vector2(543.5, 281.5), Vector2(65.0, 85.0))
	panel.set_card_bounds(card_rect, card_rect)
	panel.set_entries([
		{
			"owner_label": "力量",
			"owner_kind": "buff",
			"owner_side": "player",
			"effect": "这是一条非常长的效果文本，用来验证固定宽度面板在文字超长时会自动换行、行高随内容变高、并且不会被截断或溢出面板边缘。",
		},
		{"owner_label": "虚弱", "owner_kind": "buff", "owner_side": "enemy", "effect": "伤害×0.75"},
	])
	panel.visible = true
	panel.modulate.a = 1.0
	for i in 4:
		await get_tree().process_frame

	var left = panel.get_child(0)
	var vbox: VBoxContainer = null
	for c in left.get_children():
		if c is VBoxContainer:
			vbox = c
	var first_row: HBoxContainer = vbox.get_child(0) if vbox != null else null
	var lbl: Label = first_row.get_child(1) if first_row != null else null
	var lines: int = lbl.get_line_count() if lbl != null else 0
	var row_h: float = first_row.custom_minimum_size.y if first_row != null else 0.0
	var panel_bottom: float = left.position.y + left.size.y
	var ok: bool = lines > 1 and row_h > 20.0 and left.size.y > 40.0 and panel_bottom <= 632.0
	print("[longtext] lines=%d row_h=%.1f panel_w=%.1f panel_h=%.1f bottom=%.1f %s" % [
		lines, row_h, left.size.x, left.size.y, panel_bottom, "PASS" if ok else "FAIL"])
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	var dir := OS.get_environment("TEMP").path_join("hook-long-text")
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir.path_join("04-long-text.png")
	var err: int = img.save_png(path)
	print("[longtext] save %s err=%d" % [path, err])
	get_tree().quit()
