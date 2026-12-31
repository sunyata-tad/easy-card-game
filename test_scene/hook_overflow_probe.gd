## 钩子面板溢出验证（10 行截断 + 第 8/9/10 行渐隐）——取证脚本，test_scene 不入库。
## 运行：<godot> --fixed-fps 60 --log-file <tmp> --path <root> res://test_scene/hook_overflow_probe.tscn
## 产出：%TEMP%/hook-overflow/04-overflow.png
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
	panel.name = "OverflowPanel"
	add_child(panel)
	# 直接灌 12 条钩子调用（同一侧），验证 10 行截断
	var entries: Array = []
	for i in 12:
		entries.append({
			"owner_label": "来源%d" % (i + 1),
			"owner_kind": ["passive", "buff", "other"][i % 3],
			"owner_side": "player",
			"effect": "效果 +%d" % (i + 1),
			"before": 0,
			"after": i + 1,
		})
	panel.set_entries(entries)
	panel.visible = true
	panel.modulate.a = 1.0
	for i in 3:
		await get_tree().process_frame

	var left = panel.get_child(0)
	var vbox: VBoxContainer = null
	for c in left.get_children():
		if c is VBoxContainer:
			vbox = c
	var rows: Array = vbox.get_children() if vbox != null else []
	var texts: Array = []
	for row in rows:
		if row.get_child_count() > 1:
			var lbl = row.get_child(1)
			if lbl is Label:
				texts.append(lbl.text)
	var alphas: Array = []
	for i in rows.size():
		alphas.append(rows[i].modulate.a)

	var ok_rows: bool = panel.row_count() == 10 and rows.size() == 10
	var ok_alpha: bool = alphas.size() >= 10 \
		and absf(float(alphas[7]) - 0.8) < 0.01 \
		and absf(float(alphas[8]) - 0.6) < 0.01 \
		and absf(float(alphas[9]) - 0.4) < 0.01
	var ok_hidden: bool = true
	for i in range(10, 12):
		for t in texts:
			if str(t).begins_with("来源%d：" % (i + 1)):
				ok_hidden = false
	print("[overflow] rows %s total=%d rendered=%d" % ["PASS" if ok_rows else "FAIL", panel.row_count(), rows.size()])
	print("[overflow] alpha %s row8=%.2f row9=%.2f row10=%.2f" % [
		"PASS" if ok_alpha else "FAIL", alphas[7], alphas[8], alphas[9]])
	print("[overflow] hidden %s entries11/12 texts=%s" % ["PASS" if ok_hidden else "FAIL", str(texts.slice(7))])
	print("[overflow] all %s" % ["PASS" if (ok_rows and ok_alpha and ok_hidden) else "FAIL"])

	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	var dir := OS.get_environment("TEMP").path_join("hook-overflow")
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir.path_join("04-overflow.png")
	var err: int = img.save_png(path)
	print("[overflow] save %s err=%d" % [path, err])
	get_tree().quit()
