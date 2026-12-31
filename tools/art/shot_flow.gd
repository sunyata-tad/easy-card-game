extends Node
## 临时：真战斗流程截图（不动游戏逻辑）。装配方式和 gate_battle.gd 一样，
## 但驱动走"真 UI"（按钮 pressed / 骰子节点 gui_input），和 TestDriver 用同一条链。
##
## 用法：<godot> --path . res://tools/art/shot_flow.tscn

const OUT := "res://assets/draft/"
const BATTLE := "res://scenes/BattleScene.tscn"

var _scene: Control = null
var _bc = null


func _ready() -> void:
	await _assemble()
	await _run()
	get_tree().quit()


func _assemble() -> void:
	_scene = load(BATTLE).instantiate()
	add_child(_scene)
	_scene.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var deck: Array = GameData.card_database.create_deck([{"card_id": "斩击", "count": 6}])
	var enemy = GameData.enemy_database.get_enemy("哥布林")
	_bc = BattleController.new()
	_bc.setup_battle(_scene, deck, [enemy])
	_scene.battle_controller = _bc
	if _bc.ui_controller != null and _scene.screen_shake != null:
		_bc.ui_controller.screen_shake = _scene.screen_shake
	_bc.start_battle()
	await get_tree().create_timer(1.0).timeout


func _run() -> void:
	# ---- 现状核对（背景到底用哪张）
	var bg := _find_bg()
	if bg != null:
		print("BG use_pixel_bg=", bg.get("use_pixel_bg"),
			" scene=", bg.get("pixel_bg_scene"),
			" tex=", (bg.texture.resource_path if bg.texture else "null"),
			" filter=", bg.texture_filter,
			" mat=", (bg.material.shader.resource_path if bg.material is ShaderMaterial else "null"))
	# ---- 角色槽脚底 vs 台沿
	var belt_bottom := 170.0 * 2.0           # SKELETON.belt_bottom * 2
	for n in get_tree().root.find_children("*", "Control", true, false):
		if n.get("hp_bar") != null:
			var r: Rect2 = n.get_global_rect()
			print("SLOT rect=", r, " feet=", r.position.y + r.size.y, " 台沿=", belt_bottom,
				" 差=", (r.position.y + r.size.y) - belt_bottom)
	print("STATE phase=", _phase())
	await _shot("shot_01_battle_start.png")

	# ---- 推进到出牌阶段（真按钮）
	_press_end_turn()
	var ok := await _wait_phase(func(): return _bc.state_machine.is_player_select(), 6.0)
	print("PLAYER_SELECT=", ok, " phase=", _phase())
	await get_tree().create_timer(0.6).timeout

	# ---- 选骰 + 装牌 + 指目标（全部走真节点）
	var dice_nodes = _bc.ui_controller.get("_dice_nodes")
	if dice_nodes != null and dice_nodes.size() > 0 and dice_nodes[0] != null:
		var ev := InputEventMouseButton.new()
		ev.pressed = true
		ev.button_index = MOUSE_BUTTON_LEFT
		dice_nodes[0].emit_signal("gui_input", ev)
		await get_tree().create_timer(0.5).timeout
	var uc = _bc.ui_controller
	# 装牌：等价玩家点手牌（ui_controller 的 card_clicked 信号）
	var hand = uc.get("current_hand_cards")
	var card_data = null
	var card_node = null
	for c in hand.keys():
		if str(c.name) == "斩击":
			card_data = c
			card_node = hand[c]
			break
	if card_data == null and hand.size() > 0:
		card_data = hand.keys()[0]
		card_node = hand[card_data]
	uc.emit_signal("card_clicked", card_data, card_node)
	print("play_card card=", (card_data.name if card_data else "null"))
	await get_tree().create_timer(0.4).timeout
	var r2: Dictionary = _bc.request_select_target(0, 0)
	print("select_target=", r2)
	await get_tree().create_timer(0.5).timeout
	# 箭头有没有、在不在最上层
	var arrows := get_tree().root.find_children("*", "Control", true, false)
	var vis := 0
	for a in arrows:
		if a.get_script() != null and str(a.get_script().get_global_name()) == "DragArrow" and a.visible:
			vis += 1
			print("ARROW node=", a.get_path(), " z=", a.z_index, " visible=", a.visible,
				" rect=", a.get_global_rect())
	print("ARROW visible_count=", vis)
	await _shot("shot_02_aim.png")

	# ---- 结算（真按钮）
	_press_end_turn()
	await get_tree().create_timer(0.45).timeout
	print("RESOLVING phase=", _phase())
	await _shot("shot_03_clash.png")
	await get_tree().create_timer(0.8).timeout
	print("AFTER phase=", _phase())
	await _shot("shot_04_endturn.png")


func _press_end_turn() -> void:
	var btn := _scene.get_node_or_null("EndTurnButton") as Button
	if btn == null:
		return
	btn.emit_signal("pressed")


func _wait_phase(pred: Callable, timeout: float) -> bool:
	var t := 0.0
	while t < timeout:
		if pred.call():
			return true
		await get_tree().process_frame
		t += get_process_delta_time()
	return pred.call()


func _phase() -> String:
	if _bc == null or _bc.state_machine == null:
		return "?"
	return _bc.state_machine.get_state_name(_bc.state_machine.current_state)


func _find_bg() -> TextureRect:
	for n in get_tree().root.find_children("*", "TextureRect", true, false):
		if n.get("use_pixel_bg") != null:
			return n
	return null


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(OUT + name)
	print("SHOT ", name, " ", img.get_size())
