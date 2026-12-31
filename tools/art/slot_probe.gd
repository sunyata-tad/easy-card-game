extends Node
## 一次性探针：打印战斗场景里角色槽/DPS 区域的实际矩形，用来定"受光边"的 y。
## 用法：<godot> --path . res://tools/art/slot_probe.tscn

func _ready() -> void:
	var gate = load("res://scripts/test/gate_battle.tscn").instantiate()
	add_child(gate)
	await get_tree().create_timer(2.2).timeout
	var scene := get_tree().root.find_child("BattleScene", true, false)
	print("PROBE BattleScene rect=", (scene as Control).get_global_rect() if scene else "null")
	for n in get_tree().root.find_children("*", "Control", true, false):
		var has_hp := n.get("hp_bar") != null
		if has_hp:
			print("PROBE ActorSlot name=", n.name, " global_rect=", n.get_global_rect(),
				" bottom=", n.get_global_rect().position.y + n.get_global_rect().size.y)
	for name in ["Background/PlayerArea", "Background/EnemyArea", "Background/HandArea"]:
		var area := scene.get_node_or_null(name) as Control if scene else null
		if area:
			print("PROBE ", name, " global_rect=", area.get_global_rect())
	var bg := get_tree().root.find_child("Background", true, false)
	if bg:
		print("PROBE Background rect=", (bg as Control).get_global_rect(), " tex=", bg.texture.resource_path)
	get_tree().quit()
