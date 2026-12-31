extends Node
## 临时截图器（只做背景验收取证，不属于游戏逻辑）：
##   --mode=skins          真战斗界面，三张皮各截一张（UI 状态不变） -> bg_skin_<名字>.png
##   --mode=battle_legacy   同一个界面 + 旧写实背景（开关回退）          -> bg_skin_legacy.png
##   --mode=bg_only        只截背景（空 UI），能看清 2x 网格            -> bg_only_<名字>.png
##   --mode=menu            主菜单（确认没被改）                         -> bg_check_menu.png
##   --mode=map             地图（确认没被改）                           -> bg_check_map.png
##
## 用法（要真窗口）：
##   <godot_console.exe> --path . res://tools/art/shot_bg.tscn -- --mode=skins

const OUT := "res://assets/draft/"
const SCENES := ["stone", "forest", "frost"]

var _mode := "skins"


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--mode="):
			_mode = arg.substr("--mode=".length())
	print("SHOT mode=", _mode)
	match _mode:
		"skins":
			await _skins()
		"grounds":
			await _grounds()
		"battle_legacy":
			await _battle_legacy()
		"bg_only":
			await _bg_only()
		"menu":
			await _simple("res://scenes/start.tscn", "bg_check_menu.png")
		"map":
			await _simple("res://scenes/MapScreen.tscn", "bg_check_map.png")
		_:
			push_error("未知 mode: " + _mode)
	get_tree().quit()


## 地面三方案对比：同一张皮（stone）、同一帧 UI，只换地面
func _grounds() -> void:
	var gate = load("res://scripts/test/gate_battle.tscn").instantiate()
	add_child(gate)
	await get_tree().create_timer(2.2).timeout
	var bg := _find_bg()
	if bg == null:
		push_error("找不到背景节点")
		return
	get_tree().paused = true
	await get_tree().process_frame
	print("BG 冻结在同一帧，战斗状态=", _battle_state())
	for letter in ["A", "B", "C"]:
		var path := "res://assets/bg/battle_stone_g%s_px.png" % letter
		var tex := load(path) as Texture2D
		if tex == null:
			push_error("缺 " + path)
			continue
		bg.texture = tex
		bg.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		print("BG ground=", letter, " tex=", path)
		await _shot(OUT + "bg_ground_%s.png" % letter)
	get_tree().paused = false


## 三张皮放进同一个战斗界面：先把整棵树暂停，UI 就冻在同一帧，
## 三张图之间只有背景不同（不然卡牌动画会让对比失真）
func _skins() -> void:
	var gate = load("res://scripts/test/gate_battle.tscn").instantiate()
	add_child(gate)
	await get_tree().create_timer(2.2).timeout
	var bg := _find_bg()
	if bg == null:
		push_error("找不到背景节点")
		return
	get_tree().paused = true
	await get_tree().process_frame
	print("BG 冻结在同一帧，战斗状态=", _battle_state())
	for name in SCENES:
		bg.set("pixel_bg_scene", name)
		print("BG scene=", name, " tex=", _tex_path(bg.texture))
		await _shot(OUT + "bg_skin_%s.png" % name)
	get_tree().paused = false


func _battle_legacy() -> void:
	var gate = load("res://scripts/test/gate_battle.tscn").instantiate()
	add_child(gate)
	await get_tree().create_timer(2.2).timeout
	var bg := _find_bg()
	if bg == null:
		push_error("找不到背景节点")
		return
	bg.set("use_pixel_bg", false)
	await get_tree().create_timer(0.3).timeout
	print("BG legacy tex=", _tex_path(bg.texture), " 战斗状态=", _battle_state())
	await _shot(OUT + "bg_skin_legacy.png")


## 只截背景本身：BattleScene 不进战斗逻辑，画面静态，能看清 2x 网格
func _bg_only() -> void:
	var scene = load("res://scenes/BattleScene.tscn").instantiate()
	add_child(scene)
	await get_tree().create_timer(1.0).timeout
	var bg := _find_bg()
	if bg != null:
		for name in SCENES:
			bg.set("pixel_bg_scene", name)
			await get_tree().process_frame
			await _shot(OUT + "bg_only_%s.png" % name)
	else:
		push_error("找不到背景节点")


func _simple(path: String, shot_name: String) -> void:
	add_child(load(path).instantiate())
	await get_tree().create_timer(1.5).timeout
	await _shot(OUT + shot_name)


## 背景节点：带 use_pixel_bg 属性的那个 TextureRect（ActorSlot 里也有叫 Background 的，不能按名字找）
func _find_bg() -> TextureRect:
	for n in get_tree().root.find_children("*", "TextureRect", true, false):
		if n.get("use_pixel_bg") != null:
			return n
	return null


## 打一行战斗状态，证明三次截图时 UI 没变
func _battle_state() -> String:
	var scene := get_tree().root.find_child("BattleScene", true, false)
	if scene == null:
		return "无"
	var bc = scene.get("battle_controller")
	if bc == null or bc.state_machine == null:
		return "无控制器"
	var hp := "?"
	var enemies = bc.enemy_system.get_all_enemies()
	if enemies.size() > 0:
		hp = str(int(enemies[0].current_hp))
	return "%s 敌hp=%s" % [bc.state_machine.get_state_name(bc.state_machine.current_state), hp]


func _tex_path(tex) -> String:
	return tex.resource_path if tex is Texture2D else "null"


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(path)
	print("SHOT ", path, " ", img.get_size())



