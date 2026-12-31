## run_gate.ps1 的补充内存用例（P0-1）：多敌人、DEFEAT、牌组耗尽、被动、时点、存档失败。
## 只用公开入口与内存夹具；除存档用例外不碰磁盘。存档用例只在 OS 临时目录读写，
## 通过运行时替换 SAVE_PATH 重载同一份 save_manager.gd 源码，绝不调用真实 user:// 存档。
extends RefCounted

const TimingBusScript := preload("res://scripts/effects/timing_bus.gd")
const COVERAGE_SEED := 20261231

var _check
var _log

func run(checks, log_tail, host) -> void:
	_check = checks
	_log = log_tail
	var tree: SceneTree = host.get_tree()
	_multi_enemy_flow()
	_defeat_flow()
	_deck_exhaustion()
	_guard_plus_passive()
	_terminal_cycle_awaken_and_redirect()
	_terminal_cycle_victory_heal()
	_terminal_cycle_deck_exhausted_defeat()
	_timing_gaps()
	await _save_failure_paths(tree)

# ---------------------------------------------------------------------------
# 夹具
# ---------------------------------------------------------------------------

## 重开内存局并注入 setup_battle 会读取的 GameData 字段；不写 data、不存档。
func _fresh_run(hp: int = 50, max_hp: int = 50, speed: int = 3, passive_id: String = "") -> void:
	GameData.initialize_new_run()
	GameData.player_max_hp = max_hp
	GameData.player_current_hp = hp
	GameData.player_speed_min = speed
	GameData.player_speed_max = speed
	if passive_id != "":
		GameData.add_passive(passive_id)
	BattleRules.seed_rng(COVERAGE_SEED)

func _enemy_spec(label: String, hp: int, card_id: String = "斩击", speed: int = 3, count: int = 6) -> Dictionary:
	return {"id": label, "name": label, "max_hp": hp, "energy": 3, "slots": 1,
		"speed_min": speed, "speed_max": speed, "deck": [{"card_id": card_id, "count": count}]}

func _setup_battle(deck_spec: Array, enemy_specs: Array) -> BattleController:
	var bc := BattleController.new()
	var enemies: Array = []
	for spec in enemy_specs:
		enemies.append(EnemyData.new(spec))
	bc.setup_battle(null, GameData.card_database.create_deck(deck_spec), enemies)
	return bc

func _battle(deck_spec: Array, enemy_specs: Array) -> BattleController:
	var bc := _setup_battle(deck_spec, enemy_specs)
	bc.start_battle()
	return bc

func _state(bc: BattleController) -> String:
	return bc.state_machine.get_state_name(bc.state_machine.current_state)

func _find_card(hand: Array, id: String):
	for card in hand:
		if card.id == id:
			return card
	return null

# ---------------------------------------------------------------------------
# 多敌人：真实 setup_battle 传 >=2 个敌人
# ---------------------------------------------------------------------------

func _multi_enemy_flow() -> void:
	_fresh_run()
	var bc := _battle([{"card_id": "斩击", "count": 6}], [_enemy_spec("敌甲", 5), _enemy_spec("敌乙", 10)])
	var enemies: Array = bc.enemy_system.get_all_enemies()
	var ended := []
	bc.battle_ended.connect(func(victory): ended.append(victory))
	_check.eq("[多敌人] setup 建立两个存活敌人", [2, false, false],
		[enemies.size(), enemies[0].is_dead, enemies[1].is_dead])
	_check.eq("[多敌人] 准备阶段推进", "ok", bc.request_end_turn().code)
	_check.eq("[多敌人] 两敌同时选牌亮意图", 2, bc.turn_plan.pending_plays.size())
	var pending: Array = bc.turn_plan.pending_plays
	_check.ok("[多敌人] 意图各自属于完整数组的原索引",
		pending.size() == 2 and pending[0].enemy_index == 0 and pending[0].source == enemies[0]
		and pending[1].enemy_index == 1 and pending[1].source == enemies[1])
	_check.ok("[多敌人] 两敌意图都指向玩家骰",
		pending.size() == 2 and pending[0].target_dice.get("is_player", false)
		and pending[1].target_dice.get("is_player", false))
	_check.eq("[多敌人] 两敌意图分到不同玩家骰", [0, 1],
		[pending[0].target_dice.slot_index, pending[1].target_dice.slot_index] if pending.size() == 2 else [])
	_check.ok("[多敌人] 两敌速度都已掷出", bc.turn_plan.enemy_speeds.has(0) and bc.turn_plan.enemy_speeds.has(1))
	# 槽0用重斩与敌0互指（14 对 5，差 9），击杀 5 血敌0；敌1 的意图打空槽1，仍命中玩家 5。
	var heavy := GameData.card_database.get_card("重斩")
	bc.card_system.add_to_hand(heavy)
	_check.ok("[多敌人] 指向敌人0槽0", bc.request_play_card(heavy, 0).ok and bc.request_select_target(0, 0).ok)
	_check.eq("[多敌人] 目标骰保留完整数组索引", {"is_player": false, "enemy_index": 0, "slot_index": 0},
		bc.turn_plan.target_at(0))
	_check.eq("[多敌人] 击杀一个敌人的回合确认", "ok", bc.request_end_turn().code)
	_check.ok("[多敌人] 只杀死敌人0，战斗继续",
		enemies[0].is_dead and not enemies[1].is_dead and enemies[1].current_hp == 10
		and bc.state_machine.is_battle_active() and ended.is_empty())
	_check.eq("[多敌人] 死亡占位保留在原数组", 2, bc.enemy_system.get_all_enemies().size())
	_check.eq("[多敌人] 存活列表只剩原索引1", [enemies[1]], bc.enemy_system.get_alive_enemies())
	_check.eq("[多敌人] 敌1单张斩击命中空槽玩家", 45, bc.player_manager.current_hp)
	_check.eq("[多敌人] 击杀一个后下一回合回到准备", "TURN_PREPARE", _state(bc))
	# 第二回合：只剩敌人1；轮到它继续选牌、亮意图，索引仍是 1。
	_check.eq("[多敌人] 剩余敌人回合推进", "ok", bc.request_end_turn().code)
	_check.eq("[多敌人] 只剩一条存活敌人意图", 1, bc.turn_plan.pending_plays.size())
	if bc.turn_plan.pending_plays.size() == 1:
		_check.ok("[多敌人] 剩余敌人意图保留原索引1",
			bc.turn_plan.pending_plays[0].enemy_index == 1 and bc.turn_plan.pending_plays[0].source == enemies[1])
	var slash = _find_card(bc.card_system.get_hand(), "斩击")
	_check.ok("[多敌人] 第二回合槽0装载斩击", slash != null and bc.request_play_card(slash, 0).ok)
	_check.eq("[多敌人] 已死敌人索引被拒绝", "not_found", bc.request_select_target(0, 0).code)
	_check.ok("[多敌人] 拒绝后仍等待目标", bc.turn_plan.target_at(0) == null and bc.turn_plan.awaiting_slot == 0)
	_check.ok("[多敌人] 用完整数组索引1指向剩余敌人", bc.request_select_target(1, 0).ok)
	_check.eq("[多敌人] 选中的是原索引1的目标骰", {"is_player": false, "enemy_index": 1, "slot_index": 0},
		bc.turn_plan.target_at(0))
	_check.eq("[多敌人] 剩余敌人回合确认", "ok", bc.request_end_turn().code)
	_check.ok("[多敌人] 剩余敌人仅受该次 5 点斩击且继续",
		enemies[1].current_hp == 5 and not enemies[1].is_dead and bc.state_machine.is_battle_active()
		and bc.enemy_system.get_all_enemies().size() == 2 and ended.is_empty())
	_check.eq("[多敌人] 敌1再次命中空槽玩家", 40, bc.player_manager.current_hp)
	# 第三回合：击杀最后的敌人1。
	_check.eq("[多敌人] 最后一回合准备", "ok", bc.request_end_turn().code)
	var last_attack = bc.card_system.get_hand()[0] if not bc.card_system.get_hand().is_empty() else null
	_check.ok("[多敌人] 最后一击装载并指向索引1",
		last_attack != null and bc.request_play_card(last_attack, 0).ok and bc.request_select_target(1, 0).ok)
	_check.eq("[多敌人] 击杀最后敌人的确认", "ok", bc.request_end_turn().code)
	_check.ok("[多敌人] 最后敌人死亡", enemies[0].is_dead and enemies[1].is_dead)
	_check.eq("[多敌人] 最终状态为胜利", "VICTORY", _state(bc))
	_check.eq("[多敌人] 胜利信号恰好一次", [true], ended)
	_check.eq("[多敌人] 胜利后完整数组仍保留两个占位", 2, bc.enemy_system.get_all_enemies().size())
	_check.eq("[多敌人] 胜利后拒绝再次确认", "wrong_state", bc.request_end_turn().code)
	_check.eq("[多敌人] 再次确认不重复发胜利", [true], ended)

# ---------------------------------------------------------------------------
# DEFEAT：玩家生命归零
# ---------------------------------------------------------------------------

func _defeat_flow() -> void:
	_fresh_run(5, 5)
	var bc := _battle([{"card_id": "斩击", "count": 6}], [_enemy_spec("强敌", 60)])
	var ended := []
	bc.battle_ended.connect(func(victory): ended.append(victory))
	_check.eq("[DEFEAT] 低血夹具经 setup 注入开局", [5, 5, "TURN_PREPARE"],
		[bc.player_manager.current_hp, bc.player_manager.max_hp, _state(bc)])
	_check.eq("[DEFEAT] 回合准备", "ok", bc.request_end_turn().code)
	_check.eq("[DEFEAT] 玩家不出牌确认", "ok", bc.request_end_turn().code)
	_check.ok("[DEFEAT] 玩家生命归零且判死", bc.player_manager.current_hp == 0 and bc.player_manager.is_dead)
	_check.eq("[DEFEAT] 状态为 DEFEAT", "DEFEAT", _state(bc))
	_check.eq("[DEFEAT] battle_ended(false) 恰好一次", [false], ended)
	_check.eq("[DEFEAT] 生命同步到 GameData", 0, GameData.player_current_hp)
	_check.eq("[DEFEAT] 无胜利奖励结算记录", {}, GameData.last_victory_rewards)
	_check.eq("[DEFEAT] 金币/经验/胜场/背包均未增加", [0, 0, 0, 0],
		[GameData.gold, GameData.player_exp, GameData.battles_won, GameData.inventory.size()])
	_check.eq("[DEFEAT] 终局后拒绝再次确认", "wrong_state", bc.request_end_turn().code)
	bc.player_manager.take_damage(5, bc.enemy_system.enemies[0])
	_check.eq("[DEFEAT] 死亡后不再发第二次信号", [false], ended)

# ---------------------------------------------------------------------------
# 牌组耗尽：按现有 CardSystem / BattleController 行为
# ---------------------------------------------------------------------------

func _deck_exhaustion() -> void:
	_fresh_run()
	var bc := _setup_battle([], [_enemy_spec("木桩", 60)])
	var exhausted := []
	bc.card_system.deck_exhausted.connect(func(): exhausted.append(1))
	bc.start_battle()
	_check.ok("[牌组耗尽] 空牌组开局在准备阶段且未死亡",
		_state(bc) == "TURN_PREPARE" and not bc.player_manager.is_dead)
	_check.eq("[牌组耗尽] 空牌组开局手牌与抽牌堆均为空", [0, 0],
		[bc.card_system.get_hand().size(), bc.card_system.get_draw_pile_count()])
	_check.eq("[牌组耗尽] 起手与首回合各广播一次 deck_exhausted", 2, exhausted.size())
	_check.eq("[牌组耗尽] 空手仍可推进到玩家规划", "ok", bc.request_end_turn().code)
	_check.eq("[牌组耗尽] 空手到达 PLAYER_SELECT 且存活", ["PLAYER_SELECT", false],
		[_state(bc), bc.player_manager.is_dead])
	_check.eq("[牌组耗尽] 空手空规划仍可确认", "ok", bc.request_end_turn().code)
	_check.eq("[牌组耗尽] 再经过一次回合开始抽牌广播耗尽", 3, exhausted.size())
	_check.eq("[牌组耗尽] 耗尽后回合仍回到准备", "TURN_PREPARE", _state(bc))
	_check.ok("[牌组耗尽] 耗尽不杀无被动玩家且战斗继续",
		not bc.player_manager.is_dead and bc.state_machine.is_battle_active())
	_check.eq("[牌组耗尽] 耗尽不凭空生成手牌", [0, 0],
		[bc.card_system.get_hand().size(), bc.card_system.get_draw_pile_count()])
	# 单张牌组：起手 1 张后耗尽不死亡；打出回牌堆后下一回合能抽回，不再广播耗尽。
	_fresh_run()
	var bc2 := _setup_battle([{"card_id": "斩击", "count": 1}], [_enemy_spec("木桩", 60, "铁壁")])
	var exhausted2 := []
	bc2.card_system.deck_exhausted.connect(func(): exhausted2.append(1))
	bc2.start_battle()
	_check.eq("[牌组耗尽] 单张牌组起手只抽到一张", [1, 0, "斩击"],
		[bc2.card_system.get_hand().size(), bc2.card_system.get_draw_pile_count(), bc2.card_system.get_hand()[0].id])
	_check.eq("[牌组耗尽] 单张牌组起手与首回合各耗尽一次", 2, exhausted2.size())
	_check.ok("[牌组耗尽] 单张牌组耗尽后仍可行动", not bc2.player_manager.is_dead and _state(bc2) == "TURN_PREPARE")
	_check.eq("[牌组耗尽] 单张牌组准备", "ok", bc2.request_end_turn().code)
	var only = bc2.card_system.get_hand()[0]
	_check.ok("[牌组耗尽] 唯一手牌装载并指向", bc2.request_play_card(only, 0).ok and bc2.request_select_target(0, 0).ok)
	_check.eq("[牌组耗尽] 唯一手牌确认", "ok", bc2.request_end_turn().code)
	_check.eq("[牌组耗尽] 回收牌在下一回合开始已抽回，抽牌堆 0 手牌 1", [0, 1],
		[bc2.card_system.get_draw_pile_count(), bc2.card_system.get_hand().size()])
	_check.eq("[牌组耗尽] 回收后可回到准备", "TURN_PREPARE", _state(bc2))
	_check.ok("[牌组耗尽] 下回合抽回回收的斩击", bc2.card_system.get_hand().size() == 1
		and bc2.card_system.get_hand()[0].id == "斩击" and bc2.card_system.get_draw_pile_count() == 0)
	_check.eq("[牌组耗尽] 抽回回收牌不再新增耗尽广播", 2, exhausted2.size())

# ---------------------------------------------------------------------------
# 被动：guard_plus（真实 PassiveDatabase → _load_player_passives → 钩子链）
# ---------------------------------------------------------------------------

func _guard_plus_passive() -> void:
	var deck := [{"card_id": "格挡", "count": 1}, {"card_id": "斩击", "count": 5}]
	_fresh_run()
	var plain := _battle(deck, [_enemy_spec("木桩", 60, "铁壁")])
	var plain_seen := []
	plain.hook_chain.register(HookRegistry.TIMING_ROUND_END_PRE, func(v, _ctx):
		plain_seen.append([plain.player_manager.block, plain.enemy_system.enemies[0].block])
		return v)
	_check.eq("[被动 guard_plus] 无被动对照准备", "ok", plain.request_end_turn().code)
	var plain_block = _find_card(plain.card_system.get_hand(), "格挡")
	_check.ok("[被动 guard_plus] 无被动对照装载格挡", plain_block != null and plain.request_play_card(plain_block, 0).ok)
	_check.eq("[被动 guard_plus] 无被动对照确认", "ok", plain.request_end_turn().code)
	_check.eq("[被动 guard_plus] 无被动时格挡仍为 5（回合末观测）", [[5, 14]], plain_seen)

	_fresh_run(50, 50, 3, "guard_plus")
	var bc := _battle(deck, [_enemy_spec("木桩", 60, "铁壁")])
	var guard_seen := []
	bc.hook_chain.register(HookRegistry.TIMING_ROUND_END_PRE, func(v, _ctx):
		guard_seen.append([bc.player_manager.block, bc.enemy_system.enemies[0].block])
		return v)
	var buff = bc.player_manager.buff_manager.get_buff_by_id("guard_plus")
	_check.ok("[被动 guard_plus] 经真实装载路径成为常驻 buff",
		buff != null and buff.permanent and buff.duration == -1 and buff.stacks == 1)
	_check.eq("[被动 guard_plus] 数据来自 PassiveDatabase", "护甲 +1",
		GameData.passive_database.get_passive("guard_plus").name)
	_check.ok("[被动 guard_plus] 钩子注册在玩家受击链",
		bc.player_manager.hook_chain.has_hooks(HookRegistry.HOOK_CALC_BLOCK))
	_check.eq("[被动 guard_plus] 准备", "ok", bc.request_end_turn().code)
	var block_card = _find_card(bc.card_system.get_hand(), "格挡")
	_check.ok("[被动 guard_plus] 装载格挡", block_card != null and bc.request_play_card(block_card, 0).ok)
	_check.eq("[被动 guard_plus] 出牌确认", "ok", bc.request_end_turn().code)
	_check.eq("[被动 guard_plus] 格挡经钩子链成为 5+1（回合末观测）", [[6, 14]], guard_seen)
	_check.eq("[被动 guard_plus] 第二回合准备", "ok", bc.request_end_turn().code)
	_check.ok("[被动 guard_plus] 回合结束被动仍在", bc.player_manager.buff_manager.has_buff("guard_plus"))
	var block_again = _find_card(bc.card_system.get_hand(), "格挡")
	_check.ok("[被动 guard_plus] 第二回合装载格挡", block_again != null and bc.request_play_card(block_again, 0).ok)
	_check.eq("[被动 guard_plus] 第二回合确认", "ok", bc.request_end_turn().code)
	_check.eq("[被动 guard_plus] 第二回合护甲仍为 5+1（回合末观测）", [6, 14],
		guard_seen[1] if guard_seen.size() > 1 else [])

# ---------------------------------------------------------------------------
# 被动：terminal_cycle（真实路径，五个钩子）
# ---------------------------------------------------------------------------

func _terminal_cycle_awaken_and_redirect() -> void:
	_fresh_run(3, 20, 3, "terminal_cycle")
	var bc := _battle([{"card_id": "斩击", "count": 10}], [_enemy_spec("敌甲", 60), _enemy_spec("敌乙", 60)])
	var enemies: Array = bc.enemy_system.get_all_enemies()
	var buff = bc.player_manager.buff_manager.get_buff_by_id("terminal_cycle")
	_check.ok("[被动 terminal_cycle] 经真实装载路径成为常驻 buff",
		buff != null and buff.permanent and buff.duration == -1 and buff.stacks == 1)
	_check.eq("[被动 terminal_cycle] 数据来自 PassiveDatabase", "终末轮回",
		GameData.passive_database.get_passive("terminal_cycle").name)
	_check.ok("[被动 terminal_cycle] 单位钩子注册在玩家链",
		bc.player_manager.hook_chain.has_hooks(HookRegistry.HOOK_ON_BEFORE_DEATH)
		and bc.player_manager.hook_chain.has_hooks(HookRegistry.HOOK_ON_DAMAGE_TAKEN))
	_check.ok("[被动 terminal_cycle] 抽牌/耗尽/胜利钩子注册在流程链",
		bc.hook_chain.has_hooks(HookRegistry.HOOK_ON_DRAW_COUNT)
		and bc.hook_chain.has_hooks(HookRegistry.HOOK_ON_DECK_EXHAUSTED)
		and bc.hook_chain.has_hooks(HookRegistry.HOOK_ON_BATTLE_VICTORY))
	_check.ok("[被动 terminal_cycle] 未觉醒前状态不变", not bool(buff.state.get("awakened", false))
		and _state(bc) == "TURN_PREPARE" and bc.player_manager.current_hp == 3)
	_check.eq("[被动 terminal_cycle] 第一回合准备", "ok", bc.request_end_turn().code)
	_check.eq("[被动 terminal_cycle] 两敌意图已亮", 2, bc.turn_plan.pending_plays.size())
	_check.eq("[被动 terminal_cycle] 第一回合不出牌确认", "ok", bc.request_end_turn().code)
	_check.ok("[被动 terminal_cycle] 首次致死只觉醒不死亡、允许负血",
		bc.player_manager.current_hp == -2 and not bc.player_manager.is_dead
		and bool(buff.state.get("awakened", false)))
	_check.eq("[被动 terminal_cycle] 觉醒后第二击由两敌各承担完整伤害", [55, 55],
		[enemies[0].current_hp, enemies[1].current_hp])
	_check.eq("[被动 terminal_cycle] 觉醒后回合开始抽到十张", 10, bc.card_system.get_hand().size())
	_check.eq("[被动 terminal_cycle] 觉醒后抽到十张时牌堆为 0 且未再耗尽", [0, "TURN_PREPARE"],
		[bc.card_system.get_draw_pile_count(), _state(bc)])
	_check.ok("[被动 terminal_cycle] 抽满后玩家仍负血存活", bc.player_manager.current_hp == -2 and not bc.player_manager.is_dead)
	_check.eq("[被动 terminal_cycle] 觉醒后第二回合准备", "ok", bc.request_end_turn().code)
	_check.eq("[被动 terminal_cycle] 手牌满 10 不额外抽牌", 2, bc.turn_plan.pending_plays.size())
	_check.eq("[被动 terminal_cycle] 第二回合不出牌确认", "ok", bc.request_end_turn().code)
	_check.eq("[被动 terminal_cycle] 每次转移都由全体敌人各承担", [45, 45],
		[enemies[0].current_hp, enemies[1].current_hp])
	_check.ok("[被动 terminal_cycle] 转移不改玩家负血且战斗继续",
		bc.player_manager.current_hp == -2 and bc.state_machine.is_battle_active())

func _terminal_cycle_victory_heal() -> void:
	_fresh_run(3, 20, 3, "terminal_cycle")
	var bc := _battle([{"card_id": "斩击", "count": 10}], [_enemy_spec("残敌", 11)])
	var enemy: EnemyUnit = bc.enemy_system.enemies[0]
	var ended := []
	var ended_hp := []
	bc.battle_ended.connect(func(victory):
		ended.append(victory)
		ended_hp.append(bc.player_manager.current_hp))
	_check.eq("[被动 terminal_cycle] 回血夹具准备", "ok", bc.request_end_turn().code)
	_check.eq("[被动 terminal_cycle] 单敌意图一条", 1, bc.turn_plan.pending_plays.size())
	_check.eq("[被动 terminal_cycle] 回血夹具首次致死回合", "ok", bc.request_end_turn().code)
	_check.ok("[被动 terminal_cycle] 回血夹具觉醒态", bc.player_manager.current_hp == -2
		and not bc.player_manager.is_dead and bc.card_system.get_hand().size() == 10)
	_check.eq("[被动 terminal_cycle] 回血夹具第二回合", "ok", bc.request_end_turn().code)
	var heavy := GameData.card_database.get_card("重斩")
	bc.card_system.add_to_hand(heavy)
	var slash = _find_card(bc.card_system.get_hand(), "斩击")
	_check.ok("[被动 terminal_cycle] 装载重斩与斩击指向唯一敌人",
		bc.request_play_card(heavy, 0).ok and bc.request_select_target(0, 0).ok
		and slash != null and bc.request_play_card(slash, 1).ok and bc.request_select_target(0, 0).ok)
	_check.eq("[被动 terminal_cycle] 击杀最后敌人确认", "ok", bc.request_end_turn().code)
	_check.ok("[被动 terminal_cycle] 最后敌人死亡", enemy.is_dead)
	_check.eq("[被动 terminal_cycle] 胜利状态", "VICTORY", _state(bc))
	_check.eq("[被动 terminal_cycle] 胜利信号一次且信号内已回血", [[true], [10]], [ended, ended_hp])
	_check.eq("[被动 terminal_cycle] 觉醒胜利回血到上限一半", 10, bc.player_manager.current_hp)
	_check.eq("[被动 terminal_cycle] 回血同步到 GameData", 10, GameData.player_current_hp)
	_check.eq("[被动 terminal_cycle] 胜利仍按现状发奖励", 10, int(GameData.last_victory_rewards.get("exp", -1)))
	_check.eq("[被动 terminal_cycle] 胜利后拒绝再次确认", "wrong_state", bc.request_end_turn().code)
	_check.eq("[被动 terminal_cycle] 再次确认不重复发胜利", [[true], [10]], [ended, ended_hp])

func _terminal_cycle_deck_exhausted_defeat() -> void:
	_fresh_run(3, 20, 3, "terminal_cycle")
	var bc := _battle([{"card_id": "斩击", "count": 6}], [_enemy_spec("强敌", 60)])
	var buff = bc.player_manager.buff_manager.get_buff_by_id("terminal_cycle")
	var ended := []
	bc.battle_ended.connect(func(victory): ended.append(victory))
	_check.eq("[被动 terminal_cycle] 耗尽死亡夹具准备", "ok", bc.request_end_turn().code)
	_check.eq("[被动 terminal_cycle] 耗尽死亡夹具起手六张牌堆为空", [6, 0],
		[bc.card_system.get_hand().size(), bc.card_system.get_draw_pile_count()])
	_check.eq("[被动 terminal_cycle] 耗尽死亡夹具确认", "ok", bc.request_end_turn().code)
	_check.ok("[被动 terminal_cycle] 觉醒后牌空抽牌死亡而非伤害死亡",
		bool(buff.state.get("awakened", false)) and bc.player_manager.is_dead and bc.player_manager.current_hp == -2)
	_check.eq("[被动 terminal_cycle] 觉醒后牌空抽牌状态为 DEFEAT", "DEFEAT", _state(bc))
	_check.eq("[被动 terminal_cycle] 觉醒后牌空死亡只发一次 battle_ended(false)", [false], ended)
	_check.eq("[被动 terminal_cycle] 死亡抽牌未新增手牌", [6, 0],
		[bc.card_system.get_hand().size(), bc.card_system.get_draw_pile_count()])
	_check.eq("[被动 terminal_cycle] 牌空死亡不写胜利奖励", {}, GameData.last_victory_rewards)
	_check.eq("[被动 terminal_cycle] 死亡后拒绝再次确认", "wrong_state", bc.request_end_turn().code)
	_check.eq("[被动 terminal_cycle] 死亡后不重复信号", [false], ended)

# ---------------------------------------------------------------------------
# 时点补漏：当前时点即场一次；延迟攻击跨回合只触发一次
# ---------------------------------------------------------------------------

func _timing_gaps() -> void:
	_fresh_run()
	var bc := _battle([{"card_id": "斩击", "count": 6}], [_enemy_spec("木桩", 60)])
	_check.eq("[时点] 当前时点夹具准备", "ok", bc.request_end_turn().code)
	var clash_now := CardData.new({"name": "时点拼点攻击", "effects": [
		{"effect_type": "damage", "value": 8, "timing": HookRegistry.TIMING_CLASH_MAIN}]})
	var play_now := CardData.new({"name": "时点单张攻击", "effects": [
		{"effect_type": "damage", "value": 8, "timing": HookRegistry.TIMING_PLAY_MAIN}]})
	bc.card_system.add_to_hand(clash_now)
	bc.card_system.add_to_hand(play_now)
	_check.ok("[时点] 声明当前时点的攻击装载并指向",
		bc.request_play_card(clash_now, 0).ok and bc.request_select_target(0, 0).ok
		and bc.request_play_card(play_now, 1).ok and bc.request_select_target(0, 0).ok)
	_check.eq("[时点] 当前时点攻击确认", "ok", bc.request_end_turn().code)
	_check.eq("[时点] 拼点 clash.main 与单张 play.main 各立即命中一次", 49,
		bc.enemy_system.enemies[0].current_hp)
	_check.eq("[时点] 当前时点攻击不挂一次性监听", [0, 0],
		[TimingBusScript.count(HookRegistry.TIMING_CLASH_MAIN), TimingBusScript.count(HookRegistry.TIMING_PLAY_MAIN)])

	_fresh_run()
	var bc2 := _battle([{"card_id": "斩击", "count": 6}], [_enemy_spec("木桩", 60)])
	_check.eq("[时点] 延迟幂等夹具准备", "ok", bc2.request_end_turn().code)
	var delayed := CardData.new({"name": "时点延迟攻击", "effects": [
		{"effect_type": "damage", "value": 8, "timing": HookRegistry.TIMING_PLAY_POST}]})
	bc2.card_system.add_to_hand(delayed)
	_check.ok("[时点] 延迟攻击装载在未配对槽", bc2.request_play_card(delayed, 1).ok and bc2.request_select_target(0, 0).ok)
	_check.eq("[时点] 延迟攻击确认", "ok", bc2.request_end_turn().code)
	var enemy: EnemyUnit = bc2.enemy_system.enemies[0]
	_check.ok("[时点] 声明 play.post 的攻击只在到点执行一次",
		enemy.current_hp == 52 and TimingBusScript.count(HookRegistry.TIMING_PLAY_POST) == 0)
	_check.eq("[时点] 延迟攻击下回合准备", "ok", bc2.request_end_turn().code)
	var slash = _find_card(bc2.card_system.get_hand(), "斩击")
	_check.ok("[时点] 下回合装载普通斩击", slash != null and bc2.request_play_card(slash, 1).ok and bc2.request_select_target(0, 0).ok)
	_check.eq("[时点] 下回合普通斩击确认", "ok", bc2.request_end_turn().code)
	_check.eq("[时点] 再经过同一时点不重放旧延迟攻击", 47, enemy.current_hp)
	_check.eq("[时点] 下回合敌方也完成结算", 40, bc2.player_manager.current_hp)
	_check.eq("[时点] 延迟攻击已被摘除", 0, TimingBusScript.count(HookRegistry.TIMING_PLAY_POST))

# ---------------------------------------------------------------------------
# 存档失败路径：只在 OS 临时目录，替换 SAVE_PATH 后重载同一份源码
# ---------------------------------------------------------------------------

func _isolated_save_manager(src: String, save_path: String):
	var script := GDScript.new()
	script.source_code = src.replace("user://savegame.json", save_path)
	if script.reload() != OK:
		return null
	return script.new()

func _log_contains(errors: PackedStringArray, needle: String) -> bool:
	for line in errors:
		if needle in line:
			return true
	return false

func _save_failure_paths(tree: SceneTree) -> void:
	var src := FileAccess.get_file_as_string("res://scripts/save_manager.gd")
	_check.ok("[存档] 可读正式 SaveManager 源码且仅一处 SAVE_PATH 常量",
		not src.is_empty() and src.count("const SAVE_PATH := \"user://savegame.json\"") == 1)
	var base := OS.get_temp_dir().replace("\\", "/").path_join("card-gate-coverage-%d" % OS.get_process_id())
	var made := DirAccess.make_dir_recursive_absolute(base)
	_check.eq("[存档] 隔离临时目录可创建", OK, made)
	_check.ok("[存档] 隔离目录不在 user://", not base.begins_with("user://") and not base.begins_with("res://"))
	var ok_path := base + "/savegame.json"
	var bad_path := base + "/corrupt.json"
	var missing_dir := base + "-no-such-dir"
	for leftover in [ok_path, bad_path]:
		if FileAccess.file_exists(leftover):
			DirAccess.remove_absolute(leftover)

	# 1) 写入失败：目标目录不存在 → FileAccess.open 返回 null → false + 预期引擎错误。
	var writer = _isolated_save_manager(src, missing_dir + "/savegame.json")
	_check.ok("[存档] 写失败夹具可实例化隔离 SaveManager", writer != null)
	var wrote: bool = writer.save_game() if writer != null else true
	_check.eq("[存档] 写失败返回 false", false, wrote)
	_check.ok("[存档] 写失败不产生临时存档文件", not FileAccess.file_exists(missing_dir + "/savegame.json"))

	# 2) 隔离下的成功写读回环，证明同一份逻辑可用、只有失败路径返回 false。
	var worker = _isolated_save_manager(src, ok_path)
	_check.ok("[存档] 回环夹具可实例化隔离 SaveManager", worker != null)
	_check.eq("[存档] 隔离路径写成功返回 true", true, worker.save_game() if worker != null else false)
	_check.eq("[存档] 隔离路径写后 has_save 为 true", true, worker.has_save() if worker != null else false)
	var loaded: Dictionary = worker.load_game() if worker != null else {}
	_check.eq("[存档] 隔离路径读回版本 2 且含局内数据", [2, true],
		[int(loaded.get("version", 0)), loaded.has("game_data") and loaded.has("progress")])
	_check.ok("[存档] 成功写读只发生在临时目录", FileAccess.file_exists(ok_path))

	# 3) 无档读取：has_save false，load_game 返回空字典。
	var reader = _isolated_save_manager(src, base + "/absent.json")
	_check.ok("[存档] 无档夹具可实例化隔离 SaveManager", reader != null)
	_check.eq("[存档] 无档时 has_save 为 false", false, reader.has_save() if reader != null else true)
	_check.eq("[存档] 无档读取返回空字典", {}, reader.load_game() if reader != null else {"x": 1})

	# 4) 损坏存档：解析失败 → 预期引擎错误 + 空字典。
	var bad_file := FileAccess.open(bad_path, FileAccess.WRITE)
	var wrote_bad := bad_file != null
	if bad_file != null:
		bad_file.store_string("{ 这不是合法 JSON")
		bad_file.close()
	_check.ok("[存档] 临时损坏存档夹具已写入", wrote_bad and FileAccess.file_exists(bad_path))
	var bad_reader = _isolated_save_manager(src, bad_path)
	_check.ok("[存档] 坏档夹具可实例化隔离 SaveManager", bad_reader != null)
	_check.eq("[存档] 损坏存档 has_save 为 true", true, bad_reader.has_save() if bad_reader != null else false)
	var bad_loaded: Dictionary = bad_reader.load_game() if bad_reader != null else {"x": 1}
	_check.eq("[存档] 损坏存档读取返回空字典", {}, bad_loaded)

	# 等引擎把预期 push_error 写进日志；消费并断言是预期错误，避免污染末尾的“引擎错误数=0”。
	for i in 6:
		await tree.process_frame
	var expected_errors: PackedStringArray = _log.read_new_errors() if _log != null else PackedStringArray()
	_check.ok("[存档] 写失败只产生预期的 SaveManager 错误日志",
		_log_contains(expected_errors, "SaveManager: Failed to open save file"))
	_check.ok("[存档] 坏档只产生预期的解析失败错误日志",
		_log_contains(expected_errors, "SaveManager: Failed to parse save file"))
	_check.eq("[存档] 除两条预期错误外没有其它引擎错误", 2, expected_errors.size())
	if _log != null:
		for line in expected_errors:
			print("[gate] expected-save-error: %s" % line)

	# 清理临时文件与目录；真实 user:// 从未被访问。
	for f in [writer, worker, reader, bad_reader]:
		if f != null:
			f.free()
	if FileAccess.file_exists(ok_path):
		DirAccess.remove_absolute(ok_path)
	if FileAccess.file_exists(bad_path):
		DirAccess.remove_absolute(bad_path)
	DirAccess.remove_absolute(base)
	_check.ok("[存档] 临时存档已清理且无残留", not FileAccess.file_exists(ok_path)
		and not FileAccess.file_exists(bad_path) and not DirAccess.dir_exists_absolute(base))
