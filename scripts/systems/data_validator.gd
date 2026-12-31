## 数据校验器（只读，绝不改数据）：把 data/ 下 JSON 的字段错误从"运行时才炸"提前到"载入就报"。
## 用法：
##   var report := DataValidator.new().validate_all()   # {"errors": [...], "warnings": [...]}
## 接在 GameData._ready() 里跑一次（只报不改、不阻塞启动），另有 scripts/check/check_data.ps1 供 CI。
## 口径见 doc/data-validation.md。
class_name DataValidator
extends RefCounted

const CARDS_DIR := "res://data/cards/"
const ITEMS_DIR := "res://data/items/"
const ENEMIES_DIR := "res://data/enemies/"
const PASSIVES_DIR := "res://data/passives/"
const BUFFS_PATH := "res://data/buffs.json"
const DROPS_PATH := "res://data/drops.json"
const LEVEL_REWARDS_PATH := "res://data/level_rewards.json"
## 被动 hooks 的 effect 注册表（headless 下 class_name 类缓存可能没刷新，按项目惯例用 preload 引用）
const BuffEffectsScript := preload("res://scripts/effects/buff_effects.gd")

## 卡牌枚举（和 doc/card-face-spec.md / rarity.md 对齐）
const CARD_TYPES: Array = ["attack", "skill", "power"]
const RARITIES: Array = ["basic", "common", "rare", "epic", "unique"]
const TARGET_TYPES: Array = ["self", "single_enemy", "single_ally", "all_enemies"]
## 这些 effect 必须带 buff_id
const BUFF_EFFECT_TYPES: Array = ["apply_buff", "apply_debuff", "damage_if_debuff"]

var errors: Array = []
var warnings: Array = []

func validate_all() -> Dictionary:
	errors = []
	warnings = []
	var items := _load_dir(ITEMS_DIR, "物品")
	var cards := _load_dir(CARDS_DIR, "卡牌")
	var enemies := _load_dir(ENEMIES_DIR, "敌人")
	var passives := _load_dir(PASSIVES_DIR, "被动")
	var buff_ids := _load_buffs()
	var effect_types := _known_effect_types()
	var timings := HookRegistry.get_timings()

	_validate_cards(cards, effect_types, timings, buff_ids)
	_validate_items(items)
	_validate_enemies(enemies, cards)
	_validate_passives(passives)
	_validate_drops(items)
	_validate_level_rewards()

	return {"errors": errors.duplicate(), "warnings": warnings.duplicate()}

# ============================================================================
# 载入
# ============================================================================

## 读一个目录下所有 .json；返回 [{file: 文件名(不含扩展), data: Dictionary}]
## 以 `_` 开头的文件按模板跳过（如 data/cards/_模板_卡牌名.json —— 它的 id 故意叫"模板示例"）
func _load_dir(dir_path: String, kind: String) -> Array:
	var result: Array = []
	var dir = DirAccess.open(dir_path)
	if dir == null:
		_err("%s 目录打不开：%s" % [kind, dir_path])
		return result
	dir.list_dir_begin()
	var file_name = dir.get_next()
	while file_name != "":
		if dir.current_is_dir() or not file_name.ends_with(".json"):
			file_name = dir.get_next()
			continue
		var stem := file_name.trim_suffix(".json")
		if stem.begins_with("_"):
			_warn("%s %s 是模板文件（_ 开头），跳过校验" % [kind, file_name])
			file_name = dir.get_next()
			continue
		var json = JSON.new()
		if json.parse(FileAccess.get_file_as_string(dir_path + file_name)) != OK:
			_err("%s %s 解析失败（第 %d 行）" % [kind, file_name, json.get_error_line()])
			file_name = dir.get_next()
			continue
		if not (json.data is Dictionary):
			_err("%s %s 顶层不是对象" % [kind, file_name])
			file_name = dir.get_next()
			continue
		result.append({"file": stem, "data": json.data})
		file_name = dir.get_next()
	dir.list_dir_end()
	return result

func _load_buffs() -> Array:
	var parsed := _read_json(BUFFS_PATH)
	if parsed.is_empty():
		return []
	var buffs = parsed.get("buffs", {})
	return buffs.keys() if buffs is Dictionary else []

## 已注册的 effect_type（直接读 EffectResolver 的 handler 注册表，不手抄一份）
func _known_effect_types() -> Array:
	if GameData == null:
		return []
	return EffectResolver.new().get_registered_effect_types()

func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var json = JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		return {}
	return json.data if json.data is Dictionary else {}

# ============================================================================
# 卡牌
# ============================================================================

func _validate_cards(cards: Array, effect_types: Array, timings: Array, buff_ids: Array) -> void:
	for entry in cards:
		var file: String = entry.file
		var data: Dictionary = entry.data
		var where := "卡牌 %s" % file
		_check_id(where, data, file)
		_check_enum(where, "type", str(data.get("type", "")), CARD_TYPES)
		_check_enum(where, "rarity", str(data.get("rarity", "")), RARITIES)
		_check_enum(where, "target_type", str(data.get("target_type", "")), TARGET_TYPES)
		var effects = data.get("effects", [])
		if not (effects is Array) or effects.is_empty():
			_err("%s：effects 为空或不是数组" % where)
			continue
		for i in effects.size():
			var e = effects[i]
			if not (e is Dictionary):
				_err("%s 第 %d 个 effect 不是对象" % [where, i + 1])
				continue
			var et := str(e.get("effect_type", ""))
			if not effect_types.has(et):
				_err("%s 第 %d 个 effect：effect_type '%s' 没有注册处理器" % [where, i + 1, et])
			var timing := str(e.get("timing", ""))
			if not timing.is_empty() and not timings.has(timing):
				_err("%s 第 %d 个 effect：timing '%s' 不是合法时点（见 doc/battle-rules.md §6.4）" % [where, i + 1, timing])
			if BUFF_EFFECT_TYPES.has(et):
				var buff_id := str(e.get("buff_id", e.get("buff_type", "")))
				if buff_id.is_empty():
					_err("%s 第 %d 个 effect：%s 缺 buff_id" % [where, i + 1, et])
				elif not buff_ids.has(buff_id):
					_err("%s 第 %d 个 effect：buff_id '%s' 不在 data/buffs.json" % [where, i + 1, buff_id])
		# 美术资源：缺图只警告（assets/ 会被清理重建，不能因此判数据错）
		var art := str(data.get("art", ""))
		if not art.is_empty() and not (ResourceLoader.exists(art) or FileAccess.file_exists(art)):
			_warn("%s：art 不存在 %s" % [where, art])

# ============================================================================
# 物品
# ============================================================================

func _validate_items(items: Array) -> void:
	for entry in items:
		var file: String = entry.file
		var data: Dictionary = entry.data
		var where := "物品 %s" % file
		_check_id(where, data, file)
		if int(data.get("max_stack", 0)) < 1:
			_err("%s：max_stack 必须 >= 1（当前 %s）" % [where, str(data.get("max_stack", "缺失"))])
		var actions = data.get("actions", null)
		if actions == null:
			_err("%s：缺 actions 数组" % where)
			continue
		if not (actions is Array):
			_err("%s：actions 不是数组" % where)
			continue
		for i in actions.size():
			var a = actions[i]
			if not (a is Dictionary):
				_err("%s 第 %d 个 action 不是对象" % [where, i + 1])
				continue
			for key in ["id", "label", "enabled"]:
				if not a.has(key):
					_err("%s 第 %d 个 action 缺字段 %s" % [where, i + 1, key])
			if a.has("enabled") and typeof(a["enabled"]) != TYPE_BOOL:
				_err("%s 第 %d 个 action：enabled 不是布尔" % [where, i + 1])

# ============================================================================
# 敌人
# ============================================================================

func _validate_enemies(enemies: Array, cards: Array) -> void:
	var card_ids: Array = []
	for c in cards:
		card_ids.append(str(c.data.get("id", "")))
	for entry in enemies:
		var file: String = entry.file
		var data: Dictionary = entry.data
		var where := "敌人 %s" % file
		_check_id(where, data, file)
		var smin := int(data.get("speed_min", 0))
		var smax := int(data.get("speed_max", 0))
		if smin < 1 or smin > 99:
			_err("%s：speed_min=%d 不在 1..99" % [where, smin])
		if smax < 1 or smax > 99:
			_err("%s：speed_max=%d 不在 1..99" % [where, smax])
		if smin > smax:
			_err("%s：speed_min(%d) > speed_max(%d)" % [where, smin, smax])
		if int(data.get("slots", 0)) < 1:
			_err("%s：slots 必须 >= 1" % where)
		# deck：数组 = 敌人专属卡组，校验 card_id 存在且 count >= 1；字符串预设名（如 "basic"）跳过
		var deck = data.get("deck", null)
		if deck is Array:
			for i in deck.size():
				var d = deck[i]
				var card_id := ""
				var count := 1
				if d is String:
					card_id = d
				elif d is Dictionary:
					card_id = str(d.get("card_id", d.get("id", "")))
					count = int(d.get("count", 1))
				if card_id.is_empty():
					_err("%s 的 deck 第 %d 项取不到 card_id" % [where, i + 1])
				elif not card_ids.has(card_id):
					_err("%s 的 deck 引用了不存在的卡牌 '%s'" % [where, card_id])
				if count < 1:
					_err("%s 的 deck 第 %d 项：count 必须 >= 1（当前 %d）" % [where, i + 1, count])

# ============================================================================
# 被动（被动 = 常驻 buff，见 doc/passives.md §8）
# ============================================================================

## 校验 data/passives/*.json：id 与文件名一致；hooks 是数组且每条的
## effect 必须在 BuffEffects 注册表里、hook 必须是已知钩子/时点
func _validate_passives(passives: Array) -> void:
	var effect_names: Array = BuffEffectsScript.get_effect_names()
	for entry in passives:
		var file: String = entry.file
		var data: Dictionary = entry.data
		var where := "被动 %s" % file
		_check_id(where, data, file)
		var hooks = data.get("hooks", null)
		if not (hooks is Array) or hooks.is_empty():
			_err("%s：hooks 为空或不是数组" % where)
			continue
		for i in hooks.size():
			var h = hooks[i]
			if not (h is Dictionary):
				_err("%s hooks 第 %d 条不是对象" % [where, i + 1])
				continue
			var hook_name := str(h.get("hook", ""))
			if hook_name.is_empty():
				_err("%s hooks 第 %d 条：缺 hook" % [where, i + 1])
			elif not HookRegistry.is_known_hook(hook_name):
				_err("%s hooks 第 %d 条：hook '%s' 不是已知钩子/时点（见 hook_registry.gd）" % [where, i + 1, hook_name])
			var effect_name := str(h.get("effect", ""))
			if effect_name.is_empty():
				_err("%s hooks 第 %d 条：缺 effect" % [where, i + 1])
			elif not effect_names.has(effect_name):
				_err("%s hooks 第 %d 条：effect '%s' 没有注册（BuffEffects 已注册：%s）" % [
					where, i + 1, effect_name, str(effect_names)])

# ============================================================================
# 掉落 / 等级表
# ============================================================================

func _validate_drops(items: Array) -> void:
	var item_ids: Array = []
	for it in items:
		item_ids.append(str(it.data.get("id", "")))
	var parsed := _read_json(DROPS_PATH)
	if parsed.is_empty():
		_warn("drops.json 缺失或解析失败，跳过")
		return
	var drops = parsed.get("drops", {})
	if not (drops is Dictionary):
		_err("drops.json：drops 不是对象")
		return
	for enemy_id in drops:
		var entries = drops[enemy_id]
		if not (entries is Array):
			_err("drops.json 敌人 %s 的掉落项不是数组" % str(enemy_id))
			continue
		for i in entries.size():
			var e = entries[i]
			if not (e is Dictionary):
				_err("drops.json 敌人 %s 第 %d 项不是对象" % [str(enemy_id), i + 1])
				continue
			var item_id := str(e.get("item_id", ""))
			if item_id.is_empty():
				_err("drops.json 敌人 %s 第 %d 项缺 item_id" % [str(enemy_id), i + 1])
			elif not item_ids.has(item_id):
				_err("drops.json 敌人 %s 第 %d 项：item_id '%s' 不在 data/items/ 里" % [str(enemy_id), i + 1, item_id])

func _validate_level_rewards() -> void:
	var parsed := _read_json(LEVEL_REWARDS_PATH)
	if parsed.is_empty():
		_warn("level_rewards.json 缺失或解析失败，跳过")
		return
	for key in ["default", "levels"]:
		if parsed.has(key) and not (parsed[key] is Dictionary):
			_err("level_rewards.json：%s 必须是对象" % key)
	var levels = parsed.get("levels", {})
	if levels is Dictionary:
		for level_key in levels:
			if not (levels[level_key] is Dictionary):
				_err("level_rewards.json：levels['%s'] 必须是对象" % str(level_key))
			elif not str(level_key).is_valid_int():
				_err("level_rewards.json：levels 的键 '%s' 不是整数等级" % str(level_key))

# ============================================================================
# 公共小工具
# ============================================================================

func _check_id(where: String, data: Dictionary, file: String) -> void:
	var id := str(data.get("id", ""))
	if id.is_empty():
		_err("%s：缺 id" % where)
	elif id != file:
		_err("%s：id '%s' 与文件名不一致" % [where, id])

# ============================================================================
# 开发期自检：定义了但从未被任何代码引用的时点（只打印，不影响流程）
# ============================================================================

## 返回 ["TIMING_XXX(值)", ...]：常量表里有、但 scripts/ 下没有任何 .gd 引用它
## 做法：读 hook_registry 的脚本常量表 + 扫 scripts/ 源码（跳过 hook_registry 本身）
## 用途：立刻发现"时点常量建了、触发点忘了插"——那种情况会安静地什么都不发生
func report_unused_timings() -> Array:
	var registry: Script = preload("res://scripts/effects/hook_registry.gd")
	var constants: Dictionary = registry.get_script_constant_map()
	var sources := _collect_script_sources("res://scripts/", "res://scripts/effects/hook_registry.gd")
	var unused: Array = []
	for const_name in constants:
		var key := str(const_name)
		if not key.begins_with("TIMING_"):
			continue
		if not sources.contains(key):
			unused.append("%s(%s)" % [key, str(constants[const_name])])
	return unused

## 拼接一个目录下所有 .gd 的源码（跳过 skip_path）；用于"常量有没有被引用"的粗查
func _collect_script_sources(dir_path: String, skip_path: String) -> String:
	var text := ""
	var dir = DirAccess.open(dir_path)
	if dir == null:
		return text
	dir.list_dir_begin()
	var name = dir.get_next()
	while name != "":
		var path := dir_path.path_join(name)
		if dir.current_is_dir():
			text += _collect_script_sources(path + "/", skip_path)
		elif name.ends_with(".gd") and path != skip_path:
			text += FileAccess.get_file_as_string(path) + "\n"
		name = dir.get_next()
	dir.list_dir_end()
	return text

func _check_enum(where: String, field: String, value: String, allowed: Array) -> void:
	if not allowed.has(value):
		_err("%s：%s '%s' 不在 %s" % [where, field, value, str(allowed)])

func _err(message: String) -> void:
	errors.append(message)

func _warn(message: String) -> void:
	warnings.append(message)
