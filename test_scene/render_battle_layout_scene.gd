extends Control

var _frame_count = 0
var _scene = null
var _started = false

func _ready():
	var bc = BattleConfig.new()
	var cfg = bc.get_random_elite_config()
	print("=== 精英战配置: ", cfg.get("name", "?"))
	var enemies_data = cfg.get("enemies", [])
	for e in enemies_data:
		print("  敌人: id=%s x=%s y=%s" % [e.get("id"), e.get("x"), e.get("y")])
	_scene = load("res://scenes/BattleScene.tscn").instantiate()
	get_tree().root.add_child.call_deferred(_scene)
	_scene.receive_data.call_deferred({"enemies": enemies_data, "test_mode": true})

func _process(_delta):
	if not _started and _scene and _scene.is_inside_tree():
		_started = true
	if _started:
		_frame_count += 1
		if _frame_count == 90:
			var img = get_tree().root.get_texture().get_image()
			var path = "D:/游戏开发/项目文件/card/test_scene/battle_layout_check.png"
			img.save_png(path)
			print("SAVED ", path)
			print("窗口保持打开，请查看效果后手动关闭")