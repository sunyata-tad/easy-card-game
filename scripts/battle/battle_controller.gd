class_name BattleController

var state_machine: StateMachine
var turn_manager: TurnManager
var card_system: CardSystem
var enemy_system: EnemySystem
var player_manager: PlayerManager
var effect_resolver: EffectResolver
var ui_controller: UIController

var card_database: CardDatabase
var enemy_database: EnemyDatabase
var rules: BattleRules


var is_first_turn: bool = true
var is_discard_phase: bool = false

var is_turn_ready: bool = false  ## 回合准备是否完成（投骰+敌人意图）


signal battle_ended(victory: bool)
signal turn_changed(is_player_turn: bool)


func _init():
	_initialize_systems()
	_connect_signals()

func _initialize_systems() -> void:
	rules = BattleRules.new()
	state_machine = StateMachine.new()
	turn_manager = TurnManager.new()
	card_system = CardSystem.new()
	card_system.max_hand_size = rules.max_hand_size
	enemy_system = EnemySystem.new()
	player_manager = PlayerManager.new(rules.initial_max_hp)
	effect_resolver = EffectResolver.new()
	card_database = GameData.card_database
	enemy_database = GameData.enemy_database

func _connect_signals() -> void:
	state_machine.state_enter.connect(_on_state_enter)

	card_system.card_played.connect(_on_card_played)
	card_system.hand_changed.connect(_on_hand_changed)
	card_system.deck_count_changed.connect(_on_deck_count_changed)
	enemy_system.enemy_died.connect(_on_enemy_died)
	enemy_system.enemy_damaged.connect(_on_enemy_damaged)
	effect_resolver.healing_done.connect(_on_healing_done)
	effect_resolver.block_gained.connect(_on_block_gained)
	enemy_system.all_enemies_defeated.connect(_on_all_enemies_defeated)
	card_system.deck_exhausted.connect(_on_deck_exhausted)
	player_manager.hp_changed.connect(_on_player_hp_changed)
	player_manager.block_changed.connect(_on_player_block_changed)
	player_manager.player_died.connect(_on_player_died)
	player_manager.counter_damage.connect(_on_counter_damage)
	player_manager.player_damaged.connect(_on_player_damaged)

func _on_player_damaged(amount: int) -> void:
	if ui_controller:
		ui_controller.show_damage_number(player_manager, amount)
		ui_controller.flash_player_area(amount)

func setup_battle(root_node: Control, initial_deck: Array = [], enemies: Array = []) -> void:
	ui_controller = UIController.new(root_node)
	ui_controller.battle_controller = self
	ui_controller.player_manager = player_manager
	_connect_ui_signals()
	card_system.initialize_deck(initial_deck)
	effect_resolver.card_system = card_system
	effect_resolver.ui_controller = ui_controller
	effect_resolver.pending_plays = _pending_plays
	player_manager.max_hp = GameData.player_max_hp
	player_manager.current_hp = GameData.player_current_hp
	player_manager.base_strength = GameData.player_strength
	player_manager.base_dexterity = GameData.player_dexterity
	# 加载遗物（规则改变来源）并注入战斗上下文
	_load_player_relics()
	# 添加敌人：支持 EnemyData（无坐标默认居中）或 Dictionary（带id+x+y坐标）
	const CENTER_X := 130.0  # (320-60)/2
	const CENTER_Y := 139.0  # (350-72)/2
	for enemy_entry in enemies:
		if enemy_entry is EnemyData:
			var unit = enemy_system.add_enemy(enemy_entry)
			unit.position_x = CENTER_X
			unit.position_y = CENTER_Y
		elif enemy_entry is Dictionary:
			var ed = enemy_database.get_enemy(enemy_entry.get("id", ""))
			if ed:
				var unit = enemy_system.add_enemy(ed)
				unit.position_x = float(enemy_entry.get("x", CENTER_X))
				unit.position_y = float(enemy_entry.get("y", CENTER_Y))
	if enemies.is_empty():
		var e = enemy_database.get_enemy("腐化法师")
		if e:
			var unit = enemy_system.add_enemy(e)
			unit.position_x = CENTER_X
			unit.position_y = CENTER_Y

## 从 GameData 加载玩家遗物（独立实例，直接加入），并注入战斗上下文
func _load_player_relics() -> void:
	if GameData:
		for relic in GameData.get_relics():
			if relic:
				player_manager.relic_manager.add_relic(relic)
	player_manager.relic_manager.battle_controller = self

func start_battle() -> void:
	_update_initial_ui()
	_init_enemy_card_systems()
	_on_battle_init()
	state_machine.change_state(StateMachine.BattleState.DRAW_PHASE)

func _init_enemy_card_systems() -> void:
	_enemy_card_systems.clear()
	for enemy_idx in enemy_system.enemies.size():
		var enemy = enemy_system.enemies[enemy_idx]
		var enemy_cs = CardSystem.new()
		enemy_cs.initialize_deck(_get_enemy_deck(enemy))
		_enemy_card_systems[enemy_idx] = enemy_cs

func _connect_ui_signals() -> void:
	ui_controller.card_clicked.connect(_on_ui_card_clicked)

	ui_controller.card_cancelled.connect(_on_ui_card_cancelled)
	ui_controller.card_dropped.connect(_on_ui_card_dropped)
	ui_controller.card_played.connect(_on_ui_card_played)
	ui_controller.enemy_selected.connect(_on_ui_enemy_selected)
	ui_controller.end_turn_clicked.connect(_on_ui_end_turn_clicked)


## 检查战斗是否结束（可被 HookChain 拦截修改）
## 通过 player_manager.hook_chain 的 HOOK_CHECK_BATTLE_END 钩子实现自定义结束条件
func _check_battle_end_state() -> bool:
	if not state_machine.is_battle_active():
		return true
	# 钩子上下文：允许外部修改结束判定逻辑
	var ctx: Dictionary = {"should_end": false, "result": "", "reason": ""}
	if enemy_system.is_all_defeated():
		ctx.should_end = true; ctx.result = "victory"; ctx.reason = "all_enemies_defeated"
	elif not player_manager.is_alive():
		ctx.should_end = true; ctx.result = "defeat"; ctx.reason = "player_dead"
	player_manager.hook_chain.trigger(HookRegistry.HOOK_CHECK_BATTLE_END, 0, ctx)
	if not ctx.should_end:
		return false
	if ctx.result == "victory":
		state_machine.change_state(StateMachine.BattleState.VICTORY)
	elif ctx.result == "defeat":
		state_machine.change_state(StateMachine.BattleState.DEFEAT)
	return true

func _on_state_enter(state: int) -> void:
	match state:
		StateMachine.BattleState.INIT: _on_battle_init()
		StateMachine.BattleState.DRAW_PHASE: _on_draw_phase()
		StateMachine.BattleState.TURN_PREPARE: _on_turn_prepare_phase()
		StateMachine.BattleState.ENEMY_SELECT: _on_enemy_select_phase()
		StateMachine.BattleState.PLAYER_SELECT: _on_player_select_phase()
		StateMachine.BattleState.PLAYER_TURN: _on_player_turn_phase()
		StateMachine.BattleState.RESOLVING: _on_resolving_phase()
		StateMachine.BattleState.ENEMY_TURN: _on_enemy_turn_phase()
		StateMachine.BattleState.TURN_END: _on_turn_end_phase()
		StateMachine.BattleState.VICTORY: _on_victory()
		StateMachine.BattleState.DEFEAT: _on_defeat()

func _on_battle_init() -> void:
	turn_manager.reset()
	is_first_turn = true
	is_discard_phase = false

func _on_draw_phase() -> void:
	player_manager.reset_block()
	enemy_system.reset_all_block()
	if not is_first_turn:
		player_manager.regen_energy()
		# 敌人也恢复能量
		for enemy in enemy_system.get_alive_enemies():
			enemy.regen_energy()
	# on_turn_start buff tick（再生等）：能量恢复后、抽牌前触发
	_tick_buffs_on_turn_start(player_manager)
	for enemy in enemy_system.get_alive_enemies():
		_tick_buffs_on_turn_start(enemy)
	effect_resolver.clear_all_temp_hooks(player_manager)
	var draw_count = rules.initial_draw_count if is_first_turn else rules.turn_draw_count
	# 遗物"终末轮回"效果②生效后：每回合开始抽卡直到手卡≥10
	if player_manager.relic_manager and player_manager.relic_manager.is_awakened("immortal_cycle"):
		draw_count = maxi(card_system.max_hand_size - card_system.hand.size(), 0)
	# Innate 标签：第一回合优先将 Innate 牌从牌库抽到手牌（不占用抽牌数）
	if is_first_turn:
		var innate_cards: Array = []
		for i in range(card_system.draw_pile.size() - 1, -1, -1):
			if card_system.draw_pile[i].has_tag("Innate"):
				innate_cards.append(card_system.draw_pile.pop_at(i))
		for card in innate_cards:
			card_system.hand.append(card)
			card_system.card_drawn.emit(card)
		if innate_cards.size() > 0:
			card_system.hand_changed.emit(card_system.hand)
	is_first_turn = false
	# 每回合开始必定抽 1 张（游戏王模式）；新流程不弃牌，手牌跨回合保留
	card_system.draw_cards(draw_count)
	turn_changed.emit(true)
	# 清除上回合的敌人意图显示
	if ui_controller:
		ui_controller.clear_all_enemy_intents()
	if not _check_battle_end_state():
		state_machine.change_state(StateMachine.BattleState.TURN_PREPARE)


func _on_player_turn_phase() -> void:
	ui_controller.set_interactive(true)
	_update_player_ui()
	if state_machine.previous_state != StateMachine.BattleState.RESOLVING:
		ui_controller.show_turn_banner("你的回合")

func _on_resolving_phase() -> void:
	ui_controller.set_interactive(false)
	ui_controller.deactivate_dice_and_hide_hand()
	# 结算中：按钮灰色不可用
	ui_controller.show_end_turn_button("回合开始", false)

func _on_enemy_turn_phase() -> void:
	ui_controller.set_interactive(false)
	ui_controller.show_turn_banner("敌人回合")
	turn_manager.start_new_turn(false)
	turn_changed.emit(false)
	await _execute_enemy_turns()

## B4: 回合准备阶段——骰子速度未知(?)，等待玩家按下"回合准备"
func _on_turn_prepare_phase() -> void:
	is_turn_ready = false
	if ui_controller:
		ui_controller.set_interactive(false)
		ui_controller.deactivate_dice_and_hide_hand()
		ui_controller.create_dice_bar(player_manager.slots, _player_slot_speeds, true)
		ui_controller.update_energy_display(player_manager.energy, player_manager.max_energy)
		ui_controller.update_slots_display(player_manager.slots, _player_slot_speeds)
		ui_controller.show_end_turn_button("回合准备", true)

## 玩家按下"回合准备"——投骰+揭示速度+进入敌人选牌阶段
func on_turn_prepare_clicked() -> void:
	if not state_machine.is_turn_prepare():
		return
	_roll_all_speeds()
	if ui_controller:
		ui_controller.reveal_player_dice(_player_slot_speeds)
	state_machine.change_state(StateMachine.BattleState.ENEMY_SELECT)

## B4: 敌人选牌阶段——AI决定出牌，玩家可见
func _on_enemy_select_phase() -> void:
	# 检查是否有新敌人加入（召唤等），如有则重新排列位置
	var alive_enemies := enemy_system.get_alive_enemies()
	if ui_controller and ui_controller.current_enemy_nodes.size() != alive_enemies.size():

		ui_controller.update_enemy_display(alive_enemies)
	_pending_plays.clear()
	for enemy_idx in enemy_system.enemies.size():
		var enemy = enemy_system.enemies[enemy_idx]
		if enemy.is_dead:
			continue
		var enemy_cs = _enemy_card_systems.get(enemy_idx)
		if enemy_cs == null:
			enemy_cs = CardSystem.new()
			enemy_cs.initialize_deck(_get_enemy_deck(enemy))
			_enemy_card_systems[enemy_idx] = enemy_cs
		enemy_cs.discard_hand()
		enemy_cs.draw_cards(5)
		var EnemyAIClass = load("res://scripts/battle/enemy_ai.gd")
		var plays = EnemyAIClass.decide_plays(enemy, enemy_cs, player_manager, enemy_system.enemies)
		var enemy_speeds: Array = _enemy_slot_speeds.get(enemy_idx, [])
		for play in plays:
			var s_idx: int = play.slot_index
			var spd: int = enemy_speeds[s_idx] if s_idx < enemy_speeds.size() else 1
			_add_pending_play(play.card, enemy, play.target, spd, false, s_idx, enemy_idx, play.get("target_dice", null))
		if ui_controller:
			# 创建敌人骰子栏并显示AI出的牌
			ui_controller.create_enemy_dice_bar(enemy_idx, enemy.slots, enemy_speeds)
			for play in plays:
				ui_controller.place_enemy_dice_card(enemy_idx, play.slot_index, play.card)
			# 显示敌人意图连线（需在骰子栏创建之后）
			await ui_controller.show_enemy_intent(enemy_idx, plays)
	if not _check_battle_end_state():
		state_machine.change_state(StateMachine.BattleState.PLAYER_SELECT)

## B4: 玩家选牌阶段——骰子已就绪，等待玩家装载卡牌
func _on_player_select_phase() -> void:

	if ui_controller:
		ui_controller.set_interactive(true)
		ui_controller.deactivate_dice_and_hide_hand()

		ui_controller.show_turn_banner("你的回合")
		ui_controller.reveal_player_dice()
		ui_controller.show_end_turn_button("回合开始", true)
	_update_player_ui()
	if ui_controller:
		ui_controller.update_energy_display(player_manager.energy, player_manager.max_energy)
		ui_controller.update_slots_display(player_manager.slots, _player_slot_speeds)

## 玩家按下"回合开始"——结算
func on_turn_start_clicked() -> void:
	if not state_machine.is_player_select():
		return
	if ui_controller and ui_controller.has_unresolved_dice_targets():

		return
	confirm_player_plays()


## B4: 更新新流程HUD（基于骰子已装载卡牌计算剩余能量）
func _update_new_flow_hud() -> void:
	if not ui_controller:
		return
	var remaining_energy = player_manager.energy
	for p in ui_controller.get_loaded_plays():
		remaining_energy -= p.card.cost
	var used_energy = player_manager.energy - remaining_energy
	ui_controller.update_energy_display(remaining_energy, player_manager.max_energy, used_energy)


## B4: 玩家确认出牌——收集玩家槽位出牌，进入结算
func confirm_player_plays(slot_plays: Array = []) -> void:
	# 未显式传入时从骰子UI获取装载的卡牌
	if slot_plays.is_empty() and ui_controller:
		slot_plays = ui_controller.get_loaded_plays()
	for play in slot_plays:
		var card: CardData = play.card
		var target = play.target
		var target_dice = play.get("target_dice", null)
		var slot_index: int = play.get("slot_index", 0)
		var default_speed = _player_slot_speeds[slot_index] if slot_index < _player_slot_speeds.size() else 1
		var speed: int = play.get("speed", default_speed)
		_add_pending_play(card, player_manager, target, speed, true, slot_index, 0, target_dice)
		# 消耗玩家能量
		player_manager.spend_energy(card.cost)
	# 消耗敌人能量（AI选出的牌）
	for enemy_idx in _enemy_card_systems.size():
		var enemy = enemy_system.enemies[enemy_idx] if enemy_idx < enemy_system.enemies.size() else null
		if enemy == null or enemy.is_dead:
			continue
		for play in _pending_plays:
			if not play.is_player and play.enemy_index == enemy_idx:
				enemy.spend_energy(play.card.cost)
	# 隐藏骰子栏（保留卡牌节点供结算动画复用）
	if ui_controller:
		ui_controller.hide_dice_bar_ui()
	state_machine.change_state(StateMachine.BattleState.RESOLVING)
	await _resolve_all_plays()
	# 结算后释放骰子卡牌节点
	if ui_controller:
		ui_controller.clear_dice_card_nodes()
	if not _check_battle_end_state():
		state_machine.change_state(StateMachine.BattleState.TURN_END)

## B4: 获取敌人卡组（basic卡组或自定义）
func _get_enemy_deck(_enemy: EnemyUnit) -> Array:
	var db = GameData.card_database
	return db.create_deck([
		{"card_id": "斩击", "count": 2},
		{"card_id": "格挡", "count": 2},
		{"card_id": "重斩", "count": 1},
		{"card_id": "铁壁", "count": 1},
		{"card_id": "攻守兼备", "count": 2},
		{"card_id": "烈斩", "count": 1}
	])

func _on_turn_end_phase() -> void:
	await _resolve_end_turn()

func _resolve_end_turn() -> void:
	is_discard_phase = false

	await _process_turn_end_effects()
	turn_manager.end_current_turn()
	if not state_machine.is_battle_active() or _check_battle_end_state():
		return
	state_machine.change_state(StateMachine.BattleState.DRAW_PHASE)


## ========== 弃牌攻击（主动攻击） ==========

func _on_victory() -> void:
	# 遗物"终末轮回"效果③：触发过②的战斗，战斗结束时生命设为上限 50%
	if player_manager.relic_manager and player_manager.relic_manager.is_awakened("immortal_cycle"):
		player_manager.current_hp = int(round(player_manager.max_hp * 0.5))
		player_manager.hp_changed.emit(player_manager.current_hp, player_manager.max_hp)
	sync_player_stats_to_gamedata()
	battle_ended.emit(true)

func _on_defeat() -> void:
	sync_player_stats_to_gamedata()
	battle_ended.emit(false)

func sync_player_stats_to_gamedata() -> void:
	if GameData:
		GameData.player_current_hp = player_manager.current_hp
		GameData.player_max_hp = player_manager.max_hp
		GameData.player_strength = player_manager.base_strength
		GameData.player_dexterity = player_manager.base_dexterity

func _process_turn_end_effects() -> void:
	_tick_buffs_on_turn_end(player_manager)
	for enemy in enemy_system.get_alive_enemies():
		_tick_buffs_on_turn_end(enemy)
	_execute_player_auto_block()
	if _check_battle_end_state():
		return
	player_manager.buff_manager.decrease_durations()
	player_manager.buff_manager.remove_at_turn_end()
	for enemy in enemy_system.get_alive_enemies():
		enemy.buff_manager.decrease_durations()
		enemy.buff_manager.remove_at_turn_end()

## 回合结束阶段：玩家自动获取敏捷护甲（base_dexterity 自动护甲保留；攻击改为主动弃牌攻击）
func _execute_player_auto_block() -> void:
	var total_block = player_manager.get_total_block()
	if total_block > 0:
		player_manager.gain_block(total_block)
		_update_player_ui()

func _perform_attack(source, target, base_damage: int) -> void:
	if not source or not target:
		return
	var hc = source.hook_chain if source.hook_chain else null
	if source is PlayerManager and hc:
		var ctx: Dictionary = {}
		hc.trigger(HookRegistry.HOOK_ON_ATTACK_START, 0, ctx)
		var base = hc.trigger(HookRegistry.HOOK_CALC_BASE, source.base_strength, ctx)
		base = int(hc.trigger(HookRegistry.HOOK_CALC_MULT, int(base), ctx))
		var add = hc.trigger(HookRegistry.HOOK_CALC_ADD, 0, ctx)
		var raw = int(base) + int(add)
		var final_dmg = hc.trigger(HookRegistry.HOOK_CALC_FINAL, raw, ctx)
		hc.trigger(HookRegistry.HOOK_ON_ATTACK_HIT, final_dmg, {"hit_index": 0})
		if target is EnemyUnit:
			var actual = target.take_damage(final_dmg, ctx.get("ignore_block", false))
			ui_controller.update_single_enemy(target)
			ui_controller.show_damage_number(target, actual)
		elif target is PlayerManager:
			var actual = target.take_damage(final_dmg)
			ui_controller.show_damage_number(target, actual)
		hc.trigger(HookRegistry.HOOK_ON_ATTACK_END, 0, ctx)
		return
	if hc:
		var ctx: Dictionary = {}
		hc.trigger(HookRegistry.HOOK_ON_ATTACK_START, base_damage, ctx)
		var hit_value = hc.trigger(HookRegistry.HOOK_CALC_BASE, base_damage, ctx)
		hit_value = hc.trigger(HookRegistry.HOOK_CALC_MULT, hit_value, ctx)
		hit_value = hc.trigger(HookRegistry.HOOK_CALC_ADD, hit_value, ctx)
		hit_value = hc.trigger(HookRegistry.HOOK_CALC_FINAL, hit_value, ctx)
		hit_value = hc.trigger(HookRegistry.HOOK_ON_ATTACK_HIT, hit_value, {"hit_index": 0})
		if target is PlayerManager:
			var actual = target.take_damage(hit_value)
			ui_controller.show_damage_number(target, actual)
		hc.trigger(HookRegistry.HOOK_ON_ATTACK_END, 0, ctx)
		return
	var actual = target.take_damage(base_damage)
	ui_controller.show_damage_number(target, actual)

func _tick_buffs_on_turn_end(target) -> void:
	if target.has_method("get") and target.get("buff_manager"):
		for effect in target.buff_manager.tick_buffs("on_turn_end"):
			_apply_tick_effect(target, effect)

func _execute_enemy_turns() -> void:
	await get_tree().create_timer(0.3).timeout
	state_machine.change_state(StateMachine.BattleState.TURN_END)


func _tick_buffs_on_turn_start(target) -> void:
	if target.has_method("get") and target.get("buff_manager"):
		for effect in target.buff_manager.tick_buffs("on_turn_start"):
			_apply_tick_effect(target, effect)

func _apply_tick_effect(target, effect: Dictionary) -> void:
	var effect_type = effect.get("type", "")
	var value = effect.get("value", 0)
	var stacks = effect.get("stacks", 1)
	match effect_type:
		"damage":
			if target is PlayerManager:
				target.take_damage(value * stacks)
			elif target is EnemyUnit:
				target.take_damage(value * stacks)
		"heal":
			if target is PlayerManager:
				target.heal(value * stacks)
			elif target is EnemyUnit:
				target.heal(value * stacks)

func play_card(card: CardData, target = null) -> bool:
	if not state_machine.is_player_turn():
		return false
	# 出牌条件检查（如逆流：生命低于最大10%才可打出）
	if not card.can_play(player_manager):
		ui_controller.show_state_message("条件不满足，无法打出：%s" % card.name, 1.2)
		return false
	# 能量检查
	if not player_manager.can_afford(card.cost):
		ui_controller.show_state_message("能量不足，无法打出：%s" % card.name, 1.2)
		return false
	var target_to_use = target
	if card.target_type == "self":
		target_to_use = player_manager
	elif card.target_type == "single_enemy" and target == null:

		return false
	if card.target_type == "single_enemy" and target_to_use == null:
		return false
	state_machine.change_state(StateMachine.BattleState.RESOLVING)
	player_manager.spend_energy(card.cost)
	effect_resolver.resolve_effects(card.effects, player_manager, target_to_use)
	card_system.play_card(card, target_to_use)
	_update_player_ui()
	await get_tree().create_timer(0.3).timeout
	if not state_machine.is_battle_active():
		return true
	if not _check_battle_end_state():
		state_machine.change_state(StateMachine.BattleState.PLAYER_TURN)
	return true

func end_player_turn() -> void:
	if not state_machine.is_player_turn():
		return
	sync_player_stats_to_gamedata()
	state_machine.change_state(StateMachine.BattleState.ENEMY_TURN)

func _on_card_played(card: CardData, _target) -> void:
	if not ui_controller.is_card_select_active():
		ui_controller.remove_card_from_hand(card)
	if GameData:
		GameData.record_card_played()

func _on_hand_changed(hand: Array) -> void:
	ui_controller.update_hand_display(hand)

func _on_deck_count_changed(draw_count: int, discard_count: int) -> void:
	ui_controller.update_deck_info(draw_count, discard_count)

func _on_enemy_died(_enemy: EnemyUnit) -> void:
	ui_controller.update_enemy_display(enemy_system.get_alive_enemies())

func _on_enemy_damaged(enemy: EnemyUnit, amount: int) -> void:
	ui_controller.update_single_enemy(enemy)
	ui_controller.show_damage_number(enemy, amount)
	if GameData:
		GameData.record_damage_dealt(amount)

## 治疗结算 → 绿色飘字
func _on_healing_done(target, amount: int) -> void:
	if ui_controller:
		ui_controller.show_damage_number(target, amount, "heal")

## 护甲获得结算 → 蓝色飘字
func _on_block_gained(target, amount: int) -> void:
	if ui_controller:
		ui_controller.show_damage_number(target, amount, "block")

func _on_all_enemies_defeated() -> void:
	if state_machine.is_battle_active():
		state_machine.change_state(StateMachine.BattleState.VICTORY)

func _on_deck_exhausted() -> void:
	# 遗物"终末轮回"效果②生效后：失败条件改为"卡组为空时进行抽卡"
	if player_manager.relic_manager and player_manager.relic_manager.is_awakened("immortal_cycle"):
		if state_machine.is_battle_active():
			player_manager.die()

func _on_player_hp_changed(current: int, _maximum: int) -> void:
	_update_player_ui()
	if GameData:
		GameData.player_current_hp = current

func _on_player_block_changed(_amount: int) -> void:
	_update_player_ui()

func _on_player_died() -> void:
	if state_machine.is_battle_active():
		state_machine.change_state(StateMachine.BattleState.DEFEAT)

func _on_counter_damage(amount: int) -> void:
	var target = player_manager.selected_target
	if target == null or not target.is_alive():
		for e in enemy_system.get_alive_enemies():
			target = e
			break
	if target and target.is_alive():
		var actual = target.take_damage(amount)
		ui_controller.update_single_enemy(target)
		ui_controller.show_damage_number(target, actual)
		ui_controller.show_state_message("招架反击! 造成 %d 伤害" % actual, 1.2)

func _update_player_ui() -> void:
	if not ui_controller:
		return
	ui_controller.update_player_display(player_manager.current_hp, player_manager.max_hp, player_manager.block)
	ui_controller.update_player_stats_info(player_manager)
	ui_controller.update_player_buff_bar(player_manager)


func _update_initial_ui() -> void:
	ui_controller.update_enemy_display(enemy_system.get_all_enemies())
	_update_player_ui()
	ui_controller.update_deck_info(card_system.get_draw_pile_count(), card_system.get_discard_pile_count())

func _on_ui_card_clicked(card: CardData, card_node: Control) -> void:
	if card == null or ui_controller.is_card_select_active():
		return
	# 玩家选牌阶段：点击手牌装载到骰子
	if state_machine.is_player_select():
		if ui_controller.has_active_dice():
			ui_controller.load_card_to_dice(card, card_node)
			_update_new_flow_hud()
		return


func _on_ui_card_played(card: CardData, target) -> void:
	if card == null:
		return
	# 玩家选牌阶段：装载到骰子（而非直接打出）
	if state_machine.is_player_select():
		if ui_controller.has_active_dice():
			var card_node = ui_controller.get_card_node(card)
			ui_controller.load_card_to_dice(card, card_node)
			_update_new_flow_hud()
		else:
			pass

func _on_ui_card_cancelled(card: CardData) -> void:

	ui_controller.clear_target_highlights()

func _on_ui_card_dropped(card: CardData, target) -> void:
	if card == null:
		return
	# 打出时确保箭头与目标高亮彻底清理（防止箭头残留）
	if ui_controller:
		ui_controller.drag_arrow.hide_arrow()
		ui_controller.clear_target_highlights()
	var card_node = ui_controller.get_card_node(card) if ui_controller else null
	if target == null:
		if card_node and card_node.has_method("reset_position"):
			card_node.reset_position()
		return
	# 玩家选牌阶段，装载到骰子
	if state_machine.is_player_select():
		if ui_controller.has_active_dice():
			ui_controller.load_card_to_dice(card, card_node)
			_update_new_flow_hud()
		else:
			if card_node and card_node.has_method("reset_position"):
				card_node.reset_position()



func _on_ui_enemy_selected(enemy: EnemyUnit) -> void:
	player_manager.selected_target = enemy
	if ui_controller:
		ui_controller.clear_target_highlights()

func _on_ui_end_turn_clicked() -> void:
	# 回合准备阶段（按下"回合准备"→投骰+敌人意图）
	if state_machine.is_turn_prepare():
		on_turn_prepare_clicked()
		return
	# 玩家选牌阶段（按下"回合开始"→结算）
	if state_machine.is_player_select():
		on_turn_start_clicked()
		return
	end_player_turn()

func get_tree():
	return Engine.get_main_loop()
## ==========================================
## B4: 同时出牌+速度排序结算
## ==========================================

## 槽位出牌列表（每回合收集双方所有槽位的出牌）
var _pending_plays: Array = []


## 玩家槽位速度（回合开始掷骰分配）
var _player_slot_speeds: Array = []
## 敌人槽位速度：{enemy_index: [speed_per_slot]}
var _enemy_slot_speeds: Dictionary = {}
## 敌人卡组CardSystem：{enemy_index: CardSystem}
var _enemy_card_systems: Dictionary = {}

## 回合开始时为所有槽位掷速度骰
func _roll_all_speeds() -> void:
	_player_slot_speeds.clear()
	for i in player_manager.slots:
		_player_slot_speeds.append(BattleRules.roll_speed(player_manager.speed))
	_enemy_slot_speeds.clear()
	for enemy_idx in enemy_system.enemies.size():
		var enemy = enemy_system.enemies[enemy_idx]
		if enemy.is_dead:
			continue
		var speeds: Array = []
		for i in enemy.slots:
			speeds.append(BattleRules.roll_speed(enemy.speed))
		_enemy_slot_speeds[enemy_idx] = speeds

## 添加一个槽位出牌到待结算列表
func _add_pending_play(card: CardData, source, target, speed: int, is_player: bool, slot_index: int, enemy_index: int = 0, target_dice = null) -> void:
	_pending_plays.append({
		"card": card,
		"source": source,
		"target": target,
		"target_dice": target_dice,
		"speed": speed,
		"is_player": is_player,
		"slot_index": slot_index,
		"enemy_index": enemy_index,
	})

## 速度排序结算：对拼抵消 + 未连线按速度↓排序依次执行
func _resolve_all_plays() -> void:
	# 1. 检测对拼对（双向连线）和未连线的play
	var clash_pairs: Array = []  # [[play_a, play_b], ...]
	var unlinked: Array = []
	var used: Dictionary = {}
	for i in _pending_plays.size():
		if used.has(i):
			continue
		var play_a = _pending_plays[i]
		if play_a.target_dice == null:
			unlinked.append(play_a)
			used[i] = true
			continue
		var found_pair := false
		for j in range(i + 1, _pending_plays.size()):
			if used.has(j):
				continue
			if _is_clash_pair(play_a, _pending_plays[j]):
				# 双方都无伤害不进入对拼流程，各自按速度单独结算
				if _extract_damage_value(play_a.card) == 0 and _extract_damage_value(_pending_plays[j].card) == 0:
					continue
				clash_pairs.append([play_a, _pending_plays[j]])
				used[i] = true
				used[j] = true
				found_pair = true
				break
		if not found_pair:
			unlinked.append(play_a)
			used[i] = true
	# 1.5 检测单向拦截对（高速方指向低速方，强制对拼）
	var intercept_used: Dictionary = {}
	var new_unlinked: Array = []
	for i in unlinked.size():
		if intercept_used.has(i):
			continue
		var play_a = unlinked[i]
		var found_intercept := false
		if play_a.target_dice != null:
			for j in range(i + 1, unlinked.size()):
				if intercept_used.has(j):
					continue
				var play_b = unlinked[j]
				if _is_intercept_pair(play_a, play_b):
					# 双方都无伤害不拦截（无抵消意义）
					if _extract_damage_value(play_a.card) == 0 and _extract_damage_value(play_b.card) == 0:
						continue
					# self类型卡牌保持原target（自己），不改为拦截方
					if play_b.card.target_type != "self":
						play_b.target = play_a.source
					clash_pairs.append([play_a, play_b])
					intercept_used[i] = true
					intercept_used[j] = true
					found_intercept = true
					print("[CLASH] intercept: %s(spd=%d) intercepts %s(spd=%d)" % [play_a.card.name, play_a.speed, play_b.card.name, play_b.speed])
					break
				elif _is_intercept_pair(play_b, play_a):
					if _extract_damage_value(play_a.card) == 0 and _extract_damage_value(play_b.card) == 0:
						continue
					# self类型卡牌保持原target（自己），不改为拦截方
					if play_a.card.target_type != "self":
						play_a.target = play_b.source
					clash_pairs.append([play_b, play_a])
					intercept_used[i] = true
					intercept_used[j] = true
					found_intercept = true
					print("[CLASH] intercept: %s(spd=%d) intercepts %s(spd=%d)" % [play_b.card.name, play_b.speed, play_a.card.name, play_a.speed])
					break
		if not found_intercept:
			new_unlinked.append(play_a)
			intercept_used[i] = true
	unlinked = new_unlinked
	print("[CLASH] clash_pairs=%d unlinked=%d total_plays=%d" % [clash_pairs.size(), unlinked.size(), _pending_plays.size()])
	for pair in clash_pairs:
		var pa = pair[0]
		var pb = pair[1]
		print("[CLASH] pair: %s(dmg=%d,spd=%d,is_player=%d) vs %s(dmg=%d,spd=%d,is_player=%d)" % [pa.card.name, _extract_damage_value(pa.card), pa.speed, int(pa.is_player), pb.card.name, _extract_damage_value(pb.card), pb.speed, int(pb.is_player)])
	for play in unlinked:
		print("[CLASH] unlinked: %s(dmg=%d,spd=%d,is_player=%d target_dice=%s)" % [play.card.name, _extract_damage_value(play.card), play.speed, int(play.is_player), str(play.target_dice)])
	# 2. 构建执行列表（对拼对+未连线），按最高速度↓排序
	# 无伤害unlinked卡牌（block/heal等防御效果）优先执行（sort_speed=999），确保在伤害结算前生效
	var exec_list: Array = []
	for pair in clash_pairs:
		exec_list.append({"type": "clash", "plays": pair, "sort_speed": max(pair[0].speed, pair[1].speed)})
	for play in unlinked:
		var dmg = _extract_damage_value(play.card)
		var sp = 999 if dmg == 0 else play.speed
		exec_list.append({"type": "single", "plays": [play], "sort_speed": sp})
	exec_list.sort_custom(func(a, b): return a.sort_speed > b.sort_speed)
	# 3. 依次执行
	var battle_ended := false
	for item in exec_list:
		var plays: Array = item.plays
		# 检查是否需要结算
		var should_resolve := not battle_ended
		if should_resolve:
			for play in plays:
				if play.source is PlayerManager and play.source.is_dead:
					should_resolve = false
				elif play.source is EnemyUnit and play.source.is_dead:
					should_resolve = false
				elif play.target is EnemyUnit and play.target.is_dead:
					should_resolve = false
				elif play.target is PlayerManager and play.target.is_dead:
					should_resolve = false
		if should_resolve:
			if item.type == "clash":
				await _resolve_clash_pair(plays[0], plays[1])
			else:
				await _resolve_single_play(plays[0])
		# 回收卡牌
		for play in plays:
			_recycle_play_card(play)
		if not battle_ended:
			battle_ended = _check_battle_end_state()
	_update_player_ui()
	_pending_plays.clear()


## 判断两个play是否双向连线（对拼对）
func _is_clash_pair(a: Dictionary, b: Dictionary) -> bool:
	if a.target_dice == null or b.target_dice == null:
		return false
	# a指向b的骰子，b指向a的骰子
	var a_to_b: bool = false
	var b_to_a: bool = false
	if a.is_player and not b.is_player:
		a_to_b = (not a.target_dice.is_player) and a.target_dice.enemy_index == b.enemy_index and a.target_dice.slot_index == b.slot_index
		b_to_a = (b.target_dice.is_player) and b.target_dice.slot_index == a.slot_index
	elif b.is_player and not a.is_player:
		a_to_b = (not b.target_dice.is_player) and b.target_dice.enemy_index == a.enemy_index and b.target_dice.slot_index == a.slot_index
		b_to_a = (a.target_dice.is_player) and a.target_dice.slot_index == b.slot_index
	return a_to_b and b_to_a


## 判断a是否单向拦截b（a指向b的骰子且a速度>b速度）
func _is_intercept_pair(a: Dictionary, b: Dictionary) -> bool:
	if a.target_dice == null:
		return false
	if a.speed <= b.speed:
		return false
	# a指向b的骰子
	if a.is_player and not b.is_player:
		return (not a.target_dice.is_player) and a.target_dice.enemy_index == b.enemy_index and a.target_dice.slot_index == b.slot_index
	elif not a.is_player and b.is_player:
		return (a.target_dice.is_player) and a.target_dice.slot_index == b.slot_index
	return false


## 提取卡牌的伤害值（取第一个damage效果的value）
func _extract_damage_value(card: CardData) -> int:
	for e in card.effects:
		if e.get("effect_type", "") == "damage":
			return int(e.get("value", 0))
	return 0


## 深拷贝effects并覆盖damage值
func _clone_effects_with_damage_override(card: CardData, new_dmg: int) -> Array:
	var cloned: Array = []
	for e in card.effects:
		var copy = e.duplicate()
		if copy.get("effect_type", "") == "damage":
			copy["value"] = new_dmg
		cloned.append(copy)
	return cloned


## 结算单个play（未连线，正常执行）
func _resolve_single_play(play: Dictionary) -> void:
	var card: CardData = play.card
	var source = play.source
	var target = play.target
	if ui_controller:
		await ui_controller.show_resolve_animation(card, source is PlayerManager, _get_effect_sources(card, source, target), play.slot_index, play.get("enemy_index", -1))
	var results = effect_resolver.resolve_effects(card.effects, source, target)
	for r in results:
		if r is Dictionary and r.get("pending", false):
			await effect_resolver.pending_effect_completed
			break
	if ui_controller:
		if source is PlayerManager:
			_update_player_ui()
		elif source is EnemyUnit:
			ui_controller.update_single_enemy(source)


## 结算对拼对（伤害抵消，双方同时结算）
func _resolve_clash_pair(play_a: Dictionary, play_b: Dictionary) -> void:
	var dmg_a = _extract_damage_value(play_a.card)
	var dmg_b = _extract_damage_value(play_b.card)
	# 伤害抵消：高伤害方实际造成 (高-低)，低伤害方伤害为0
	var actual_dmg_a := 0
	var actual_dmg_b := 0
	if dmg_a > dmg_b:
		actual_dmg_a = dmg_a - dmg_b
	elif dmg_b > dmg_a:
		actual_dmg_b = dmg_b - dmg_a
	print("[CLASH] resolve: %s(dmg=%d→%d) vs %s(dmg=%d→%d)" % [play_a.card.name, dmg_a, actual_dmg_a, play_b.card.name, dmg_b, actual_dmg_b])
	# 同时播放两张卡的结算动画（左右并排）
	if ui_controller:
		await ui_controller.show_clash_resolve_animation(
			play_a.card, play_b.card,
			play_a.source is PlayerManager, play_b.source is PlayerManager,
			_get_effect_sources(play_a.card, play_a.source, play_a.target),
			_get_effect_sources(play_b.card, play_b.source, play_b.target),
			play_a.slot_index, play_b.slot_index,
			play_a.get("enemy_index", -1), play_b.get("enemy_index", -1)
		)
	# 效果依次执行（会改变HP等状态，有先后）：一方无伤害时先结算无伤害方效果，再结算有伤害方伤害；双方都有伤害按速度排序
	var ordered: Array = [play_a, play_b]
	var ordered_dmg: Array = [actual_dmg_a, actual_dmg_b]
	if dmg_a == 0 and dmg_b > 0:
		ordered = [play_a, play_b]
		ordered_dmg = [actual_dmg_a, actual_dmg_b]
	elif dmg_b == 0 and dmg_a > 0:
		ordered = [play_b, play_a]
		ordered_dmg = [actual_dmg_b, actual_dmg_a]
	elif play_b.speed > play_a.speed:
		ordered = [play_b, play_a]
		ordered_dmg = [actual_dmg_b, actual_dmg_a]
	for i in range(ordered.size()):
		var play = ordered[i]
		var actual_dmg: int = ordered_dmg[i]
		var card: CardData = play.card
		var source = play.source
		var target = play.target
		if source is PlayerManager and source.is_dead:
			continue
		if source is EnemyUnit and source.is_dead:
			continue
		if target is EnemyUnit and target.is_dead:
			continue
		if target is PlayerManager and target.is_dead:
			continue
		var effects_to_use = _clone_effects_with_damage_override(card, actual_dmg)
		var results = effect_resolver.resolve_effects(effects_to_use, source, target)
		for r in results:
			if r is Dictionary and r.get("pending", false):
				await effect_resolver.pending_effect_completed
				break
		if ui_controller:
			if source is PlayerManager:
				_update_player_ui()
			elif source is EnemyUnit:
				ui_controller.update_single_enemy(source)


## 回收已打出的卡牌到牌库
func _recycle_play_card(play: Dictionary) -> void:
	var card: CardData = play.card
	var source = play.source
	var target = play.target
	if source is PlayerManager:
		card_system.recycle_played_card(card, target)
	elif source is EnemyUnit:
		var e_idx: int = play.enemy_index
		var e_cs = _enemy_card_systems.get(e_idx)
		if e_cs:
			e_cs.play_card(card, target)



## B4: 获取对该卡牌效果产生影响的来源标注（buff/遗物等）
## 返回格式：["力量：伤害+2", "易伤：受到伤害×1.5", ...]
func _get_effect_sources(card: CardData, source, target) -> Dictionary:
	var has_damage := false
	var has_block := false
	for effect in card.effects:
		var et = effect.get("effect_type", "")
		if et in ["damage", "damage_if_debuff", "damage_if_kill_max_hp", "damage_and_stun_intent", "contract"]:
			has_damage = true
		if et == "block":
			has_block = true
	var player_sources: Array = []
	var enemy_sources: Array = []
	var src_bm = _get_buff_manager(source)
	var tgt_bm = _get_buff_manager(target)
	if source is PlayerManager:
		if src_bm:
			player_sources.append_array(src_bm.get_source_annotations(has_damage, has_block, true))
		if tgt_bm:
			enemy_sources.append_array(tgt_bm.get_source_annotations(has_damage, has_block, false))
	else:
		if src_bm:
			enemy_sources.append_array(src_bm.get_source_annotations(has_damage, has_block, true))
		if tgt_bm:
			player_sources.append_array(tgt_bm.get_source_annotations(has_damage, has_block, false))
	return {"player": player_sources, "enemy": enemy_sources}



func _get_buff_manager(unit) -> BuffManager:
	if unit is PlayerManager: return unit.buff_manager
	if unit is EnemyUnit: return unit.buff_manager
	return null
