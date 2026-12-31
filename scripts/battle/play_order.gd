## battle-rules §5。预览和结算都在副本上配对，掩护/拦截不能改写规划中的意图。
extends RefCounted

static func build(plays: Array) -> Array:
	var remaining := plays.duplicate(true)
	var groups := []
	var used := {}
	# 互指优先，不看速度。
	for i in remaining.size():
		var a: Dictionary = remaining[i]
		if used.has(i) or not _participates(a):
			continue
		for j in range(i + 1, remaining.size()):
			var b: Dictionary = remaining[j]
			if not used.has(j) and _participates(b) and _points_at(a, b) and _points_at(b, a):
				groups.append(_clash(a, b))
				used[i] = true
				used[j] = true
				break
	remaining = _unpaired(remaining, used)
	# 攻击直接指到纯防御牌：不比速度，防御先完整结算。
	used.clear()
	for i in remaining.size():
		var attack: Dictionary = remaining[i]
		if used.has(i) or not _participates(attack) or attack.target_dice == null:
			continue
		for j in remaining.size():
			var guard: Dictionary = remaining[j]
			if not used.has(j) and _can_guard(guard) and _points_at(attack, guard):
				groups.append(_group("defense", [guard, attack]))
				used[i] = true
				used[j] = true
				break
	remaining = _unpaired(remaining, used)
	# 掩护：按攻击速度降序，为每张攻击找尚未配对、严格更快的最快防御牌。
	used.clear()
	var attacks := []
	for i in remaining.size():
		if remaining[i].target_dice != null and _participates(remaining[i]):
			attacks.append(i)
	attacks.sort_custom(func(x, y): return remaining[x].speed > remaining[y].speed)
	for i in attacks:
		var attack: Dictionary = remaining[i]
		var best := -1
		for j in remaining.size():
			var candidate: Dictionary = remaining[j]
			if used.has(j) or candidate.is_player == attack.is_player or not _can_guard(candidate):
				continue
			if candidate.speed > attack.speed and (best < 0 or candidate.speed > remaining[best].speed):
				best = j
		if best >= 0:
			var guard: Dictionary = remaining[best]
			attack.target = guard.source
			attack.target_dice = _dice_of(guard)
			groups.append(_group("defense", [guard, attack]))
			used[i] = true
			used[best] = true
	remaining = _unpaired(remaining, used)
	# 单向拦截保留原意图顺序与槽序，不给同速开例外。
	used.clear()
	for i in remaining.size():
		var a: Dictionary = remaining[i]
		if used.has(i) or not _participates(a) or a.target_dice == null:
			continue
		for j in range(i + 1, remaining.size()):
			var b: Dictionary = remaining[j]
			if used.has(j) or not _participates(b):
				continue
			var fast := a if a.speed > b.speed else b
			var slow := b if a.speed > b.speed else a
			if fast.speed <= slow.speed or not _points_at(fast, slow):
				continue
			if not slow.card.is_defense_card():
				slow.target = fast.source
			groups.append(_clash(fast, slow))
			used[i] = true
			used[j] = true
			break
	for play in _unpaired(remaining, used):
		groups.append(_group("single", [play]))
	groups.sort_custom(_exec_sort_before)
	return groups

static func _participates(play: Dictionary) -> bool:
	return not play.card.is_no_clash() and not play.card.is_no_dice()

static func _can_guard(play: Dictionary) -> bool:
	return play.target_dice == null and play.card.is_defense_card() and _participates(play)

static func _points_at(a: Dictionary, b: Dictionary) -> bool:
	var ref = a.target_dice
	return ref != null and a.is_player != b.is_player and ref.is_player == b.is_player \
		and ref.slot_index == b.slot_index and (b.is_player or ref.enemy_index == b.enemy_index)

static func _dice_of(play: Dictionary) -> Dictionary:
	return {"is_player": play.is_player, "enemy_index": -1 if play.is_player else play.enemy_index,
		"slot_index": play.slot_index}

static func _unpaired(plays: Array, used: Dictionary) -> Array:
	var out := []
	for i in plays.size():
		if not used.has(i):
			out.append(plays[i])
	return out

static func _clash(a: Dictionary, b: Dictionary) -> Dictionary:
	var a_first: bool = a.speed > b.speed or (a.speed == b.speed and a.is_player)
	return _group("clash", [a, b] if a_first else [b, a])

static func _group(kind: String, plays: Array) -> Dictionary:
	var lead: Dictionary = plays[0]
	return {"type": kind, "plays": plays, "sort_speed": maxi(lead.speed, plays.back().speed),
		"is_player": lead.is_player, "slot_index": lead.slot_index}

static func _exec_sort_before(a: Dictionary, b: Dictionary) -> bool:
	if a.sort_speed != b.sort_speed:
		return a.sort_speed > b.sort_speed
	if a.is_player != b.is_player:
		return a.is_player
	return a.slot_index < b.slot_index

## 纯防御对仍表现为普通攻击；只有拼点组画红蓝相抵。
static func clash_targets(plays: Array) -> Dictionary:
	var targets := {}
	for group in build(plays):
		if group.type != "clash":
			continue
		var first: Dictionary = group.plays[0]
		var second: Dictionary = group.plays[1]
		var player := first if first.is_player else second
		var enemy := second if first.is_player else first
		targets[player.slot_index] = _dice_of(enemy)
	return targets
