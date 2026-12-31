## 结算预演（先算后播）：只算不应用，产出钩子面板要显示的**修正**条目。
## ============================================================================
## 面板的验收标准见 doc/battle-rules.md「结算面板 · 最终效果规格」：
##   - 只收录**起了作用的效果**（改变了数值、改变了结果的）；
##   - 攻击方（力量/虚弱…）和受击方（易伤/减伤/残像…）**都收录**，按"效果属于谁"分左右；
##   - 不收录卡牌基础效果、不收录纯结算步骤（对拼差值、护甲吸收）；
##   - 一条都没有就不建面板。
##
## 三段怎么对应：
##   preview_single()  单张结算：攻击侧 + 受击侧放**同一个**面板（单张只有一段）
##   preview_clash()   对拼段2：只算攻击侧（拼点数值）
##   preview_landing() 伤害落地段3：算受击侧（易伤/减伤/残像/薄葬）
##
## 安全边界（必须守）：
##   - 只调用"只算不扣"的入口：`EffectResolver.compute_attack_damage()` / `base_value_for()`、
##     `DamageIntake.apply_taken_hooks()/split_block()`；**不许** take_damage / gain_block /
##     apply_buff / draw_* / pay_life。
##   - 预演期间 `is_active()` 为真：会改状态的钩子（如终末轮回"伤害转移"）自己跳过，
##     见 buff_effects.gd 的 redirect_damage_to_all。
##
## 不用 class_name（headless 下新脚本的全局类名可能还没进类缓存，项目惯例用 preload）。
extends RefCounted

const HookCallLogScript := preload("res://scripts/effects/hook_call_log.gd")

## 预演进行中（给"改状态的钩子"用来提前返回；见 buff_effects.gd）
static var _active: bool = false

static func is_active() -> bool:
	return _active

## 单张结算：卡上每个 damage 效果 → 攻击侧修正 + 受击侧修正，都进同一个面板
static func preview_single(card, source, target, resolver) -> Array:
	HookCallLogScript.begin()
	_enter()
	if card != null:
		for e in card.effects:
			_preview_damage(e, source, target, resolver)
	_leave()
	var entries: Array = HookCallLogScript.snapshot()
	HookCallLogScript.end()
	return entries

## 对拼段2：只算双方拼点那一个伤害效果（口径同 _resolve_clash_pair 的 b 步）
static func preview_clash(play_a: Dictionary, play_b: Dictionary, resolver) -> Array:
	HookCallLogScript.begin()
	_enter()
	for play in [play_a, play_b]:
		var card = play.get("card")
		if card == null:
			continue
		# 段2 只算攻击侧：受击侧属于段3（preview_landing），别混进来
		_preview_damage(_first_damage_effect(card), play.get("source"), play.get("target"), resolver, false)
	_leave()
	var entries: Array = HookCallLogScript.snapshot()
	HookCallLogScript.end()
	return entries

## 对拼段3（伤害落地）：按"这一下会打成什么样"算受击侧修正（易伤/减伤/残像）与命中侧修正（薄葬）
## @param amount 落地前的差值伤害（拼点差值），不是扣完护甲的
static func preview_landing(target, amount: int, source) -> Array:
	HookCallLogScript.begin()
	_enter()
	_preview_taken(target, amount, source)
	_leave()
	var entries: Array = HookCallLogScript.snapshot()
	HookCallLogScript.end()
	return entries

## 一条 damage 效果：攻击侧走纯计算管线 → 拿到最终伤害 → （单张时才）再按受击侧算一遍
## @param include_taken: 单张结算为 true（一段结算两条链都上屏）；对拼段2 为 false（受击侧留给段3）
static func _preview_damage(effect, source, target, resolver, include_taken: bool = true) -> void:
	if not (effect is Dictionary):
		return
	if str(effect.get("effect_type", "")) != "damage":
		return
	if target == null or resolver == null:
		return
	var base: int = resolver.base_value_for(effect, source)
	if base <= 0:
		return
	var dmg: int = resolver.compute_attack_damage(base, source, target, {})
	if include_taken and dmg > 0:
		_preview_taken(target, dmg, source)

## 受击侧：先走命中侧钩子（薄葬这类"命中时改结果"的修正），再算目标的受击修正
## 只产生面板条目，不改任何状态；改状态的钩子看到 is_active() 会自己跳过。
static func _preview_taken(target, amount: int, source) -> void:
	if target == null or amount <= 0:
		return
	# 命中侧（攻击方链）：与 apply_attack_damage 里 HOOK_ON_ATTACK_HIT 同一位置
	if source != null and source.hook_chain != null:
		source.hook_chain.trigger(HookRegistry.HOOK_ON_ATTACK_HIT, amount, {})
	# 受击侧（目标链）：与 take_damage 同一份口径（钩子修正 + 护甲拆分）
	if target.has_method("preview_damage_taken"):
		target.preview_damage_taken(amount, source)

static func _first_damage_effect(card):
	for e in card.effects:
		if str(e.get("effect_type", "")) == "damage":
			return e
	return null

static func _enter() -> void:
	_active = true

static func _leave() -> void:
	_active = false
