extends Node

## 测试驱动 autoload — 通过 socket 或文件通信接收命令，调用游戏内部 API 执行操作
## 主要通信：socket（端口 9876，仅绑 127.0.0.1），可靠无竞态
## 后备通信：文件（user://test_cmd.json / test_result.json）
##
## 门控（AC6）：只有命令行 `--` 之后的 user args 带 `--harness` 才真正启动。
## 正常游玩时 _ready() 立刻 set_process(false) 返回：不监听端口、不建日志索引、不改 ProjectSettings。
## 判定为什么用 user args：`--` 之后的参数才是调用方参数，编辑器 F5 不可能带（那里是 --path/--editor）。

const CMD_FILE := "user://test_cmd.json"
const RESULT_FILE := "user://test_result.json"
const POLL_INTERVAL := 0.05
const SOCKET_PORT_DEFAULT := 9876
const LogTail := preload("res://scripts/test/log_tail.gd")
const PlayerActions := preload("res://scripts/test/player_actions.gd")

var _timer := 0.0
var _busy := false
var _server: TCPServer = null
var _client: StreamPeerTCP = null
var _recv_buffer := PackedByteArray()
## 语义动作层（harness-only）：get_actions / act / wait_until 共用
var _player_actions = null
## 引擎运行时错误的唯一来源 = 引擎日志文件（不再维护永远为空的 _error_log 内存通道）
## 两条独立偏移的读取器：get_errors 与批量响应的 game_errors 互不"吃掉"对方的错误
var _log_tail = LogTail.new()
var _batch_log_tail = LogTail.new()
var _socket_port: int = SOCKET_PORT_DEFAULT

func _ready() -> void:
	if not _is_harness_mode():
		set_process(false)
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	_setup_log_source()
	_start_socket_server()

## 是否测试模式：命令行为 `godot ... -- --harness`
func _is_harness_mode() -> bool:
	return OS.get_cmdline_user_args().has("--harness")

## 找到引擎日志文件并记录当前末尾（之后 get_errors 只读新增行）
## 文件日志本身由 project.godot 的 [debug] file_logging 段在引擎启动时启用
## （运行时 ProjectSettings.set_setting 发生在 logger 初始化之后，对本次运行无效）
func _setup_log_source() -> void:
	var explicit_path := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--log-path="):
			explicit_path = arg.substr("--log-path=".length())
	if explicit_path.is_empty():
		explicit_path = OS.get_environment("HARNESS_LOG_PATH")
	var resolved: String = _log_tail.resolve_path(explicit_path)
	var readable: bool = _log_tail.open(resolved)
	_batch_log_tail.open(resolved)
	if readable:
		print("[TestDriver] error-log source: readable")
	else:
		print("[TestDriver] error-log source: NOT-READABLE (get_errors 将报告检测器不可用)")

func _start_socket_server() -> void:
	var port_str := OS.get_environment("TEST_DRIVER_PORT")
	if port_str.is_valid_int():
		_socket_port = port_str.to_int()
	else:
		_socket_port = SOCKET_PORT_DEFAULT
	_server = TCPServer.new()
	# 只绑 loopback：调试后门不暴露到局域网
	var err := _server.listen(_socket_port, "127.0.0.1")
	if err == OK:
		print("[TestDriver] Socket server listening on port %d" % _socket_port)
	else:
		print("[TestDriver] Failed to listen on port %d: error %d" % [_socket_port, err])
		_server = null

func _process(delta: float) -> void:
	if _busy:
		return
	# socket 通信优先
	_poll_socket()
	# 文件通信后备
	_timer += delta
	if _timer < POLL_INTERVAL:
		return
	_timer = 0.0
	_check_command()

func _poll_socket() -> void:
	if _server == null:
		return
	# 接受新连接
	if _client == null or _client.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		var new_peer := _server.take_connection()
		if new_peer != null and new_peer.get_status() == StreamPeerTCP.STATUS_CONNECTED:
			_client = new_peer
			_recv_buffer.clear()
	# 处理现有连接
	if _client and _client.get_status() == StreamPeerTCP.STATUS_CONNECTED:
		_client.poll()
		var available := _client.get_available_bytes()
		if available > 0:
			var data := _client.get_data(available)
			if data[0] == OK:
				_recv_buffer.append_array(data[1])
				_try_process_socket_command()

func _try_process_socket_command() -> void:
	while _recv_buffer.size() >= 4:
		var msg_len := _recv_buffer.decode_u32(0)
		if _recv_buffer.size() < 4 + msg_len:
			break
		var json_bytes := _recv_buffer.slice(4, 4 + msg_len)
		_recv_buffer = _recv_buffer.slice(4 + msg_len)
		var json_str := json_bytes.get_string_from_utf8()
		var cmd = JSON.parse_string(json_str)
		if cmd == null or typeof(cmd) != TYPE_DICTIONARY:
			_send_socket_response({"success": false, "error": "invalid json"})
			continue
		_busy = true
		await _execute_socket_batch(cmd)
		_busy = false

func _execute_socket_batch(cmd: Dictionary) -> void:
	var commands: Array = cmd.get("commands", [])
	var take_screenshot: bool = cmd.get("screenshot", false)
	var screenshot_each_step: bool = cmd.get("screenshot_each_step", false)
	var stop_on_error: bool = cmd.get("stop_on_error", false)
	var results: Array = []
	var errors: Array = []
	var step_screenshots: Array = []
	for i in commands.size():
		var c = commands[i]
		var action: String = c.get("cmd", "")
		var args: Dictionary = c.get("args", {})
		var delay: float = c.get("delay", 0.3)
		var result: Dictionary = await _execute_command(action, args)
		var entry := {
			"cmd": action,
			"success": result.get("success", false),
			"data": result.get("data"),
			"error": result.get("error")
		}
		if screenshot_each_step:
			var img := get_viewport().get_texture().get_image()
			var img_bytes := img.save_png_to_buffer()
			entry["screenshot"] = Marshalls.raw_to_base64(img_bytes)
		results.append(entry)
		if not result.get("success", false):
			errors.append({"cmd": action, "error": result.get("error")})
			if stop_on_error:
				break
		if delay > 0.0:
			await get_tree().create_timer(delay).timeout
	var game_errors := _collect_engine_errors()
	var response := {"success": errors.is_empty(), "results": results, "errors": errors, "game_errors": game_errors}
	if take_screenshot:
		var img := get_viewport().get_texture().get_image()
		var img_bytes := img.save_png_to_buffer()
		response["screenshot"] = Marshalls.raw_to_base64(img_bytes)
	_send_socket_response(response)

func _send_socket_response(response: Dictionary) -> void:
	if _client == null or _client.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		return
	var json_str := JSON.stringify(response)
	var json_bytes := json_str.to_utf8_buffer()
	var header := PackedByteArray()
	header.resize(4)
	header.encode_u32(0, json_bytes.size())
	_client.put_data(header)
	_client.put_data(json_bytes)

func _execute_command(action: String, args: Dictionary) -> Dictionary:
	match action:
		"ping":
			return {"success": true, "data": "pong"}
		"get_viewport_info":
			return _cmd_get_viewport_info()
		"get_state":
			return _cmd_get_state()
		"get_scene_info":
			return _cmd_get_scene_info()
		"click":
			return await _cmd_click(args)
		"hover_at":
			return await _cmd_hover_at(args)
		"click_at":
			return await _cmd_click_at(args)
		"release_at":
			return await _cmd_release_at(args)
		"select_dice":
			return await _cmd_select_dice(args)
		"unload_dice":
			return await _cmd_unload_dice(args)
		"select_enemy_dice":
			return await _cmd_select_enemy_dice(args)
		"play_card":
			return await _cmd_play_card(args)
		"play_to_target":
			return await _cmd_play_to_target(args)
		"end_turn":
			return await _cmd_end_turn()
		"inspect":
			return _cmd_inspect(args)
		"screenshot":
			return _cmd_screenshot(args)
		"wait":
			return await _cmd_wait(args)
		"get_scene":
			return _cmd_get_scene()
		"list_buttons":
			return _cmd_list_buttons()
		"press_key":
			return await _cmd_press_key(args)
		"click_and_capture":
			return await _cmd_click_and_capture(args)
		"dump_tree":
			return _cmd_dump_tree(args)
		"hand_info":
			return _cmd_hand_info()
		"wait_stable":
			return await _cmd_wait_stable(args)
		"get_errors":
			return _cmd_get_errors()
		"inject_error":
			return _cmd_inject_error(args)
		"get_actions":
			return _cmd_get_actions()
		"act":
			return await _cmd_act(args)
		"wait_until":
			return await _cmd_wait_until(args)
		_:
			return {"success": false, "error": "unknown cmd: %s" % action}

# === 语义动作（get_actions / act / wait_until）===

func _ensure_actions():
	if _player_actions == null:
		_player_actions = PlayerActions.new(self)
	return _player_actions

func _cmd_get_actions() -> Dictionary:
	var pa = _ensure_actions()
	return {"success": true, "data": {"state": pa.state(), "actions": pa.list_actions()}}

func _cmd_act(args: Dictionary) -> Dictionary:
	var pa = _ensure_actions()
	var timeout: float = float(args.get("timeout", 8.0))
	# 批量形态：{"actions": [{"id": "...", "params": {}}, ...]}
	if args.get("actions") is Array:
		var batch_results: Array = []
		var all_ok := true
		var continue_on_error: bool = bool(args.get("continue_on_error", false))
		for item in args.actions:
			var one: Dictionary = item if item is Dictionary else {}
			var id := str(one.get("id", ""))
			var params: Dictionary = one.get("params", {}) if one.get("params") is Dictionary else {}
			var result: Dictionary = pa.perform(id, params)
			if result.get("ok", false):
				var settled := await _wait_state_stable(timeout, _transitional_for(id))
				if not settled:
					result = {"ok": false, "code": "timeout"}
			batch_results.append({
				"id": id,
				"ok": result.get("ok", false),
				"code": result.get("code", ""),
				"state": pa.state(),
			})
			if not result.get("ok", false):
				all_ok = false
				if not continue_on_error:
					break
		return {"success": all_ok, "data": {"results": batch_results, "state": pa.state()}}
	var id: String = str(args.get("id", ""))
	var params: Dictionary = args.get("params", {}) if args.get("params") is Dictionary else {}
	var result: Dictionary = pa.perform(id, params)
	if result.get("ok", false):
		var settled := await _wait_state_stable(timeout, _transitional_for(id))
		if not settled:
			return {"success": false, "data": {"ok": false, "code": "timeout", "state": pa.state()}}
	return {
		"success": result.get("ok", false),
		"data": {"ok": result.get("ok", false), "code": result.get("code", ""), "state": pa.state()},
	}

## 推进回合后要等过"结算中"的过渡态，才算真正稳定
func _transitional_for(id: String) -> Array:
	if id == "battle:end_turn":
		return ["RESOLVING", "TURN_END", "ENEMY_SELECT"]
	return []

## 等场景/战斗/回合连续稳定；返回 false 表示超时
func _wait_state_stable(timeout: float, avoid_battles: Array = []) -> bool:
	var pa = _ensure_actions()
	var deadline := Time.get_ticks_msec() + int(maxf(timeout, 0.1) * 1000.0)
	var last_key := ""
	var stable := 0
	while Time.get_ticks_msec() < deadline:
		var st: Dictionary = pa.state()
		var battle := str(st.get("battle", ""))
		if avoid_battles.has(battle):
			last_key = ""
			stable = 0
		else:
			var key := "%s|%s|%s" % [st.get("scene", ""), battle, st.get("turn", 0)]
			if key == last_key:
				stable += 1
				if stable >= 3:
					return true
			else:
				stable = 0
				last_key = key
		await get_tree().process_frame
	return false

func _cmd_wait_until(args: Dictionary) -> Dictionary:
	var pa = _ensure_actions()
	var cond: String = str(args.get("cond", ""))
	var timeout: float = float(args.get("timeout", 8.0))
	var start := Time.get_ticks_msec()
	var deadline := start + int(maxf(timeout, 0.1) * 1000.0)
	while true:
		if pa.match_condition(cond):
			return {
				"success": true,
				"data": {"matched": true, "waited": float(Time.get_ticks_msec() - start) / 1000.0, "state": pa.state()},
			}
		if Time.get_ticks_msec() >= deadline:
			return {
				"success": false,
				"error": "timeout",
				"data": {"matched": false, "waited": float(Time.get_ticks_msec() - start) / 1000.0, "state": pa.state()},
			}
		await get_tree().process_frame
	return {"success": false, "error": "unreachable"}

func _check_command() -> void:
	if not FileAccess.file_exists(CMD_FILE):
		return
	var fa := FileAccess.open(CMD_FILE, FileAccess.READ)
	if fa == null:
		return
	var content := fa.get_as_text()
	fa.close()
	var cmd = JSON.parse_string(content)
	if cmd == null or typeof(cmd) != TYPE_DICTIONARY:
		return
	DirAccess.remove_absolute(ProjectSettings.globalize_path(CMD_FILE))
	_busy = true
	await _execute(cmd)
	_busy = false

func _execute(cmd: Dictionary) -> void:
	var action: String = cmd.get("cmd", "")
	var args: Dictionary = cmd.get("args", {})
	var delay: float = cmd.get("delay", 0.5)
	var result := await _execute_command(action, args)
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
	var s := get_tree().current_scene
	if s and is_instance_valid(s):
		return s
	# fallback 1: GameManager.current_scene
	if GameManager and GameManager.get("current_scene") and is_instance_valid(GameManager.current_scene):
		return GameManager.current_scene
	# fallback 2: 遍历root子节点找非autoload的Control/Node2D场景
	var autoload_names := {"GameManager":true, "GameData":true, "SaveManager":true, "CardPoolManager":true, "UIStyle":true, "TransitionManager":true, "SettingsManager":true, "TestDriver":true, "MCPRuntimeProbe":true}
	for c in get_tree().root.get_children():
		if is_instance_valid(c) and not autoload_names.has(c.name) and (c is Control or c is Node2D):
			return c
	return null

## 查找战斗场景：遍历root子节点找有battle_controller的节点
func _find_battle_scene() -> Node:
	var ts := get_tree().current_scene
	if ts and is_instance_valid(ts) and ts.get("battle_controller") != null:
		return ts
	if GameManager and GameManager.current_scene and is_instance_valid(GameManager.current_scene) and GameManager.current_scene.get("battle_controller") != null:
		return GameManager.current_scene
	for c in get_tree().root.get_children():
		if is_instance_valid(c) and c.get("battle_controller") != null:
			return c

	return null

func _cmd_get_scene() -> Dictionary:
	var s := _get_current_scene()
	return {"success": true, "data": {"scene": s.name if s else "null"}}

## 获取当前场景详细信息：name、class、children列表、按钮列表、是否在战斗
func _cmd_get_scene_info() -> Dictionary:
	var s := _get_current_scene()
	if s == null:
		return {"success": true, "data": {"scene": "null", "in_battle": false}}
	var data := {
		"scene": s.name,
		"scene_class": s.get_class(),
		"in_battle": _find_battle_scene() != null,
	}
	if "scene_file_path" in s:
		data["scene_file"] = s.scene_file_path
	var child_names: Array = []
	for c in s.get_children():
		child_names.append(c.name)
	data["children"] = child_names
	var buttons := []
	_collect_buttons(s, buttons)
	data["buttons"] = buttons
	return {"success": true, "data": data}

func _cmd_list_buttons() -> Dictionary:
	var s := _get_current_scene()
	if s == null:
		s = get_tree().root
	if s == null:
		return {"success": false, "error": "no scene"}
	var buttons := []
	_collect_buttons(s, buttons)
	return {"success": true, "data": buttons}

func _collect_buttons(node: Node, out: Array) -> void:
	if node is Button:
		var b := node as Button
		out.append({
			"text": b.text,
			"path": str(b.get_path()),
			"disabled": b.disabled,
			"visible": b.is_visible_in_tree(),
		})
	if node is AcceptDialog:
		var d := node as AcceptDialog
		var entry := {
			"text": d.ok_button_text,
			"path": str(d.get_path()),
			"type": "dialog",
			"visible": d.visible,
		}
		var cancel_btn: Button = d.get_cancel_button()
		if cancel_btn:
			entry["cancel_text"] = cancel_btn.text
		out.append(entry)
	for c in node.get_children():
		_collect_buttons(c, out)

func _cmd_get_state() -> Dictionary:
	var s := _get_current_scene()
	var data := {"scene": s.name if s else "null"}
	if s:
		data["scene_class"] = s.get_class()
		if "scene_file_path" in s:
			data["scene_file"] = s.scene_file_path
		var child_names: Array = []
		for c in s.get_children():
			child_names.append(c.name)
		data["scene_children"] = child_names
	var bs := _find_battle_scene()
	if bs:
		var bc = bs.get("battle_controller")
		if bc:
			var cs = bc.card_system
			var pm = bc.player_manager
			data["hand"] = []
			if cs:
				var hand = cs.get_hand()
				if hand:
					for c in hand:
						var card_info := {"name": c.name, "cost": c.cost, "type": c.type, "target_type": c.target_type, "description": c.description}
						card_info["effects"] = _make_json_safe(c.effects)
						data["hand"].append(card_info)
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
				var dice_nodes = uc.get("_dice_nodes")
				var dice_cards = uc.get("_dice_cards")
				data["dice"] = []
				var slot_count: int = 0
				if dice_cards:
					slot_count = dice_cards.size()
				if dice_nodes and dice_nodes.size() > slot_count:
					slot_count = dice_nodes.size()
				for i in slot_count:
					var slot := {"slot": i, "name": null, "value": null}
					if dice_cards and i < dice_cards.size() and dice_cards[i]:
						slot["name"] = dice_cards[i].name
					if dice_nodes and i < dice_nodes.size() and dice_nodes[i] and is_instance_valid(dice_nodes[i]):
						slot["value"] = dice_nodes[i].get("dice_value")
					data["dice"].append(slot)
				data["active_dice"] = uc.get("_active_dice_index")
				var hc = uc.get("hand_container")
				if hc and is_instance_valid(hc):
					data["hand_visible"] = hc.visible
			data["awaiting_dice_target"] = uc.get("_awaiting_dice_target")

			var dt = uc.get("_dice_targets")
			if dt:
				data["dice_targets"] = []
				for t in dt:
					if t:
						data["dice_targets"].append({"is_player": t.get("is_player"), "enemy_index": t.get("enemy_index"), "slot_index": t.get("slot_index")})
					else:
						data["dice_targets"].append(null)
			var bars = uc.get("_enemy_dice_bars")
			if bars:
				data["enemy_dice"] = []
				var enemy_keys: Array = bars.keys()
				enemy_keys.sort()
				for ei in enemy_keys:
					var bar_data = bars[ei]
					var enemy_slots: Array = []
					var enemy_nodes = bar_data.get("nodes")
					if enemy_nodes:
						for si in enemy_nodes.size():
							var n = enemy_nodes[si]
							var v = null
							if n and is_instance_valid(n):
								v = n.get("dice_value")
							enemy_slots.append({"slot": si, "value": v})
					data["enemy_dice"].append({"enemy_index": ei, "slots": enemy_slots})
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
	# 先从 current_scene 搜索
	var btn: Button = null
	if s:
		btn = _find_button_by_text(s, target)
	# 找不到则从 root 搜索（current_scene 可能不是按钮祖先或为null）
	if btn == null:
		btn = _find_button_by_text(get_tree().root, target)
	if btn:
		# 玩家只能点看得见的按钮：隐藏节点（如已关闭但仍留在树里的弹窗按钮）不响应
		if not btn.is_visible_in_tree():
			return {"success": false, "error": "button hidden (not clickable): %s" % target}
		btn.emit_signal("pressed")
		return {"success": true, "data": "clicked: %s" % target}
	# 找 ConfirmationDialog/AcceptDialog，按 ok_button_text 匹配
	var dialog := _find_dialog_by_ok_text(s if s else get_tree().root, target)
	if dialog == null:
		dialog = _find_dialog_by_ok_text(get_tree().root, target)
	if dialog:
		if not dialog.visible:
			return {"success": false, "error": "dialog hidden (not clickable): %s" % target}
		dialog.emit_signal("confirmed")
		return {"success": true, "data": "confirmed dialog: %s" % target}
	# 对话框的取消键是内部 Button（get_children() 默认不含内部子节点），按文字找并真正按下它：
	# 这样 AcceptDialog 自己的 _cancel_pressed 会 hide() + emit canceled，与玩家点取消一致。
	var cancel_dialog := _find_dialog_by_cancel_text(s if s else get_tree().root, target)
	if cancel_dialog == null:
		cancel_dialog = _find_dialog_by_cancel_text(get_tree().root, target)
	if cancel_dialog:
		if not (cancel_dialog as AcceptDialog).visible:
			return {"success": false, "error": "dialog hidden (not clickable): %s" % target}
		var cancel_btn: Button = (cancel_dialog as AcceptDialog).get_cancel_button()
		cancel_btn.emit_signal("pressed")
		return {"success": true, "data": "canceled dialog: %s" % target}
	return {"success": false, "error": "button not found: %s" % target}

func _find_dialog_by_cancel_text(root: Node, text: String) -> AcceptDialog:
	if root is AcceptDialog:
		var d := root as AcceptDialog
		var cb: Button = d.get_cancel_button()
		if cb and cb.text == text:
			return d
	for c in root.get_children():
		var r := _find_dialog_by_cancel_text(c, text)
		if r:
			return r
	return null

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
	var s := _find_battle_scene()
	if s == null:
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

## 把鼠标移到视口坐标 (x, y)，按钮全放开。
## 走真实输入管线（不是直接 emit gui_input），所以 GUI 的 mouse_entered / hover 会真的触发。
func _cmd_hover_at(args: Dictionary) -> Dictionary:
	var pos := Vector2(float(args.get("x", 0)), float(args.get("y", 0)))
	_push_mouse_motion(pos)
	await get_tree().process_frame
	await get_tree().process_frame
	return {"success": true, "data": {"x": pos.x, "y": pos.y}}


## 在视口坐标 (x, y) 左键点一下：先 motion 再按下 + 抬起，同样走真实输入管线。
## args.hold = true 时只按下不抬起（用来造拖拽：按住 -> 再用 hover_at 移动 -> 截图）。
func _cmd_click_at(args: Dictionary) -> Dictionary:
	var pos := Vector2(float(args.get("x", 0)), float(args.get("y", 0)))
	var hold: bool = args.get("hold", false)
	_push_mouse_motion(pos)
	await get_tree().process_frame
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = pos
	down.global_position = pos
	Input.parse_input_event(down)
	await get_tree().process_frame
	if not hold:
		var up := InputEventMouseButton.new()
		up.button_index = MOUSE_BUTTON_LEFT
		up.pressed = false
		up.position = pos
		up.global_position = pos
		Input.parse_input_event(up)
		await get_tree().process_frame
	return {"success": true, "data": {"x": pos.x, "y": pos.y, "hold": hold}}


## 松开左键（配合 click_at hold=true 用：按住 -> 移动 -> 松手）
func _cmd_release_at(args: Dictionary) -> Dictionary:
	var pos := Vector2(float(args.get("x", 0)), float(args.get("y", 0)))
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = pos
	up.global_position = pos
	Input.parse_input_event(up)
	await get_tree().process_frame
	return {"success": true, "data": {"x": pos.x, "y": pos.y}}


## 合成一条鼠标移动事件，注入当前视口；按键状态取 Input 的真实状态（拖拽需要 button_mask）
func _push_mouse_motion(pos: Vector2) -> void:
	# 先把窗口提到前台再 warp：某些平台未聚焦时 warp / 注入都不会更新全局鼠标位置
	DisplayServer.window_move_to_foreground()
	Input.warp_mouse(pos)
	var ev := InputEventMouseMotion.new()
	ev.position = pos
	ev.global_position = pos
	ev.relative = Vector2.ZERO
	ev.button_mask = 0
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		ev.button_mask |= MOUSE_BUTTON_MASK_LEFT
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		ev.button_mask |= MOUSE_BUTTON_MASK_RIGHT
	Input.parse_input_event(ev)


## 右键点击骰子取消装载
func _cmd_unload_dice(args: Dictionary) -> Dictionary:
	var index: int = args.get("index", 0)
	var s := _find_battle_scene()
	if s == null:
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
		ev.button_index = MOUSE_BUTTON_RIGHT
		dice.emit_signal("gui_input", ev)
		return {"success": true, "data": "unloaded dice %d" % index}
	return {"success": false, "error": "dice node is null"}

func _cmd_select_enemy_dice(args: Dictionary) -> Dictionary:
	var enemy_index: int = args.get("enemy_index", 0)
	var slot_index: int = args.get("slot_index", 0)
	var s := _find_battle_scene()
	if s == null:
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
	var s := _find_battle_scene()
	if s == null:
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

## 一步出牌到敌方骰子：模拟玩家拖拽卡牌到敌方骰子
## 需要先选骰子（dice命令）。流程：设置拖拽→调用_on_card_drag_ended→装载卡牌+选目标
func _cmd_play_to_target(args: Dictionary) -> Dictionary:
	var card_name: String = args.get("card_name", "")
	var enemy_index: int = args.get("enemy_index", 0)
	var enemy_slot_index: int = args.get("enemy_slot_index", 0)
	var s := _find_battle_scene()
	if s == null:
		return {"success": false, "error": "not in battle"}
	var bc = s.get("battle_controller")
	if bc == null or bc.ui_controller == null:
		return {"success": false, "error": "no ui_controller"}
	var uc = bc.ui_controller
	# 检查是否在PLAYER_SELECT
	if not bc.state_machine.is_player_select():
		return {"success": false, "error": "not in PLAYER_SELECT state"}
	# 检查是否已选骰子
	if not uc.has_method("has_active_dice") or not uc.has_active_dice():
		return {"success": false, "error": "no active dice, select dice first"}
	# 找到卡牌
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
	# 找到敌方骰子位置
	var bars = uc.get("_enemy_dice_bars")
	if bars == null or not bars.has(enemy_index):
		return {"success": false, "error": "enemy_index %d not found" % enemy_index}
	var bar_data = bars[enemy_index]
	var nodes = bar_data.get("nodes")
	if nodes == null or enemy_slot_index >= nodes.size():
		return {"success": false, "error": "enemy_slot_index %d out of range" % enemy_slot_index}
	var enemy_dice_node = nodes[enemy_slot_index]
	if enemy_dice_node == null or not is_instance_valid(enemy_dice_node):
		return {"success": false, "error": "enemy dice node is null"}
	var target_pos = enemy_dice_node.global_position + enemy_dice_node.size * 0.5
	# 设置拖拽状态（模拟玩家拖拽卡牌）
	uc.set("is_dragging", true)
	uc.set("dragging_card", card_data)
	uc.set("drag_card_node", card_node)
	# 调用_on_card_drag_ended，模拟在敌方骰子位置释放
	uc.call("_on_card_drag_ended", card_data, target_pos)
	return {"success": true, "data": "played %s to enemy %d dice %d" % [card_name, enemy_index, enemy_slot_index]}

func _cmd_end_turn() -> Dictionary:
	var s := _find_battle_scene()
	if s == null:
		return {"success": false, "error": "not in battle"}
	var bc = s.get("battle_controller")
	if bc == null or bc.ui_controller == null:
		return {"success": false, "error": "no ui_controller"}
	# 阶段推进键的文字随状态变化（回合准备 / 回合开始），先按节点名找，再按常见文字兜底
	var btn: Button = s.get_node_or_null("EndTurnButton") as Button
	if btn == null:
		for label in ["结束回合", "回合准备", "回合开始"]:
			btn = _find_button_by_text(s, label)
			if btn:
				break
	if btn:
		if not btn.is_visible_in_tree():
			return {"success": false, "error": "end turn button hidden (not clickable)"}
		btn.emit_signal("pressed")
		return {"success": true, "data": "end turn (button: %s)" % btn.text}
	return {"success": false, "error": "end turn button not found"}

func _cmd_inspect(args: Dictionary) -> Dictionary:
	var node_path: String = args.get("node_path", "")
	var props: Array = args.get("props", [])
	var s := _get_current_scene()
	if s == null:
		s = get_tree().root
	if s == null:
		return {"success": false, "error": "no scene"}
	# 支持 root/... 路径从根节点开始
	if node_path.begins_with("root"):
		s = get_tree().root
		node_path = node_path.substr(4)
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

func _cmd_dump_tree(args: Dictionary) -> Dictionary:
	var node_path: String = args.get("node_path", "")
	var max_depth: int = args.get("max_depth", 3)
	var s := _get_current_scene()
	if s == null:
		s = get_tree().root
	if s == null:
		return {"success": false, "error": "no scene"}
	# 支持 root/... 路径从根节点开始
	if node_path.begins_with("root"):
		s = get_tree().root
		node_path = node_path.substr(4)
	var node = _resolve_path(s, node_path) if not node_path.is_empty() else s
	if node == null or not (node is Node):
		return {"success": false, "error": "node not found: %s" % node_path}
	var lines: PackedStringArray = []
	_dump_node_recursive(node, 0, max_depth, lines)
	return {"success": true, "data": "\n".join(lines)}

func _cmd_hand_info() -> Dictionary:
	var s := _find_battle_scene()
	if s == null:
		return {"success": false, "error": "not in battle"}
	var bc = s.get("battle_controller")
	if bc == null or bc.ui_controller == null:
		return {"success": false, "error": "no ui_controller"}
	var uc = bc.ui_controller
	var hand_cards = uc.get("current_hand_cards")
	var dice_nodes = uc.get("_dice_card_nodes")
	var dice_cards = uc.get("_dice_cards")
	var info := {}
	info["hand_size"] = bc.card_system.get_hand().size()
	info["hand_names"] = []
	for c in bc.card_system.get_hand():
		info["hand_names"].append(c.name)
	info["current_hand_cards_size"] = hand_cards.size() if hand_cards else 0
	info["current_hand_cards_names"] = []
	if hand_cards:
		for c in hand_cards.keys():
			info["current_hand_cards_names"].append(c.name)
	info["dice_card_nodes"] = []
	if dice_nodes:
		for i in dice_nodes.size():
			var n = dice_nodes[i]
			if n and is_instance_valid(n):
				info["dice_card_nodes"].append({"index": i, "name": n.get("card_data").name if n.get("card_data") else "?", "parent": n.get_parent().name if n.get_parent() else "?"})
			else:
				info["dice_card_nodes"].append({"index": i, "name": null})
	info["dice_cards"] = []
	if dice_cards:
		for i in dice_cards.size():
			var c = dice_cards[i]
			info["dice_cards"].append({"index": i, "name": c.name if c else null})
	var hand_container = uc.get("hand_container")
	if hand_container:
		var card_count := 0
		for child in hand_container.get_children():
			if child is Control and child.get("card_data") != null:
				card_count += 1
		info["hand_container_card_nodes"] = card_count
	return {"success": true, "data": info}

func _dump_node_recursive(node: Node, depth: int, max_depth: int, lines: PackedStringArray) -> void:
	var indent = "  ".repeat(depth)
	var info = node.name
	if node is BaseButton:
		var b := node as BaseButton
		var t = b.text if "text" in b else ""
		info += " text=\"%s\"" % t
	if node is Control:
		var c := node as Control
		info += " [Control size=%s pos=%s gpos=%s visible=%s]" % [c.size, c.position, c.global_position, c.visible]
	elif node is Node2D:
		var n := node as Node2D
		info += " [Node2D pos=%s gpos=%s visible=%s]" % [n.position, n.global_position, n.visible]
	else:
		info += " [%s]" % node.get_class()
	lines.append(indent + info)
	if depth >= max_depth:
		if node.get_child_count() > 0:
			lines.append(indent + "  ... (%d children)" % node.get_child_count())
		return
	for child in node.get_children():
		_dump_node_recursive(child, depth + 1, max_depth, lines)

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
				var card_scale := HandLayoutPresets.CARD_SCALE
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
	if not btn.is_visible_in_tree():
		return {"success": false, "error": "button hidden (not clickable): %s" % text}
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
## 等待场景稳定：连续N帧场景有效且不变则认为稳定
func _cmd_wait_stable(args: Dictionary) -> Dictionary:
	var max_wait: float = args.get("max_wait", 5.0)
	var need_frames: int = int(args.get("stable_frames", 3))
	var elapsed: float = 0.0
	var stable_frames: int = 0
	var last_scene_name: String = ""
	while elapsed < max_wait:
		var s = _get_current_scene()
		if s != null and is_instance_valid(s):
			var cur_name: String = s.name
			if cur_name == last_scene_name:
				stable_frames += 1
				if stable_frames >= need_frames:
					return {"success": true, "data": "stable after %.1fs" % elapsed}
			else:
				stable_frames = 0
				last_scene_name = cur_name
		else:
			stable_frames = 0
			last_scene_name = ""
		await get_tree().process_frame
		elapsed += get_process_delta_time()
	return {"success": false, "error": "timeout waiting for stable (%.1fs)" % elapsed}

## 返回自上次调用以来的引擎运行时错误（读引擎日志文件的新增部分）
## 检测器坏掉时明确返回 detector_broken，不能返回"空数组=无错误"
func _cmd_get_errors() -> Dictionary:
	if not _log_tail.is_readable():
		return {
			"success": false,
			"error": "detector_broken: 引擎日志不可读（get_errors 没有输入来源）",
			"data": [],
			"detector_broken": true,
		}
	var errors := _log_tail.read_new_errors()
	return {"success": true, "data": errors, "detector_broken": false}

## 判断日志行是否为引擎运行时错误（规则集中在 log_tail.gd，避免两处漂移）
func _is_engine_error(line: String) -> bool:
	return LogTail.is_engine_error(line)

## 从日志文件收集引擎错误（批量响应用；独立偏移，不影响 get_errors）
func _collect_engine_errors() -> Array:
	var collected: Array = []
	collected.append_array(_batch_log_tail.read_new_errors())
	return collected

## 注入一条可控引擎错误（AC7 自检：证明检测器本身在工作）
## push_error → ERROR: [HARNESS_PROBE] ...；对 null 实例调方法 → SCRIPT ERROR: Invalid call ...
## 这里**不读**日志（不消费偏移），注入的 2 条留给调用方用 get_errors 读
func _cmd_inject_error(_args: Dictionary) -> Dictionary:
	push_error("[HARNESS_PROBE] injected by inject_error")
	_inject_null_call_error()
	return {
		"success": true,
		"data": {"injected": 2, "log_readable": _log_tail.is_readable(), "log_path": _log_tail.path},
	}

## 故意制造真引擎运行期错误（对 null 实例调用方法）
## 放在独立函数里：运行期错误只中断这一层，调用方继续
func _inject_null_call_error() -> void:
	var probe = null
	probe.call("harness_probe_method")