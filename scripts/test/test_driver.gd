extends Node

## 测试驱动 autoload — 通过文件通信接收命令，调用游戏内部 API 执行操作
## Python 端写 user://test_cmd.json，本脚本轮询读取并执行，写 user://test_result.json

const CMD_FILE := "user://test_cmd.json"
const RESULT_FILE := "user://test_result.json"
const POLL_INTERVAL := 0.05

var _timer := 0.0
var _busy := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

func _process(delta: float) -> void:
	if _busy:
		return
	_timer += delta
	if _timer < POLL_INTERVAL:
		return
	_timer = 0.0
	_check_command()

func _check_command() -> void:
	if not FileAccess.file_exists(CMD_FILE):
		return
	var fa := FileAccess.open(CMD_FILE, FileAccess.READ)
	if fa == null:
		return
	var content := fa.get_as_text()
	fa.close()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(CMD_FILE))
	var cmd = JSON.parse_string(content)
	if cmd == null or typeof(cmd) != TYPE_DICTIONARY:
		_write_result({"success": false, "error": "invalid json"})
		return
	_busy = true
	await _execute(cmd)
	_busy = false

func _execute(cmd: Dictionary) -> void:
	var action: String = cmd.get("cmd", "")
	var args: Dictionary = cmd.get("args", {})
	var delay: float = cmd.get("delay", 0.5)
	var result: Dictionary = {"success": false, "data": null, "error": null}
	match action:
		"ping":
			result = {"success": true, "data": "pong"}
		"get_viewport_info":
			result = _cmd_get_viewport_info()
		"get_state":
			result = _cmd_get_state()
		"click":
			result = await _cmd_click(args)
		"select_dice":
			result = await _cmd_select_dice(args)
		"select_enemy_dice":
			result = await _cmd_select_enemy_dice(args)
		"play_card":
			result = await _cmd_play_card(args)
		"end_turn":
			result = await _cmd_end_turn()
		"inspect":
			result = _cmd_inspect(args)
		"screenshot":
			result = _cmd_screenshot(args)
		"wait":
			result = await _cmd_wait(args)
		"get_scene":
			result = _cmd_get_scene()
		"list_buttons":
			result = _cmd_list_buttons()
		"press_key":
			result = await _cmd_press_key(args)
		"click_and_capture":
			result = await _cmd_click_and_capture(args)
		_:
			result = {"success": false, "error": "unknown cmd: %s" % action}
	_write_result(result)
	if delay > 0.0:
		await get_tree().create_timer(delay).timeout

func _write_result(result: Dictionary) -> void:
	var rf := FileAccess.open(RESULT_FILE, FileAccess.WRITE)
	if rf:
		rf.store_string(JSON.stringify(result))
		rf.close()

# === 命令实现 ===

func _get_scene_tree() -> SceneTree:
	return get_tree()

func _get_current_scene() -> Node:
	if GameManager and GameManager.current_scene:
		return GameManager.current_scene
	return get_tree().current_scene

func _cmd_get_scene() -> Dictionary:
	var s := _get_current_scene()
	return {"success": true, "data": {"scene": s.name if s else "null"}}

func _cmd_list_buttons() -> Dictionary:
	var s := _get_current_scene()
	if s == null:
		return {"success": false, "error": "no scene"}
	var buttons := []
	_collect_buttons(s, buttons)
	return {"success": true, "data": buttons}

func _collect_buttons(node: Node, out: Array) -> void:
	if node is Button:
		out.append({"text": node.text, "path": str(node.get_path())})
	if node is ConfirmationDialog:
		out.append({"text": node.ok_button_text, "path": str(node.get_path()), "type": "dialog"})
	for c in node.get_children():
		_collect_buttons(c, out)

func _cmd_get_state() -> Dictionary:
	var s := _get_current_scene()
	var data := {"scene": s.name if s else "null"}
	if s and s.name == "BattleScene":
		var bc = s.get("battle_controller")
		if bc:
			var cs = bc.card_system
			var pm = bc.player_manager
			data["hand"] = []
			if cs:
				var hand = cs.get_hand()
				if hand:
					for c in hand:
						data["hand"].append({"name": c.name, "cost": c.cost, "type": c.type})
			data["enemies"] = []
			if bc.enemy_system:
				for e in bc.enemy_system.get_all_enemies():
					var ename = "?"
					if e and e.data:
						ename = e.data.name
					var edata = {"name": ename, "hp": e.current_hp, "hp_max": e.max_hp, "is_dead": e.is_dead}
					if e.get("buff_manager"):
						edata["buffs"] = _collect_buffs(e.buff_manager)
					data["enemies"].append(edata)
			var pdata = {"hp": pm.current_hp if pm else 0, "hp_max": pm.max_hp if pm else 0, "energy": pm.energy if pm else 0}
			if pm and pm.get("buff_manager"):
				pdata["buffs"] = _collect_buffs(pm.buff_manager)
			data["player"] = pdata
			data["draw_pile_count"] = cs.get_draw_pile_count() if cs else 0
			if bc.get("state_machine"):
				data["battle_state"] = bc.state_machine.get_state_name(bc.state_machine.current_state)
			if bc.get("turn_count"):
				data["turn"] = bc.turn_count
			var uc = bc.ui_controller
			if uc:
				data["dice"] = []
				var dc = uc.get("_dice_cards")
				if dc:
					for d in dc:
						if d:
							data["dice"].append({"name": d.name})
						else:
							data["dice"].append(null)
				data["active_dice"] = uc.get("_active_dice_index")
			data["awaiting_dice_target"] = uc.get("_awaiting_dice_target")

			var dt = uc.get("_dice_targets")
			if dt:
				data["dice_targets"] = []
				for t in dt:
					if t:
						data["dice_targets"].append({"is_player": t.get("is_player"), "enemy_index": t.get("enemy_index"), "slot_index": t.get("slot_index")})
					else:
						data["dice_targets"].append(null)
	return {"success": true, "data": data}

func _collect_buffs(bm) -> Array:
	var result := []
	if bm == null:
		return result
	var buffs = bm.get("buffs")
	if buffs:
		for b in buffs:
			result.append({"name": b.name, "stacks": b.stacks, "duration": b.duration})
	return result

func _find_button_by_text(root: Node, text: String) -> Button:
	if root is Button and root.text == text:
		return root
	for c in root.get_children():
		var r := _find_button_by_text(c, text)
		if r:
			return r
	return null

func _cmd_click(args: Dictionary) -> Dictionary:
	var target: String = args.get("target", "")
	var s := _get_current_scene()
	if s == null:
		return {"success": false, "error": "no scene"}
	# 先从 current_scene 搜索
	var btn := _find_button_by_text(s, target)
	# 找不到则从 root 搜索（current_scene 可能不是按钮祖先）
	if btn == null:
		btn = _find_button_by_text(get_tree().root, target)
	if btn:
		btn.emit_signal("pressed")
		return {"success": true, "data": "clicked: %s" % target}
	# 找 ConfirmationDialog/AcceptDialog，按 ok_button_text 匹配
	var dialog := _find_dialog_by_ok_text(s, target)
	if dialog == null:
		dialog = _find_dialog_by_ok_text(get_tree().root, target)
	if dialog:
		dialog.emit_signal("confirmed")
		return {"success": true, "data": "confirmed dialog: %s" % target}
	return {"success": false, "error": "button not found: %s" % target}

func _find_dialog_by_ok_text(root: Node, text: String) -> ConfirmationDialog:
	if root is ConfirmationDialog:
		if root.ok_button_text == text:
			return root
	for c in root.get_children():
		var r := _find_dialog_by_ok_text(c, text)
		if r:
			return r
	return null

func _cmd_select_dice(args: Dictionary) -> Dictionary:
	var index: int = args.get("index", 0)
	var s := _get_current_scene()
	if s == null or s.name != "BattleScene":
		return {"success": false, "error": "not in battle"}
	var bc = s.get("battle_controller")
	if bc == null or bc.ui_controller == null:
		return {"success": false, "error": "no ui_controller"}
	var uc = bc.ui_controller
	var dice_nodes = uc.get("_dice_nodes")
	if dice_nodes == null or index >= dice_nodes.size():
		return {"success": false, "error": "dice index out of range"}
	var dice = dice_nodes[index]
	if dice:
		var ev := InputEventMouseButton.new()
		ev.pressed = true
		ev.button_index = MOUSE_BUTTON_LEFT
		dice.emit_signal("gui_input", ev)
		return {"success": true, "data": "selected dice %d" % index}
	return {"success": false, "error": "dice node is null"}

func _cmd_select_enemy_dice(args: Dictionary) -> Dictionary:
	var enemy_index: int = args.get("enemy_index", 0)
	var slot_index: int = args.get("slot_index", 0)
	var s := _get_current_scene()
	if s == null or s.name != "BattleScene":
		return {"success": false, "error": "not in battle"}
	var bc = s.get("battle_controller")
	if bc == null or bc.ui_controller == null:
		return {"success": false, "error": "no ui_controller"}
	var uc = bc.ui_controller
	var bars = uc.get("_enemy_dice_bars")
	if bars == null or not bars.has(enemy_index):
		return {"success": false, "error": "enemy_index %d not found" % enemy_index}
	var bar_data = bars[enemy_index]
	var nodes = bar_data.get("nodes")
	if nodes == null or slot_index >= nodes.size():
		return {"success": false, "error": "slot_index %d out of range" % slot_index}
	var dice = nodes[slot_index]
	if dice:
		var ev := InputEventMouseButton.new()
		ev.pressed = true
		ev.button_index = MOUSE_BUTTON_LEFT
		dice.emit_signal("gui_input", ev)
		return {"success": true, "data": "selected enemy %d dice %d" % [enemy_index, slot_index]}
	return {"success": false, "error": "enemy dice node is null"}

func _cmd_play_card(args: Dictionary) -> Dictionary:
	var card_name: String = args.get("card_name", "")
	var s := _get_current_scene()
	if s == null or s.name != "BattleScene":
		return {"success": false, "error": "not in battle"}
	var bc = s.get("battle_controller")
	if bc == null or bc.ui_controller == null:
		return {"success": false, "error": "no ui_controller"}
	var uc = bc.ui_controller
	var hand_cards = uc.get("current_hand_cards")
	if hand_cards == null:
		return {"success": false, "error": "no hand cards"}
	var card_data = null
	var card_node = null
	for c in hand_cards.keys():
		if c.name == card_name:
			card_data = c
			card_node = hand_cards[c]
			break
	if card_data == null:
		return {"success": false, "error": "card not found: %s" % card_name}
	uc.emit_signal("card_clicked", card_data, card_node)
	return {"success": true, "data": "clicked card: %s" % card_name}

func _cmd_end_turn() -> Dictionary:
	var s := _get_current_scene()
	if s == null or s.name != "BattleScene":
		return {"success": false, "error": "not in battle"}
	var bc = s.get("battle_controller")
	if bc == null or bc.ui_controller == null:
		return {"success": false, "error": "no ui_controller"}
	var btn := _find_button_by_text(s, "结束回合")
	if btn:
		btn.emit_signal("pressed")
		return {"success": true, "data": "end turn"}
	return {"success": false, "error": "end turn button not found"}

func _cmd_inspect(args: Dictionary) -> Dictionary:
	var node_path: String = args.get("node_path", "")
	var props: Array = args.get("props", [])
	var s := _get_current_scene()
	if s == null:
		return {"success": false, "error": "no scene"}
	var node = _resolve_path(s, node_path)
	if node == null:
		return {"success": false, "error": "node not found: %s" % node_path}
	var data := {}
	for p in props:
		if p in node:
			data[p] = _make_json_safe(node.get(p))
		elif node.has_method(p):
			data[p] = _make_json_safe(node.call(p))
		else:
			data[p] = "<not found>"
	return {"success": true, "data": data}

## 按路径遍历：先尝试子节点，再尝试属性/数组索引
func _resolve_path(start: Node, path: String) -> Variant:
	if path.is_empty():
		return start
	var current: Variant = start
	for part in path.split("/"):
		if part.is_empty():
			continue
		if current == null:
			return null
		# 尝试作为子节点
		if current is Node:
			var child = current.get_node_or_null(part)
			if child:
				current = child
				continue
		# 尝试作为属性
		if current is Object:
			if part in current:
				current = current.get(part)
				continue
		# 尝试作为数组索引
		if current is Array:
			var idx = part.to_int()
			if idx >= 0 and idx < current.size():
				current = current[idx]
				continue
		return null
	return current

## 将 Godot 变量转为 JSON 安全类型
func _make_json_safe(v: Variant) -> Variant:
	match typeof(v):
		TYPE_VECTOR2:
			return {"x": v.x, "y": v.y}
		TYPE_VECTOR2I:
			return {"x": v.x, "y": v.y}
		TYPE_COLOR:
			return {"r": v.r, "g": v.g, "b": v.b, "a": v.a}
		TYPE_OBJECT:
			if v:
				return str(v)
			return null
		TYPE_ARRAY:
			var arr := []
			for item in v:
				arr.append(_make_json_safe(item))
			return arr
		TYPE_DICTIONARY:
			var dict := {}
			for key in v:
				dict[key] = _make_json_safe(v[key])
			return dict
		_:
			return v

func _cmd_screenshot(args: Dictionary) -> Dictionary:
	var path: String = args.get("path", "user://test_screenshot.png")
	var img := get_viewport().get_texture().get_image()
	var err := img.save_png(path)
	return {"success": err == OK, "data": path if err == OK else "error: %d" % err}

func _cmd_wait(args: Dictionary) -> Dictionary:
	var t: float = args.get("time", 1.0)
	await get_tree().create_timer(t).timeout
	return {"success": true, "data": "waited %.1fs" % t}

func _cmd_press_key(args: Dictionary) -> Dictionary:
	var key: String = args.get("key", "enter")
	var ie := InputEventKey.new()
	ie.pressed = true
	match key:
		"enter":
			ie.keycode = KEY_ENTER
		"escape":
			ie.keycode = KEY_ESCAPE
		"space":
			ie.keycode = KEY_SPACE
		_:
			return {"success": false, "error": "unknown key: %s" % key}
	Input.parse_input_event(ie)
	await get_tree().process_frame
	return {"success": true, "data": "pressed: %s" % key}
func _cmd_get_viewport_info() -> Dictionary:
	var s := _get_current_scene()
	if s == null:
		return {"success": false, "error": "no scene"}
	var vp = s.get_viewport()
	var vp_rect = vp.get_visible_rect()
	var data := {
		"viewport_size": {"x": vp_rect.size.x, "y": vp_rect.size.y},
		"viewport_rect": {"x": vp_rect.position.x, "y": vp_rect.position.y, "w": vp_rect.size.x, "h": vp_rect.size.y},
		"scene_size": {"x": s.size.x, "y": s.size.y},
		"scene_global_position": {"x": s.global_position.x, "y": s.global_position.y},
	}
	if s.name == "BattleScene":
		var bc = s.get("battle_controller")
		if bc and bc.ui_controller:
			var uc = bc.ui_controller
			var root = uc.get("root_node")
			if root:
				var root_vp = root.get_viewport_rect()
				data["root_viewport_size"] = {"x": root_vp.size.x, "y": root_vp.size.y}
				data["root_size"] = {"x": root.size.x, "y": root.size.y}
				data["root_global_position"] = {"x": root.global_position.x, "y": root.global_position.y}
				# 模拟 show_resolve_animation 的位置计算
				var card_scale := 0.72
				var card_size = Vector2(160, 210) * card_scale
				var pivot = Vector2(160 / 2, 210 / 2)
				var desired_pos_player = Vector2(root_vp.size.x * 0.5 - card_size.x / 2, 110)
				var desired_pos_enemy = Vector2(root_vp.size.x * 0.5 - card_size.x / 2, 360)
				var gp_player = desired_pos_player - (1.0 - card_scale) * pivot
				var gp_enemy = desired_pos_enemy - (1.0 - card_scale) * pivot
				data["calc_player"] = {
					"desired_pos": {"x": desired_pos_player.x, "y": desired_pos_player.y},
					"global_position": {"x": gp_player.x, "y": gp_player.y},
					"card_size": {"x": card_size.x, "y": card_size.y},
					"pivot": {"x": pivot.x, "y": pivot.y},
				}
				data["calc_enemy"] = {
					"desired_pos": {"x": desired_pos_enemy.x, "y": desired_pos_enemy.y},
					"global_position": {"x": gp_enemy.x, "y": gp_enemy.y},
				}
	return {"success": true, "data": data}

## 点击按钮后立即连续截图（无通信延迟，从游戏内部捕捉动画）
func _cmd_click_and_capture(args: Dictionary) -> Dictionary:
	var text: String = args.get("text", "")
	var count: int = int(args.get("count", 30))
	var frame_interval: int = int(args.get("frame_interval", 2))
	var dir_path: String = args.get("dir", "user://capture_seq/")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_path))
	var s := _get_current_scene()
	if s == null:
		return {"success": false, "error": "no scene"}
	var btn := _find_button_by_text(s, text)
	if btn == null:
		btn = _find_button_by_text(get_tree().root, text)
	if btn == null:
		return {"success": false, "error": "button not found: %s" % text}
	btn.emit_signal("pressed")
	await get_tree().process_frame
	var saved: Array = []
	for i in range(count):
		var img := get_viewport().get_texture().get_image()
		var fname := dir_path + "frame_%04d.png" % i
		img.save_png(fname)
		saved.append(fname)
		for j in range(frame_interval):
			await get_tree().process_frame
	return {"success": true, "data": {"count": count, "dir": dir_path, "files": saved}}