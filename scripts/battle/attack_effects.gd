## 攻击描述器只读数据，返回 {base, hit?, after?}。base 为 -1 表示不发起攻击。
## 使用哪些描述器由 EffectResolver 的效果注册决定，不再维护伤害类型清单。
extends RefCounted

static func direct(effect: Dictionary, _ctx: Dictionary) -> Dictionary:
	return {"base": int(effect.get("value", 0))}

static func against_enemy(effect: Dictionary, ctx: Dictionary) -> Dictionary:
	return direct(effect, ctx) if ctx.target is EnemyUnit else {"base": -1}

static func player_attack(effect: Dictionary, ctx: Dictionary) -> Dictionary:
	return against_enemy(effect, ctx) if ctx.source is PlayerManager else {"base": -1}

static func on_kill_max_hp(effect: Dictionary, ctx: Dictionary, legacy_delta: int = 0) -> Dictionary:
	var attack := against_enemy(effect, ctx)
	attack["hit"] = {"max_hp_gain": int(effect.get("max_hp_gain", legacy_delta))}
	return attack

static func with_debuff(effect: Dictionary, ctx: Dictionary) -> Dictionary:
	var attack := direct(effect, ctx)
	if ctx.target != null and ctx.target.buff_manager.has_buff(str(effect.get("buff_id", ""))):
		attack.base += int(effect.get("bonus_value", 0))
	elif ctx.clash:
		# 旧口径：普通打出无减益仍有基础值，拼点则不发起攻击。
		attack.base = -1
	return attack

static func has_attack(enemy, pending_plays: Array) -> bool:
	for play in pending_plays:
		if play.source == enemy and play.card.type == "attack":
			return true
	return false

static func by_intent(effect: Dictionary, ctx: Dictionary) -> Dictionary:
	if not (ctx.source is PlayerManager and ctx.target is EnemyUnit):
		return {"base": -1}
	# 旧存档把整份 effects 写回实例，旧版 intent_damage 只有类型，没有参数。
	var base := int(effect.get("value", 10))
	if not has_attack(ctx.target, ctx.pending_plays):
		var lost: int = ctx.target.max_hp - ctx.target.current_hp
		return {"base": base + int(lost * float(effect.get("lost_hp_ratio", 0.5)))}
	return {"base": base, "after": [{"effect_type": "self_damage", "value": int(effect.get("self_damage", base))}]}

## 保留原槽内效果顺序：护甲已先处理，首个攻击决定拼点，其余攻击不重放。
static func split_clash(play: Dictionary, resolver) -> Dictionary:
	var remaining := []
	var deferred := []
	var first := {}
	for effect in play.card.effects:
		if effect.get("effect_type") == "block":
			continue
		var attack: Dictionary = resolver.describe_attack(effect, play.source, play.target, true)
		if attack.is_empty():
			remaining.append(effect)
		elif attack.get("deferred", false):
			deferred.append(effect)
		elif first.is_empty():
			first = attack
			remaining.append_array(attack.get("after", []))
	return {"base": first.get("base", -1), "hit": first.get("hit", {}), "remaining": remaining, "deferred": deferred}
