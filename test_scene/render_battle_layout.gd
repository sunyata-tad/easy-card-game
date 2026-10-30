extends SceneTree

var _frame_count = 0
var _scene = null

func _init():
	get_root().size = Vector2i(1152, 648)
	get_root().gui_embed_subwindows = true
	_scene = load("res://scenes/BattleScene.tscn").instantiate()
	get_root().add_child(_scene)
	# 构造8个敌人数据测试3列布局
	var db = EnemyDatabase.new()
	var enemy_ids = db.get_all_enemy_ids()
	var enemies_data = []
	for i in mini(8, enemy_ids.size()):
		enemies_data.append(db.get_enemy(enemy_ids[i]))
	_scene.receive_data({"enemies": enemies_data, "test_mode": true})
	process_frame.connect(_on_frame)

func _on_frame():
	_frame_count += 1
	if _frame_count == 60:
		_shot()

func _shot():
	var img = get_root().get_texture().get_image()
	var path = "D:/游戏开发/项目文件/card/test_scene/battle_layout_check.png"
	img.save_png(path)
	print("SAVED ", path)
	quit()