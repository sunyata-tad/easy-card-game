extends Node
## 临时截图器：启动主菜单，抓一张图作为「theme 没被动过」的对照证据。

func _ready() -> void:
	var m = load("res://scenes/start.tscn").instantiate()
	add_child(m)
	await get_tree().create_timer(1.5).timeout
	await _shot("res://assets/draft/menu_unchanged.png")
	await get_tree().create_timer(0.3).timeout
	get_tree().quit()

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(path)
	print("SHOT ", path, " ", img.get_size())
