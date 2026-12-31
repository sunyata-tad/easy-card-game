## 玩家规划与确认。只持有战斗对象；没有 Control、节点索引或动画回调。
extends RefCounted

var active_slot := -1
var awaiting_slot: int:
	get:
		for slot in _slots:
			if _slots[slot].card.target_type == "single_enemy" and _slots[slot].target_dice == null:
				return slot
		return -1

var player_speeds: Array = []
var enemy_speeds: Dictionary = {}
var enemy_decks: Dictionary = {}
## 始终保留同一数组，EffectResolver 也用它读敌人意图。
var pending_plays: Array = []

var _slots: Dictionary = {}
var _busy := false
var _state: StateMachine
var _cards: CardSystem
var _player: PlayerManager
var _enemies: EnemySystem
var _resolver: EffectResolver

func _init(state: StateMachine, cards: CardSystem, player: PlayerManager, enemies: EnemySystem, resolver: EffectResolver):
	_state = state
	_cards = cards
	_player = player
	_enemies = enemies
	_resolver = resolver

func prepare() -> void:
	active_slot = -1
	_busy = false
	player_speeds.clear()
	enemy_speeds.clear()
	pending_plays.clear()

func roll_speeds() -> void:
	for i in _player.slots:
		player_speeds.append(_roll_slot(_player))
	# 旧版玩家按降序显示并按显示槽出牌，敌人按 AI 的原槽号结算。
	player_speeds.sort()
	player_speeds.reverse()
	for index in _enemies.enemies.size():
		var enemy: EnemyUnit = _enemies.enemies[index]
		if enemy.is_dead:
			continue
		var speeds := []
		for i in enemy.slots:
			speeds.append(_roll_slot(enemy))
		enemy_speeds[index] = speeds

func _roll_slot(unit) -> int:
	var base := BattleRules.roll_speed(unit.speed_min, unit.speed_max)
	if BattleRules.speed_is_infinite(base):
		return base
	var swift = unit.buff_manager.get_buff_by_id("swift")
	return mini(base + swift.stacks, BattleRules.SPEED_CAP) if swift and swift.stacks > 0 else base

func add_enemy_play(index: int, play: Dictionary) -> bool:
	# 自定义 AI 可以覆盖 decide_plays，交付意图时仍要过同一门槛。
	if not _valid_intent(index, play):
		push_warning("TurnPlan: 拒绝敌人 %d 的非法意图" % index)
		return false
	var enemy: EnemyUnit = _enemies.enemies[index]
	var card: CardData = play.card
	var slot: int = play.slot_index
	for other in pending_plays:
		if other.source == enemy and (other.slot_index == slot or other.card == card):
			push_warning("TurnPlan: 敌人 %d 重复使用槽位或卡牌" % index)
			return false
	pending_plays.append({
		"card": card, "source": enemy, "target": play.target, "target_dice": play.get("target_dice"),
		"speed": enemy_speeds[index][slot], "is_player": false, "slot_index": slot, "enemy_index": index,
	})
	return true

func _valid_intent(index: int, play: Dictionary) -> bool:
	var card: CardData = play.get("card")
	var slot: int = play.get("slot_index", -1)
	var enemy := target_enemy(index, slot)
	var deck: CardSystem = enemy_decks.get(index)
	if not enemy or not deck or not EnemyAI.can_choose(card, enemy) or not deck.can_take_for_play(card):
		return false
	if card.target_type == "single_enemy":
		var ref = play.get("target_dice")
		return play.get("target") == _player and ref is Dictionary and ref.get("is_player", false) \
			and _valid_player_slot(ref.get("slot_index", -1))
	return play.get("target") == enemy if card.target_type == "self" else play.has("target")

func _valid_player_slot(slot: int) -> bool:
	return slot >= 0 and slot < _player.slots and slot < player_speeds.size()

func card_at(slot: int) -> CardData:
	return _slots[slot].card if _slots.has(slot) else null

func target_at(slot: int) -> Variant:
	var target = _slots[slot].target_dice if _slots.has(slot) else null
	return target.duplicate() if target != null else null

func reserved_cost() -> int:
	var total := 0
	for play in _slots.values():
		total += play.card.cost
	return total

func available_energy() -> int:
	return _player.energy - reserved_cost()

func can_act() -> bool:
	return not _busy and _planning()

func _planning() -> bool:
	return _state.is_player_select() and _player.is_alive() and not _resolver.selection.is_active()

func _input_status() -> Dictionary:
	if not can_act():
		return {"ok": false, "code": "wrong_state"}
	if awaiting_slot >= 0:
		return {"ok": false, "code": "needs_target", "error": "请先选择目标或卸下卡牌"}
	return {"ok": true, "code": "ok"}

func select_dice(slot: int) -> Dictionary:
	var status := _input_status()
	if not status.ok:
		return status
	if not _valid_player_slot(slot):
		return {"ok": false, "code": "not_found"}
	active_slot = -1 if active_slot == slot else slot
	return status

func unload(slot: int) -> Dictionary:
	if not can_act():
		return {"ok": false, "code": "wrong_state"}
	if not _slots.has(slot):
		return {"ok": false, "code": "not_found"}
	var play: Dictionary = _slots[slot]
	_busy = true
	_slots.erase(slot)
	var returned := _cards.return_to_hand(play.card)
	_busy = false
	if not returned:
		_slots[slot] = play
		return {"ok": false, "code": "not_found", "error": "卡牌已不在槽中"}
	return {"ok": true, "code": "ok"}

func target_enemy(index: int, slot: int) -> EnemyUnit:
	if index < 0 or index >= _enemies.enemies.size() or not enemy_speeds.has(index):
		return null
	var unit: EnemyUnit = _enemies.enemies[index]
	if not unit.is_alive() or slot < 0 or slot >= unit.slots or slot >= enemy_speeds[index].size():
		return null
	return unit

func _set_target(play: Dictionary, index: int, slot: int) -> bool:
	var enemy := target_enemy(index, slot)
	if enemy == null:
		return false
	play.target = enemy
	play.target_dice = {"is_player": false, "enemy_index": index, "slot_index": slot}
	return true

func select_target(index: int, slot: int) -> Dictionary:
	var waiting := awaiting_slot
	if not can_act() or waiting < 0:
		return {"ok": false, "code": "wrong_state"}
	if not _set_target(_slots[waiting], index, slot):
		return {"ok": false, "code": "not_found", "error": "目标骰子不可用"}
	return {"ok": true, "code": "ok"}

func play_status(card: CardData, slot: int = -1) -> Dictionary:
	var status := _input_status()
	if not status.ok:
		return status
	if not _cards.can_take_for_play(card):
		return {"ok": false, "code": "not_found"}
	if not card.can_play(_player):
		return {"ok": false, "code": "disabled", "error": "不满足出牌条件"}
	if card.cost > available_energy():
		return {"ok": false, "code": "disabled", "error": "可用能量不足"}
	if card.is_no_dice():
		return status
	if slot == -1:
		slot = active_slot
	if slot == -1:
		return {"ok": false, "code": "needs_dice", "error": "请先选择骰子"}
	if not _valid_player_slot(slot):
		return {"ok": false, "code": "not_found"}
	if _slots.has(slot):
		return {"ok": false, "code": "disabled", "error": "该骰子已有卡牌"}
	return status

## 拖放可随请求附上目标；非法落点不能先把牌移走。
func play(card: CardData, slot: int = -1, target_dice: Dictionary = {}) -> Dictionary:
	var status := play_status(card, slot)
	if not status.ok:
		return status
	if card.is_no_dice():
		return _play_free(card)
	if slot == -1:
		slot = active_slot
	var entry := {"card": card, "target": _player if card.target_type == "self" else null, "target_dice": null}
	if card.target_type == "single_enemy" and not target_dice.is_empty():
		if target_dice.get("is_player", false) or not _set_target(
				entry, target_dice.get("enemy_index", -1), target_dice.get("slot_index", -1)):
			return {"ok": false, "code": "not_found", "error": "目标骰子不可用"}
	_busy = true
	var previous_slot := active_slot
	active_slot = -1
	_slots[slot] = entry
	if not _cards.take_for_play(card):
		_slots.erase(slot)
		active_slot = previous_slot
		_busy = false
		return {"ok": false, "code": "not_found"}
	_busy = false
	return status

func _play_free(card: CardData) -> Dictionary:
	_busy = true
	var cost := card.cost
	if not _player.spend_energy(cost, false):
		_busy = false
		return {"ok": false, "code": "disabled", "error": "可用能量不足"}
	if not _cards.take_for_play(card):
		_player.restore_energy(cost, false)
		_busy = false
		return {"ok": false, "code": "not_found"}
	_player.energy_changed.emit(_player.energy, _player.max_energy)
	_resolve_free(card)
	return {"ok": true, "code": "ok"}

func _resolve_free(card: CardData) -> void:
	HookRegistry.trigger_timing(_player.hook_chain, HookRegistry.TIMING_PLAY_PRE, 0, {"card": card, "slot_index": -1})
	_resolver.set_current_timing(HookRegistry.TIMING_PLAY_MAIN)
	HookRegistry.trigger_timing(_player.hook_chain, HookRegistry.TIMING_PLAY_MAIN, 0, {"card": card})
	await _resolver.resolve_effects(card.effects, _player, _player)
	_resolver.set_current_timing(HookRegistry.TIMING_EFFECT_MAIN)
	HookRegistry.trigger_timing(_player.hook_chain, HookRegistry.TIMING_PLAY_POST, 0, {"card": card})
	_cards.recycle_played_card(card, _player)
	_busy = false

## 给箭头预览和确认用同一槽序快照。未指向的牌不能参加预览。
func planned_plays() -> Array:
	var plays := []
	var waiting := awaiting_slot
	for slot in player_speeds.size():
		if not _slots.has(slot) or slot == waiting:
			continue
		var entry: Dictionary = _slots[slot]
		plays.append({
			"card": entry.card, "source": _player, "target": entry.target, "target_dice": target_at(slot),
			"speed": player_speeds[slot], "is_player": true, "slot_index": slot, "enemy_index": 0,
			"cost": entry.card.cost,
		})
	return plays

func confirmation_status() -> Dictionary:
	var status := _input_status()
	return _check_batch({}) if status.ok else status

func _check_batch(costs: Dictionary) -> Dictionary:
	if not _planning():
		return {"ok": false, "code": "wrong_state"}
	var seen := {}
	for slot in _slots:
		var entry: Dictionary = _slots[slot]
		var card: CardData = entry.card
		if not _valid_player_slot(slot) or seen.has(card) or not _cards.is_in_play(card):
			return {"ok": false, "code": "not_found", "error": "装载的卡牌或骰子已失效"}
		seen[card] = true
		if card.is_no_dice() or not card.can_play(_player):
			return {"ok": false, "code": "disabled", "error": "「%s」不满足出牌条件" % card.name}
		if card.target_type == "single_enemy":
			var ref = entry.target_dice
			if ref == null or entry.target == null or entry.target != target_enemy(ref.enemy_index, ref.slot_index):
				return {"ok": false, "code": "needs_target", "error": "请卸下目标失效的卡牌后重新选择"}
	if not _slots.is_empty():
		costs[_player] = reserved_cost()
	for play in pending_plays:
		var enemy: EnemyUnit = play.source
		if enemy.is_dead:
			continue
		if seen.has(play.card) or not _valid_intent(play.enemy_index, play):
			return {"ok": false, "code": "disabled", "error": "敌方意图已失效"}
		seen[play.card] = true
		costs[enemy] = int(costs.get(enemy, 0)) + play.card.cost
	for unit in costs:
		if not unit.can_afford(costs[unit]):
			return {"ok": false, "code": "disabled", "error": "行动能量不足"}
	return {"ok": true, "code": "ok"}

## pre 本身可改变条件。第二次校验至发布期间不 await、不发信号，不暴露半批结果。
func commit(chain: HookChain) -> Dictionary:
	var status := confirmation_status()
	if not status.ok:
		return status
	_busy = true
	HookRegistry.trigger_timing(chain, HookRegistry.TIMING_ACT_START_PRE, 0, {"slot_plays": _slots.size()})
	var costs := {}
	status = _check_batch(costs)
	if not status.ok:
		_busy = false
		return status
	var paid := []
	for unit in costs:
		if not unit.spend_energy(costs[unit], false):
			for previous in paid:
				previous.restore_energy(costs[previous], false)
			_busy = false
			return {"ok": false, "code": "disabled", "error": "行动扣费失败"}
		paid.append(unit)
	pending_plays.append_array(planned_plays())
	_slots.clear()
	active_slot = -1
	for unit in paid:
		unit.energy_changed.emit(unit.energy, unit.max_energy)
	# 直到下次准备阶段都不接受新请求，包括 act.start.main 里的同步重入。
	return status
