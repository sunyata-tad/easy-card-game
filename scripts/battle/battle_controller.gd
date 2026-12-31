class_name BattleController

## 本次结算的钩子调用缓冲（HookChain.trigger 往里记；这里负责 begin/end 与取快照）
const HookCallLogScript := preload("res://scripts/effects/hook_call_log.gd")
## 单张结算的钩子面板（对拼那套在 ClashShow 里；面板本体同一份）
const HookLogPanelScript := preload("res://scripts/ui/hook_log_panel.gd")
## 结算预演（先算后播）：只算不应用，产出面板条目（见该文件头注释）
const SettlePreviewScript := preload("res://scripts/effects/settle_preview.gd")
const TurnPlan := preload("res://scripts/battle/turn_plan.gd")
const PlayOrder := preload("res://scripts/battle/play_order.gd")
const AttackEffects := preload("res://scripts/battle/attack_effects.gd")

var state_machine: StateMachine
var card_system: CardSystem
var enemy_system: EnemySystem
var player_manager: PlayerManager
var effect_resolver: EffectResolver
var turn_plan: TurnPlan
var ui_controller: UIController

var card_database: CardDatabase
var enemy_database: EnemyDatabase
var rules: BattleRules
var hook_chain: HookChain          ## 流程级钩子链（流程钩子注入点：抽牌数/牌组耗尽/胜利等）


var is_first_turn: bool = true
var _pending_end: StateMachine.BattleState = StateMachine.BattleState.INIT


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
	turn_plan = TurnPlan.new(state_machine, card_system, player_manager, enemy_system, effect_resolver)
	effect_resolver.card_system = card_system
	effect_resolver.pending_plays = turn_plan.pending_plays
	effect_resolver.battle_controller = self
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
	effect_resolver.damage_dealt.connect(_on_hit_completed)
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
	if root_node != null:
		ui_controller = UIController.new(root_node)
		ui_controller.battle_controller = self
		ui_controller.player_manager = player_manager
		_connect_ui_signals()
	card_system.initialize_deck(initial_deck)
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
	turn_plan.enemy_decks.clear()
	for enemy_idx in enemy_system.enemies.size():
		var enemy = enemy_system.enemies[enemy_idx]
		var enemy_cs = CardSystem.new()
		enemy_cs.initialize_deck(_get_enemy_deck(enemy))
		turn_plan.enemy_decks[enemy_idx] = enemy_cs

func _connect_ui_signals() -> void:
	effect_resolver.selection.opened.connect(ui_controller.enter_card_select_mode)
	effect_resolver.selection.closed.connect(ui_controller.exit_card_select_mode)
	ui_controller.card_clicked.connect(_on_ui_card_clicked)

	ui_controller.card_cancelled.connect(_on_ui_card_cancelled)
	ui_controller.card_dropped.connect(_on_ui_card_dropped)
	ui_controller.card_played.connect(_on_ui_card_played)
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
		var enemy_cs: CardSystem = turn_plan.enemy_decks[enemy_idx]
		enemy_cs.draw_cards(rules.initial_draw_count)
	# 时点 battle.start.post：起手已发完，即将进入第一次回合开始（§6.1）
	HookRegistry.trigger_timing(hook_chain, HookRegistry.TIMING_BATTLE_START_POST, 0, {})

## 固有牌（Innate）：开局从抽牌堆抓进手牌，不占起手抽牌数
func _pull_innate_to_hand() -> void:
	var innate_cards := card_system.draw_pile.filter(func(card): return card.has_tag("Innate"))
	innate_cards.reverse()
	card_system.draw_selected(innate_cards)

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
	if not ui_controller:
		return
	ui_controller.set_interactive(false)
	ui_controller.deactivate_dice_and_hide_hand()
	# 结算中：按钮灰色不可用
	ui_controller.show_end_turn_button("回合开始", false)

## B4: 回合准备阶段——骰子速度未知(?)，等待玩家按下"回合准备"
func _on_turn_prepare_phase() -> void:
	turn_plan.prepare()
	if ui_controller:
		ui_controller.set_interactive(false)
		ui_controller.deactivate_dice_and_hide_hand()
		ui_controller.create_dice_bar(player_manager.slots)
		ui_controller.update_energy_display(player_manager.energy, player_manager.max_energy)
		ui_controller.show_end_turn_button("回合准备", true)

## 玩家按下"回合准备"——投骰+揭示速度+进入敌人选牌阶段
func _prepare_turn() -> void:
	turn_plan.roll_speeds()
	if ui_controller:
		ui_controller.reveal_player_dice()
	state_machine.change_state(StateMachine.BattleState.ENEMY_SELECT)

## B4: 敌人选牌阶段——AI决定出牌，玩家可见
func _on_enemy_select_phase() -> void:
	# 检查是否有新敌人加入（召唤等），如有则重新排列位置
	var alive_enemies := enemy_system.get_alive_enemies()
	if ui_controller and ui_controller.current_enemy_nodes.size() != alive_enemies.size():

		ui_controller.update_enemy_display(alive_enemies)
	for enemy_idx in enemy_system.enemies.size():
		var enemy = enemy_system.enemies[enemy_idx]
		if enemy.is_dead:
			continue
		var enemy_cs = turn_plan.enemy_decks.get(enemy_idx)
		if enemy_cs == null:
			enemy_cs = CardSystem.new()
			enemy_cs.initialize_deck(_get_enemy_deck(enemy))
			turn_plan.enemy_decks[enemy_idx] = enemy_cs
		# 敌人抽牌与玩家对称：起手已在 _on_battle_start() 抽过，这里每回合固定抽 turn_draw_count
		# 手牌跨回合保留，使"断续航"（没牌/没能量=不出牌）对敌人成立
		var enemy_draw_count = rules.turn_draw_count
		enemy_cs.draw_cards(enemy_draw_count)
		var ai = EnemyAI.create_for(enemy.data)
		var plays := []
		for play in ai.decide_plays(enemy, enemy_idx, enemy_cs, player_manager, enemy_system.enemies):
			if turn_plan.add_enemy_play(enemy_idx, play):
				plays.append(play)
		if ui_controller:
			ui_controller.create_enemy_dice_bar(enemy_idx, enemy, turn_plan.enemy_speeds[enemy_idx])
			await ui_controller.show_enemy_intent(enemy_idx, plays)
	if not _check_battle_end_state():
		state_machine.change_state(StateMachine.BattleState.PLAYER_SELECT)

## B4: 玩家选牌阶段——骰子已就绪，等待玩家装载卡牌
func _on_player_select_phase() -> void:

	if ui_controller:
		ui_controller.set_interactive(true)
		ui_controller.deactivate_dice_and_hide_hand()

		ui_controller.show_turn_banner("你的回合")
		ui_controller.show_end_turn_button("回合开始", true)
	_update_player_ui()
	if ui_controller:
		ui_controller.update_energy_display(player_manager.energy, player_manager.max_energy)

## 仅在整批已提交后启动；请求同步返回，演出和效果选牌可跨帧。
func _resolve_confirmed_plays() -> void:
	# 隐藏骰子栏（保留卡牌节点供结算动画复用）
	if ui_controller:
		ui_controller.hide_dice_bar_ui()
	# 时点 act.start.main：扣能量、锁定出牌（§6.1）
	HookRegistry.trigger_timing(hook_chain, HookRegistry.TIMING_ACT_START_MAIN, 0, {"pending_plays": turn_plan.pending_plays.size()})
	if state_machine.is_battle_active():
		state_machine.change_state(StateMachine.BattleState.RESOLVING)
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
	queue_next_turn_energy(source, play.cost)


## ========== 战斗终局 ==========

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

func _on_card_played(_card: CardData, _target) -> void:
	if GameData:
		GameData.record_card_played()

func _on_hand_changed(hand: Array) -> void:
	if ui_controller:
		ui_controller.update_hand_display(hand)

func _on_deck_count_changed(draw_count: int, discard_count: int) -> void:
	if ui_controller:
		ui_controller.update_deck_info(draw_count, discard_count)

func _on_enemy_died(_enemy: EnemyUnit) -> void:
	# 时点 death.main：死亡（§6.1；death.pre 的"判定之前可阻止"仍由 take_damage 里的 HOOK_ON_BEFORE_DEATH 承载）
	HookRegistry.trigger_timing(_unit_chain(_enemy), HookRegistry.TIMING_DEATH_MAIN, 1, {"unit": _enemy})
	if ui_controller:
		ui_controller.update_enemy_display(enemy_system.get_alive_enemies())
	# 时点 death.post：死亡之后（§6.1）
	HookRegistry.trigger_timing(_unit_chain(_enemy), HookRegistry.TIMING_DEATH_POST, 1, {"unit": _enemy})

func _on_enemy_damaged(enemy: EnemyUnit, amount: int) -> void:
	if ui_controller:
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
	_end_from_signal(StateMachine.BattleState.VICTORY)

## 死亡信号在 take_damage 返回前同步到达。仍按原信号先后受理，只延后发布终局。
func _end_from_signal(outcome: StateMachine.BattleState) -> void:
	if not state_machine.is_battle_active() or _pending_end != StateMachine.BattleState.INIT:
		return
	if effect_resolver.is_applying_hit():
		_pending_end = outcome
	else:
		state_machine.change_state(outcome)

func _on_hit_completed(_target, _amount: int) -> void:
	if effect_resolver.is_applying_hit() or _pending_end == StateMachine.BattleState.INIT:
		return
	var outcome := _pending_end
	_pending_end = StateMachine.BattleState.INIT
	if state_machine.is_battle_active():
		state_machine.change_state(outcome)

func _on_deck_exhausted() -> void:
	# 流程钩子：牌组耗尽时可被遗物/buff 修正死亡条件（终末轮回觉醒后牌组空死亡注入点）
	var exhaust_ctx: Dictionary = {"should_die": false}
	hook_chain.trigger(HookRegistry.HOOK_ON_DECK_EXHAUSTED, 0, exhaust_ctx)
	if exhaust_ctx.get("should_die", false) and state_machine.is_battle_active():
		player_manager.die()

func _on_player_hp_changed(current: int, maximum: int) -> void:
	_update_player_ui()
	if GameData:
		GameData.player_current_hp = current
		GameData.player_max_hp = maximum

func _on_player_block_changed(_amount: int) -> void:
	_update_player_ui()

func _on_player_died() -> void:
	# 时点 death.main：死亡（§6.1）
	HookRegistry.trigger_timing(_unit_chain(player_manager), HookRegistry.TIMING_DEATH_MAIN, 1, {"unit": player_manager})
	_end_from_signal(StateMachine.BattleState.DEFEAT)
	# 时点 death.post：死亡之后（§6.1）
	HookRegistry.trigger_timing(_unit_chain(player_manager), HookRegistry.TIMING_DEATH_POST, 1, {"unit": player_manager})


func _update_player_ui() -> void:
	if not ui_controller:
		return
	ui_controller.update_player_display(player_manager.current_hp, player_manager.max_hp, player_manager.block)
	ui_controller.update_player_stats_info(player_manager)
	ui_controller.update_player_buff_bar(player_manager)


func _update_initial_ui() -> void:
	if not ui_controller:
		return
	ui_controller.update_enemy_display(enemy_system.get_all_enemies())
	_update_player_ui()
	ui_controller.update_deck_info(card_system.get_draw_pile_count(), card_system.get_discard_pile_count())

func _on_ui_card_clicked(card: CardData, _card_node: Control) -> void:
	request_play_card(card)


func _on_ui_card_played(card: CardData, _target) -> void:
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
	var result := request_play_card(card)
	if not result.ok and card_node and card_node.has_method("reset_position"):
		card_node.reset_position()


## UI、模拟、门禁的同一请求入口。结果表示是否受理，不表示演出已经结束。
func request_select_dice(index: int) -> Dictionary:
	var result := turn_plan.select_dice(index)
	if ui_controller and result.ok:
		ui_controller.set_hand_visible(turn_plan.active_slot >= 0)
	return _present_request(result)

func request_unload_dice(index: int) -> Dictionary:
	return _present_request(turn_plan.unload(index))

func request_select_target(enemy_idx: int, slot_idx: int) -> Dictionary:
	return _present_request(turn_plan.select_target(enemy_idx, slot_idx))

func request_play_card(card: CardData, dice_index: int = -1, target_dice: Dictionary = {}) -> Dictionary:
	if card != null and card.is_no_dice():
		return request_play_free_card(card)
	return _present_request(turn_plan.play(card, dice_index, target_dice), card)

func request_play_free_card(card: CardData) -> Dictionary:
	if card == null or not card.is_no_dice():
		return {"ok": false, "code": "not_found"}
	return _present_request(turn_plan.play(card), card)

func _present_request(result: Dictionary, card: CardData = null) -> Dictionary:
	if ui_controller:
		if result.ok:
			ui_controller.refresh_plan()
		elif result.has("error"):
			ui_controller.show_plan_error(result.error, card)
	return result

## 相位自动分派：TURN_PREPARE → 回合准备；PLAYER_SELECT → 结算
func request_end_turn() -> Dictionary:
	if effect_resolver.selection.is_active():
		return {"ok": false, "code": "wrong_state"}
	if state_machine.is_turn_prepare():
		_prepare_turn()
		return {"ok": true, "code": "ok"}
	var result := turn_plan.commit(hook_chain)
	if not result.ok:
		return _present_request(result)
	_resolve_confirmed_plays()
	return result

func _on_ui_end_turn_clicked() -> void:
	request_end_turn()

func get_tree():
	return Engine.get_main_loop()
## ==========================================
## B4: 同时出牌+速度排序结算
## ==========================================

func preview_clash_targets() -> Dictionary:
	return PlayOrder.clash_targets(turn_plan.pending_plays + turn_plan.planned_plays())

## 速度排序结算：拼点抵消 + 未连线按速度↓依次执行（§5.3）
func _resolve_all_plays() -> void:
	var exec_list := PlayOrder.build(turn_plan.pending_plays)
	var battle_ended := not state_machine.is_battle_active()
	for item in exec_list:
		var plays: Array = item.plays
		if not battle_ended and plays.all(_is_play_sides_alive):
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
	turn_plan.pending_plays.clear()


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
	await effect_resolver.resolve_effects(card.effects, source, target)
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
## plays[0] = 组内先手（= 高速方，同速为玩家），由 PlayOrder 排好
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
		var parts := AttackEffects.split_clash(play, effect_resolver)
		# 真正分派时才挂一次性效果；等到 remaining 再挂就错过本次 clash.post 了。
		if not parts.deferred.is_empty():
			await effect_resolver.resolve_effects(parts.deferred, play.source, play.target)
		var ctx: Dictionary = parts.hit
		var base: int = parts.base
		var dmg: int = 0
		if base >= 0:
			dmg = effect_resolver.compute_attack_damage(base, play.source, play.target, ctx)
		computed.append({"play": play, "dmg": dmg, "ctx": ctx, "remaining": parts.remaining})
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
					SettlePreviewScript.preview_landing(w_play.target, diff, w_play.source, winner.ctx))
			effect_resolver.apply_attack_damage(diff, w_play.source, w_play.target, winner.ctx)
	if fx:
		# 段3 收尾：让命中演出（伤害数字/震屏）与钩子日志一起播完再收掉对拼画面
		await fx.finish()
	# 时点 clash.post：拼点结果之后（§6.1）
	HookRegistry.trigger_timing(hook_chain, HookRegistry.TIMING_CLASH_POST, 0, {"diff": diff})
	# e. 其余效果（伤害/护甲已单独结算，这里不再重复）
	for side in computed:
		var play: Dictionary = side.play
		if _is_play_sides_alive(play) and not side.remaining.is_empty():
			await effect_resolver.resolve_effects(side.remaining, play.source, play.target)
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
	await effect_resolver.resolve_effects(picked, play.source, play.target)

## 回收已打出的卡牌到牌库
func _recycle_play_card(play: Dictionary) -> void:
	var card: CardData = play.card
	var source = play.source
	var target = play.target
	if source is PlayerManager:
		card_system.recycle_played_card(card, target)
	elif source is EnemyUnit:
		var e_idx: int = play.enemy_index
		var e_cs: CardSystem = turn_plan.enemy_decks.get(e_idx)
		if e_cs == null or not e_cs.play_card(card, target):
			push_error("BattleController: 无法回收敌人 %d 的卡牌「%s」" % [e_idx, card.name])
