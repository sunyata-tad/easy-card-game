## run_gate.ps1 -Case battle_requests。只建内存战斗，不进入场景导航或存档流程。
extends RefCounted

const DeckManager := preload("res://scripts/deck_manager.gd")
const Preview := preload("res://scripts/effects/settle_preview.gd")
const PlayOrder := preload("res://scripts/battle/play_order.gd")
const AttackEffects := preload("res://scripts/battle/attack_effects.gd")
const TimingBusScript := preload("res://scripts/effects/timing_bus.gd")

var _check

func run(checks) -> void:
	_check = checks
	_deck_limits()
	_enemy_candidates()
	_planning_and_payment()
	_pairing()
	_pending_selection()
	_attack_follow_up_waits()
	_timed_attack()
	_preview_and_damage()
	_intent_attacks()
	_kill_reactions()

func _deck_limits() -> void:
	# 卡库尚无红卡；在本进程临时补两条定义，不写入 data 或 user://。
	var original := GameData.card_database
	var db := CardDatabase.new()
	for id in ["测试红甲", "测试红乙"]:
		db._cards[id] = {"id": id, "name": id, "rarity": "unique"}
	GameData.card_database = db
	var rows := [{"card_id": "测试红甲", "count": 1}, {"card_id": "测试红乙", "count": 1},
		{"card_id": "贪食", "count": 2.0}, {"card_id": "贪食", "count": 1},
		{"card_id": "格挡", "count": 3}]
	_check.ok("编辑允许不足九张、不同红卡与三张史诗", DeckManager.validate_deck(rows, true).valid)
	_check.ok("同一草稿不能保存或出战", not DeckManager.validate_deck(rows).valid
		and not DeckManager.validate_battle_deck(db.create_deck(rows)).valid)
	for id in ["测试红甲", "贪食"]:
		var invalid := rows + [{"card_id": id, "count": 1}]
		_check.ok("分行超限拒绝：" + id, not DeckManager.validate_deck(invalid, true).valid
			and not DeckManager.validate_battle_deck(db.create_deck(invalid)).valid)
	rows.append({"card_id": "斩击", "count": 1})
	_check.ok("九张合法配置与逐张出战判定一致", DeckManager.validate_deck(rows).valid
		and DeckManager.validate_battle_deck(db.create_deck(rows)).valid)
	_check.ok("拒绝第十张", not DeckManager.validate_deck(rows + [{"card_id": "斩击", "count": 1}], true).valid)
	GameData.card_database = original

func _enemy_candidates() -> void:
	var ai := EnemyAI.new()
	var enemy := EnemyUnit.new(EnemyData.new({"slots": 1}))
	var player := PlayerManager.new()
	var cards := CardSystem.new()
	var free := GameData.card_database.get_card("寒芒出鞘")
	var normal := GameData.card_database.get_card("斩击")
	cards.add_to_hand(free)
	_check.eq("只有免骰牌的敌人不出牌", [], ai.decide_plays(enemy, 0, cards, player, [enemy]))
	cards.add_to_hand(normal)
	enemy.hook_chain.register(HookRegistry.HOOK_AI_PICK_CARD_OVERRIDE, func(_v, _ctx): return free)
	var plays := ai.decide_plays(enemy, 0, cards, player, [enemy])
	_check.ok("强制免骰被拒，改从合法候选中选择", plays.size() == 1 and plays[0].card == normal)
	_check.ok("AI 规划不删手牌", cards.get_hand() == [free, normal])

func _battle(enemy_card: String, speed: int = 3, enemy_hp: int = 60) -> BattleController:
	GameData.initialize_new_run()
	var bc := BattleController.new()
	var enemy := EnemyData.new({"max_hp": enemy_hp, "speed_min": 3, "speed_max": 3,
		"deck": [{"card_id": enemy_card, "count": 6}]})
	bc.setup_battle(null, GameData.card_database.create_deck([{"card_id": "斩击", "count": 6}]), [enemy])
	bc.player_manager.speed_min = speed
	bc.player_manager.speed_max = speed
	bc.start_battle()
	_check.eq("准备前拒绝装牌", "wrong_state", bc.request_play_card(bc.card_system.get_hand()[0], 0).code)
	_check.eq("无界面推进回合准备", "ok", bc.request_end_turn().code)
	return bc

func _planning_and_payment() -> void:
	var bc := _battle("铁壁")
	var pm := bc.player_manager
	var cs := bc.card_system
	var plan := bc.turn_plan
	var two := GameData.card_database.get_card("攻守兼备")
	var one := GameData.card_database.get_card("重斩")
	var free := GameData.card_database.get_card("寒芒出鞘")
	var conditional := GameData.card_database.get_card("逆流")
	for card in [two, one, free, conditional]:
		cs.add_to_hand(card)
	var searched: CardData = cs.get_hand()[0]
	cs.move_hand_to_draw_pile(searched)
	_check.ok("准备三点能量", pm.spend_energy(pm.energy - 3))
	_check.eq("同名复制品不能代替手牌", "not_found", bc.request_play_card(two.duplicate(), 0).code)
	_check.eq("普通牌也检查生命条件", "disabled", bc.request_play_card(conditional, 0).code)
	_check.eq("非法拖放不离手", "not_found", bc.request_play_card(two, 0, {"enemy_index": 0, "slot_index": 99}).code)
	_check.ok("装二费，待指向也预留", bc.request_play_card(two, 0).ok and plan.available_energy() == 1)
	_check.eq("缺目标不提交", "needs_target", bc.request_end_turn().code)
	_check.eq("等目标不能插入免骰牌", "needs_target", bc.request_play_card(free).code)
	_check.ok("选目标再装一费", bc.request_select_target(0, 0).ok and bc.request_play_card(one, 1).ok
		and bc.request_select_target(0, 0).ok)
	var paid := []
	var recycled := []
	pm.energy_changed.connect(func(current, _max): paid.append(current))
	cs.card_played.connect(func(card, _target): recycled.append(card))
	_check.eq("免骰不能动用三点预留", "disabled", bc.request_play_card(free).code)
	_check.ok("拒绝不移牌、不扣费", cs.get_hand().has(free) and paid.is_empty() and recycled.is_empty())
	_check.ok("卸下一费只释放预留", bc.request_unload_dice(1).ok and plan.available_energy() == 1
		and plan.target_at(1) == null and cs.get_hand().count(one) == 1 and paid.is_empty())
	_check.ok("同实例再装，不能重复装卸", bc.request_play_card(one, 1).ok
		and bc.request_unload_dice(1).ok and not bc.request_unload_dice(1).ok)
	_check.ok("免骰即时支付和检索", bc.request_play_card(free).ok and pm.energy == 2
		and cs.get_hand().has(searched) and cs.draw_pile.count(free) == 1)
	_check.eq("不能重打已离手的免骰牌", "not_found", bc.request_play_card(free).code)
	var before := plan.pending_plays.duplicate(true)
	bc.hook_chain.register(HookRegistry.TIMING_ACT_START_PRE, func(v, _ctx):
		_check.ok("pre 改变实时预算", pm.spend_energy(1))
		return v, 0, "test_budget")
	_check.eq("pre 后不足拒绝整批", "disabled", bc.request_end_turn().code)
	_check.ok("保留规划和敌方意图，不额外扣款", plan.card_at(0) == two and pm.energy == 1
		and plan.pending_plays == before and bc.state_machine.is_player_select())
	bc.hook_chain.unregister(HookRegistry.TIMING_ACT_START_PRE, "test_budget")
	pm.restore_energy(1)
	var speed_snapshot := plan.player_speeds.duplicate()
	var state_before := BattleRules.rng.state
	bc.hook_chain.register(HookRegistry.TIMING_ACT_START_MAIN, func(v, _ctx):
		_check.eq("确认不重掷", state_before, BattleRules.rng.state)
		_check.eq("槽速沿用准备值", speed_snapshot[0], plan.pending_plays.back().speed)
		_check.eq("确认不可重入", "wrong_state", bc.request_end_turn().code)
		return v)
	_check.ok("恢复预算后可以确认", bc.request_end_turn().ok)
	_check.ok("免骰与普通牌各回收一次", recycled == [free, two])
	_check.eq("实付、钩子消耗、补回、整批实付、次轮回复", [2, 1, 2, 0, 1], paid)

func _pairing() -> void:
	var bc := _battle("斩击")
	var plan := bc.turn_plan
	var hand := bc.card_system.get_hand()
	_check.ok("单向指定敌骰", bc.request_play_card(hand[0], 1).ok and bc.request_select_target(0, 0).ok)
	_check.ok("同速不拦截", bc.preview_clash_targets().is_empty())
	var order := PlayOrder.build(plan.pending_plays + plan.planned_plays())
	_check.ok("同速单张仍玩家优先", order.size() == 2 and order[0].is_player)
	_check.ok("同速互指仍配对", bc.request_play_card(hand[1], 0).ok and bc.request_select_target(0, 0).ok
		and bc.preview_clash_targets().keys() == [0])
	var fast := _battle("斩击", 4)
	var target := {"enemy_index": 0, "slot_index": 0}
	_check.ok("严格更快能拦截", fast.request_play_card(fast.card_system.get_hand()[0], 1, target).ok
		and fast.preview_clash_targets().has(1))
	_check.eq("预览不改敌方目标", 0, fast.turn_plan.pending_plays[0].target_dice.slot_index)
	var defense := GameData.card_database.get_card("格挡")
	fast.card_system.add_to_hand(defense)
	_check.ok("主动撤销后用更快的纯防御牌掩护", fast.request_unload_dice(1).ok and fast.request_play_card(defense, 1).ok)
	order = PlayOrder.build(fast.turn_plan.pending_plays + fast.turn_plan.planned_plays())
	_check.ok("防御对先完整结算防御", order.size() == 1 and order[0].type == "defense"
		and order[0].plays[0].card == defense)
	var isolated := defense.duplicate()
	isolated.tags.append("NoClash")
	fast.card_system.add_to_hand(isolated)
	_check.ok("换成不参与对拼的防御牌", fast.request_unload_dice(1).ok and fast.request_play_card(isolated, 0).ok)
	order = PlayOrder.build(fast.turn_plan.pending_plays + fast.turn_plan.planned_plays())
	_check.ok("直接指向也不能绕过 NoClash", order.size() == 2 and order[0].type == "single")

func _pending_selection() -> void:
	var bc := _battle("格挡")
	var cs := bc.card_system
	var choice := bc.effect_resolver.selection
	var card := CardData.new({"tags": ["NoDice"], "effects": [
		{"effect_type": "flow_reversal"}, {"effect_type": "block", "value": 2}]})
	cs.add_to_hand(card)
	_check.ok("免骰选牌挂起，后续效果未执行", bc.request_play_card(card).ok and choice.is_active()
		and bc.player_manager.block == 0 and cs.is_in_play(card))
	_check.eq("选牌中不得确认行动", "wrong_state", bc.request_end_turn().code)
	_check.eq("选牌中不得装牌", "wrong_state", bc.request_play_card(cs.get_hand()[0], 0).code)
	_check.ok("跳过也恢复，不滞留输入锁", choice.submit([]).ok and bc.turn_plan.can_act()
		and bc.player_manager.block == 2 and cs.draw_pile.count(card) == 1)
	cs.draw_selected([card])
	_check.ok("重新抽到后可再次发起选择", bc.request_play_card(card).ok and choice.is_active())
	var selected := choice.options().slice(0, 5)
	_check.ok("逆流第二步提供牌堆", choice.submit(selected).ok and choice.options().size() == 5)
	_check.ok("重复实例被拒且保持等待", not choice.submit([selected[0], selected[0]]).ok and choice.is_active())
	_check.ok("提交后恢复效果并回收", choice.submit([selected[0]]).ok and cs.get_hand().has(selected[0])
		and bc.player_manager.block == 4 and cs.draw_pile.count(card) == 1 and bc.turn_plan.can_act())
	_check.eq("旧选择不能二次恢复", "wrong_state", choice.submit([]).code)

func _attack_follow_up_waits() -> void:
	for slot in [0, 1]: # 互指拼点 / 同速单张
		var bc := _battle("斩击")
		var resolver := bc.effect_resolver
		var trace := []
		resolver.register_effect_handler("test_mark", func(e, _source, _target):
			trace.append(e.mark)
			return {"success": true, "value": 0})
		resolver.register_attack_handler("test_choice_attack", func(_e, _ctx):
			return {"base": 7, "after": [{"effect_type": "flow_reversal"}, {"effect_type": "test_mark", "mark": "after"}]})
		var card := CardData.new({"effects": [{"effect_type": "test_choice_attack"}, {"effect_type": "test_mark", "mark": "card"}]})
		bc.card_system.add_to_hand(card)
		bc.card_system.card_played.connect(func(_card, _target): trace.append("recycled"))
		_check.ok("槽%d 攻击后续等待" % slot, bc.request_play_card(card, slot).ok and bc.request_select_target(0, 0).ok
			and bc.request_end_turn().ok and resolver.selection.is_active() and trace.is_empty() and bc.card_system.is_in_play(card))
		_check.ok("槽%d 回应后顺序继续并只回收一次" % slot, resolver.selection.submit([]).ok
			and trace == ["after", "card", "recycled"])

func _timed_attack() -> void:
	for slot in [0, 1]:
		var bc := _battle("斩击")
		var resolver := bc.effect_resolver
		var pm := bc.player_manager
		var enemy: EnemyUnit = bc.enemy_system.enemies[0]
		var when_key := HookRegistry.TIMING_CLASH_POST if slot == 0 else HookRegistry.TIMING_PLAY_POST
		var card := CardData.new({"effects": [{"effect_type": "damage", "value": 7, "timing": when_key}]})
		resolver.apply_buff({"buff_id": "strength", "stacks": 1}, pm)
		bc.card_system.add_to_hand(card)
		_check.ok("装载定时攻击", bc.request_play_card(card, slot).ok and bc.request_select_target(0, 0).ok)
		var plan := bc.turn_plan
		var entries := Preview.preview_clash(plan.planned_plays()[0], plan.pending_plays[0], resolver) if slot == 0 \
			else Preview.preview_single(card, pm, enemy, resolver)
		_check.ok("%s 预演不计算也不挂监听" % when_key, entries.is_empty() and TimingBusScript.count(when_key) == 0)
		var before := []
		var chain := bc.hook_chain if slot == 0 else pm.hook_chain
		chain.register(when_key, func(v, _ctx):
			before.append(enemy.current_hp)
			return v)
		_check.ok("%s 到点才命中一次" % when_key, bc.request_end_turn().ok and before == [60]
			and enemy.current_hp == 52 and pm.current_hp == 45 and TimingBusScript.count(when_key) == 0)

func _preview_and_damage() -> void:
	var resolver := EffectResolver.new()
	var source := PlayerManager.new()
	var target := EnemyUnit.new(EnemyData.new({}))
	var card := GameData.card_database.get_card("斩击")
	var hits := []
	var attempts := []
	source.hook_chain.register(HookRegistry.HOOK_ON_ATTACK_HIT, func(v, _ctx):
		attempts.append(v)
		return v)
	source.hook_chain.register(HookRegistry.HOOK_ON_DAMAGE_DEALT, func(v, ctx):
		hits.append([ctx.source, ctx.target, ctx.amount])
		return v)
	resolver.resolve_effect({"effect_type": "block", "value": 2, "timing": "damage.pre"}, source, source)
	target.gain_block(5)
	Preview.preview_single(card, source, target, resolver)
	_check.ok("预演不发真实命中、不改护甲或消费一次性效果", attempts.is_empty() and source.block == 0 and target.block == 5)
	resolver.resolve_effect(card.effects[0], source, target)
	_check.ok("真实攻击消费一次，护甲全挡不触发扣血回调", attempts == [5] and source.block == 2
		and target.block == 0 and hits.is_empty())
	resolver.resolve_effect(card.effects[0], source, target)
	_check.ok("实际命中回调携带双方和数值", hits == [[source, target, 5]])
	var scaled := {"effect_type": "damage", "value": 3, "base_stat": "strength"}
	resolver.apply_buff({"buff_id": "strength", "stacks": 2}, source)
	var resolved := []
	resolver.effect_resolved.connect(func(kind: String, result: Dictionary): resolved.append([kind, result.value]))
	resolver.resolve_effect(scaled, source, target)
	resolver.resolve_effect(scaled, source, target)
	_check.eq("重复结算不污染原值", 3, scaled.value)
	_check.eq("相同基础修正只算一次且类型为字符串", [["damage", 7], ["damage", 7]], resolved)

func _intent_attacks() -> void:
	var intent := GameData.card_database.get_card("杀意")
	_intent_case(intent, "斩击", 0, 60, 5, [10])
	_intent_case(intent, "斩击", 0, 5, 5, []) # 差值击杀，跳过后续
	_intent_case(intent, "斩击", 1, 60, 10, [10]) # 同速单向，不拼点
	var other := CardData.new({"name": "试探", "effects": [
		{"effect_type": "intent_damage", "value": 8, "self_damage": 3, "lost_hp_ratio": 0.25}]})
	_intent_case(other, "斩击", 0, 60, 3, [3])
	_intent_case(other, "斩击", 1, 60, 8, [3])
	_intent_case(other, "批命", 0, 60, 10, [], 8) # 不含攻击：8 + 8 × 0.25
	_intent_case(CardData.new({"effects": [{"effect_type": "intent_damage"}]}), "斩击", 0, 60, 5, [10])
	var bc := _battle("斩击")
	# 全新注册键复用描述器；若预演或拼点按类型名穷举，下面两条就会失败。
	bc.effect_resolver.register_attack_handler("test_intent", AttackEffects.by_intent)
	other.effects[0].effect_type = "test_intent"
	bc.effect_resolver.apply_buff({"buff_id": "strength", "stacks": 2}, bc.player_manager)
	var entries := Preview.preview_single(other, bc.player_manager, bc.enemy_system.enemies[0], bc.effect_resolver)
	_check.ok("参数化攻击也预览力量，不执行独立自伤", not entries.is_empty()
		and bc.player_manager.current_hp == 50 and bc.enemy_system.enemies[0].current_hp == 60)
	bc.card_system.add_to_hand(other)
	_check.ok("新注册键走同一差值和后续", bc.request_play_card(other, 0).ok and bc.request_select_target(0, 0).ok
		and bc.request_end_turn().ok and bc.player_manager.current_hp == 47 and bc.enemy_system.enemies[0].current_hp == 55)

func _intent_case(card: CardData, enemy_card: String, slot: int, hp: int, loss: int, self_hits: Array, injured: int = 0) -> void:
	var bc := _battle(enemy_card, 3, hp)
	var enemy: EnemyUnit = bc.enemy_system.enemies[0]
	var pm := bc.player_manager
	var seen := []
	if injured > 0:
		enemy.take_damage(injured)
	pm.hook_chain.register(HookRegistry.HOOK_ON_DAMAGE_TAKEN, func(v, ctx):
		if ctx.source == pm:
			seen.append(v)
		return v)
	var label := "%s 对 %s 槽%d HP%d" % [card.name, enemy_card, slot, hp]
	var before := enemy.current_hp
	bc.card_system.add_to_hand(card)
	Preview.preview_single(card, pm, enemy, bc.effect_resolver)
	_check.ok(label + " 预演未伤害", seen.is_empty() and pm.current_hp == pm.max_hp and enemy.current_hp == before)
	_check.ok(label + " 受理", bc.request_play_card(card, slot).ok and bc.request_select_target(0, 0).ok
		and bc.request_end_turn().ok)
	_check.eq(label + " 对敌不重放", loss, before - enemy.current_hp)
	_check.eq(label + " 自伤来源及次数", self_hits, seen)

func _kill_reactions() -> void:
	# 同速下槽 0 互指、槽 1 单张，两条路径都击杀最后一敌。
	for slot in [0, 1]:
		for id in ["贪食", "契约"]:
			var bc := _battle("斩击", 3, 5)
			var card := GameData.card_database.get_card(id)
			bc.card_system.add_to_hand(card)
			var observed := []
			var changes := []
			bc.player_manager.max_hp_changed.connect(func(_old, current): changes.append(current))
			bc.battle_ended.connect(func(won):
				observed.append([won, bc.player_manager.max_hp, GameData.player_max_hp, GameData.player_current_hp]))
			_check.ok("击杀最后一敌", bc.request_play_card(card, slot).ok and bc.request_select_target(0, 0).ok
				and bc.request_end_turn().ok)
			var expected := 55 if id == "贪食" else 49
			_check.eq("%s 槽%d 仅一次上限变化" % [id, slot], [expected], changes)
			_check.eq("%s 槽%d 终局观察到写回" % [id, slot], [[true, expected, expected, mini(50, expected)]], observed)
	var resolver := EffectResolver.new()
	var player := PlayerManager.new(50)
	var enemy := EnemyUnit.new(EnemyData.new({"max_hp": 15}))
	var effect := {"effect_type": "damage_if_kill_max_hp", "value": 10, "max_hp_gain": 7}
	enemy.gain_block(10)
	resolver.resolve_effect(effect, player, enemy)
	resolver.resolve_effect(effect, player, enemy)
	resolver.apply_buff({"buff_id": "thin_burial"}, player)
	resolver.resolve_effect(effect, player, enemy)
	_check.ok("全挡、未死和薄葬阻止死亡都不触发", player.max_hp == 50 and enemy.current_hp == 1 and not enemy.is_dead)
	player.buff_manager.remove_buff("thin_burial")
	resolver.resolve_effect(effect, player, enemy)
	resolver.resolve_effect(effect, player, enemy)
	_check.eq("击杀按参数结算，已死目标不重复奖励", 57, player.max_hp)
	resolver.resolve_effect({"effect_type": "contract", "value": 50}, player, EnemyUnit.new(EnemyData.new({})))
	_check.eq("旧存档契约仍扣一点上限", 56, player.max_hp)
	var nested := EnemyUnit.new(EnemyData.new({"max_hp": 11}))
	player.hook_chain.register(HookRegistry.HOOK_ON_DAMAGE_DEALT, func(v, ctx):
		if not ctx.target.is_dead:
			resolver.resolve_effect({"effect_type": "damage", "value": 1}, player, ctx.target)
		return v)
	resolver.resolve_effect(effect, player, nested)
	_check.ok("扣血反应补刀不能把击杀算给外层", nested.is_dead and player.max_hp == 56)
