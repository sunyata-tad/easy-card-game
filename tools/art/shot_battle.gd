extends Node
## 临时截图器：跑 gate 的战斗装配（真实 BattleScene），抓一张战斗界面图。
## 只用于本轮验收取证，不属于游戏逻辑。

func _ready() -> void:
	var gate = load("res://scripts/test/gate_battle.tscn").instantiate()
	add_child(gate)
	await get_tree().create_timer(2.0).timeout
	await _shot("res://assets/draft/integrated_battle.png")
	await get_tree().create_timer(0.3).timeout
	get_tree().quit()

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(path)
	print("SHOT ", path, " ", img.get_size())
