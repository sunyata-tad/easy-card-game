## 回归测试：验证回溯验证任务中所有未实测修复
extends Control

var _log_path := "user://test_regression_log.txt"
var _faf
var _pass_count := 0
var _fail_count := 0

func _ready() -> void:
	_faf = FileAccess.open(_log_path, FileAccess.WRITE)
	_log("=== 回归测试：未实测修复验证 ===")
	call_deferred("_run_test")

func _log(msg: String) -> void:
	if _faf: _faf.store_line(msg)
	print(msg)

func _check(cond: bool, desc: String) -> void:
	if cond:
		_pass_count += 1
		_log("PASS: %s" % desc)
	else:
		_fail_count += 1
		_log("FAIL: %s" % desc)

func _run_test() -> void:
	var main_menu = load("res://scenes/start.tscn").instantiate()
	get_tree().root.add_child(main_menu)
	GameManager.current_scene = main_menu
	GameManager.current_scene_type = GameManager.GameScene.MAIN_MENU
	GameData.initialize_new_run()
	GameData.player_strength = 5
	GameData.player_dexterity = 5
	GameData.player_max_hp = 80
	GameData.player_current_hp = 80
	CardPoolManager.unlock_all_cards()
	GameData.player_deck = GameData.card_database.create_deck([
		{"card_id": "斩击", "count": 2}, {"card_id": "格挡", "count": 2},
		{"card_id": "重斩", "count": 1}, {"card_id": "铁壁", "count": 1},
		{"card_id": "攻守兼备", "count": 2}, {"card_id": "烈斩", "count": 1}
	])
	var enemy = GameData.enemy_database.get_enemy("腐化法师")
	GameManager.start_battle([enemy], true)
	await get_tree().create_timer(2.5).timeout
	var bc = _get_bc()
	if bc == null:
		_log("FAIL: battle_controller 为空")
		_finish()
		return
	if bc.enemy_system.enemies.size() > 0:
		bc.enemy_system.enemies[0].max_hp = 999
		bc.enemy_system.enemies[0].current_hp = 999

	# ===== 测试1: 数据库复用 =====
	_log("\n--- 测试1: 数据库复用 GameData 单例 ---")
	_check(bc.card_database == GameData.card_database, "bc.card_database == GameData.card_database")
	_check(bc.enemy_database == GameData.enemy_database, "bc.enemy_database == GameData.enemy_database")
	_check(bc.effect_resolver.card_database == GameData.card_database, "effect_resolver.card_database == GameData.card_database")

	# ===== 测试2: 杀意效果（从pending_plays推断意图） =====
	_log("\n--- 测试2: 杀意效果（从pending_plays推断意图） ---")
	var er = bc.effect_resolver
	var test_enemy = bc.enemy_system.enemies[0] if bc.enemy_system.enemies.size() > 0 else null
	if test_enemy:
		var atk_card = GameData.card_database.get_card("斩击")
		bc._pending_plays.clear()
		bc._add_pending_play(atk_card, test_enemy, bc.player_manager, 3, false, 0, 0)
		var has_atk = er._enemy_intent_has_attack(test_enemy)
		_log("敌人出攻击牌(斩击) → _enemy_intent_has_attack: %s" % str(has_atk))
		_check(has_atk, "敌人出攻击牌时意图含攻击")
		var skl_card = GameData.card_database.get_card("格挡")
		bc._pending_plays.clear()
		bc._add_pending_play(skl_card, test_enemy, bc.player_manager, 3, false, 0, 0)
		var has_atk2 = er._enemy_intent_has_attack(test_enemy)
		_log("敌人出技能牌(格挡) → _enemy_intent_has_attack: %s" % str(has_atk2))
		_check(not has_atk2, "敌人出技能牌时意图不含攻击")
	else:
		_log("跳过: 无敌人")

	# ===== 测试3: 逆流效果返回pending =====
	_log("\n--- 测试3: 逆流效果返回pending标志 ---")
	er.card_system = bc.card_system
	er.ui_controller = bc.ui_controller
	_log("手牌数: %d" % bc.card_system.hand.size())
	if bc.card_system.hand.size() >= 5:
		var result = er.resolve_effect({"effect_type": "flow_reversal"}, bc.player_manager)
		_log("逆流效果返回: %s" % str(result))
		_check(result.get("pending", false), "手牌>=5时逆流返回pending=true")
	else:
		var result = er.resolve_effect({"effect_type": "flow_reversal"}, bc.player_manager)
		_log("逆流效果返回: %s" % str(result))
		_check(not result.get("pending", false), "手牌<5时逆流不返回pending")

	# ===== 测试4: gain_exp不重复emit level_changed =====
	_log("\n--- 测试4: gain_exp不重复emit level_changed ---")
	var level_emit_count := {"count": 0}
	var sig_conn = func(_l): level_emit_count["count"] += 1
	GameData.level_changed.connect(sig_conn)
	var level_before = GameData.player_level
	GameData.gain_exp(200)
	await get_tree().create_timer(0.1).timeout
	_log("升级前等级: %d, 升级后等级: %d, emit次数: %d" % [level_before, GameData.player_level, level_emit_count["count"]])
	if GameData.player_level > level_before:
		_check(level_emit_count["count"] == 1, "升级时level_changed只emit一次(实际%d)" % level_emit_count["count"])
	else:
		_log("跳过: 未触发升级")
	GameData.level_changed.disconnect(sig_conn)

	# ===== 测试5: on_turn_start buff触发 =====
	_log("\n--- 测试5: on_turn_start buff触发 ---")
	var regen_buff = load("res://scripts/effects/buff_data.gd").new({
		"id": "regen", "name": "再生", "stacks": 3, "duration": -1,
		"trigger_timing": "on_turn_start", "tick_effect": {"type": "heal", "value": 1}
	})
	bc.player_manager.buff_manager.apply_buff(regen_buff)
	bc.player_manager.current_hp = maxi(bc.player_manager.current_hp - 10, 1)
	var hp_before = bc.player_manager.current_hp
	bc._tick_buffs_on_turn_start(bc.player_manager)
	var hp_after = bc.player_manager.current_hp
	_log("regen buff: HP %d → %d" % [hp_before, hp_after])
	_check(hp_after > hp_before, "regen buff on_turn_start恢复HP")

	# ===== 测试6: 遗物duplicate防污染 =====
	_log("\n--- 测试6: 遗物duplicate防污染 ---")
	var relic = GameData.relic_database.get_relic("immortal_cycle")
	if relic:
		var relic_copy = relic.duplicate()
		_check(relic_copy != relic, "遗物duplicate返回新实例")
		_check(relic_copy.id == relic.id, "遗物duplicate保留id")
	else:
		_log("跳过: 无immortal_cycle遗物")

	# ===== 测试7: GameData默认max_hp=50 =====
	_log("\n--- 测试7: GameData默认max_hp=50 ---")
	var fresh_gd = load("res://scripts/game_data.gd").new()
	_check(fresh_gd.player_max_hp == 50, "GameData默认max_hp=50")
	_check(fresh_gd.player_current_hp == 50, "GameData默认current_hp=50")

	# ===== 测试8: 装载卡牌能量检查（剩余能量） =====
	_log("\n--- 测试8: 装载卡牌能量检查（剩余能量） ---")
	bc.on_turn_prepare_clicked()
	await get_tree().create_timer(1.0).timeout
	var energy_total = bc.player_manager.energy
	_log("玩家能量: %d/%d" % [energy_total, bc.player_manager.max_energy])
	var hand = bc.card_system.get_hand()
	for c in hand:
		_log("  手牌: %s cost=%d" % [c.id, c.cost])
	var c0 = hand[0]
	var c1 = hand[1] if hand.size() > 1 else null
	if c0 and c1:
		bc.ui_controller._active_dice_index = 0
		var ok0 = bc.ui_controller.load_card_to_dice(c0, null)
		bc.ui_controller._active_dice_index = 1
		var remaining = energy_total - c0.cost
		var ok1 = bc.ui_controller.load_card_to_dice(c1, null)
		_log("装载: %s(cost=%d ok=%s) + %s(cost=%d ok=%s) 剩余=%d" % [c0.id, c0.cost, str(ok0), c1.id, c1.cost, str(ok1), remaining])
		if c1.cost <= remaining:
			_check(ok1, "剩余能量足够时装载成功(剩余%d,需要%d)" % [remaining, c1.cost])
		else:
			_check(not ok1, "剩余能量不足时装载失败(剩余%d,需要%d)" % [remaining, c1.cost])

	# ===== 测试9: 敌人牌组持久化 =====
	_log("\n--- 测试9: 敌人牌组持久化 ---")
	var e_cs = bc._enemy_card_systems.get(0)
	if e_cs:
		var deck_size_r1 = e_cs.draw_pile.size() + e_cs.hand.size()
		_log("敌人牌组总数(回合1): %d" % deck_size_r1)
		_check(deck_size_r1 > 0, "敌人牌组非空")
		# 卸载所有卡牌，空结算
		bc.ui_controller.deactivate_dice_and_hide_hand()
		bc.confirm_player_plays()
		await get_tree().create_timer(6.0).timeout
		bc = _get_bc()
		if bc:
			e_cs = bc._enemy_card_systems.get(0)
			if e_cs:
				var deck_size_r2 = e_cs.draw_pile.size() + e_cs.hand.size()
				_log("敌人牌组总数(回合2): %d" % deck_size_r2)
				_check(deck_size_r2 == deck_size_r1, "敌人牌组总数不变(持久化)")
			else:
				_log("跳过: 回合2无敌人牌组")
		else:
			_log("跳过: 回合2 bc为空(可能场景已切换)")
	else:
		_log("跳过: 无敌人牌组")

	# ===== 测试10: battle_ended信号 =====
	_log("\n--- 测试10: battle_ended信号 ---")
	var battle_ended_received := {"victory": false, "received": false}
	var battle_sig = func(v): battle_ended_received["victory"] = v; battle_ended_received["received"] = true
	GameManager.battle_ended.connect(battle_sig)

	bc = _get_bc()
	if bc and bc.enemy_system.enemies.size() > 0:
		bc.enemy_system.enemies[0].current_hp = 1
		bc.enemy_system.enemies[0].take_damage(999)
		await get_tree().create_timer(3.0).timeout
		_log("battle_ended received: %s victory: %s" % [str(battle_ended_received["received"]), str(battle_ended_received["victory"])])
		_check(battle_ended_received["received"], "战斗结束时battle_ended信号被发射")
		_check(battle_ended_received["victory"], "胜利时victory=true")
	else:
		_log("跳过: bc为空或无敌人")
	GameManager.battle_ended.disconnect(battle_sig)

	_finish()

func _get_bc():
	var root = GameManager.current_scene
	if root == null: return null
	return root.get("battle_controller")

func _finish() -> void:
	_log("\n=== 测试结束 ===")
	_log("通过: %d, 失败: %d" % [_pass_count, _fail_count])
	if _faf: _faf.close()
	get_tree().quit()