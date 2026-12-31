## 一致性验证：同一 seed 组装两场完全相同的战斗，
## A 场走旧 UI 点击 handler，B 场走 player_actions.perform（act 路径），
## 每个稳定点用 TestDriver 的 get_state 快照，逐字段 diff 必须全等。
##
## 入口：
##   <godot> --headless --fixed-fps 60 --quit-after 7200 --path <项目根> \
##           res://scripts/test/action_consistency.tscn -- --harness --seed=20261124
## 输出： [consistency] PASS|FAIL ...；FAIL 时打印首个不同的快照 key
extends Control

const BATTLE_SCENE_PATH := "res://scenes/BattleScene.tscn"
const PlayerActions := preload("res://scripts/test/player_actions.gd")
const DEFAULT_SEED := 20261124
const WAIT_FRAMES := 1200

var _seed: int = DEFAULT_SEED
var _bc: BattleController = null
var _battle_scene: Control = null
var _pa = null
## 让 TestDriver._find_battle_scene() 能识别本场景（快照复用 TestDriver._cmd_get_state）
var battle_controller = null

func _ready() -> void:
	_parse_args()
	print("[consistency] start seed=%d" % _seed)
	var ui_snaps: Array = await _run_path("ui")
	var act_snaps: Array = await _run_path("act")
	if ui_snaps.is_empty() or act_snaps.size() != ui_snaps.size():
		print("[consistency] FAIL snapshot-count ui=%d act=%d" % [ui_snaps.size(), act_snaps.size()])
		_finish(false)
		return
	var ok := true
	for i in ui_snaps.size():
		var a := JSON.stringify(ui_snaps[i])
		var b := JSON.stringify(act_snaps[i])
		if a != b:
			ok = false
			print("[consistency] DIFF step=%d" % i)
			print("[consistency] ui =%s" % a)
			print("[consistency] act=%s" % b)
			break
	print("[consistency] %s steps=%d" % ["PASS" if ok else "FAIL", ui_snaps.size()])
	_finish(ok)

func _finish(ok: bool) -> void:
	print("[consistency] SUMMARY result=%s seed=%d" % ["PASS" if ok else "FAIL", _seed])
	get_tree().quit(0 if ok else 10)

func _parse_args() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="):
			_seed = int(arg.substr("--seed=".length()))

func _run_path(kind: String) -> Array:
	await _cleanup_battle()
	# battle_controller.setup_battle 会从 GameData 取玩家血量：第一场打完后
	# GameData 已被写回，第二场必须复位，否则 "同一局面" 就不成立。
	GameData.player_max_hp = 50
	GameData.player_current_hp = 50
	BattleRules.seed_rng(_seed)
	if not await _assemble_battle():
		return []
	_pa = PlayerActions.new(self)
	var snaps: Array = []
	if not await _wait_battle_state("TURN_PREPARE", WAIT_FRAMES):
		print("[consistency] FAIL path=%s no TURN_PREPARE" % kind)
		return snaps
	for turn in 2:
		# 1) 回合准备 → 玩家选牌
		_step_end_turn(kind)
		if not await _wait_battle_state("PLAYER_SELECT", WAIT_FRAMES):
			print("[consistency] FAIL path=%s turn=%d no PLAYER_SELECT" % [kind, turn + 1])
			return []
		await _frames(30)
		snaps.append(_snapshot())
		# 2) 选骰 → 出斩击 → 选目标
		_step_select_dice(kind, 0)
		await _frames(10)
		var card = _first_hand_card()
		if card == null:
			print("[consistency] FAIL path=%s turn=%d no hand card" % [kind, turn + 1])
			return []
		var original_node := _bc.ui_controller.get_card_node(card)
		_step_play_card(kind, card)
		if _bc.turn_plan.card_at(0) != card:
			print("[consistency] FAIL path=%s turn=%d card not loaded" % [kind, turn + 1])
			return []
		# 在飞入动画结束前撤销，再用同一实例装回。
		if kind == "ui":
			var event := _mouse_event()
			event.button_index = MOUSE_BUTTON_RIGHT
			_bc.ui_controller._on_dice_input(event, 0, false, -1)
		else:
			_pa.perform("unload:0")
		await _frames(24)
		if not _bc.card_system.get_hand().has(card) or _bc.turn_plan.card_at(0) != null \
				or not is_instance_valid(original_node) or not original_node.visible \
				or _bc.ui_controller.get_card_node(card) != original_node:
			print("[consistency] FAIL path=%s turn=%d card not restored" % [kind, turn + 1])
			return []
		snaps.append(_snapshot())
		_step_select_dice(kind, 0)
		_step_play_card(kind, card)
		_step_select_target(kind, 0, 0)
		if _bc.turn_plan.target_at(0) == null:
			print("[consistency] FAIL path=%s turn=%d missing target" % [kind, turn + 1])
			return []
		await _frames(40)
		snaps.append(_snapshot())
		# 3) 结算
		_step_end_turn(kind)
		if not await _wait_settle(WAIT_FRAMES):
			print("[consistency] FAIL path=%s turn=%d not settled" % [kind, turn + 1])
			return []
		await _frames(10)
		snaps.append(_snapshot())
		if not _bc.state_machine.is_battle_active():
			break
	return snaps

# ============================================================================
# 两种路径的同一动作
# ============================================================================

func _step_end_turn(kind: String) -> void:
	if kind == "ui":
		_bc._on_ui_end_turn_clicked()
		return
	_pa.perform("battle:end_turn")

func _step_select_dice(kind: String, index: int) -> void:
	if kind == "ui":
		_bc.ui_controller._on_dice_input(_mouse_event(), index, false, -1)
		return
	_pa.perform("dice:%d" % index)

func _step_play_card(kind: String, card) -> void:
	if kind == "ui":
		_bc.ui_controller._on_card_ui_clicked(card)
		return
	_pa.perform("play:%s" % str(card.get_instance_id()))

func _step_select_target(kind: String, enemy_idx: int, slot_idx: int) -> void:
	if kind == "ui":
		_bc.ui_controller._on_dice_input(_mouse_event(), slot_idx, true, enemy_idx)
		return
	_pa.perform("target:%d:%d" % [enemy_idx, slot_idx])

func _mouse_event() -> InputEventMouseButton:
	var ev := InputEventMouseButton.new()
	ev.pressed = true
	ev.button_index = MOUSE_BUTTON_LEFT
	return ev

# ============================================================================
# 组装 / 清理 / 等待
# ============================================================================

func _assemble_battle() -> bool:
	var packed := load(BATTLE_SCENE_PATH)
	if packed == null:
		print("[consistency] FAIL load BattleScene")
		return false
	_battle_scene = packed.instantiate()
	add_child(_battle_scene)
	_battle_scene.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var deck: Array = GameData.card_database.create_deck([{"card_id": "斩击", "count": 6}])
	var goblin = GameData.enemy_database.get_enemy("哥布林")
	if deck.size() != 6 or goblin == null:
		print("[consistency] FAIL deck/enemy setup")
		return false
	_bc = BattleController.new()
	_bc.setup_battle(_battle_scene, deck, [goblin])
	_battle_scene.battle_controller = _bc
	battle_controller = _bc
	if _bc.ui_controller != null and _battle_scene.screen_shake != null:
		_bc.ui_controller.screen_shake = _battle_scene.screen_shake
	_bc.start_battle()
	return true

func _cleanup_battle() -> void:
	if _battle_scene != null and is_instance_valid(_battle_scene):
		_battle_scene.queue_free()
		_battle_scene = null
	await _frames(3)
	_bc = null
	battle_controller = null
	_pa = null

func _wait_battle_state(name: String, max_frames: int) -> bool:
	for i in max_frames:
		if _state_name() == name:
			return true
		await get_tree().process_frame
	return _state_name() == name

func _wait_settle(max_frames: int) -> bool:
	for i in max_frames:
		var n := _state_name()
		if _bc.turn_plan.pending_plays.is_empty() and (n == "TURN_PREPARE" or not _bc.state_machine.is_battle_active()):
			return true
		await get_tree().process_frame
	return false

func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame

func _state_name() -> String:
	return _bc.state_machine.get_state_name(_bc.state_machine.current_state)

func _first_hand_card():
	for card in _bc.card_system.get_hand():
		return card
	return null

func _snapshot() -> Dictionary:
	var result: Dictionary = TestDriver._cmd_get_state()
	return result.get("data", {})
