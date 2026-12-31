## 效果解析器：将卡牌的 effect 字典翻译成实际的游戏操作（伤害/格挡/治疗/抽牌/buff等）。
## 这是卡牌效果系统的核心，所有卡牌效果的最终执行都经过这个类。
##
## ========== 可扩展架构说明 ==========
## 效果处理器采用"字典注册模式"：effect_type → 处理函数的映射表。
## - 内置效果在 _init() 中通过 _register_default_handlers() 注册
## - 新增效果只需写一个签名为 func(effect: Dictionary, source, target) -> Dictionary 的函数，
##   然后调用 register_effect_handler("新效果名", 处理函数) 即可，无需修改 resolve_effect()
## - 处理器可通过注册表互相调用，实现"复合效果"（如"先施加力量buff，再造成基于力量的伤害"）
##
## 旧版使用 match 硬编码分发，现已改为查表分发，向后兼容所有现有卡牌。
class_name EffectResolver

## 时点总线（headless 下 class_name 类缓存可能没刷新，按项目惯例用 preload 引用，见 gate_battle.gd 头注释）
const TimingBusScript := preload("res://scripts/effects/timing_bus.gd")
## 伤害来源三态（ctx 的 {source, source_kind}）
const DamageSource := preload("res://scripts/effects/damage_source.gd")

var card_database: CardDatabase         ## 卡牌数据库，用于根据卡牌 id 创建卡牌实例
var card_system: CardSystem = null      ## 卡牌系统引用，用于抽牌/弃牌/消耗等操作
var ui_controller = null                ## UI 控制器引用（供需要选择界面的效果使用，如逆流）
var battle_controller = null            ## 战斗控制器引用（由 battle_controller 设置），供"下回合结算队列"等流程注入点使用
var pending_plays: Array = []           ## 待结算出牌列表引用（由 battle_controller 设置），用于推断敌人意图
var _temp_hook_ids: Array = []          ## 临时攻击力钩子的 id 列表，用于清理

## 效果处理器注册表：{ "effect_type": Callable }
## Callable 签名为 func(effect: Dictionary, source, target) -> Dictionary
var _handlers: Dictionary = {}

## [未连接] 效果结算完成通知。若已连接接收方，请删除此标记注释。
signal effect_resolved(effect_type: int, result: Dictionary)  ## 效果结算完成
## [未连接] 造成伤害通知。若已连接接收方，请删除此标记注释。
signal damage_dealt(target, amount: int)    ## 造成了伤害
signal block_gained(target, amount: int)    ## 获得了格挡
signal healing_done(target, amount: int)    ## 完成了治疗
## [未连接] 抽牌通知。若已连接接收方，请删除此标记注释。
signal cards_drawn(count: int)              ## 抽了牌
## [未连接] 施加buff通知。若已连接接收方，请删除此标记注释。
signal buff_applied(target, buff: BuffData) ## 施加了 buff
## 异步效果（如逆流选牌）完成通知，结算循环 await 此信号
signal pending_effect_completed

func _init():
	card_database = GameData.card_database
	_register_default_handlers()

## ========== 注册表管理 ==========

## 注册一个新的效果处理器
## @param effect_type: 效果类型字符串，在卡牌 JSON 中的 effect_type 字段使用
## @param handler: 处理函数，签名为 func(effect: Dictionary, source, target) -> Dictionary
##
## 示例：注册一个"对全体敌人施加易伤"的复合效果
##   resolver.register_effect_handler("aoe_vulnerable", func(e, s, t):
##       for enemy in enemy_system.get_alive_enemies():
##           resolver.resolve_effect({"effect_type": "apply_debuff", "buff_id": "vulnerable", "value": e.get("value", 1)}, s, enemy)
##       return {"success": true, "value": e.get("value", 0)})
func register_effect_handler(effect_type: String, handler: Callable) -> void:
	_handlers[effect_type] = handler

## 检查是否存在指定类型的效果处理器
func has_handler(effect_type: String) -> bool:
	return _handlers.has(effect_type)

## 获取所有已注册的效果类型列表
## [未调用] 获取已注册效果类型。若已实现调用方，请删除此标记注释。
func get_registered_effect_types() -> Array:
	return _handlers.keys()

## 连续解析多个效果（一张卡牌可以有多个效果）
func resolve_effects(effects: Array, source, target = null) -> Array:
	var results: Array = []
	for e in effects:
		results.append(resolve_effect(e, source, target))
	return results

## 解析单个效果（核心分发逻辑）
## timing 字段（§6.4 / §6.6）：
##   不写，或 == 当前正在执行的时点 → 立即执行（现有卡全走这条）
##   写了合法值且 ≠ 当前时点 → 不当场执行，挂到 TimingBus 上，到点执行一次
##   写了非法值 → push_error（仍按当前结算执行，不静默通过）
func resolve_effect(effect: Dictionary, source, target = null) -> Dictionary:
	var effect_type_str = str(effect.get("effect_type", ""))
	var declared := str(effect.get("timing", ""))
	if not declared.is_empty() and not HookRegistry.is_known_timing(declared):
		push_error("EffectResolver: 非法 timing '%s'（effect=%s），合法值见 doc/battle-rules.md §6.4" % [declared, effect_type_str])
		declared = ""
	if not declared.is_empty() and declared != current_timing:
		return _defer_effect_to_timing(declared, effect, source, target)
	return _execute_effect(effect, effect_type_str, source, target)

## 真正执行一个 effect（不含 timing 判断；timing 的分流在 resolve_effect 里做）
## 同步嵌套深度计数（doc/battle-rules.md §6.8）：这里包住"效果处理"的进入/退出。
## GDScript 没有 finally，所以整个函数体只走"进入 +1 → 调 body → 退出 -1"这一条路径，
## body 里任何 return 都不影响计数（不会泄漏）。
func _execute_effect(effect: Dictionary, effect_type_str: String, source, target) -> Dictionary:
	if _chain_depth >= MAX_CHAIN_DEPTH:
		push_warning("[depth] 超过 99 层，已停止")
		return {"success": false, "value": 0, "depth_truncated": true}
	_chain_depth += 1
	var result: Dictionary = _execute_effect_body(effect, effect_type_str, source, target)
	_chain_depth -= 1
	return result

## 同步嵌套上限：发起的效果是 0 层，它抛出的事件调起的效果是 1 层；超过 99 层不再往下处理
const MAX_CHAIN_DEPTH := 99
## 当前正在处理的嵌套层数（0 = 没有效果在处理）。只做防卡死兜底，不暴露给卡牌效果（§6.8）
var _chain_depth: int = 0

## 当前嵌套层数（只读，给测试/自检用；**不要**拿它做玩法逻辑）
func get_chain_depth() -> int:
	return _chain_depth

## 取一个 effect 的声明值（含 base_stat 修正：如 base_stat="strength" → 基值 + 力量层数）
## 纯读、不改状态：结算预演（settle_preview.gd）靠它拿到和真实执行同一个基值口径。
func base_value_for(effect: Dictionary, source) -> int:
	var value := int(effect.get("value", 0))
	if str(effect.get("base_stat", "")) != "strength":
		return value
	if not (source is PlayerManager):
		return value
	return value + int(source.get_strength() * float(effect.get("multiplier", 1.0)))

## 效果处理本体（不含深度计数）
## base_stat 字段允许效果值基于玩家属性（力量/敏捷）来计算
func _execute_effect_body(effect: Dictionary, effect_type_str: String, source, target) -> Dictionary:
	var value = effect.get("value", 0)
	var result: Dictionary = {"success": false, "value": 0}

	# 如果效果配置了 base_stat，则从源单位获取对应属性并乘以 multiplier 加到 value 上
	# 例如 base_stat="strength" multiplier=1.0 表示"基于力量值的伤害"
	var base_stat = effect.get("base_stat", "")
	if base_stat != "":
		# 写回 effect 字典，确保闭包通过 effect.get("value") 能拿到修正后的值
		effect["value"] = base_value_for(effect, source)

	# 时点 effect.pre：某个 effect 开始前（§6.1）
	var chain = _get_hook_chain(source)
	HookRegistry.trigger_timing(chain, HookRegistry.TIMING_EFFECT_PRE, value, {
		"effect_type": effect_type_str, "effect": effect, "target": target})
	# 查表分发：所有处理器统一签名为 func(effect: Dictionary, source, target) -> Dictionary
	if _handlers.has(effect_type_str):
		result = _handlers[effect_type_str].call(effect, source, target)
	else:
		push_warning("EffectResolver: Unknown effect type: " + effect_type_str)

	# 时点 effect.main：该 effect 执行完（§6.1）
	HookRegistry.trigger_timing(chain, HookRegistry.TIMING_EFFECT_MAIN, result.get("value", 0), {
		"effect_type": effect_type_str, "effect": effect, "result": result})
	effect_resolved.emit(effect_type_str, result)
	# 时点 effect.post：该 effect 之后（§6.1）
	HookRegistry.trigger_timing(chain, HookRegistry.TIMING_EFFECT_POST, result.get("value", 0), {
		"effect_type": effect_type_str, "effect": effect, "result": result})
	return result

## 把 effect 挂到指定时点（一次性）：到点由 TimingBus 执行
## 捕获一份 effect 副本 + 当时的 source/target；返回 queued=true 表示"已排队、还没执行"
func _defer_effect_to_timing(timing: String, effect: Dictionary, source, target) -> Dictionary:
	var captured: Dictionary = effect.duplicate(true)
	var cb := func(_ctx: Dictionary) -> Dictionary:
		return _run_deferred_effect(timing, captured, source, target)
	TimingBusScript.on(timing, cb, true)
	return {"success": true, "value": 0, "queued": true, "timing": timing}

## 到点执行挂起的效果：来源或目标已死 → 直接跳过（不报错）
## 执行期间把 current_timing 切到触发它的时点：同一 timing 的嵌套效果会立即执行而不是再排队（防死循环第一层；
## 第二层在 TimingBus.emit() 的同链路防重入标记）
func _run_deferred_effect(timing: String, effect: Dictionary, source, target) -> Dictionary:
	if source != null and bool(source.get("is_dead")):
		return {"success": false, "value": 0, "skipped": "source_dead"}
	if target != null and bool(target.get("is_dead")):
		return {"success": false, "value": 0, "skipped": "target_dead"}
	var previous := current_timing
	current_timing = timing
	var result: Dictionary = _execute_effect(effect, str(effect.get("effect_type", "")), source, target)
	current_timing = previous
	return result

## 当前正在执行的时点（battle_controller 在对应结算位置调用；默认 effect.main）
var current_timing: String = HookRegistry.TIMING_EFFECT_MAIN

## 外部入口：告诉 resolver 现在在哪个时点结算
func set_current_timing(key: String) -> void:
	current_timing = key

## 获取来源单位的 HookChain
func _get_hook_chain(source) -> HookChain:
	if source is PlayerManager: return source.hook_chain
	if source is EnemyUnit: return source.hook_chain
	return null

## 结算伤害效果
## 攻击侧拆成两段，单张出牌和拼点差值共用同一条链，避免两条路径算出不同结果：
##   compute_attack_damage()（只算不扣）→ apply_attack_damage()（命中落地）
func _resolve_damage(base_damage: int, source, target) -> Dictionary:
	if target == null:
		return {"success": false, "value": 0}
	var ctx: Dictionary = {}
	var final_dmg = compute_attack_damage(base_damage, source, target, ctx)
	apply_attack_damage(final_dmg, source, target, ctx)
	return {"success": true, "value": final_dmg, "target": target}

## 只算不扣：跑完整攻击侧管线（on_attack_start → calc_base → calc_mult → calc_add → calc_final）
## 返回"结算好的伤害数字"。**不扣血、不触发 on_attack_hit / on_attack_end**（拼点 §5.2b 用）
## ctx 由调用方传入，钩子写入的标记（ignore_block 等）会留在里面给 apply_attack_damage() 用
func compute_attack_damage(base: int, source, target, ctx: Dictionary = {}) -> int:
	var hc = _get_hook_chain(source)
	# 攻击链 ctx 一律带 source/target（被动要"对目标做事"必须有它，见 doc/passives.md §7.3）
	ctx["source"] = source
	ctx["target"] = target
	ctx["source_kind"] = DamageSource.kind(source)
	if hc == null:
		return base
	# 时点 damage.pre：伤害值确定之前（§6.1）
	HookRegistry.trigger_timing(hc, HookRegistry.TIMING_DAMAGE_PRE, base, {"source": source, "target": target})
	hc.trigger(HookRegistry.HOOK_ON_ATTACK_START, 0, ctx)
	var value = int(hc.trigger(HookRegistry.HOOK_CALC_BASE, base, ctx))
	value = int(hc.trigger(HookRegistry.HOOK_CALC_MULT, value, ctx))
	var add = int(hc.trigger(HookRegistry.HOOK_CALC_ADD, 0, ctx))
	value = int(hc.trigger(HookRegistry.HOOK_CALC_FINAL, value + add, ctx))
	# 时点 damage.main：走完伤害管线（§6.1）
	HookRegistry.trigger_timing(hc, HookRegistry.TIMING_DAMAGE_MAIN, value, {"source": source, "target": target})
	return value

## 伤害落地：触发命中链 → 目标 take_damage（护甲会挡、易伤会乘）→ 击杀钩子 → 攻击结束 → 通知
## 单张出牌与拼点差值（§5.2d）都走这里；返回目标实际承受的伤害
func apply_attack_damage(amount: int, source, target, ctx: Dictionary = {}) -> int:
	if target == null or amount <= 0:
		return 0
	var hc = _get_hook_chain(source)
	# 攻击链 ctx 一律带 source/target（拼点差值路径也要有，见 doc/passives.md §7.3）
	ctx["source"] = source
	ctx["target"] = target
	ctx["source_kind"] = DamageSource.kind(source)
	if hc:
		ctx["hit_index"] = 0
		hc.trigger(HookRegistry.HOOK_ON_ATTACK_HIT, amount, ctx)
	var actual := 0
	if target is EnemyUnit:
		actual = target.take_damage(amount, bool(ctx.get("ignore_block", false)), bool(ctx.get("prevent_target_death", false)), source)
		# 实际造成伤害之后（护甲全挡住 = 0，不触发；被对拼抵消 = 0，也不触发）
		if actual > 0 and hc:
			hc.trigger(HookRegistry.HOOK_ON_DAMAGE_DEALT, actual, {"target": target, "source": source, "source_kind": DamageSource.kind(source), "amount": actual})
		if target.is_dead and hc:
			hc.trigger(HookRegistry.HOOK_ON_KILL_ENEMY, amount, ctx)
	elif target is PlayerManager:
		actual = target.take_damage(amount, source)
		if actual > 0 and hc:
			hc.trigger(HookRegistry.HOOK_ON_DAMAGE_DEALT, actual, {"target": target, "source": source, "source_kind": DamageSource.kind(source), "amount": actual})
	else:
		return 0
	if hc:
		hc.trigger(HookRegistry.HOOK_ON_ATTACK_END, 0, ctx)
	damage_dealt.emit(target, amount)
	# 时点 damage.post：命中之后（§6.1）
	HookRegistry.trigger_timing(hc, HookRegistry.TIMING_DAMAGE_POST, actual, {"source": source, "target": target, "amount": amount, "actual": actual})
	return actual

## 拼点用的"伤害类效果"（§5.2b）：不只是 effect_type == "damage"，
## 条件伤害/附带晕眩/斩杀增上限/契约/意图伤害 这些也都有基础伤害数值，都要参与相减。
const CLASH_DAMAGE_EFFECT_TYPES: Array = [
	"damage", "damage_if_debuff", "damage_if_kill_max_hp", "damage_and_stun_intent", "contract", "intent_damage",
]

## 取卡牌"第一个伤害类效果"的拼点伤害基数（§5.2b）；含 base_stat 修正（算法同 resolve_effect）。
## **条件伤害先判条件**：条件不满足 = 这张牌不发起攻击，返回 -1（后续伤害加成不会把 0 变成正数）。
func first_damage_base(card, source, target = null) -> int:
	if card == null:
		return -1
	for e in card.effects:
		var et := str(e.get("effect_type", ""))
		if not CLASH_DAMAGE_EFFECT_TYPES.has(et):
			continue
		if et == "damage_if_debuff":
			# 目标没有指定减益 → 条件不满足，这张牌根本不该发起攻击（0 也不会被加成成非 0）
			var buff_id := str(e.get("buff_id", ""))
			var has_debuff := false
			if target != null and target.get("buff_manager") != null:
				has_debuff = target.buff_manager.has_buff(buff_id)
			if not has_debuff:
				return -1
			var total := int(e.get("value", 0)) + int(e.get("bonus_value", 0))
			if str(e.get("base_stat", "")) == "strength" and source is PlayerManager:
				total += int(source.get_strength() * float(e.get("multiplier", 1.0)))
			return total
		if et == "intent_damage":
			# 数值与 _resolve_intent_damage 一致：意图含攻击 → 10；否则 已损生命×0.5+10
			if target is EnemyUnit and _enemy_intent_has_attack(target):
				return 10
			if target is EnemyUnit:
				return int((target.max_hp - target.current_hp) * 0.5) + 10
			return -1
		var value = int(e.get("value", 0))
		if str(e.get("base_stat", "")) == "strength" and source is PlayerManager:
			value += int(source.get_strength() * float(e.get("multiplier", 1.0)))
		return value
	return -1

## 条件伤害：目标拥有指定减益（buff_id）时附加额外伤害（减益利用，如"压制"对易伤目标增伤）
func _resolve_damage_if_debuff(effect: Dictionary, source, target) -> Dictionary:
	var buff_id = effect.get("buff_id", "")
	var base = effect.get("value", 0)
	var bonus = effect.get("bonus_value", 0)
	var total = base
	if target and target.buff_manager and target.buff_manager.has_buff(buff_id):
		total = base + bonus
	return _resolve_damage(total, source, target)

## 结算格挡效果（出牌者获得格挡值，受 block_mult 倍率影响）
## 护甲是防御属性，始终加给 source（出牌者自己），而非 target
func _resolve_block(base_block: int, source, _target) -> Dictionary:
	# 时点 block.pre：护甲值确定之前（§6.1）
	var chain = _get_hook_chain(source)
	HookRegistry.trigger_timing(chain, HookRegistry.TIMING_BLOCK_PRE, base_block, {"source": source})
	var block_mult: float = 1.0
	if source is PlayerManager: block_mult = source.buff_manager.get_mult("block")
	elif source is EnemyUnit: block_mult = source.buff_manager.get_mult("block")
	var final_block = int(base_block * block_mult)
	if final_block <= 0: return {"success": false, "value": 0}
	# 时点 block.main：加护甲（§6.1）
	HookRegistry.trigger_timing(chain, HookRegistry.TIMING_BLOCK_MAIN, final_block, {"source": source})
	if source is PlayerManager: source.gain_block(final_block); block_gained.emit(source, final_block)
	elif source is EnemyUnit: source.gain_block(final_block); block_gained.emit(source, final_block)
	# 时点 block.post：之后（§6.1）
	HookRegistry.trigger_timing(chain, HookRegistry.TIMING_BLOCK_POST, final_block, {"source": source})
	return {"success": true, "value": final_block, "target": source}

## 结算治疗效果（倍率修正与钩子在 target.heal() 内部完成）
func _resolve_heal(base_heal: int, source, target) -> Dictionary:
	if target is PlayerManager or target is EnemyUnit:
		var actual = target.heal(base_heal)
		healing_done.emit(target, actual)
		return {"success": true, "value": actual, "target": target}
	return {"success": false, "value": 0}

## 永久攻击力提升：施加力量 buff（力量属性已删除，buff 走 HOOK_CALC_ADD，每次攻击 +层数）
func _resolve_damage_boost(value: int, source) -> Dictionary:
	if source is PlayerManager:
		if value > 0:
			var buff = _create_buff_from_id("strength", value)
			if buff: source.buff_manager.apply_buff(buff)
		return {"success": true, "value": value}
	return {"success": false, "value": 0}

## 临时攻击力提升（通过 HookChain 实现，需要时可以清理）
func _resolve_temp_damage_boost(value: int, source) -> Dictionary:
	if source is PlayerManager:
		var hook_id = "temp_atk_%d" % _temp_hook_ids.size()
		source.hook_chain.register(HookRegistry.HOOK_CALC_BASE, func(v, _c): return v + value, 5, hook_id,
			{"label": "临时增伤", "kind": "other", "effect": "基础伤害+%d" % value})
		_temp_hook_ids.append(hook_id)
		return {"success": true, "value": value}
	return {"success": false, "value": 0}

## 无视格挡：施加 ignore_block buff，攻击时忽略目标的格挡值
func _resolve_ignore_block(source) -> Dictionary:
	if source is PlayerManager:
		var buff = BuffData.new({"id": "ignore_block", "name": "破甲", "buff_type": "buff", "duration": 1, "stacks": 1, "trigger_timing": "on_turn_end_remove"})
		source.buff_manager.apply_buff(buff)
		return {"success": true, "value": 1}
	return {"success": false, "value": 0}


## 抽牌效果
func _resolve_draw(count: int, source) -> Dictionary:
	if card_system: var drawn = card_system.draw_cards(count); cards_drawn.emit(drawn.size()); return {"success": true, "value": drawn.size()}
	elif source.has_method("get") and source.get("card_system"): var cs = source.card_system; var drawn = cs.draw_cards(count); return {"success": true, "value": drawn.size()}
	return {"success": false, "value": 0}

## 从抽牌堆搜索并抽取指定 id 的卡牌
func _resolve_search_draw(effect: Dictionary, source) -> Dictionary:
	var cs = card_system
	if not cs and source.has_method("get") and source.get("card_system"): cs = source.card_system
	if cs: var card = cs.search_and_draw(effect.get("card_id", "")); return {"success": card != null, "value": 1} if card else {}
	return {"success": false, "value": 0}

## 从牌库搜索并抽取指定 id 的卡牌到手牌（无弃牌堆模型，等价于 search_draw）
func _resolve_search_discard(effect: Dictionary, source) -> Dictionary:
	var cs = card_system
	if not cs and source.has_method("get") and source.get("card_system"): cs = source.card_system
	if cs: var card = cs.search_and_draw(effect.get("card_id", "")); return {"success": card != null, "value": 1} if card else {}
	return {"success": false, "value": 0}

## 公开的施加 buff 接口
func apply_buff(effect: Dictionary, target) -> Dictionary:
	return _resolve_apply_buff(effect, target)

## 施加 buff/debuff 效果（通过 buff_id 查找预设配置创建 BuffData）
## apply_mode == "next_turn" 的 buff（迅捷）不当场生效：进"下回合结算队列"，下回合开始才真正施加
func _resolve_apply_buff(effect: Dictionary, target) -> Dictionary:
	var buff_id = effect.get("buff_id", effect.get("buff_type", ""))
	var stacks = effect.get("stacks", effect.get("value", 1))
	if buff_id.is_empty(): return {"success": false, "value": 0}
	var buff_data = _create_buff_from_id(buff_id, stacks)
	if buff_data == null: return {"success": false, "value": 0}
	if _get_buff_apply_mode(buff_id) == "next_turn":
		if battle_controller == null: return {"success": false, "value": 0}
		battle_controller.queue_next_turn_buff(target, buff_id, stacks, 1)
		return {"success": true, "value": stacks, "queued": true}
	if target is PlayerManager: target.apply_buff(buff_data); buff_applied.emit(target, buff_data)
	elif target is EnemyUnit: target.apply_buff(buff_data); buff_applied.emit(target, buff_data)
	return {"success": true, "value": stacks, "buff": buff_data}

## buff 的施加方式：读 data/buffs.json 的 apply_mode（唯一配置来源），默认 "immediate"
## "next_turn" = 延迟施加，走 battle_controller.queue_next_turn_buff()
static var _buff_apply_modes: Dictionary = {}
static var _apply_modes_loaded: bool = false

func _get_buff_apply_mode(buff_id: String) -> String:
	if not _apply_modes_loaded:
		var f := FileAccess.open("res://data/buffs.json", FileAccess.READ)
		if f:
			var parsed = JSON.parse_string(f.get_as_text())
			f.close()
			if parsed is Dictionary:
				for bid in parsed.get("buffs", {}):
					var mode = str(parsed["buffs"][bid].get("apply_mode", ""))
					if not mode.is_empty():
						_buff_apply_modes[bid] = mode
		_apply_modes_loaded = true
	return str(_buff_apply_modes.get(buff_id, "immediate"))

## 将指定卡牌加入手牌
func _resolve_add_card(effect: Dictionary, source) -> Dictionary:
	var card = card_database.get_card(effect.get("card_id", ""))
	if card == null: return {"success": false, "value": 0}
	if card_system: card_system.add_to_hand(card.duplicate()); return {"success": true, "value": 1}
	return {"success": false, "value": 0}

## 按标签从抽牌堆搜索并抽取卡牌
func _resolve_search_draw_by_tag(effect: Dictionary, source) -> Dictionary:
	if card_system:
		var card = card_system.search_and_draw_by_tag(effect.get("target_tag", ""))
		return {"success": card != null, "value": 1}
	return {"success": false, "value": 0}

## 按标签从牌库搜索并抽取卡牌（无弃牌堆模型，等价于 search_draw_by_tag）
func _resolve_search_discard_by_tag(effect: Dictionary, source) -> Dictionary:
	if card_system:
		var card = card_system.search_and_draw_by_tag(effect.get("target_tag", ""))
		return {"success": card != null, "value": 1}
	return {"success": false, "value": 0}

## 随机消耗手牌
func _resolve_exhaust_random(count: int, source) -> Dictionary:
	if source.has_method("get") and source.get("card_system"):
		var cs = source.card_system; var exhausted = 0
		for i in count: if cs.exhaust_random_hand_card(): exhausted += 1
		return {"success": exhausted > 0, "value": exhausted}
	return {"success": false, "value": 0}

## 检查弃牌是否被规则阻止（触发 check_discard 钩子，如"本场不弃牌"能力）
func _is_discard_blocked(source) -> bool:
	var ctx := {"block_discard": false}
	if source and source.hook_chain:
		source.hook_chain.trigger(HookRegistry.HOOK_CHECK_DISCARD, 0, ctx)
	return ctx.get("block_discard", false)

## 随机弃置手牌
func _resolve_discard_random(count: int, source) -> Dictionary:
	if _is_discard_blocked(source):
		return {"success": false, "value": 0, "blocked": true}
	var cs = card_system
	if not cs and source.has_method("get") and source.get("card_system"): cs = source.card_system
	if cs:
		var discarded = 0
		for i in count: if cs.discard_random_hand_card(): discarded += 1
		return {"success": discarded > 0, "value": discarded}
	return {"success": false, "value": 0}

## 清理所有临时攻击力钩子
func clear_temp_hooks(source) -> void:
	if source and source.hook_chain:
		for hook_id in _temp_hook_ids: source.hook_chain.unregister(HookRegistry.HOOK_CALC_BASE, hook_id)
	_temp_hook_ids.clear()

func clear_all_temp_hooks(source) -> void:
	clear_temp_hooks(source)

## 将弃牌堆洗牌后移回抽牌堆
func _resolve_shuffle_discard_to_draw(source) -> Dictionary:
	if source.has_method("get") and source.get("card_system"): source.card_system.manual_shuffle_discard_to_draw(); return {"success": true, "value": 1}
	return {"success": false, "value": 0}

## ========== 新机制（2026-08-12 卡牌）==========

## 支付生命：直接扣 HP，不被护盾格挡 / 不被伤害转移；可触发遗物归零判定（终末轮回"卖血启动"）
func _resolve_pay_life(value: int, source) -> Dictionary:
	if source is PlayerManager:
		source.pay_life(value)
		return {"success": true, "value": value}
	return {"success": false, "value": 0}

## 交换抽牌堆与弃牌堆所有卡（生死轮转）
## 新模型中打出回牌库，无弃牌堆，改为洗牌
func _resolve_swap_draw_discard(source) -> Dictionary:
	var cs = card_system
	if not cs and source.has_method("get") and source.get("card_system"): cs = source.card_system
	if cs:
		cs.shuffle_draw_pile()
		cs._emit_deck_count()
		return {"success": true, "value": 1}
	return {"success": false, "value": 0}

## 契约：造成伤害；若击杀敌人 → 生命永久上限-1（走 increase_max_hp，触发 max_hp_changed 信号）
func _resolve_contract(effect: Dictionary, source, target) -> Dictionary:
	var value = effect.get("value", 0)
	if target is EnemyUnit:
		var result = _resolve_damage(value, source, target)
		if target.is_dead and source is PlayerManager:
			source.increase_max_hp(-1)
			if GameData:
				GameData.player_max_hp = source.max_hp
				if GameData.player_current_hp > source.max_hp:
					GameData.player_current_hp = source.max_hp
			return {"success": true, "value": result.get("value", 0), "killed": true}
		return result
	return {"success": false, "value": 0}

## 逆流：选5张手牌回抽牌堆（顶部）+ 从牌库选择至多3张回手。
## 新牌堆模型：无墓地，改为从牌库选牌回手。
## 出牌条件（生命<最大10%）由 play_card 拦截，此处只做效果。
func _resolve_flow_reversal(effect: Dictionary, source) -> Dictionary:
	if ui_controller == null or card_system == null:
		return {"success": false, "value": 0}
	var cs = card_system
	if cs.hand.size() < 5:
		pending_effect_completed.emit()
		return {"success": false, "value": 0}
	ui_controller.enter_card_select_mode(
		"逆流：选择 5 张手牌回到牌库", 5, 5,
		func(selected: Array) -> void:
			_flow_step_hand_to_draw(selected, cs)
	)
	return {"success": true, "value": 0, "pending": true}

func _flow_step_hand_to_draw(selected: Array, cs: CardSystem) -> void:
	if selected.is_empty():
		pending_effect_completed.emit()
		return  # 取消：效果作废
	for card in selected:
		cs.move_hand_to_draw_pile(card, true)
	# 新模型：从牌库选择至多3张回手（替代旧的从墓地选择）
	var draw_pile: Array = cs.draw_pile
	if draw_pile.size() <= 3:
		for card in draw_pile.duplicate():
			cs.draw_pile.erase(card)
			cs.hand.append(card)
			cs.card_drawn.emit(card)
		cs.hand_changed.emit(cs.hand)
		cs._emit_deck_count()
		pending_effect_completed.emit()
	elif draw_pile.size() > 3:
		ui_controller.enter_card_select_mode(
			"逆流：从牌库选择至多 3 张回手", 1, 3,
			func(selected2: Array) -> void:
				for card in selected2:
					if cs.draw_pile.has(card):
						cs.draw_pile.erase(card)
						cs.hand.append(card)
						cs.card_drawn.emit(card)
				cs.hand_changed.emit(cs.hand)
				cs._emit_deck_count()
				pending_effect_completed.emit()
		)

## 杀意：根据敌人意图条件造成不同伤害
func _resolve_intent_damage(_effect: Dictionary, source, target) -> Dictionary:
	if not (source is PlayerManager and target is EnemyUnit):
		return {"success": false, "value": 0}
	if _enemy_intent_has_attack(target):
		_resolve_damage(10, source, target)
		source.take_damage(10, source)   # 卡牌自伤：来源就是打出者
		return {"success": true, "value": 10}
	else:
		var lost_hp = target.max_hp - target.current_hp
		var damage = int(lost_hp * 0.5) + 10
		return _resolve_damage(damage, source, target)

## 判断敌人本回合意图是否含攻击卡（从待结算出牌中推断）
func _enemy_intent_has_attack(enemy) -> bool:
	for play in pending_plays:
		if play.get("source", null) == enemy:
			var card = play.get("card", null)
			if card != null and card.type == "attack":
				return true
	return false

## 移除指定 buff
func _resolve_remove_buff(effect: Dictionary, target) -> Dictionary:
	var buff_id = effect.get("buff_id", "")
	if buff_id == "" or target == null:
		return {"success": false, "value": 0}
	if target is PlayerManager:
		target.buff_manager.remove_buff(buff_id)
		return {"success": true, "value": 1}
	elif target is EnemyUnit:
		target.buff_manager.remove_buff(buff_id)
		return {"success": true, "value": 1}
	return {"success": false, "value": 0}

## 寒芒出鞘：从抽牌堆搜索一张能造成直接伤害的攻击卡加入手牌
func _resolve_search_draw_damage_attack(_effect: Dictionary, source) -> Dictionary:
	if card_system == null:
		return {"success": false, "value": 0}
	for i in range(card_system.draw_pile.size()):
		var card = card_system.draw_pile[i]
		if card.type == "attack" and _has_damage_effect(card):
			card_system.draw_pile.remove_at(i)
			card_system.add_to_hand(card.duplicate())
			card_system._emit_deck_count()
			return {"success": true, "value": 1}
	return {"success": false, "value": 0}

func _has_damage_effect(card: CardData) -> bool:
	for effect in card.effects:
		if effect.get("effect_type", "") == "damage":
			return true
	return false

## 贪食：造成伤害，若杀死敌人，增加最大生命值（走 increase_max_hp，触发 max_hp_changed 信号）
func _resolve_damage_if_kill_max_hp(effect: Dictionary, source, target) -> Dictionary:
	var damage = effect.get("value", 0)
	var max_hp_gain = effect.get("max_hp_gain", 0)
	if target is EnemyUnit:
		var result = _resolve_damage(damage, source, target)
		if target.is_dead and source is PlayerManager:
			source.increase_max_hp(max_hp_gain)
			if GameData:
				GameData.player_max_hp = source.max_hp
				GameData.player_current_hp = source.current_hp
			return {"success": true, "value": result.get("value", 0), "killed": true, "max_hp_gain": max_hp_gain}
		return result
	return {"success": false, "value": 0}

## 截除：造成伤害，若敌人意图不含攻击，将意图变为晕眩
func _resolve_damage_and_stun_intent(effect: Dictionary, source, target) -> Dictionary:
	var damage = effect.get("value", 0)
	if not (source is PlayerManager and target is EnemyUnit):
		return {"success": false, "value": 0}
	var result = _resolve_damage(damage, source, target)
	if not _enemy_intent_has_attack(target):
		var stun_buff = _create_buff_from_id("stun", 1)
		if stun_buff:
			target.apply_buff(stun_buff)
	return result

## 根据 buff_id 创建 BuffData 实例
## 这是 buff 配置的硬编码版本（也可从 JSON 加载）
func _create_buff_from_id(buff_id: String, stacks: int = 1) -> BuffData:
	var configs = {
		"strength": {"id": "strength", "name": "力量", "buff_type": "buff", "duration": -1, "stacks": stacks},

		"weak": {"id": "weak", "name": "虚弱", "buff_type": "debuff", "duration": 2, "stacks": stacks, "modifiers": {"damage_mult": 0.75}},
		"vulnerable": {"id": "vulnerable", "name": "易伤", "buff_type": "debuff", "duration": 2, "stacks": stacks, "modifiers": {"damage_taken_mult": 1.5}},
		"poison": {"id": "poison", "name": "中毒", "buff_type": "debuff", "duration": -1, "stacks": stacks, "trigger_timing": "on_turn_end", "tick_effect": {"type": "damage", "value": 1}},
		"regen": {"id": "regen", "name": "再生", "buff_type": "buff", "duration": -1, "stacks": stacks, "trigger_timing": "on_turn_start", "tick_effect": {"type": "heal", "value": 1}},
		"no_discard": {"id": "no_discard", "name": "不弃", "buff_type": "buff", "duration": -1, "stacks": 1},
		"stun": {"id": "stun", "name": "迷惑", "buff_type": "debuff", "duration": -1, "stacks": stacks, "stack_decay": {"on_turn_end": 1}},
		"after_image": {"id": "after_image", "name": "残像", "buff_type": "debuff", "duration": -1, "stacks": 1},
		"thin_burial": {"id": "thin_burial", "name": "薄葬", "buff_type": "buff", "duration": -1, "stacks": 1},
		# 迅捷：延迟施加（buffs.json apply_mode=next_turn），持续回合由队列条目决定，激活时给 1
		"swift": {"id": "swift", "name": "迅捷", "buff_type": "buff", "duration": -1, "stacks": stacks},
	}
	if configs.has(buff_id): return BuffData.new(configs[buff_id].duplicate(true))
	return null

## ========== 默认处理器注册 ==========
## 将所有内置效果注册到 _handlers 字典。
## 新增效果时只需在此函数中添加一行 register_effect_handler() 调用，无需修改 resolve_effect()。
##
## 处理器函数签名分两种：
## 1. 旧版（2-3参数）：func(value, source[, target]) -> Dictionary  — 仅接收 value 和 source/target
## 2. 新版（3+参数）：func(effect: Dictionary, source, target) -> Dictionary — 接收完整 effect 字典
##    新版推荐，因为可以读取 effect 中的任何自定义字段（如 buff_id、card_id、target_tag 等）
func _register_default_handlers() -> void:
	## 所有处理器通过闭包统一签名为 func(effect: Dictionary, source, target) -> Dictionary
	## 闭包内部负责从 effect 中提取 value，并用正确的参数数量调用旧版处理函数

	# === 战斗效果（value, source, target） ===
	register_effect_handler("damage", func(e, s, t): return _resolve_damage(e.get("value", 0), s, t))
	register_effect_handler("damage_if_debuff", func(e, s, t): return _resolve_damage_if_debuff(e, s, t))
	register_effect_handler("block",  func(e, s, t): return _resolve_block(e.get("value", 0), s, t))
	register_effect_handler("heal",   func(e, s, t): return _resolve_heal(e.get("value", 0), s, t))

	# === 攻击力提升（value, source） ===
	register_effect_handler("damage_boost",      func(e, s, _t): return _resolve_damage_boost(e.get("value", 0), s))
	register_effect_handler("temp_damage_boost", func(e, s, _t): return _resolve_temp_damage_boost(e.get("value", 0), s))

	# === 机制效果（value, source）或（source） ===
	register_effect_handler("ignore_block",   func(_e, s, _t): return _resolve_ignore_block(s))


	# === 卡牌操作（value, source）或（source） ===
	register_effect_handler("draw",          func(e, s, _t): return _resolve_draw(e.get("value", 0), s))
	register_effect_handler("shuffle_discard_to_draw", func(_e, s, _t): return _resolve_shuffle_discard_to_draw(s))

	# === 搜索/检索（effect, source）—— 原生即接收 effect 字典 ===
	register_effect_handler("search_draw",           func(e, s, _t): return _resolve_search_draw(e, s))
	register_effect_handler("search_discard",        func(e, s, _t): return _resolve_search_discard(e, s))
	register_effect_handler("search_draw_by_tag",    func(e, s, _t): return _resolve_search_draw_by_tag(e, s))
	register_effect_handler("search_discard_by_tag", func(e, s, _t): return _resolve_search_discard_by_tag(e, s))

	# === Buff/Debuff（effect, target） ===
	register_effect_handler("apply_buff",   func(e, _s, t): return _resolve_apply_buff(e, t))
	register_effect_handler("apply_debuff", func(e, _s, t): return _resolve_apply_buff(e, t))

	# === 手牌操作（value, source）或（effect, source） ===
	register_effect_handler("exhaust_random",  func(e, s, _t): return _resolve_exhaust_random(e.get("value", 0), s))
	register_effect_handler("discard_random",  func(e, s, _t): return _resolve_discard_random(e.get("value", 0), s))
	register_effect_handler("add_card_to_hand", func(e, s, _t): return _resolve_add_card(e, s))

	# === 新机制（2026-08-12 卡牌） ===
	register_effect_handler("pay_life",          func(e, s, _t): return _resolve_pay_life(e.get("value", 0), s))
	register_effect_handler("swap_draw_discard", func(_e, s, _t): return _resolve_swap_draw_discard(s))
	register_effect_handler("contract",          func(e, s, t): return _resolve_contract(e, s, t))
	register_effect_handler("flow_reversal",     func(e, s, _t): return _resolve_flow_reversal(e, s))
	register_effect_handler("intent_damage",     func(e, s, t): return _resolve_intent_damage(e, s, t))
	register_effect_handler("remove_buff",       func(e, _s, t): return _resolve_remove_buff(e, t))

	# === 新卡牌效果（2026-10-16） ===
	register_effect_handler("search_draw_damage_attack", func(e, s, _t): return _resolve_search_draw_damage_attack(e, s))
	register_effect_handler("damage_if_kill_max_hp",     func(e, s, t): return _resolve_damage_if_kill_max_hp(e, s, t))
	register_effect_handler("damage_and_stun_intent",    func(e, s, t): return _resolve_damage_and_stun_intent(e, s, t))

	## ========== 扩展指南 ==========
	## 在此处添加你的自定义效果处理器，示例：
	##
	##   # 复合效果：对全体敌人造成伤害
	##   register_effect_handler("aoe_damage", func(effect: Dictionary, source, _target) -> Dictionary:
	##       var total = 0
	##       for enemy in source.get("enemy_system", {}).get_alive_enemies() if source.has_method("get"):
	##           pass  # 需要从外部传入 enemy_system 引用
	##       return {"success": false, "value": 0}
	##   )
	##
	##   # 基于当前格挡值造成伤害的反击
	##   register_effect_handler("block_bash", func(effect: Dictionary, source, target) -> Dictionary:
	##       if not (source is PlayerManager and target is EnemyUnit):
	##           return {"success": false, "value": 0}
	##       var block_damage = source.block
	##       return resolve_effect({"effect_type": "damage", "value": block_damage}, source, target)
	##   )
