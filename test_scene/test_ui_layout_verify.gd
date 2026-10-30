## 布局验证：2敌人精英战下检查多列布局/骰子栏独立定位/详细信息窗口双侧声明
extends Control

var _log_path := "user://test_ui_layout_verify_log.txt"
var _faf
var _pass_count := 0
var _fail_count := 0
var _phase := 0
var _elapsed := 0.0
var _sample_count := 0

func _ready() -> void:
	_faf = FileAccess.open(_log_path, FileAccess.WRITE)
	_log("=== 布局验证：2敌人精英战 ===")
	call_deferred("_setup")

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

func _setup() -> void:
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
	var e1 = GameData.enemy_database.get_enemy("腐化法师")
	var e2 = GameData.enemy_database.get_enemy("骷髅战士")
	_log("启动2敌人战斗: %s + %s" % [e1.name, e2.name])
	GameManager.start_battle([e1, e2], true)

func _process(delta: float) -> void:
	_elapsed += delta
	match _phase:
		0:
			if _elapsed > 1.5:
				var bc = _get_bc()
				if bc:
					_log("点击回合准备，推进到 enemy_intent")
					bc.on_turn_prepare_clicked()
				_phase = 1
				_elapsed = 0.0
		1:
			if _elapsed > 1.0:
				var bc = _get_bc()
				if bc:
					_log("[t=%.1f] 骰子栏键数: %d 状态: %s" % [_elapsed, bc.ui_controller._enemy_dice_bars.size(), bc.state_machine.get_state_name(bc.state_machine.current_state)])
				_elapsed = 0.0
				_sample_count += 1
				if _sample_count >= 5:
					_verify()
					_phase = 2
					_elapsed = 0.0
		2:
			if _elapsed > 1.0:
				_finish()

func _get_bc():
	var root = GameManager.current_scene
	if root == null: return null
	return root.get("battle_controller")

func _verify() -> void:
	var bc = _get_bc()
	if bc == null:
		_log("FAIL: battle_controller 为空")
		return
	var ui = bc.ui_controller
	var root = GameManager.current_scene

	# 1. EnemyArea/PlayerArea 是 HBoxContainer
	var enemy_area = root.get_node_or_null("Background/EnemyArea")
	var player_area = root.get_node_or_null("Background/PlayerArea")
	_check(enemy_area is HBoxContainer, "EnemyArea 是 HBoxContainer")
	_check(player_area is HBoxContainer, "PlayerArea 是 HBoxContainer")

	# 2. 2敌人
	var n_enemies = ui.current_enemy_nodes.size()
	_log("敌人数量: %d" % n_enemies)
	_check(n_enemies == 2, "2敌人战斗敌人数量==2")

	# 3. 敌人 slots 全为1（数据驱动）
	for enemy in ui.current_enemy_nodes.keys():
		_check(enemy.slots == 1, "敌人 %s slots==1" % enemy.get_name())

	# 4. 骰子栏数量==2 且位置不重叠
	var bar_keys = ui._enemy_dice_bars.keys()
	_log("骰子栏键: %s" % str(bar_keys))
	_check(bar_keys.size() == 2, "2敌人骰子栏数量==2")
	if bar_keys.size() == 2:
		var bar0 = ui._enemy_dice_bars[bar_keys[0]]["bar"]
		var bar1 = ui._enemy_dice_bars[bar_keys[1]]["bar"]
		if is_instance_valid(bar0) and is_instance_valid(bar1):
			var gp0 = bar0.global_position
			var gp1 = bar1.global_position
			var s0 = bar0.size
			var s1 = bar1.size
			_log("骰子栏0: pos=%s size=%s" % [str(gp0), str(s0)])
			_log("骰子栏1: pos=%s size=%s" % [str(gp1), str(s1)])
			# 矩形不重叠：x 或 y 任一方向分离即可
			var x_sep = (gp0.x + s0.x <= gp1.x) or (gp1.x + s1.x <= gp0.x)
			var y_sep = (gp0.y + s0.y <= gp1.y) or (gp1.y + s1.y <= gp0.y)
			_check(x_sep or y_sep, "2敌人骰子栏矩形不重叠")
			# 垂直位置应有差异（分属不同敌人上方）或水平分离
			var separated = abs(gp0.x - gp1.x) > 5.0 or abs(gp0.y - gp1.y) > 5.0
			_check(separated, "2敌人骰子栏位置分离")

	# 5. 骰子节点大小 24x28
	var bar_data = ui._enemy_dice_bars.get(bar_keys[0]) if bar_keys.size() > 0 else null
	if bar_data:
		var nodes = bar_data["nodes"]
		if nodes.size() > 0:
			var dice = nodes[0]
			if is_instance_valid(dice):
				_log("骰子节点大小: %s" % str(dice.size))
				_check(int(dice.size.x) == 24, "骰子宽度==24")
				_check(int(dice.size.y) == 28, "骰子高度==28")

	# 6. 详细信息窗口双侧声明
	_check(ui._detail_panels is Dictionary, "_detail_panels 是 Dictionary")
	_check(ui._detail_panels.has("player"), "_detail_panels 含 player 键")
	_check(ui._detail_panels.has("enemy"), "_detail_panels 含 enemy 键")
	_check(ui._detail_tweens is Dictionary, "_detail_tweens 是 Dictionary")
	_check(ui._detail_tweens.has("player"), "_detail_tweens 含 player 键")
	_check(ui._detail_tweens.has("enemy"), "_detail_tweens 含 enemy 键")

	# 7. HandArea 高度 240
	var hand_area = root.get_node_or_null("Background/HandArea")
	if hand_area:
		_log("HandArea 高度: %d" % int(hand_area.size.y))
		_check(int(hand_area.size.y) == 240, "HandArea 高度==240")

	# 8. 详细信息窗口双侧独立开关行为
	_log("\n--- 详细信息窗口双侧独立开关 ---")
	var enemies = ui.current_enemy_nodes.keys()
	var enemy_nodes = ui.current_enemy_nodes.values()
	var pm = bc.player_manager
	var pslot = ui._player_slot
	if enemies.size() >= 2 and pslot:
		# 8a. 打开敌人0详情 → enemy 非空, player 空
		ui._open_actor_detail(enemies[0], enemy_nodes[0], false)
		_check(ui._detail_panels["enemy"] != null, "打开敌人0: enemy侧非空")
		_check(ui._detail_panels["player"] == null, "打开敌人0: player侧空")
		# 8b. 打开玩家详情 → 两侧都非空（异侧共存）
		ui._open_actor_detail(pm, pslot, true)
		_check(ui._detail_panels["player"] != null, "打开玩家: player侧非空")
		_check(ui._detail_panels["enemy"] != null, "打开玩家: enemy侧仍非空(异侧共存)")
		# 8c. 打开敌人1详情 → enemy 侧替换, player 侧保留
		var enemy0_panel = ui._detail_panels["enemy"]
		ui._open_actor_detail(enemies[1], enemy_nodes[1], false)
		_check(ui._detail_panels["enemy"] != null, "打开敌人1: enemy侧非空")
		_check(ui._detail_panels["enemy"] != enemy0_panel, "打开敌人1: enemy侧已替换(同侧关旧)")
		_check(ui._detail_panels["player"] != null, "打开敌人1: player侧仍非空(异侧保留)")
		# 8d. 关闭 enemy 侧 → enemy 空, player 非空
		ui._close_detail_panel("enemy")
		_check(ui._detail_panels["enemy"] == null, "关闭enemy侧: enemy侧空")
		_check(ui._detail_panels["player"] != null, "关闭enemy侧: player侧仍非空")
		# 8e. 关闭全部 → 两侧空
		ui._close_detail_panel()
		_check(ui._detail_panels["player"] == null, "关闭全部: player侧空")
		_check(ui._detail_panels["enemy"] == null, "关闭全部: enemy侧空")
		# 8f. 重复点击同一角色：旧窗口立即free，不出现多窗口并存
		ui._open_actor_detail(enemies[0], enemy_nodes[0], false)
		var panel_a = ui._detail_panels["enemy"]
		_check(panel_a != null, "重复点击-第1次: enemy侧非空")
		ui._open_actor_detail(enemies[0], enemy_nodes[0], false)
		var panel_b = ui._detail_panels["enemy"]
		_check(panel_b != null, "重复点击-第2次: enemy侧非空")
		_check(panel_b != panel_a, "重复点击-第2次: 新panel实例")
		_check(panel_a.is_queued_for_deletion(), "重复点击-第1次旧panel已标记free")
		# 屏幕上 enemy 侧只有一个有效 panel
		var alive_enemy_panels := 0
		for child in ui.root_node.get_children():
			if child is PanelContainer and child == panel_b:
				alive_enemy_panels += 1
		_check(alive_enemy_panels == 1, "重复点击后enemy侧仅1个存活panel")
		ui._close_detail_panel()
		# 8g. 同侧多角色连续切换 A→B→A→B：每次仅1个未标记删除的panel存活
		_log("\n--- 同侧多角色连续切换 ---")
		var sequence = [0, 1, 0, 1, 0, 1]
		var all_ok := true
		for step_i in sequence:
			ui._open_actor_detail(enemies[step_i], enemy_nodes[step_i], false)
			# 统计 root_node 子节点中未标记删除的 PanelContainer 数量
			var alive_count := 0
			for child in ui.root_node.get_children():
				if child is PanelContainer and not child.is_queued_for_deletion():
					alive_count += 1
			if alive_count != 1:
				_log("  步骤%d 点击敌人%d: 存活panel数=%d (期望1)" % [step_i, step_i, alive_count])
				all_ok = false
		_check(all_ok, "连续切换A→B→A→B→A→B: 每次仅1个未删除panel存活")
		# 8h. 同时打开两侧再连续切换同侧：异侧不受影响
		ui._close_detail_panel()
		ui._open_actor_detail(pm, pslot, true)
		var player_panel = ui._detail_panels["player"]
		ui._open_actor_detail(enemies[0], enemy_nodes[0], false)
		ui._open_actor_detail(enemies[1], enemy_nodes[1], false)
		ui._open_actor_detail(enemies[0], enemy_nodes[0], false)
		_check(ui._detail_panels["player"] == player_panel, "连续切换enemy侧时player侧panel不变")
		_check(is_instance_valid(player_panel), "player侧panel仍有效")
		_check(not player_panel.is_queued_for_deletion(), "player侧panel未标记删除")
		ui._close_detail_panel()
	else:
		_log("跳过: 敌人不足或玩家槽位空")

	# 9. 蜂窝式分布算法验证
	_log("\n--- 蜂窝式分布算法 ---")
	var expected = {
		1: [1], 2: [1, 1], 3: [2, 1], 4: [2, 2],
		5: [2, 1, 2], 6: [2, 2, 2], 7: [2, 3, 2], 8: [3, 2, 3]
	}
	for n in range(1, 9):
		var dist = ui._distribute_to_columns(n)
		var exp = expected[n]
		_check(str(dist) == str(exp), "N=%d 分布=%s (期望%s)" % [n, str(dist), str(exp)])
	# 验证2敌人分2列（横向排列），N=2→[1,1] 角色数相同应有spacer
	var enemy_area2 = root.get_node_or_null("Background/EnemyArea")
	if enemy_area2:
		var col_count = enemy_area2.get_child_count()
		_log("EnemyArea 列数: %d" % col_count)
		_check(col_count == 2, "2敌人分2列(横向排列)")
		# N=2→[1,1]：第1列与第0列角色数相同(1==1)，应有蜂窝错位spacer
		if col_count >= 2:
			var col1 = enemy_area2.get_child(1)
			var has_spacer = false
			for child in col1.get_children():
				if child is Control and child.custom_minimum_size.y == 54:
					has_spacer = true
					break
			_check(has_spacer, "N=2 [1,1] 第1列与第0列相同→有错位spacer")

func _finish() -> void:
	_log("\n=== 验证结束 ===")
	_log("通过: %d, 失败: %d" % [_pass_count, _fail_count])
	if _faf: _faf.close()
	get_tree().quit()