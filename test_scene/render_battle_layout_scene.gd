extends Control

var _frame_count = 0
var _scene = null
var _started = false
var _logged = false

func _ready():
	var db = EnemyDatabase.new()
	var enemy_ids = db.get_all_enemy_ids()
	print("=== 敌人IDs: ", enemy_ids)
	var enemies_data = []
	for i in mini(8, enemy_ids.size()):
		var ed = db.get_enemy(enemy_ids[i])
		enemies_data.append(ed)
		print("  敌人%d: id=%s hp=%d" % [i, ed.id, ed.max_hp])
	print("=== 共%d个敌人数据" % enemies_data.size())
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
				var es = bc.enemy_system
				print("=== 30帧: enemy_system.enemies.size=", es.enemies.size())
				print("=== 30帧: alive=", es.get_alive_enemies().size())
				print("=== 30帧: ui current_enemy_nodes=", bc.ui_controller.current_enemy_nodes.size())
				var ea = _scene.get_node_or_null("Background/EnemyArea")
				if ea:
					print("=== 30帧: EnemyArea children=", ea.get_child_count())
					for c in ea.get_children():
						print("    col children=", c.get_child_count())
		if _frame_count == 90:
			var img = get_tree().root.get_texture().get_image()
			var path = "D:/游戏开发/项目文件/card/test_scene/battle_layout_check.png"
			img.save_png(path)
			print("SAVED ", path)
			get_tree().quit()