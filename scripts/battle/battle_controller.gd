class_name BattleController

## 本次结算的钩子调用缓冲（HookChain.trigger 往里记；这里负责 begin/end 与取快照）
const HookCallLogScript := preload("res://scripts/effects/hook_call_log.gd")
## 单张结算的钩子面板（对拼那套在 ClashShow 里；面板本体同一份）
const HookLogPanelScript := preload("res://scripts/ui/hook_log_panel.gd")
## 结算预演（先算后播）：只算不应用，产出面板条目（见该文件头注释）
const SettlePreviewScript := preload("res://scripts/effects/settle_preview.gd")

var state_machine: StateMachine
var card_system: CardSystem
var enemy_system: EnemySystem
var player_manager: PlayerManager
var effect_resolver: EffectResolver
var ui_controller: UIController

var card_database: CardDatabase
var enemy_database: EnemyDatabase
var rules: BattleRules
var hook_chain: HookChain          ## 流程级钩子链（流程钩子注入点：抽牌数/牌组耗尽/胜利等）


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
	card_system = CardSystem.new()
	card_system.max_hand_size = rules.max_hand_size
	enemy_system = EnemySystem.new()
	player_manager = PlayerManager.new(rules.initial_max_hp)
	effect_resolver = EffectResolver.new()
	card_database = GameData.card_database
	enemy_database = GameData.enemy_database
	hook_chain = HookChain.new()

func _connect_signals() -> void:
	state_machine.state_enter.connect(_on_state_enter)

	card_system.card_played.connect(_on_card_played)
	card_system.hand_changed.connect(_on_hand_changed)
	card_system.deck_count_changed.connect(_on_deck_count_changed)
	enemy_system.enemy_died.connect(_on_enemy_died)
	enemy_system.enemy_damaged.connect(_on_enemy_damaged)
	enemy_system.enemy_blocked.connect(_on_enemy_blocked)
	effect_resolver.healing_done.connect(_on_healing_done)
	effect_resolver.block_gained.connect(_on_block_gained)
	enemy_system.all_enemies_defeated.connect(_on_all_enemies_defeated)
	card_system.deck_exhausted.connect(_on_deck_exhausted)
	player_manager.hp_changed.connect(_on_player_hp_changed)
	player_manager.block_changed.connect(_on_player_block_changed)
	player_manager.player_died.connect(_on_player_died)

	player_manager.player_damaged.connect(_on_player_damaged)
	player_manager.blocked.connect(_on_player_blocked)

func _on_player_damaged(amount: int) -> void:
	if ui_controller:
		ui_controller.show_damage_number(player_manager, amount)
		ui_controller.flash_player_area(amount)

func _on_player_blocked(amount: int) -> void:
	if ui_controller:
		ui_controller.show_block_effect(player_manager, amount)

func _on_enemy_blocked(enemy: EnemyUnit, amount: int) -> void:
	if ui_controller:
		ui_controller.show_block_effect(enemy, amount)

func setup_battle(root_node: Control, initial_deck: Array = [], enemies: Array = []) -> void:
	# 跨战斗清掉上一次结算的钩子调用记录（本次战斗的每次结算会各自 begin）
	HookCallLogScript.clear()
	ui_controller = UIController.new(root_node)
	ui_controller.battle_controller = self
	ui_controller.player_manager = player_manager
	_connect_ui_signals()
	card_system.initialize_deck(initial_deck)
	effect_resolver.card_system = card_system
	effect_resolver.ui_controller = ui_controller
	effect_resolver.pending_plays = _pending_plays
	effect_resolver.battle_controller = self
	# 时点 battle.start.pre：注入属性之前（§6.1）
	HookRegistry.trigger_timing(hook_chain, HookRegistry.TIMING_BATTLE_START_PRE, 0, {"player": player_manager})
	player_manager.max_hp = GameData.player_max_hp
	player_manager.current_hp = GameData.player_current_hp
	# 属性战斗前注入（见 doc/battle-rules.md §8-2 / doc/attributes.md §3.1）
	player_manager.max_energy = GameData.player_max_energy
	player_manager.energy = player_manager.max_energy
	player_manager.energy_regen = GameData.player_energy_regen
	player_manager.slots = GameData.player_slots
	player_manager.speed_min = GameData.player_speed_min
	player_manager.speed_max = GameData.player_speed_max

	# 加载遗物（规则改变来源）并注入战斗上下文
	_load_player_relics()
	# 加载被动（= 常驻 buff；玩家默认无被动，见 doc/passives.md §8）
	_load_player_passives()
	# 添加敌人：支持 EnemyData（无坐标，自动水平布局）或 Dictionary（带id+x+y坐标）
	const CENTER_X := 130.0  # (320-60)/2
	const CENTER_Y := 90.0  # 脚底 320（带内近处；110 + 90 + 120）
	const ENEMY_SPACING := 110.0  # 多敌人水平间距（参考精英战斗坐标 75/185）
	# 预计算无坐标（EnemyData）敌人的水平布局，避免多个敌人重叠在同一位置
	var no_coord_count := 0
	for enemy_entry in enemies:
		if enemy_entry is EnemyData:
			no_coord_count += 1
	var no_coord_index := 0
	for enemy_entry in enemies:
		if enemy_entry is EnemyData:
			var unit = enemy_system.add_enemy(enemy_entry)
			if no_coord_count <= 1:
				unit.position_x = CENTER_X
			else:
				var total_width = (no_coord_count - 1) * ENEMY_SPACING
				unit.position_x = CENTER_X - total_width / 2.0 + no_coord_index * ENEMY_SPACING
			unit.position_y = CENTER_Y
			no_coord_index += 1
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
	player_manager.relic_manager.register_flow_hooks()

## 从 GameData 加载玩家被动：被动 = 常驻 buff（doc/passives.md §8）
## 遍历 GameData.player_passives → 查 PassiveDatabase → 挂到玩家的 BuffManager；没有被动时什么都不做
func _load_player_passives() -> void:
	if GameData == null:
		return
	var passive_db = GameData.passive_database
	if passive_db == null:
		return
	# 被动可能声明流程级钩子（抽牌数/牌组耗尽/胜利）：把战斗上下文与流程链交给 BuffManager
	player_manager.buff_manager.battle_controller = self
	player_manager.buff_manager.flow_hook_chain = hook_chain
	for passive_id in GameData.get_passive_ids():
		var passive = passive_db.get_passive(str(passive_id))
		if passive == null:
			push_warning("BattleController: 未知被动 '%s'（data/passives/ 里没有）" % str(passive_id))
			continue
		player_manager.buff_manager.apply_buff(passive)

func start_battle() -> void:
	_update_initial_ui()
	_init_enemy_card_systems()
	_on_battle_init()
	_on_battle_start()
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
		# 时点 battle.victory.pre：判定之前（§6.1）
		HookRegistry.trigger_timing(hook_chain, HookRegistry.TIMING_BATTLE_VICTORY_PRE, 0, {"reason": ctx.reason})
		state_machine.change_state(StateMachine.BattleState.VICTORY)
	elif ctx.result == "defeat":
		# 时点 battle.defeat.pre：判定之前（§6.1）
		HookRegistry.trigger_timing(hook_chain, HookRegistry.TIMING_BATTLE_DEFEAT_PRE, 0, {"reason": ctx.reason})
		state_machine.change_state(StateMachine.BattleState.DEFEAT)
	return true

func _on_state_enter(state: int) -> void:
	match state:
		StateMachine.BattleState.INIT: _on_battle_init()
		StateMachine.BattleState.DRAW_PHASE: _on_draw_phase()
		StateMachine.BattleState.TURN_PREPARE: _on_turn_prepare_phase()
		StateMachine.BattleState.ENEMY_SELECT: _on_enemy_select_phase()
		StateMachine.BattleState.PLAYER_SELECT: _on_player_select_phase()
		StateMachine.BattleState.RESOLVING: _on_resolving_phase()
		StateMachine.BattleState.TURN_END: _on_turn_end_phase()
		StateMachine.BattleState.VICTORY: _on_victory()
		StateMachine.BattleState.DEFEAT: _on_defeat()

func _on_battle_init() -> void:
	is_first_turn = true
	is_discard_phase = false

## 战斗开始：只发生一次，在回合循环之外 —— 钩子点 + 双方起手抽牌 + 固有牌入手
func _on_battle_start() -> void:
	# 时点 battle.start.main：抽初始手牌、遗物生效（§6.1）
	HookRegistry.trigger_timing(hook_chain, HookRegistry.TIMING_BATTLE_START_MAIN, 0, {})
	hook_chain.trigger(HookRegistry.HOOK_BATTLE_START, 0, {})
	# 玩家：固有牌先入手（不占起手抽牌数），再抽起手
	_pull_innate_to_hand()
	var player_draw = int(hook_chain.trigger(HookRegistry.HOOK_ON_DRAW_COUNT, rules.initial_draw_count, {"hand_size": card_system.hand.size(), "max_hand_size": card_system.max_hand_size}))
	card_system.draw_cards(player_draw)
	# 敌人：每个敌人各抽一份起手（与玩家对称；之后每回合只抽 turn_draw_count）
	for enemy_idx in enemy_system.enemies.size():
		var enemy = enemy_system.enemies[enemy_idx]
		if enemy.is_dead:
			continue
		var enemy_cs = _enemy_card_systems.get(enemy_idx)
		if enemy_cs == null:
			enemy_cs = CardSystem.new()
			enemy_cs.initialize_deck(_get_enemy_deck(enemy))
			_enemy_card_systems[enemy_idx] = enemy_cs
		enemy_cs.draw_cards(rules.initial_draw_count)
	# 时点 battle.start.post：起手已发完，即将进入第一次回合开始（§6.1）
	HookRegistry.trigger_timing(hook_chain, HookRegistry.TIMING_BATTLE_START_POST, 0, {})

## 固有牌（Innate）：开局从抽牌堆抓进手牌，不占起手抽牌数
func _pull_innate_to_hand() -> void:
	var innate_cards: Array = []
	for i in range(card_system.draw_pile.size() - 1, -1, -1):
		if card_system.draw_pile[i].has_tag("Innate"):
			innate_cards.append(card_system.draw_pile.pop_at(i))
	for card in innate_cards:
		card_system.hand.append(card)
		card_system.card_drawn.emit(card)
	if innate_cards.size() > 0:
		card_system.hand_changed.emit(card_system.hand)

func _on_draw_phase() -> void:
	player_manager.reset_block()
	enemy_system.reset_all_block()
	# 时点 round.start.pre：回能量之前（§6.1）
	HookRegistry.trigger_timing(hook_chain, HookRegistry.TIMING_ROUND_START_PRE, 0, {"first_turn": is_first_turn})
	if not is_first_turn:
		player_manager.regen_energy()
		# 敌人也恢复能量
		for enemy in enemy_system.get_alive_enemies():
			enemy.regen_energy()
	# 时点 round.start.main：回能量 + 结算下回合队列（§6.1）
	HookRegistry.trigger_timing(hook_chain, HookRegistry.TIMING_ROUND_START_MAIN, 0, {})
	# 回合开始：回能量之后、抽牌之前，统一结算"下回合结算队列"（退款 / 下回合 +N 能量 / 下回合 buff）
	_settle_next_turn_queue()
	# on_turn_start buff tick（再生等）：能量恢复后、抽牌前触发
	_tick_buffs_on_turn_start(player_manager)
	for enemy in enemy_system.get_alive_enemies():
		_tick_buffs_on_turn_start(enemy)
	# 每回合开始固定抽 turn_draw_count：起手 5 已由 _on_battle_start() 发过，
	# 回合开始照常抽，所以首回合手牌是 initial_draw_count + turn_draw_count（5+1=6）
	var draw_count = rules.turn_draw_count
	# 流程钩子：抽牌数可被遗物/buff 修正（终末轮回觉醒后抽到满手注入点）
	draw_count = int(hook_chain.trigger(HookRegistry.HOOK_ON_DRAW_COUNT, draw_count, {"hand_size": card_system.hand.size(), "max_hand_size": card_system.max_hand_size}))
	# is_first_turn 现在只剩"首回合不回能量"一个用途
	is_first_turn = false
	# 每回合开始必定抽 1 张（游戏王模式）；新流程不弃牌，手牌跨回合保留
	card_system.draw_cards(draw_count)
	# 时点 round.start.post：回能量之后、行动规划之前（§6.1）
	HookRegistry.trigger_timing(hook_chain, HookRegistry.TIMING_ROUND_START_POST, 0, {})
	turn_changed.emit(true)
	# 清除上回合的敌人意图显示
	if ui_controller:
		ui_controller.clear_all_enemy_intents()
	if not _check_battle_end_state():
		state_machine.change_state(StateMachine.BattleState.TURN_PREPARE)


func _on_resolving_phase() -> void:
	ui_controller.set_interactive(false)
	ui_controller.deactivate_dice_and_hide_hand()
	# 结算中：按钮灰色不可用
	ui_controller.show_end_turn_button("回合开始", false)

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
		# 敌人抽牌与玩家对称：起手已在 _on_battle_start() 抽过，这里每回合固定抽 turn_draw_count
		# 手牌跨回合保留，使"断续航"（没牌/没能量=不出牌）对敌人成立
		var enemy_draw_count = rules.turn_draw_count
		enemy_cs.draw_cards(enemy_draw_count)
		var ai = EnemyAI.create_for(enemy.data)
		var plays = ai.decide_plays(enemy, enemy_idx, enemy_cs, player_manager, enemy_system.enemies)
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
	# 时点 act.start.pre：点"开始"之后、扣能量之前（§6.1）
	HookRegistry.trigger_timing(hook_chain, HookRegistry.TIMING_ACT_START_PRE, 0, {"slot_plays": slot_plays.size()})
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
	# 时点 act.start.main：扣能量、锁定出牌（§6.1）
	HookRegistry.trigger_timing(hook_chain, HookRegistry.TIMING_ACT_START_MAIN, 0, {"pending_plays": _pending_plays.size()})
	state_machine.change_state(StateMachine.BattleState.RESOLVING)
	# 时点 act.start.post：进入结算排序（§6.1）
	HookRegistry.trigger_timing(hook_chain, HookRegistry.TIMING_ACT_START_POST, 0, {})
	await _resolve_all_plays()
	# 结算后释放骰子卡牌节点
	if ui_controller:
		ui_controller.clear_dice_card_nodes()
	if not _check_battle_end_state():
		state_machine.change_state(StateMachine.BattleState.TURN_END)

## B4: 获取敌人卡组：优先读 enemy.data.deck 数组（专属卡组），缺省/空 → 回退默认卡组
func _get_enemy_deck(enemy: EnemyUnit) -> Array:
	var db = GameData.card_database
	if enemy != null and enemy.data != null and enemy.data.deck is Array and not enemy.data.deck.is_empty():
		return db.create_deck(enemy.data.deck)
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
	if not state_machine.is_battle_active() or _check_battle_end_state():
		return
	state_machine.change_state(StateMachine.BattleState.DRAW_PHASE)


## ========== 下回合结算队列（§4.3 / §8-7 / §8-9） ==========
## 本回合产生、但要下回合才生效的东西一律进这里。条目只有两种类型：
##   {"unit": <PlayerManager|EnemyUnit>, "kind": "energy", "amount": int}
##   {"unit": <PlayerManager|EnemyUnit>, "kind": "buff", "buff_id": String, "stacks": int, "duration": int}
## 结算时机：回合开始、回能量之后、抽牌之前（_on_draw_phase → _settle_next_turn_queue()）；
## 按入队顺序结算，结算完清空。
var _next_turn_queue: Array = []

## 入队：该单位下回合回合开始时 +amount 能量
func queue_next_turn_energy(unit, amount: int) -> void:
	if unit == null or amount <= 0:
		return
	_next_turn_queue.append({"unit": unit, "kind": "energy", "amount": amount})

## 入队：该单位下回合回合开始时获得 buff（"下回合迅捷"这类走这个口）
func queue_next_turn_buff(unit, buff_id: String, stacks: int = 1, duration: int = 1) -> void:
	if unit == null or buff_id.is_empty():
		return
	_next_turn_queue.append({"unit": unit, "kind": "buff", "buff_id": buff_id, "stacks": stacks, "duration": duration})

## 只读：该单位下回合有多少点能量待结算（UI 读取用；本批只出接口，不画界面）
func get_pending_next_turn_energy(unit) -> int:
	var total := 0
	for entry in _next_turn_queue:
		if entry.get("unit") == unit and str(entry.get("kind", "")) == "energy":
			total += int(entry.get("amount", 0))
	return total

## 只读：该单位下回合会生效的 buff 列表（UI 画半透明"排队中"标记用）
## 返回 [{buff_id, stacks, duration}, ...]，按入队顺序
func get_pending_next_turn_buffs(unit) -> Array:
	var pending: Array = []
	for entry in _next_turn_queue:
		if entry.get("unit") == unit and str(entry.get("kind", "")) == "buff":
			pending.append({
				"buff_id": str(entry.get("buff_id", "")),
				"stacks": int(entry.get("stacks", 1)),
				"duration": int(entry.get("duration", 1)),
			})
	return pending

## 回合开始统一结算：先快照再清空，按入队顺序逐条生效
## （结算过程中新入队的条目留在队列里，等再下个回合，不会被本轮吃掉）
func _settle_next_turn_queue() -> void:
	if _next_turn_queue.is_empty():
		return
	var pending := _next_turn_queue.duplicate()
	_next_turn_queue.clear()
	for entry in pending:
		var unit = entry.get("unit")
		if unit == null or bool(unit.get("is_dead")):
			continue
		match str(entry.get("kind", "")):
			"energy":
				unit.restore_energy(int(entry.get("amount", 0)))
			"buff":
				_apply_pending_buff(unit, str(entry.get("buff_id", "")), int(entry.get("stacks", 1)), int(entry.get("duration", 1)))

## 施加队列里的 buff：配置仍从 EffectResolver 的 buff 工厂取（唯一配置来源），只覆盖持续时间
func _apply_pending_buff(unit, buff_id: String, stacks: int, duration: int) -> void:
	if effect_resolver == null or buff_id.is_empty():
		return
	var buff: BuffData = effect_resolver._create_buff_from_id(buff_id, stacks)
	if buff == null:
		return
	if duration > 0:
		buff.duration = duration
	if unit.has_method("apply_buff"):
		unit.apply_buff(buff)

## 跳过退款：牌没打出去（来源或目标已死）→ 玩家侧费用进下回合队列；敌人不退（见 §8-9）
func _refund_skipped_play(play: Dictionary) -> void:
	var source = play.get("source")
	if not (source is PlayerManager):
		return
	if source.is_dead:
		return
	var card = play.get("card")
	if card == null:
		return
	queue_next_turn_energy(source, int(card.cost))


## ========== 弃牌攻击（主动攻击） ==========

func _on_victory() -> void:
	# 时点 battle.victory.main：胜利结算（§6.1）
	HookRegistry.trigger_timing(hook_chain, HookRegistry.TIMING_BATTLE_VICTORY_MAIN, 1, {})
	# 流程钩子：战斗胜利时可被遗物/buff 修正（终末轮回觉醒后生命设为上限50%注入点）
	var victory_ctx: Dictionary = {}
	hook_chain.trigger(HookRegistry.HOOK_ON_BATTLE_VICTORY, 0, victory_ctx)
	if victory_ctx.has("hp_set_ratio"):
		var ratio = float(victory_ctx["hp_set_ratio"])
		player_manager.current_hp = int(round(player_manager.max_hp * ratio))
		player_manager.hp_changed.emit(player_manager.current_hp, player_manager.max_hp)
	sync_player_stats_to_gamedata()
	# 壳子：战斗胜利结算（固定经验 + 按 drops.json 掉落）——数据层在 GameData，见 doc/items-and-progression.md §4
	_grant_shell_victory_rewards()
	# 时点 battle.victory.post：之后（§6.1）
	HookRegistry.trigger_timing(hook_chain, HookRegistry.TIMING_BATTLE_VICTORY_POST, 1, {"victory": true})
	battle_ended.emit(true)

## 壳子：战斗胜利结算（固定经验 + 按 drops.json 掉落）——数据层在 GameData，见 doc/items-and-progression.md §4
## 真实规则（掉什么、掉多少）等内容阶段再定，这里只用固定值
func _grant_shell_victory_rewards() -> void:
	if GameData == null:
		return
	var enemy_ids: Array = []
	for enemy in enemy_system.get_all_enemies():
		if enemy.data and not str(enemy.data.id).is_empty():
			enemy_ids.append(str(enemy.data.id))
	var gained: Dictionary = GameData.grant_victory_rewards(enemy_ids)
	print("[REWARD] victory exp=%d items=%s" % [int(gained.get("exp", 0)), str(gained.get("items", []))])

func _on_defeat() -> void:
	# 时点 battle.defeat.main：失败结算（§6.1）
	HookRegistry.trigger_timing(hook_chain, HookRegistry.TIMING_BATTLE_DEFEAT_MAIN, 1, {})
	sync_player_stats_to_gamedata()
	# 时点 battle.defeat.post：之后（§6.1）
	HookRegistry.trigger_timing(hook_chain, HookRegistry.TIMING_BATTLE_DEFEAT_POST, 1, {"victory": false})
	battle_ended.emit(false)

func sync_player_stats_to_gamedata() -> void:
	if GameData:
		GameData.player_current_hp = player_manager.current_hp
		GameData.player_max_hp = player_manager.max_hp

func _process_turn_end_effects() -> void:
	# 时点 round.end.pre：回合结束 buff 之前（§6.1）
	HookRegistry.trigger_timing(hook_chain, HookRegistry.TIMING_ROUND_END_PRE, 0, {})
	# 时点 round.end.main：回合结束 buff（§6.1）
	HookRegistry.trigger_timing(hook_chain, HookRegistry.TIMING_ROUND_END_MAIN, 0, {})
	_tick_buffs_on_turn_end(player_manager)
	for enemy in enemy_system.get_alive_enemies():
		_tick_buffs_on_turn_end(enemy)
	if _check_battle_end_state():
		return
	player_manager.buff_manager.decrease_durations()
	player_manager.buff_manager.remove_at_turn_end()
	for enemy in enemy_system.get_alive_enemies():
		enemy.buff_manager.decrease_durations()
		enemy.buff_manager.remove_at_turn_end()
	# 时点 round.end.post：清临时钩子（§6.1）
	HookRegistry.trigger_timing(hook_chain, HookRegistry.TIMING_ROUND_END_POST, 0, {})
	# 临时钩子（temp_damage_boost 等）在回合结束的**最后一步**清，回合开始不清
	effect_resolver.clear_all_temp_hooks(player_manager)

func _tick_buffs_on_turn_end(target) -> void:
	if target.has_method("get") and target.get("buff_manager"):
		for effect in target.buff_manager.tick_buffs("on_turn_end"):
			_apply_tick_effect(target, effect)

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
			# tick 伤害（中毒等）没有单位来源：source = null，ctx.source_kind = "none"
			if target is PlayerManager:
				target.take_damage(value * stacks, null)
			elif target is EnemyUnit:
				target.take_damage(value * stacks, false, false, null)
		"heal":
			if target is PlayerManager:
				target.heal(value * stacks)
			elif target is EnemyUnit:
				target.heal(value * stacks)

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
	# 时点 death.main：死亡（§6.1；death.pre 的"判定之前可阻止"仍由 take_damage 里的 HOOK_ON_BEFORE_DEATH 承载）
	HookRegistry.trigger_timing(_unit_chain(_enemy), HookRegistry.TIMING_DEATH_MAIN, 1, {"unit": _enemy})
	ui_controller.update_enemy_display(enemy_system.get_alive_enemies())
	# 时点 death.post：死亡之后（§6.1）
	HookRegistry.trigger_timing(_unit_chain(_enemy), HookRegistry.TIMING_DEATH_POST, 1, {"unit": _enemy})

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
	# 流程钩子：牌组耗尽时可被遗物/buff 修正死亡条件（终末轮回觉醒后牌组空死亡注入点）
	var exhaust_ctx: Dictionary = {"should_die": false}
	hook_chain.trigger(HookRegistry.HOOK_ON_DECK_EXHAUSTED, 0, exhaust_ctx)
	if exhaust_ctx.get("should_die", false) and state_machine.is_battle_active():
		player_manager.die()

func _on_player_hp_changed(current: int, _maximum: int) -> void:
	_update_player_ui()
	if GameData:
		GameData.player_current_hp = current

func _on_player_block_changed(_amount: int) -> void:
	_update_player_ui()

func _on_player_died() -> void:
	# 时点 death.main：死亡（§6.1）
	HookRegistry.trigger_timing(_unit_chain(player_manager), HookRegistry.TIMING_DEATH_MAIN, 1, {"unit": player_manager})
	if state_machine.is_battle_active():
		state_machine.change_state(StateMachine.BattleState.DEFEAT)
	# 时点 death.post：死亡之后（§6.1）
	HookRegistry.trigger_timing(_unit_chain(player_manager), HookRegistry.TIMING_DEATH_POST, 1, {"unit": player_manager})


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
	# 玩家选牌阶段：点击手牌装载到骰子（统一走 request_play_card）
	if state_machine.is_player_select():
		request_play_card(card, -1, card_node)


func _on_ui_card_played(card: CardData, target) -> void:
	if card == null:
		return
	# 玩家选牌阶段：装载到骰子（而非直接打出）
	if state_machine.is_player_select():
		request_play_card(card)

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
	# 玩家选牌阶段，装载到骰子（统一走 request_play_card）
	if state_machine.is_player_select():
		var result: Dictionary = request_play_card(card, -1, card_node)
		if not result.get("ok", false):
			if card_node and card_node.has_method("reset_position"):
				card_node.reset_position()


func _on_ui_enemy_selected(enemy: EnemyUnit) -> void:
	player_manager.selected_target = enemy
	if ui_controller:
		ui_controller.clear_target_highlights()

## ==== 玩家动作规范入口（UI 点击与 harness act 共用同一条链）====
## 返回 {ok: bool, code: String}。相位前置校验由动作层（player_actions）负责；
## 这里只做"执行前必须成立"的参数/状态校验，保证 UI 与 API 同路。
func request_select_dice(index: int) -> Dictionary:
	if ui_controller == null:
		return {"ok": false, "code": "wrong_state"}
	return ui_controller.request_select_dice(index)

func request_unload_dice(index: int) -> Dictionary:
	if ui_controller == null:
		return {"ok": false, "code": "wrong_state"}
	return ui_controller.request_unload_dice(index)

func request_select_target(enemy_idx: int, slot_idx: int) -> Dictionary:
	if ui_controller == null:
		return {"ok": false, "code": "wrong_state"}
	return ui_controller.request_select_target(enemy_idx, slot_idx)

func request_play_card(card: CardData, dice_index: int = -1, card_node = null) -> Dictionary:
	if card == null:
		return {"ok": false, "code": "not_found"}
	# 不占骰位的卡（NoDice）：直接从手牌打出、立即结算，不装骰子
	if card.is_no_dice():
		return request_play_free_card(card)
	if ui_controller == null:
		return {"ok": false, "code": "wrong_state"}
	if dice_index >= 0 and int(ui_controller.get("_active_dice_index")) != dice_index:
		var select_result: Dictionary = ui_controller.request_select_dice(dice_index)
		if not select_result.get("ok", false):
			return select_result
	if not ui_controller.has_active_dice():
		return {"ok": false, "code": "needs_dice"}
	if not ui_controller.current_hand_cards.has(card):
		return {"ok": false, "code": "not_found"}
	var node = card_node
	if node == null:
		node = ui_controller.get_card_node(card)
	var loaded: bool = ui_controller.load_card_to_dice(card, node)
	if not loaded:
		return {"ok": false, "code": "disabled"}
	_update_new_flow_hud()
	return {"ok": true, "code": "ok"}

## 不占骰位的卡（NoDice，§9）：PLAYER_SELECT 直接从手牌打出。
## 不选骰子、不占槽、不参与速度排序与对拼；扣能量后按卡面顺序立即结算，然后洗回牌堆。
## 返回同步结果；效果结算里若出现 pending（选牌之类）由 _perform_free_card 的协程等它完成。
func request_play_free_card(card: CardData) -> Dictionary:
	if state_machine == null or not state_machine.is_player_select():
		return {"ok": false, "code": "wrong_state"}
	if card == null or not card.is_no_dice():
		return {"ok": false, "code": "not_found"}
	if not card_system.get_hand().has(card):
		return {"ok": false, "code": "not_found"}
	if not card.can_play(player_manager):
		return {"ok": false, "code": "disabled"}
	if player_manager.energy < card.cost:
		return {"ok": false, "code": "disabled"}
	player_manager.spend_energy(card.cost)
	# 先从手牌移除（防止结算中途被再次打出 / 被自己的搜索效果抽到），结算完再洗回
	card_system.remove_from_hand_only(card)
	_perform_free_card(card)
	if ui_controller:
		ui_controller.update_hand_display(card_system.get_hand())
	_update_player_ui()
	_update_new_flow_hud()
	return {"ok": true, "code": "ok"}

## 自由出牌的实际结算：时点 → 效果 → 回收。同步部分立刻生效（"打出即触发"）。
func _perform_free_card(card: CardData) -> void:
	var source = player_manager
	HookRegistry.trigger_timing(_unit_chain(source), HookRegistry.TIMING_PLAY_PRE, 0, {"card": card, "slot_index": -1})
	effect_resolver.set_current_timing(HookRegistry.TIMING_PLAY_MAIN)
	HookRegistry.trigger_timing(_unit_chain(source), HookRegistry.TIMING_PLAY_MAIN, 0, {"card": card})
	# 不占骰位的卡没有"选目标"这一步：target = 自己，效果作用在自己身上。
	# 自伤 / 自增益都是正常设计（卡面写清楚"对自己造成 X"即可），不是需要拦截的异常。
	var results = effect_resolver.resolve_effects(card.effects, source, source)
	for r in results:
		if r is Dictionary and r.get("pending", false):
			await effect_resolver.pending_effect_completed
			break
	effect_resolver.set_current_timing(HookRegistry.TIMING_EFFECT_MAIN)
	HookRegistry.trigger_timing(_unit_chain(source), HookRegistry.TIMING_PLAY_POST, 0, {"card": card})
	card_system.recycle_played_card(card, source)
	if ui_controller:
		ui_controller.update_hand_display(card_system.get_hand())
	_update_player_ui()
	_update_new_flow_hud()


## 相位自动分派：TURN_PREPARE → 回合准备；PLAYER_SELECT → 结算
func request_end_turn() -> Dictionary:
	if state_machine == null:
		return {"ok": false, "code": "wrong_state"}
	if state_machine.is_turn_prepare():
		on_turn_prepare_clicked()
		return {"ok": true, "code": "ok"}
	if state_machine.is_player_select():
		if ui_controller and ui_controller.has_unresolved_dice_targets():
			return {"ok": false, "code": "needs_target"}
		on_turn_start_clicked()
		return {"ok": true, "code": "ok"}
	return {"ok": false, "code": "wrong_state"}

func _on_ui_end_turn_clicked() -> void:
	request_end_turn()

func get_tree():
	return Engine.get_main_loop()
## ==========================================
## B4: 同时出牌+速度排序结算
## ==========================================

## 槽位出牌列表（每回合收集双方所有槽位的出牌）
var _pending_plays: Array = []


## 玩家槽位速度（回合准备按下时掷骰分配）
var _player_slot_speeds: Array = []
## 敌人槽位速度：{enemy_index: [speed_per_slot]}
var _enemy_slot_speeds: Dictionary = {}
## 敌人卡组CardSystem：{enemy_index: CardSystem}
var _enemy_card_systems: Dictionary = {}

## 回合开始时为所有槽位掷速度（区间内均匀取整数，再叠"迅捷"层数）
func _roll_all_speeds() -> void:
	_player_slot_speeds.clear()
	for i in player_manager.slots:
		var base := BattleRules.roll_speed(player_manager.speed_min, player_manager.speed_max)
		_player_slot_speeds.append(_apply_swift_speed(base, player_manager))
	_enemy_slot_speeds.clear()
	for enemy_idx in enemy_system.enemies.size():
		var enemy = enemy_system.enemies[enemy_idx]
		if enemy.is_dead:
			continue
		var speeds: Array = []
		for i in enemy.slots:
			var base := BattleRules.roll_speed(enemy.speed_min, enemy.speed_max)
			speeds.append(_apply_swift_speed(base, enemy))
		_enemy_slot_speeds[enemy_idx] = speeds

## 给掷出来的速度叠"迅捷"层数（无限速度不参与加成；有限值仍夹在 1..SPEED_CAP）
func _apply_swift_speed(base_speed: int, unit) -> int:
	if BattleRules.speed_is_infinite(base_speed):
		return base_speed
	if unit == null or unit.buff_manager == null:
		return base_speed
	var swift = unit.buff_manager.get_buff_by_id("swift")
	if swift == null or swift.stacks <= 0:
		return base_speed
	return mini(base_speed + swift.stacks, BattleRules.SPEED_CAP)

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

## 会产生伤害的效果类型（拼点参与门槛 / 其余效果过滤共用同一份，见 §5.1）
const DAMAGE_EFFECT_TYPES: Array = ["damage", "damage_if_debuff", "damage_if_kill_max_hp", "damage_and_stun_intent", "contract"]

## 速度排序结算：拼点抵消 + 未连线按速度↓依次执行（§5.3）
func _resolve_all_plays() -> void:
	# 1. 检测拼点对（双向连线，且双方都参与）
	var clash_pairs: Array = []  # [{plays: [play_a, play_b], kind: "clash"|"defense"}]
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
				clash_pairs.append({"plays": [play_a, _pending_plays[j]], "kind": "clash"})
				used[i] = true
				used[j] = true
				found_pair = true
				break
		if not found_pair:
			unlinked.append(play_a)
			used[i] = true
	# 1.2 防御对（§5.1）：攻击指向的骰子上是一张**非攻击卡**（不向敌人发起攻击）→ **不论速度都配对**。
	# 结算按对拼走：护甲先结算（防御牌伤害 0），攻击方打出全额差值并先被护甲吸收。
	var defense_used: Dictionary = {}
	for i in unlinked.size():
		var atk = unlinked[i]
		if atk.target_dice == null or defense_used.has(i):
			continue
		for j in unlinked.size():
			if j == i or defense_used.has(j):
				continue
			var def = unlinked[j]
			if def.target_dice != null:
				continue
			if bool(def.is_player) == bool(atk.is_player):
				continue
			if not _is_defense_card(def.card):
				continue
			if not _same_dice(atk.target_dice, def):
				continue
			clash_pairs.append({"plays": [atk, def], "kind": "defense"})
			defense_used[i] = true
			defense_used[j] = true
			print("[CLASH] defense pair: %s → %s" % [atk.card.name, def.card.name])
			break
	unlinked = _drop_used(unlinked, defense_used)
	# 1.3 掩护（拉怪，§5.1）：非攻击卡速度更高时，把一张低速攻击的目标改到自己骰子，组成防御对。
	# 不额外识别"防御卡/增益卡"——只要没有目标且更快就能掩护；每张牌最多掩护一条，每条攻击最多被掩护一次。
	var guard_used: Dictionary = {}
	var pulled_used: Dictionary = {}
	var attack_idxs: Array = []
	for i in unlinked.size():
		if unlinked[i].target_dice != null:
			attack_idxs.append(i)
	attack_idxs.sort_custom(func(x, y): return int(unlinked[x].speed) > int(unlinked[y].speed))
	for ai in attack_idxs:
		var atk = unlinked[ai]
		if not _play_participates(atk):
			continue
		var best_j := -1
		var best_speed := -1
		for j in unlinked.size():
			if j == ai or guard_used.has(j) or pulled_used.has(j):
				continue
			var g = unlinked[j]
			if g.target_dice != null or bool(g.is_player) == bool(atk.is_player):
				continue
			# 只有"声明为 self（不指向任何骰子）"的牌能掩护；不看效果类型，也不把无目标的攻击当掩护
			if not _is_defense_card(g.card):
				continue
			if not _play_participates(g):
				continue
			if int(g.speed) <= int(atk.speed):
				continue
			if int(g.speed) > best_speed:
				best_speed = int(g.speed)
				best_j = j
		if best_j < 0:
			continue
		var guard = unlinked[best_j]
		atk.target = guard.source
		atk.target_dice = _dice_ref_of(guard)
		clash_pairs.append({"plays": [atk, guard], "kind": "defense"})
		guard_used[best_j] = true
		pulled_used[ai] = true
		print("[CLASH] guard: %s(spd=%d) pulls %s(spd=%d)" % [guard.card.name, guard.speed, atk.card.name, atk.speed])
	var after_guard: Array = []
	for i in unlinked.size():
		if guard_used.has(i) or pulled_used.has(i):
			continue
		after_guard.append(unlinked[i])
	unlinked = after_guard
	# 1.5 检测单向拦截对（高速方指向低速方，强制拼点；双方都必须参与）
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
					# 非攻击卡保持原 target（打给自己），不改为拦截方
					if not _is_defense_card(play_b.card):
						play_b.target = play_a.source
					clash_pairs.append({"plays": [play_a, play_b], "kind": "clash"})
					intercept_used[i] = true
					intercept_used[j] = true
					found_intercept = true
					print("[CLASH] intercept: %s(spd=%d) intercepts %s(spd=%d)" % [play_a.card.name, play_a.speed, play_b.card.name, play_b.speed])
					break
				elif _is_intercept_pair(play_b, play_a):
					# 非攻击卡保持原 target（打给自己），不改为拦截方
					if not _is_defense_card(play_a.card):
						play_a.target = play_b.source
					clash_pairs.append({"plays": [play_b, play_a], "kind": "clash"})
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
		var pa = pair["plays"][0]
		var pb = pair["plays"][1]
		print("[CLASH] pair(%s): %s(dmg=%d,spd=%d,is_player=%d) vs %s(dmg=%d,spd=%d,is_player=%d)" % [pair["kind"], pa.card.name, _print_damage_hint(pa), pa.speed, int(pa.is_player), pb.card.name, _print_damage_hint(pb), pb.speed, int(pb.is_player)])
	for play in unlinked:
		print("[CLASH] unlinked: %s(dmg=%d,spd=%d,is_player=%d target_dice=%s)" % [play.card.name, _print_damage_hint(play), play.speed, int(play.is_player), str(play.target_dice)])
	# 2. 构建执行列表（§5.3）：拼点组按双方较高速度排，单张按自己速度排；
	#    同速时玩家优先；同一角色同速骰子序号小的先。拼点组记住"谁先"（= 组内高速方，同速为玩家）
	var exec_list: Array = []
	for pair in clash_pairs:
		var a: Dictionary = pair["plays"][0]
		var b: Dictionary = pair["plays"][1]
		var kind: String = str(pair["kind"])
		var order: Array
		if kind == "defense":
			# 防御对：先完整结算非攻击卡，再让攻击卡做一次单方面攻击；不比较差值
			order = [b, a]
		else:
			order = _order_clash_plays(a, b)
		var lead: Dictionary = order[0]
		exec_list.append({
			"type": kind,
			"plays": order,
			"sort_speed": maxi(int(a.speed), int(b.speed)),
			"is_player": bool(lead.is_player),
			"slot_index": int(lead.slot_index),
		})
	for play in unlinked:
		exec_list.append({
			"type": "single",
			"plays": [play],
			"sort_speed": int(play.speed),
			"is_player": bool(play.is_player),
			"slot_index": int(play.slot_index),
		})
	exec_list.sort_custom(_exec_sort_before)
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
			elif item.type == "defense":
				await _resolve_defense_pair(plays[0], plays[1])
			else:
				await _resolve_single_play(plays[0])
		else:
			# 来源或目标已死 → 这张牌没打出去：玩家侧费用退款进下回合队列（§8-9）
			for play in plays:
				_refund_skipped_play(play)
		# 回收卡牌
		for play in plays:
			_recycle_play_card(play)
		if not battle_ended:
			battle_ended = _check_battle_end_state()
	_update_player_ui()
	_pending_plays.clear()


## 参与拼点的门槛（§5.1，2026-12-06 改）：**默认所有卡都参与**；
## 只有数据里声明 NoClash 的卡（如薄葬）不参与 —— 不再按"有没有伤害/护甲"猜。
func _play_participates(play: Dictionary) -> bool:
	var card = play.get("card")
	if card == null:
		return false
	return not card.is_no_clash()

## 纯防御卡：数据声明 `effect_kind == "defense"`（只有护甲、不发起攻击）。
## 引擎用它决定"防御对"（先打出防御卡、再单方面结算攻击）；**不显示在卡面**。
func _is_defense_card(card) -> bool:
	return card != null and card.is_defense_card()


## 一张 play 所在骰子的引用（"掩护"改写攻击目标时用）
func _dice_ref_of(play: Dictionary) -> Dictionary:
	if bool(play.get("is_player", false)):
		return {"is_player": true, "enemy_index": -1, "slot_index": int(play.get("slot_index", 0))}
	return {"is_player": false, "enemy_index": int(play.get("enemy_index", 0)), "slot_index": int(play.get("slot_index", 0))}


## 骰子引用和一张 play 是不是同一颗骰子
func _same_dice(dice_ref: Dictionary, play: Dictionary) -> bool:
	var play_is_player := bool(play.get("is_player", false))
	if play_is_player:
		return bool(dice_ref.get("is_player", false)) \
			and int(dice_ref.get("slot_index", -1)) == int(play.get("slot_index", -2))
	return (not bool(dice_ref.get("is_player", true))) \
		and int(dice_ref.get("enemy_index", -1)) == int(play.get("enemy_index", -2)) \
		and int(dice_ref.get("slot_index", -1)) == int(play.get("slot_index", -2))


## 按"已配对"表过滤出还没配对的 play
func _drop_used(arr: Array, used: Dictionary) -> Array:
	var out: Array = []
	for i in arr.size():
		if not used.has(i):
			out.append(arr[i])
	return out


## 判断两个play是否双向连线（拼点对）：互指 + 双方都参与
func _is_clash_pair(a: Dictionary, b: Dictionary) -> bool:
	if a.target_dice == null or b.target_dice == null:
		return false
	if not _play_participates(a) or not _play_participates(b):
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


## 判断a是否单向拦截b（a指向b的骰子且a速度>b速度）：双方都参与才成立
func _is_intercept_pair(a: Dictionary, b: Dictionary) -> bool:
	if a.target_dice == null:
		return false
	if a.speed <= b.speed:
		return false
	if not _play_participates(a) or not _play_participates(b):
		return false
	# a指向b的骰子
	if a.is_player and not b.is_player:
		return (not a.target_dice.is_player) and a.target_dice.enemy_index == b.enemy_index and a.target_dice.slot_index == b.slot_index
	elif not a.is_player and b.is_player:
		return (a.target_dice.is_player) and a.target_dice.slot_index == b.slot_index
	return false


## 拼点组内顺序（§5.3）：高速方先；同速玩家优先；同角色同速骰子序号小的先
## 返回 [先, 后]，plays[0] 就是这一组的"高速方"
func _order_clash_plays(a: Dictionary, b: Dictionary) -> Array:
	if int(a.speed) != int(b.speed):
		return [a, b] if int(a.speed) > int(b.speed) else [b, a]
	if bool(a.is_player) != bool(b.is_player):
		return [a, b] if bool(a.is_player) else [b, a]
	if int(a.slot_index) != int(b.slot_index):
		return [a, b] if int(a.slot_index) < int(b.slot_index) else [b, a]
	return [a, b]


## 执行列表排序（§5.3）：速度高者先；同速玩家优先；同角色同速骰子序号小者先
func _exec_sort_before(a: Dictionary, b: Dictionary) -> bool:
	if int(a.sort_speed) != int(b.sort_speed):
		return int(a.sort_speed) > int(b.sort_speed)
	if bool(a.is_player) != bool(b.is_player):
		return bool(a.is_player)
	return int(a.slot_index) < int(b.slot_index)


## 打印用的伤害基数（没有 damage 效果时算 0）
func _print_damage_hint(play: Dictionary) -> int:
	return maxi(effect_resolver.first_damage_base(play.get("card"), play.get("source"), play.get("target")), 0)


## 结算单个play（未连线，正常执行）
## 结算显示是「先算后播」：面板内容在动效之前用纯计算预演算好（settle_preview.gd），
## 面板创建的第一帧就是完整内容（没有占位行）；真实施加仍在动画之后（血条不会提前掉）。
func _resolve_single_play(play: Dictionary) -> void:
	var card: CardData = play.card
	var source = play.source
	var target = play.target
	# 时点 play.pre：这张牌确定要出（§6.1 非拼点分支）
	HookRegistry.trigger_timing(_unit_chain(source), HookRegistry.TIMING_PLAY_PRE, 0, {"card": card, "slot_index": play.get("slot_index", -1)})
	# 预演（只算不应用）：拿到这次结算的完整条目；空 = 什么都不显示，不建面板
	var entries: Array = SettlePreviewScript.preview_single(card, source, target, effect_resolver)
	var log_view = null
	if ui_controller and DisplayServer.get_name() != "headless" and not entries.is_empty():
		log_view = HookLogPanelScript.new(ui_controller)
		log_view.name = "SingleHookLog"
		ui_controller.root_node.add_child(log_view)
		# 单张卡最终位置：屏幕中央、结算缩放（口径在 hand_layout_presets.gd）；面板左右贴着它
		var vp: Vector2 = ui_controller.root_node.get_viewport_rect().size
		var cw: float = HandLayoutPresets.CARD_WIDTH * HandLayoutPresets.RESOLVE_SINGLE_SCALE
		var ch: float = HandLayoutPresets.CARD_HEIGHT * HandLayoutPresets.RESOLVE_SINGLE_SCALE
		var card_rect := Rect2(vp * 0.5 - Vector2(cw, ch) * 0.5, Vector2(cw, ch))
		log_view.set_card_bounds(card_rect, card_rect)
		log_view.set_entries(entries)   # 第一帧就是完整内容
		# begin_single() 只做淡入，不 await：0.12s 淡入被卡牌动画的 1.25s 完全覆盖
		log_view.begin_single()
	if ui_controller:
		await ui_controller.show_resolve_animation(card, source is PlayerManager, play.slot_index, play.get("enemy_index", -1))
	# 真实结算（数值/钩子/方向都按原样走）——位置不变，仍在动画之后
	HookCallLogScript.begin()
	# 时点 play.main：效果结算（§6.1）
	HookRegistry.trigger_timing(_unit_chain(source), HookRegistry.TIMING_PLAY_MAIN, 0, {"card": card})
	# 告诉 resolver 当前时点：声明 timing == play.main 的效果立即执行，其它时点的挂到 TimingBus（§6.6）
	effect_resolver.set_current_timing(HookRegistry.TIMING_PLAY_MAIN)
	var results = effect_resolver.resolve_effects(card.effects, source, target)
	for r in results:
		if r is Dictionary and r.get("pending", false):
			await effect_resolver.pending_effect_completed
			break
	effect_resolver.set_current_timing(HookRegistry.TIMING_EFFECT_MAIN)
	HookCallLogScript.end()
	# 时点 play.post：出的后续（回收卡在 _resolve_all_plays 里紧接着做）（§6.1）
	HookRegistry.trigger_timing(_unit_chain(source), HookRegistry.TIMING_PLAY_POST, 0, {"card": card})
	if ui_controller:
		if source is PlayerManager:
			_update_player_ui()
		elif source is EnemyUnit:
			ui_controller.update_single_enemy(source)
	# 钩子面板：内容早已填好，这里只负责和命中演出一起收掉
	if log_view:
		await log_view.finish_single()

## 取单位自己的钩子链（玩家/敌人都有 hook_chain；取不到就退到战斗流程链）
func _unit_chain(source):
	if source != null and source.get("hook_chain") != null:
		return source.hook_chain
	return hook_chain


## 防御对（§5.2，2026-12-06 主人拍板）：**两次单张结算**，不比较差值、不触发 clash 时点。
##   1. 先按卡面完整结算非攻击卡（护甲/其它效果，play 分支）；
##   2. 再让被拦下的攻击卡做一次**单方面攻击**（play 分支，目标仍是这张卡的主人）。
## plays[0] = 非攻击卡（防御牌），plays[1] = 攻击卡（由执行列表排好顺序）。
func _resolve_defense_pair(defense_play: Dictionary, attack_play: Dictionary) -> void:
	if _is_play_sides_alive(defense_play):
		await _resolve_single_play(defense_play)
	if _is_play_sides_alive(attack_play):
		await _resolve_single_play(attack_play)


## 结算拼点对（§5.2，顺序写死）：
##   a. 先结算护甲：双方的 block 效果先生效（走正常 block 处理器，触发 block 钩子）
##   b. 再各自算伤害：基数 = 卡牌第一个 damage 效果的 value，走完整攻击侧管线（只算不扣）
##   c. 相减：高的一方打出差值，相等则都不打出
##   d. 差值通过目标 take_damage 落地（护甲会挡、易伤会乘——不在 b 步重复算）
##   e. 双方其余效果（抽牌、上 buff、削上限等）按原顺序照常执行
## plays[0] = 组内先手（= 高速方，同速为玩家），由 _order_clash_plays() 排好
func _resolve_clash_pair(play_a: Dictionary, play_b: Dictionary) -> void:
	var sides: Array = [play_a, play_b]
	# 时点 clash.pre：配对确定的瞬间（§6.1 拼点分支；战斗流程链，双方在 ctx 里）
	HookRegistry.trigger_timing(hook_chain, HookRegistry.TIMING_CLASH_PRE, 0, {
		"card_a": play_a.card, "card_b": play_b.card, "play_a": play_a, "play_b": play_b})
	# 预演（只算不应用）：两个面板的内容都在动效之前算好（段2 拼点 / 段3 落地各一份）
	var clash_entries: Array = SettlePreviewScript.preview_clash(play_a, play_b, effect_resolver)
	# 真实结算的钩子记录（仅供调试/日志；面板用的是上面的预演快照）
	HookCallLogScript.begin()
	# 演出·段1（拼点）：两张卡并排飞入；钩子面板在这里就带上完整内容一起淡入
	# 这里只 await 布景；拼点数值要等 clash.main 之后的伤害管线，见下面的 play_judge。
	var fx = null
	if ui_controller:
		fx = ui_controller.begin_clash_resolve_animation(
			play_a.card, play_b.card,
			play_a.source is PlayerManager, play_b.source is PlayerManager,
			play_a.slot_index, play_b.slot_index,
			play_a.get("enemy_index", -1), play_b.get("enemy_index", -1),
			clash_entries
		)
		await fx.fly_in()
	# 时点 clash.main：护甲 → 伤害加成 → 相减（§6.1）
	HookRegistry.trigger_timing(hook_chain, HookRegistry.TIMING_CLASH_MAIN, 0, {
		"card_a": play_a.card, "card_b": play_b.card})
	# 告诉 resolver 当前时点：声明 timing == clash.main 的效果立即执行，其它时点的挂到 TimingBus（§6.6）
	effect_resolver.set_current_timing(HookRegistry.TIMING_CLASH_MAIN)
	# a. 先结算护甲
	for play in sides:
		if _is_play_sides_alive(play):
			await _resolve_effects_of_types(play, ["block"])
	# b. 再各自算伤害（只算不扣，不触发 on_attack_hit）
	var computed: Array = []
	for play in sides:
		var ctx: Dictionary = {}
		var base: int = effect_resolver.first_damage_base(play.card, play.source, play.target)
		var dmg: int = 0
		if base >= 0:
			dmg = effect_resolver.compute_attack_damage(base, play.source, play.target, ctx)
		computed.append({"play": play, "dmg": dmg, "ctx": ctx})
	var first: Dictionary = computed[0]
	var second: Dictionary = computed[1]
	# c. 相减
	var diff := 0
	var winner: Dictionary = {}
	if int(first.dmg) > int(second.dmg):
		diff = int(first.dmg) - int(second.dmg)
		winner = first
	elif int(second.dmg) > int(first.dmg):
		diff = int(second.dmg) - int(first.dmg)
		winner = second
	print("[CLASH] resolve: %s(dmg=%d) vs %s(dmg=%d) → diff=%d" % [
		play_a.card.name, int(first.dmg), play_b.card.name, int(second.dmg), diff])
	# 演出·段2（判定：输方淡出 / 平局一起淡出）。面板内容已在段1 就位，这里只做判定动作。
	if fx:
		var winner_side := "tie"
		if not winner.is_empty():
			winner_side = "player" if winner.play.source is PlayerManager else "enemy"
		await fx.play_judge(winner_side)
	# d. 差值落地：段3 面板先算好受击侧修正（易伤/减伤/残像/薄葬），命中前淡入
	if not winner.is_empty() and diff > 0:
		var w_play: Dictionary = winner.play
		if _is_play_sides_alive(w_play):
			if fx:
				await fx.prepare_damage_log(
					SettlePreviewScript.preview_landing(w_play.target, diff, w_play.source))
			effect_resolver.apply_attack_damage(diff, w_play.source, w_play.target, winner.ctx)
	if fx:
		# 段3 收尾：让命中演出（伤害数字/震屏）与钩子日志一起播完再收掉对拼画面
		await fx.finish()
	# 时点 clash.post：拼点结果之后（§6.1）
	HookRegistry.trigger_timing(hook_chain, HookRegistry.TIMING_CLASH_POST, 0, {"diff": diff})
	# e. 其余效果（伤害/护甲已单独结算，这里不再重复）
	for play in sides:
		if _is_play_sides_alive(play):
			await _resolve_remaining_clash_effects(play)
	# UI 刷新
	if ui_controller:
		for play in sides:
			if play.source is PlayerManager:
				_update_player_ui()
			elif play.source is EnemyUnit:
				ui_controller.update_single_enemy(play.source)
	# 拼点结算结束，时点复位
	effect_resolver.set_current_timing(HookRegistry.TIMING_EFFECT_MAIN)
	# 本次结算结束：停止记录（缓冲保留到下一次 begin，方便需要时再取最后一次）
	HookCallLogScript.end()

## 这张牌的来源与目标都还活着（死了就不结算）
func _is_play_sides_alive(play: Dictionary) -> bool:
	var source = play.get("source")
	var target = play.get("target")
	if source != null and bool(source.get("is_dead")):
		return false
	if target != null and bool(target.get("is_dead")):
		return false
	return true

## 只结算指定类型的 effect（拼点 a 步：护甲）
func _resolve_effects_of_types(play: Dictionary, effect_types: Array) -> void:
	var picked: Array = []
	for e in play.card.effects:
		if effect_types.has(str(e.get("effect_type", ""))):
			picked.append(e)
	if picked.is_empty():
		return
	var results = effect_resolver.resolve_effects(picked, play.source, play.target)
	for r in results:
		if r is Dictionary and r.get("pending", false):
			await effect_resolver.pending_effect_completed
			break

## 拼点 e 步：结算"其余效果"（排除伤害类与护甲，避免和差值/护甲重复结算）
func _resolve_remaining_clash_effects(play: Dictionary) -> void:
	var picked: Array = []
	for e in play.card.effects:
		var et := str(e.get("effect_type", ""))
		if et == "block" or DAMAGE_EFFECT_TYPES.has(et):
			continue
		picked.append(e)
	if picked.is_empty():
		return
	var results = effect_resolver.resolve_effects(picked, play.source, play.target)
	for r in results:
		if r is Dictionary and r.get("pending", false):
			await effect_resolver.pending_effect_completed
			break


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
