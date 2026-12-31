## ============================================================================
## 敌人出牌 AI（通用基类）
## ----------------------------------------------------------------------------
## 设计原则（见 AGENTS.md 涌现式实现原则 + project_battle_system_redesign）：
##   - 敌人完全对称：有卡组+能量+槽位+速度，和玩家同一套出牌规则，只是决策者是 AI
##   - 敌人先决定意图、玩家再决策 → 敌人选目标时看不到玩家信息，目标选择只做"分布约束"
##   - 敌人特性由牌组决定，AI 不引入策略标签；通用逻辑只负责"让敌人出牌"
##   - 特殊敌人通过继承本类重写 decide_plays / 子步骤实现
##
## 扩展性：每步留 override + modify weight 两类钩子（挂在 enemy.hook_chain）
##   - HOOK_AI_CAN_PLAY             override  能否出牌（眩晕/沉默拦截）
##   - HOOK_AI_PICK_CARD_OVERRIDE    override  强制选牌（下回合必出 X 计划）
##   - HOOK_AI_CARD_WEIGHT          modify   选牌权重（牌组优先级/倾向）
##   - HOOK_AI_TARGET_DICE_OVERRIDE  override  强制目标骰子（集火）
##   - HOOK_AI_TARGET_DICE_WEIGHT    modify   目标骰子权重（嘲讽吸引）
##   - HOOK_AI_ON_PLAYED            event    出牌后事件（条件触发器记录）
##
## 无钩子时通用逻辑退化：随机选牌 + 全局取模均匀分布选目标骰子
## ============================================================================
class_name EnemyAI
extends RefCounted

static func can_choose(card: CardData, enemy: EnemyUnit) -> bool:
	return card != null and not card.is_no_dice() and card.can_play(enemy)

## 为敌人决定每个槽位的出牌
## 返回数组：[{card, target, target_dice, slot_index}, ...]
## @param enemy_idx: 敌人在 enemies 数组中的索引（用于目标骰子全局分布偏移）
func decide_plays(enemy: EnemyUnit, enemy_idx: int, card_system: CardSystem, player_manager: PlayerManager, enemies: Array) -> Array:
	var plays: Array = []
	# 只过滤候选副本，不从敌人手牌或卡组删除 NoDice。
	var hand := card_system.get_hand()
	if hand.is_empty():
		return plays
	var available_energy = enemy.energy
	var slots_used = 0
	for slot_index in enemy.slots:
		if slots_used >= enemy.slots:
			break
		# 1. 出牌资格判定（钩子可阻止：眩晕/沉默等）
		if not _can_play(enemy, slot_index):
			continue
		# 2. 选牌（钩子可强制/加权）
		var card = _pick_card(enemy, hand, available_energy, slot_index)
		if card == null:
			break
		if not can_choose(card, enemy) or not hand.has(card) or card.cost > available_energy:
			push_warning("EnemyAI: 拒绝非法选牌")
			continue
		# 3. 选目标（仅 single_enemy 攻击卡需要指向玩家骰子）
		var target_info = _pick_target(card, enemy, enemy_idx, slot_index, player_manager, enemies)
		plays.append({"card": card, "target": target_info.target, "target_dice": target_info.target_dice, "slot_index": slot_index})
		available_energy -= card.cost
		slots_used += 1
		hand.erase(card)
		# 4. 出牌后事件钩子（条件触发器记录等）
		_trigger_on_played(enemy, card, slot_index, target_info.target_dice)
	return plays

## 出牌资格判定（钩子点：HOOK_AI_CAN_PLAY）
func _can_play(enemy: EnemyUnit, slot_index: int) -> bool:
	var ctx: Dictionary = {"enemy": enemy, "slot_index": slot_index}
	var result = enemy.hook_chain.trigger(HookRegistry.HOOK_AI_CAN_PLAY, true, ctx)
	return bool(result)

## 选牌（钩子点：HOOK_AI_PICK_CARD_OVERRIDE / HOOK_AI_CARD_WEIGHT）
func _pick_card(enemy: EnemyUnit, hand: Array, available_energy: int, slot_index: int) -> CardData:
	# 强制与加权选择共用同一候选集。钩子拿到的是快照，不能往候选里塞牌。
	var candidates := hand.filter(func(card): return can_choose(card, enemy))
	var override_ctx: Dictionary = {"enemy": enemy, "hand": candidates.duplicate(), "available_energy": available_energy, "slot_index": slot_index}
	var forced = enemy.hook_chain.trigger(HookRegistry.HOOK_AI_PICK_CARD_OVERRIDE, null, override_ctx)
	var affordable: Array = []
	for card in candidates:
		if card.cost <= available_energy:
			affordable.append(card)
	if forced is CardData and affordable.has(forced):
		return forced
	if affordable.is_empty():
		return null
	var weights: Array = []
	for card in affordable:
		var w_ctx: Dictionary = {"enemy": enemy, "card": card, "slot_index": slot_index}
		var w = enemy.hook_chain.trigger(HookRegistry.HOOK_AI_CARD_WEIGHT, 1.0, w_ctx)
		weights.append(max(float(w), 0.0))
	return _weighted_pick(affordable, weights)

## 选目标（仅 single_enemy 攻击卡需要指向玩家骰子）
func _pick_target(card: CardData, enemy: EnemyUnit, enemy_idx: int, slot_index: int, player_manager: PlayerManager, enemies: Array) -> Dictionary:
	if card.target_type == "self":
		return {"target": enemy, "target_dice": null}
	if card.target_type == "single_enemy":
		var player_slots = player_manager.slots
		var dice_slot = _pick_target_dice(enemy, card, enemy_idx, slot_index, player_slots)
		return {"target": player_manager, "target_dice": {"is_player": true, "enemy_index": -1, "slot_index": dice_slot}}
	return {"target": player_manager, "target_dice": null}

## 选目标骰子槽位（钩子点：HOOK_AI_TARGET_DICE_OVERRIDE / HOOK_AI_TARGET_DICE_WEIGHT）
## 通用逻辑：全局取模均匀分布，保证多敌人/多槽位不全部撞同一颗玩家骰子
func _pick_target_dice(enemy: EnemyUnit, card: CardData, enemy_idx: int, slot_index: int, player_slots: int) -> int:
	if player_slots <= 0:
		return 0
	# 先查 override 钩子（强制集火某骰子等）
	var override_ctx: Dictionary = {"enemy": enemy, "card": card, "slot_index": slot_index, "player_slots": player_slots}
	var forced = enemy.hook_chain.trigger(HookRegistry.HOOK_AI_TARGET_DICE_OVERRIDE, null, override_ctx)
	if forced is Dictionary and forced.has("slot_index"):
		var s = int(forced["slot_index"])
		if s >= 0 and s < player_slots:
			return s
	# 查 weight 钩子（嘲讽吸引等），无钩子时退化为全局取模均匀分布
	var has_weight = enemy.hook_chain.has_hooks(HookRegistry.HOOK_AI_TARGET_DICE_WEIGHT)
	if not has_weight:
		# 全局取模分布：偏移 = 敌人索引 * 该敌人槽位数 + 本槽位索引
		var offset = enemy_idx * enemy.slots + slot_index
		return offset % player_slots
	# 有权重钩子：按权重抽样
	var slots: Array = []
	var weights: Array = []
	for ps in player_slots:
		slots.append(ps)
		var w_ctx: Dictionary = {"enemy": enemy, "card": card, "slot_index": slot_index, "player_slot": ps}
		var w = enemy.hook_chain.trigger(HookRegistry.HOOK_AI_TARGET_DICE_WEIGHT, 1.0, w_ctx)
		weights.append(max(float(w), 0.0))
	return _weighted_pick(slots, weights)

## 出牌后事件钩子（HOOK_AI_ON_PLAYED）
func _trigger_on_played(enemy: EnemyUnit, card: CardData, slot_index: int, target_dice) -> void:
	var ctx: Dictionary = {"enemy": enemy, "card": card, "slot_index": slot_index, "target_dice": target_dice}
	enemy.hook_chain.trigger(HookRegistry.HOOK_AI_ON_PLAYED, 0, ctx)

## 加权抽样：按权重随机选一个元素（权重全 0 时退化为均匀随机）
## 随机源走 BattleRules.rng（玩法随机流），保证固定 seed 可复现
static func _weighted_pick(items: Array, weights: Array) -> Variant:
	if items.is_empty():
		return null
	if items.size() == 1:
		return items[0]
	var total: float = 0.0
	for w in weights:
		total += w
	if total <= 0.0:
		return items[BattleRules.rng.randi_range(0, items.size() - 1)]
	var roll = BattleRules.rng.randf() * total
	var cum: float = 0.0
	for i in items.size():
		cum += weights[i]
		if roll < cum:
			return items[i]
	return items.back()

## 根据 EnemyData.ai_class 加载对应 AI 实例（空=通用）
static func create_for(enemy_data: EnemyData) -> EnemyAI:
	var cls_path = enemy_data.ai_class if enemy_data != null else ""
	if cls_path == "":
		return EnemyAI.new()
	var script = load(cls_path)
	if script == null:
		push_warning("EnemyAI: 无法加载 ai_class 脚本 '%s'，回退通用 AI" % cls_path)
		return EnemyAI.new()
	return script.new()