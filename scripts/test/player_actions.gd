## 玩家语义动作层（harness-only）—— 由 TestDriver 在 --harness 模式下实例化。
## 职责：
##   list_actions()            当前场景可做的语义动作（id/kind/label/enabled/params/needs）
##   perform(id, params)       执行动作；返回 {ok, code}
##   state()                   {scene, battle, turn}（wait_until / act 返回用）
##   match_condition(cond)     wait_until 的条件求值
##
## 战斗动作只做 ID 映射，状态和拒绝原因来自战斗层。
extends RefCounted

const DeckManager := preload("res://scripts/deck_manager.gd")

var _driver: Node = null
var _hooked_bc = null
var _turn: int = 0

func _init(driver: Node) -> void:
	_driver = driver

# ============================================================================
# 状态
# ============================================================================

func state() -> Dictionary:
	var scene = _current_scene()
	var out := {"scene": "", "battle": "", "turn": _turn}
	if scene == null or not is_instance_valid(scene):
		return out
	out["scene"] = _scene_key(scene)
	var bc = _battle(scene)
	if bc != null and bc.get("state_machine") != null:
		_ensure_battle_hook(bc)
		out["battle"] = bc.state_machine.get_state_name(bc.state_machine.current_state)
		out["choosing"] = bc.effect_resolver.selection.is_active()
		out["turn"] = _turn
	return out

func _current_scene():
	var tree = _driver.get_tree() if _driver != null else null
	if tree == null:
		return null
	var s = tree.current_scene
	if s != null and is_instance_valid(s):
		return s
	# 过渡/切场景期间 current_scene 可能为 null：与 TestDriver._get_current_scene 同款兜底
	if GameManager and GameManager.get("current_scene") and is_instance_valid(GameManager.current_scene):
		return GameManager.current_scene
	var autoload_names := {"GameManager": true, "GameData": true, "SaveManager": true, "CardPoolManager": true,
		"UIStyle": true, "TransitionManager": true, "SettingsManager": true, "TestDriver": true, "MCPRuntimeProbe": true}
	for c in tree.root.get_children():
		if is_instance_valid(c) and not autoload_names.has(c.name) and (c is Control or c is Node2D):
			return c
	return null

## 场景语义名：优先用场景文件 stem（start / MapScreen / BattleScene / RewardScreen）
func _scene_key(scene: Node) -> String:
	if "scene_file_path" in scene:
		var path := str(scene.scene_file_path)
		if not path.is_empty():
			return path.get_file().get_basename()
	return str(scene.name)

## 战斗控制器：当前场景自己有，或从子节点里找
func _battle(scene: Node):
	if scene == null or not is_instance_valid(scene):
		return null
	var direct = scene.get("battle_controller")
	if direct != null:
		return direct
	return _find_battle_recursive(scene)

func _find_battle_recursive(node: Node):
	if node == null:
		return null
	for child in node.get_children():
		if child.get("battle_controller") != null:
			return child.battle_controller
		var found = _find_battle_recursive(child)
		if found != null:
			return found
	return null

func _ensure_battle_hook(bc) -> void:
	if _hooked_bc == bc:
		return
	# 换战斗：断开旧信号，回合计数重置
	if _hooked_bc != null and is_instance_valid(_hooked_bc):
		var old_sm = _hooked_bc.get("state_machine")
		if old_sm != null and old_sm.state_enter.is_connected(_on_state_enter):
			old_sm.state_enter.disconnect(_on_state_enter)
	_hooked_bc = bc
	_turn = 0
	var sm = bc.get("state_machine")
	if sm != null:
		if not sm.state_enter.is_connected(_on_state_enter):
			sm.state_enter.connect(_on_state_enter)
		# 首次挂载时如果已经在 PLAYER_SELECT，至少算第 1 回合
		if sm.is_player_select():
			_turn = 1

func _on_state_enter(battle_state: int) -> void:
	if battle_state == StateMachine.BattleState.PLAYER_SELECT:
		_turn += 1

# ============================================================================
# 动作列表
# ============================================================================

func list_actions() -> Array:
	var scene = _current_scene()
	if scene == null or not is_instance_valid(scene):
		return []
	match _scene_key(scene):
		"start":
			return _menu_actions(scene)
		"MapScreen":
			return _map_actions(scene)
		"PreBattleCardSelect":
			return _prebattle_actions(scene)
		"BattleScene":
			return _battle_actions(scene)
		"RewardScreen":
			return _reward_actions(scene)
		_:
			# 测试场景（如一致性对比）不是标准场景名：只要挂得到战斗控制器就按战斗处理
			if _battle(scene) != null:
				return _battle_actions(scene)
			return []

func _action(id: String, kind: String, label: String, enabled: bool, params: Dictionary = {}, needs: Array = []) -> Dictionary:
	return {"id": id, "kind": kind, "label": label, "enabled": enabled, "params": params, "needs": needs}

func _menu_actions(scene: Node) -> Array:
	var actions: Array = []
	var start_visible := true
	var start_btn = scene.get_node_or_null("MenuCenter/MenuBox/Button_start")
	if start_btn != null:
		start_visible = start_btn.is_visible_in_tree() and not start_btn.disabled
	actions.append(_action("menu:start", "flow", "开始游戏", start_visible, {}, []))
	var has_save: bool = SaveManager != null and SaveManager.has_save()
	actions.append(_action("menu:continue", "flow", "继续游戏", has_save, {}, []))
	var dialog = _visible_dialog(scene)
	if dialog != null:
		actions.append(_action("menu:confirm", "flow", str(dialog.ok_button_text), dialog.visible, {}, []))
	return actions

func _map_actions(scene: Node) -> Array:
	var actions: Array = []
	var mc = scene.get("map_controller")
	if mc == null:
		return actions
	var animating := bool(scene.get("is_animating")) if scene.get("is_animating") != null else false
	# 可走的楼层节点：有 id 且不是当前层
	for cell in mc.get_location_grid():
		if not (cell is Dictionary):
			continue
		var loc_id := str(cell.get("id", ""))
		if loc_id.is_empty() or bool(cell.get("is_current", false)):
			continue
		actions.append(_action("map:node:" + loc_id, "map",
			str(cell.get("name", loc_id)), not animating,
			{"location_id": loc_id}, []))
	# 交互物（先选中，才会出现动作按钮）
	for it in mc.get_interactables():
		if not (it is Dictionary):
			continue
		var iid := str(it.get("id", ""))
		if iid.is_empty():
			continue
		var label := str(it.get("name", iid))
		var st := str(it.get("state", "default"))
		if st != "default":
			label += " (%s)" % st
		actions.append(_action("map:node:interactable:" + iid, "map", label, true,
			{"interactable_id": iid}, []))
	# 已选中交互物的动作（如 战斗/打开/休息）
	var selected_id := str(mc.get("selected_interactable_id"))
	if not selected_id.is_empty():
		var selected: Dictionary = mc.get_selected_interactable()
		if not selected.is_empty():
			for action_name in selected.get("interactions", []):
				actions.append(_action("map:node:action:%s:%s" % [selected_id, str(action_name)],
					"map", str(action_name), true,
					{"interactable_id": selected_id, "action": str(action_name)}, []))
	return actions

func _prebattle_actions(_scene: Node) -> Array:
	var check := DeckManager.validate_battle_deck(GameData.get_deck())
	return [_action("battle:deploy", "flow", "出战", check.valid, {"error": check.error}, [])]

func _reward_actions(scene: Node) -> Array:
	return [_action("reward:back", "flow", "返回地图", true, {}, [])]

func _battle_actions(scene: Node) -> Array:
	var actions: Array = []
	var bc = _battle(scene)
	if bc == null or bc.state_machine == null:
		return actions
	var sm = bc.state_machine
	var plan = bc.turn_plan
	var choice = bc.effect_resolver.selection
	if choice.is_active():
		var options := []
		for card in choice.options():
			options.append({"instance_id": str(card.get_instance_id()), "name": card.name})
		return [
			_action("choice:confirm", "choice", choice.prompt, true,
				{"options": options, "min": choice.minimum, "max": choice.maximum}, ["instance_ids"]),
			_action("choice:skip", "choice", "跳过", true),
		]
	# 调试动作（只在 harness 里出现）：把存活敌人直接打到 0，用来跑通"战斗胜利 → 地图结算窗"的真实流程。
	# 和正常出牌无关，正常游玩不会出现。
	if sm.is_battle_active():
		actions.append(_action("debug:kill_enemies", "debug", "调试：秒杀敌人", true, {}, []))
	if sm.is_turn_prepare():
		actions.append(_action("battle:end_turn", "flow", "回合准备", true, {}, []))
		return actions
	if not plan.can_act():
		return actions
	# 调试：把玩家骰速度提到比敌方最高速度还高，用来验证对拼/拦截连线（正常游玩不会出现）
	actions.append(_action("debug:boost_speeds", "debug", "调试：玩家骰速度高于敌人", true, {}, []))
	# 骰子 / 卸骰
	var waiting: bool = plan.awaiting_slot >= 0
	for i in plan.player_speeds.size():
		var value := BattleRules.speed_text(plan.player_speeds[i])
		var loaded: CardData = plan.card_at(i)
		var label := "骰子 %d (%s)" % [i, value]
		if loaded != null:
			label += " [%s]" % str(loaded.name)
		actions.append(_action("dice:%d" % i, "dice", label, not waiting,
			{"slot": i, "value": value, "card": str(loaded.name) if loaded != null else null}, []))
		if loaded != null:
			actions.append(_action("unload:%d" % i, "dice", "卸下 %d: %s" % [i, str(loaded.name)], true,
				{"slot": i}, []))
	# 手牌（instance_id 唯一，不用名字/下标）
	for card in bc.card_system.get_hand():
		var card_id := "play:%s" % str(card.get_instance_id())
		var status: Dictionary = plan.play_status(card)
		var needs: Array = ["dice"] if status.code == "needs_dice" else []
		actions.append(_action(card_id, "card", str(card.name), status.ok, {
			"instance_id": str(card.get_instance_id()),
			"name": str(card.name),
			"cost": int(card.cost),
			"type": str(card.type),
			"target_type": str(card.target_type),
			"no_dice": card.is_no_dice(),
		}, needs))
	# 等目标时给出敌骰目标动作
	if waiting:
		for ei in plan.enemy_speeds:
			for si in plan.enemy_speeds[ei].size():
				if plan.target_enemy(ei, si) != null:
					actions.append(_action("target:%d:%d" % [ei, si], "target",
						"目标 敌%d 骰%d" % [ei, si], true,
						{"enemy_index": ei, "slot_index": si}, []))
	# 推进回合
	var confirm: Dictionary = plan.confirmation_status()
	actions.append(_action("battle:end_turn", "flow", "回合开始", confirm.ok, {},
		["target"] if confirm.code == "needs_target" else []))
	return actions

# ============================================================================
# 执行
# ============================================================================

func perform(id: String, params: Dictionary = {}) -> Dictionary:
	var scene = _current_scene()
	if scene == null or not is_instance_valid(scene):
		return _result(false, "wrong_state")
	if id.get_slice(":", 0) in ["dice", "unload", "play", "target", "choice"] or id == "battle:end_turn":
		return _perform_battle(_battle(scene), id, params)
	var action: Dictionary = _find_action(scene, id)
	if action.is_empty():
		return _result(false, "not_found")
	match str(action.get("kind", "")):
		"flow":
			return _perform_flow(scene, id)
		"map":
			return _perform_map(scene, action)
		"debug":
			if id == "debug:boost_speeds":
				return _debug_boost_speeds(scene)
			return _debug_kill_enemies(scene)
		_:
			return _result(false, "not_found")

func _perform_battle(bc, id: String, params: Dictionary) -> Dictionary:
	if bc == null:
		return _result(false, "wrong_state")
	if id == "battle:end_turn":
		return _wrap(bc.request_end_turn())
	if id == "choice:skip":
		return _wrap(bc.effect_resolver.selection.submit([]))
	if id == "choice:confirm":
		var choice = bc.effect_resolver.selection
		if not choice.is_active():
			return _result(false, "wrong_state")
		var ids = params.get("instance_ids")
		if not ids is Array or ids.is_empty():
			return _result(false, "disabled")
		var selected := []
		var options: Array = choice.options()
		for instance_id in ids:
			selected.append(_find_card(options, str(instance_id)))
		return _wrap(choice.submit(selected))
	var parts := id.split(":")
	if parts.size() == 2 and parts[0] == "play":
		var card = _find_card(bc.card_system.get_hand(), parts[1])
		return _wrap(bc.request_play_card(card, int(params.get("dice_index", -1))))
	if parts.size() == 2 and parts[1].is_valid_int():
		if parts[0] == "dice":
			return _wrap(bc.request_select_dice(int(parts[1])))
		if parts[0] == "unload":
			return _wrap(bc.request_unload_dice(int(parts[1])))
	if parts.size() == 3 and parts[0] == "target" and parts[1].is_valid_int() and parts[2].is_valid_int():
		return _wrap(bc.request_select_target(int(parts[1]), int(parts[2])))
	return _result(false, "not_found")

## 调试：秒杀存活敌人（harness 用；与 battle.gd 的"秒杀敌人"测试按钮同一做法）。
## 用来跑通"真实战斗胜利 → 回地图 → 结算窗"的流程，不是玩家动作。
func _debug_kill_enemies(scene: Node) -> Dictionary:
	var bc = _battle(scene)
	if bc == null or bc.enemy_system == null or bc.state_machine == null:
		return _result(false, "wrong_state")
	if not bc.state_machine.is_battle_active():
		return _result(false, "wrong_state")
	for enemy in bc.enemy_system.get_alive_enemies():
		enemy.take_damage(99999)
	return _result(true, "ok")

func _debug_boost_speeds(scene: Node) -> Dictionary:
	var bc = _battle(scene)
	if bc == null or not bc.turn_plan.can_act():
		return _result(false, "wrong_state")
	# 取敌方骰子最高速度 +1，保证玩家所有骰子都比它快
	var top := 1
	for speeds in bc.turn_plan.enemy_speeds.values():
		for s in speeds:
			top = maxi(top, int(s))
	bc.turn_plan.player_speeds.fill(top + 1)
	if bc.ui_controller:
		bc.ui_controller.reveal_player_dice()
		bc.ui_controller.refresh_plan()
	return _result(true, "ok")

func _perform_flow(scene: Node, id: String) -> Dictionary:
	match id:
		"menu:start":
			return _call_scene(scene, "request_menu_start")
		"menu:continue":
			return _call_scene(scene, "request_menu_continue")
		"menu:confirm":
			return _call_scene(scene, "request_menu_confirm")
		"battle:deploy":
			return _call_scene(scene, "request_battle_deploy")
		"reward:back":
			return _call_scene(scene, "request_reward_back")
		_:
			return _result(false, "not_found")

func _perform_map(scene: Node, action: Dictionary) -> Dictionary:
	var p: Dictionary = action.get("params", {})
	if p.has("location_id"):
		return _call_scene(scene, "request_select_node", [str(p.location_id)])
	if p.has("action"):
		return _call_scene(scene, "request_interact", [str(p.get("interactable_id", "")), str(p.action)])
	if p.has("interactable_id"):
		return _call_scene(scene, "request_select_interactable", [str(p.interactable_id)])
	return _result(false, "not_found")

# ============================================================================
# wait_until 条件
# ============================================================================

## 条件串：逗号分隔，支持的键：
##   scene=<stem|名字>  battle=<状态机名>  turn>=N / turn<=N  awaiting_target=true|false  choosing=true|false
func match_condition(cond: String) -> bool:
	var text := cond.strip_edges()
	if text.is_empty():
		return true
	var st := state()
	var scene = _current_scene()
	var bc = _battle(scene) if scene != null else null
	for raw in text.split(",", false):
		var part := raw.strip_edges()
		if part.is_empty():
			continue
		var op := "="
		var idx := -1
		for candidate in [">=", "<=", "="]:
			idx = part.find(candidate)
			if idx > 0:
				op = candidate
				break
		if idx <= 0:
			return false
		var key := part.substr(0, idx).strip_edges()
		var value := part.substr(idx + op.length()).strip_edges()
		var actual = _condition_actual(key, st, bc)
		if not _compare(actual, op, value):
			return false
	return true

func _condition_actual(key: String, st: Dictionary, bc):
	match key:
		"scene":
			return st.get("scene", "")
		"battle":
			return st.get("battle", "")
		"turn":
			return int(st.get("turn", 0))
		"awaiting_target":
			return bc != null and bc.turn_plan.awaiting_slot >= 0
		"choosing":
			return st.get("choosing", false)
		_:
			return null

func _compare(actual, op: String, value: String) -> bool:
	if actual == null:
		return false
	if op == "=":
		if actual is bool:
			return ("true" if actual else "false") == value.to_lower()
		return str(actual) == value
	var a := int(actual)
	var b := int(value) if value.is_valid_int() else 0
	if op == ">=":
		return a >= b
	return a <= b

# ============================================================================
# 辅助
# ============================================================================

func _find_action(scene: Node, id: String) -> Dictionary:
	for action in list_actions():
		if str(action.get("id", "")) == id:
			return action
	return {}

func _find_card(cards: Array, instance_id: String):
	if instance_id.is_empty():
		return null
	for card in cards:
		if card != null and str(card.get_instance_id()) == instance_id:
			return card
	return null

func _visible_dialog(scene: Node):
	for child in scene.get_children():
		if child is AcceptDialog and child.visible:
			return child
	return null

func _call_scene(scene: Node, method: String, args: Array = []) -> Dictionary:
	if scene == null or not scene.has_method(method):
		return _result(false, "wrong_state")
	var res = scene.callv(method, args)
	return _wrap(res)

func _wrap(res) -> Dictionary:
	if res is Dictionary:
		var ok := bool(res.get("ok", false))
		var code := str(res.get("code", ""))
		if code.is_empty():
			code = "ok" if ok else "disabled"
		return _result(ok, code)
	if res is bool:
		return _result(res, "ok" if res else "disabled")
	return _result(false, "not_found")

func _result(ok: bool, code: String) -> Dictionary:
	return {"ok": ok, "code": code}
