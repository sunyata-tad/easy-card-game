extends Control

var _frame_count = 0
var _scene = null
var _started = false
var _logged = false

func _ready():
	var db = EnemyDatabase.new()
	var enemy_ids = db.get_all_enemy_ids()
	var enemies_data = []
	for i in 8:
		enemies_data.append(db.get_enemy(enemy_ids[i % enemy_ids.size()]))
	print("=== 传入%d个敌人" % enemies_data.size())
	_scene = load("res://scenes/BattleScene.tscn").instantiate()
	get_tree().root.add_child.call_deferred(_scene)
	_scene.receive_data.call_deferred({"enemies": enemies_data, "test_mode": true})

func _process(_delta):
	if not _started and _scene and _scene.is_inside_tree():
		_started = true
	if _started:
		_frame_count += 1
		if _frame_count == 30 and not _logged:
			_logged = true
			var bc = _scene.get("battle_controller")
			if bc:
				var ea = _scene.get_node_or_null("Background/EnemyArea")
				print("=== EnemyArea children=", ea.get_child_count())
				for c in ea.get_children():
					print("  列%d: children=%d" % [c.get_index(), c.get_child_count()])
					for child in c.get_children():
						print("    name=%s y=%.1f" % [child.name, child.position.y])
		if _frame_count == 90:
			var img = get_tree().root.get_texture().get_image()
			var path = "D:/游戏开发/项目文件/card/test_scene/battle_layout_check.png"
			img.save_png(path)
			print("SAVED ", path)
			get_tree().quit()