## 全局游戏数据：作为单例节点持有玩家在当前 run 中的所有状态（血量/属性/牌组/金币等）。
## Godot 特色：
## - extends Node 配合全局自动加载（autoload）实现单例模式（类似 Java 的 Singleton）
## - process_mode = PROCESS_MODE_ALWAYS 确保节点在暂停时仍然运行
extends Node

## 物品数据库（headless 下 class_name 类缓存可能没刷新，按项目惯例用 preload 引用）
const ItemDatabaseScript := preload("res://scripts/item_database.gd")
## 被动数据库（被动 = 常驻 buff，见 doc/passives.md §8）
const PassiveDatabaseScript := preload("res://scripts/systems/passive_database.gd")
## 数据校验器（只报不改；口径见 doc/data-validation.md）
const DataValidatorScript := preload("res://scripts/systems/data_validator.gd")
## 壳子占位：战斗胜利固定给的经验（§4 of doc/items-and-progression.md）
const SHELL_VICTORY_EXP := 10
## 壳子占位：战斗胜利固定给的金币（§4；金币不占背包格）
const SHELL_VICTORY_GOLD := 10

var player_deck: Array = []       ## 玩家当前牌组
var player_max_hp: int = 50       ## 最大血量
var player_current_hp: int = 50   ## 当前血量
var player_max_energy: int = 5    ## 能量上限
var player_energy_regen: int = 1  ## 每回合回能
var player_slots: int = 2         ## 槽位（每回合最多出几张）
var player_speed_min: int = 2     ## 速度区间下限
var player_speed_max: int = 4     ## 速度区间上限

var relics: Array = []            ## 本局持有的遗物实例列表（RelicData，每个独立、不去重）
var player_passives: Array[String] = []  ## 本局持有的被动 id 列表（默认空；被动本体是常驻 buff，见 doc/passives.md §8）
var gold: int = 0                 ## 金币
var battles_won: int = 0          ## 胜利次数
var total_damage_dealt: int = 0   ## 累计造成伤害
var cards_played: int = 0         ## 累计打出卡牌数
var player_exp: int = 0           ## 当前经验值
var player_level: int = 1         ## 玩家等级
var player_attribute_points: int = 0  ## 未分配属性点
var inventory: Array = []         ## 背包：每项 {"id": "xxx", "qty": 2}（壳子版，见 doc/items-and-progression.md §2）
var last_victory_rewards: Dictionary = {}  ## 最近一次战斗胜利的结算内容（经验/物品），供结算悬浮窗读一次

var card_database: CardDatabase   ## 卡牌数据库
var enemy_database: EnemyDatabase ## 敌人数据库
var relic_database: RelicDatabase ## 遗物数据库
var item_database = null          ## 物品数据库（ItemDatabase，preload 创建）
var passive_database = null       ## 被动数据库（PassiveDatabase，preload 创建）

## [未连接] 牌组变化通知。若已连接接收方，请删除此标记注释。
signal deck_changed(deck: Array)                           ## 牌组变化
signal hp_changed(current: int, maximum: int)              ## 血量变化
signal gold_changed(amount: int)                           ## 金币变化
signal exp_changed(current: int, needed: int)              ## 经验值变化
signal level_changed(level: int)                           ## 等级变化
signal leveled_up(level: int)                              ## 刚升级（只用于显示；升级奖励暂未启用）
signal attribute_points_changed(points: int)               ## 属性点变化
signal inventory_changed(items: Array)                     ## 背包变化

func _ready():
	# 设置为始终运行模式（即使场景切换也不暂停更新）
	process_mode = Node.PROCESS_MODE_ALWAYS
	card_database = CardDatabase.new()
	enemy_database = EnemyDatabase.new()
	relic_database = RelicDatabase.new()
	item_database = ItemDatabaseScript.new()
	passive_database = PassiveDatabaseScript.new()
	# 数据校验：载入后查一遍 data/ 下的 JSON（只报不改，不阻塞启动；口径见 doc/data-validation.md）
	_run_data_validation()

## 跑一次数据校验：errors 汇总成一条 push_error、warnings 汇总成一条 push_warning
## 故意不 return / 不中断启动：现在数据里可能本来就有问题，只负责让人看见
func _run_data_validation() -> void:
	var validator = DataValidatorScript.new()
	var report: Dictionary = validator.validate_all()
	var errs: Array = report.get("errors", [])
	var warns: Array = report.get("warnings", [])
	if not errs.is_empty():
		push_error("[data] 校验发现 %d 个错误（数据未改动，游戏继续启动；详情跑 scripts/check/check_data.ps1）：\n%s" % [
			errs.size(), "\n".join(errs)])
	if not warns.is_empty():
		push_warning("[data] 校验发现 %d 个警告：\n%s" % [warns.size(), "\n".join(warns)])
	# 开发期自检（只打印）：定义了但没有任何代码引用的时点 = 触发点忘了插
	var unused: Array = validator.report_unused_timings()
	if not unused.is_empty():
		print("[timing] 定义了但没被任何代码引用的时点（%d）：%s" % [unused.size(), ", ".join(unused)])

## 初始化一次新的 run（使用默认初始牌组和属性）
func initialize_new_run() -> void:
	player_deck = card_database.load_starter_deck()
	player_max_hp = 50
	player_current_hp = player_max_hp
	player_max_energy = 5
	player_energy_regen = 1
	player_slots = 2
	player_speed_min = 2
	player_speed_max = 4

	relics = []
	player_passives.clear()
	gold = 0
	battles_won = 0
	total_damage_dealt = 0
	cards_played = 0
	player_exp = 0
	player_level = 1
	player_attribute_points = 0
	inventory = []
	inventory_slots = DEFAULT_INVENTORY_SLOTS
	last_victory_rewards = {}

	deck_changed.emit(player_deck)
	hp_changed.emit(player_current_hp, player_max_hp)
	exp_changed.emit(player_exp, get_exp_for_next_level())
	level_changed.emit(player_level)
	attribute_points_changed.emit(player_attribute_points)
	inventory_changed.emit(get_inventory())


## 获得一个遗物：创建独立实例加入列表（不去重；可重复遗物可拥有多个）
func grant_relic(relic_id: String) -> void:
	var relic = relic_database.get_relic(relic_id)
	if relic:
		relics.append(relic.duplicate())

## 获取遗物实例列表副本（RelicData，每个独立）
func get_relics() -> Array:
	return relics.duplicate()

## 获取已拥有遗物 id 列表（含重复，供遗物池过滤等使用）
func get_relic_ids() -> Array:
	var ids: Array = []
	for relic in relics:
		ids.append(relic.id)
	return ids

## ========== 被动（被动 = 常驻 buff；数据在 data/passives/，见 doc/passives.md §8） ==========

## 获得一个被动（只存 id，战斗开始时由 BattleController 挂到 BuffManager）
## - id 必须在 data/passives/ 里；已拥有则不重复添加（被动不叠加，见 doc/passives.md §5）
## - 返回是否真的加进去了
func add_passive(passive_id: String) -> bool:
	if passive_id.is_empty() or has_passive(passive_id):
		return false
	if passive_database == null or passive_database.get_passive(passive_id) == null:
		push_warning("GameData.add_passive: 未知被动 id '%s'（data/passives/ 里没有）" % passive_id)
		return false
	player_passives.append(passive_id)
	return true

func has_passive(passive_id: String) -> bool:
	return player_passives.has(passive_id)

## 已拥有被动 id 列表副本（顺序 = 获得顺序；存档 / 战斗加载用）
func get_passive_ids() -> Array:
	return player_passives.duplicate()

func get_deck() -> Array:
	return player_deck.duplicate()


func add_card_to_deck(card: CardData) -> void:
	player_deck.append(card.duplicate())
	deck_changed.emit(player_deck)

func remove_card_from_deck(card: CardData) -> void:
	if player_deck.has(card):
		player_deck.erase(card)
		deck_changed.emit(player_deck)

func heal(amount: int) -> void:
	player_current_hp = mini(player_current_hp + amount, player_max_hp)
	hp_changed.emit(player_current_hp, player_max_hp)

func take_damage(amount: int) -> void:
	player_current_hp = maxi(player_current_hp - amount, 0)
	hp_changed.emit(player_current_hp, player_max_hp)


func add_gold(amount: int) -> void:
	gold += amount
	gold_changed.emit(gold)


## 记录战斗统计
func record_battle_won() -> void:
	battles_won += 1

func record_damage_dealt(amount: int) -> void:
	total_damage_dealt += amount

func record_card_played() -> void:
	cards_played += 1

func get_battle_stats() -> Dictionary:
	return {
		"battles_won": battles_won,
		"total_damage": total_damage_dealt,
		"cards_played": cards_played,
		"final_hp": player_current_hp,
		"max_hp": player_max_hp
	}


## 获取升到下一级所需经验值（公式：等级 × 100）
func get_exp_for_next_level() -> int:
	return player_level * 100

## 获得经验值（溢出自动升级）
## 升级奖励**暂不生效**：只升级、给属性点、发 leveled_up 显示信号；data/level_rewards.json 标"待启用"
func gain_exp(amount: int) -> void:
	player_exp += amount
	var needed = get_exp_for_next_level()
	while player_exp >= needed:
		player_exp -= needed
		player_level += 1
		player_attribute_points += 1
		needed = get_exp_for_next_level()
		level_changed.emit(player_level)
		leveled_up.emit(player_level)
		attribute_points_changed.emit(player_attribute_points)
	exp_changed.emit(player_exp, needed)


## 使用1点属性点增加5点最大血量
func use_attribute_point_hp() -> bool:
	if player_attribute_points <= 0:
		return false
	player_attribute_points -= 1
	player_max_hp += 5
	player_current_hp += 5
	attribute_points_changed.emit(player_attribute_points)
	hp_changed.emit(player_current_hp, player_max_hp)
	return true

## ========== 背包（壳子，见 doc/items-and-progression.md §2） ==========

## 背包容量默认值：按"物品种类数"算（可配置，进存档；旧档没有该字段时用它）
const DEFAULT_INVENTORY_SLOTS := 20
var inventory_slots: int = DEFAULT_INVENTORY_SLOTS  ## 当前背包格数（种类数上限）

## 加物品进背包：一种物品占一格，格内数量上限 = 该物品自己的 max_stack
## 返回 {"ok": bool, "reason": "ok"|"full"|"stack_full"|"unknown_item"|"invalid_qty", "added": int}
## - 满格（种类数到 inventory_slots）时新种类加不进来（reason="full"），已有种类仍可继续堆到 max_stack
## - 同 id 永远占同一格，堆到 max_stack 后再加就是失败（reason="stack_full"），不会开新格
## - 一次要求的总量装不下时整次失败（不做部分添加，避免调用方以为全加了）
func add_item(item_id: String, qty: int = 1) -> Dictionary:
	if qty <= 0:
		return {"ok": false, "reason": "invalid_qty", "added": 0}
	var item: Dictionary = item_database.get_item(item_id) if item_database else {}
	if item.is_empty():
		push_warning("GameData.add_item: 未知物品 id '%s'（data/items/ 里没有）" % item_id)
		return {"ok": false, "reason": "unknown_item", "added": 0}
	var max_stack := maxi(int(item.get("max_stack", 1)), 1)
	for entry in inventory:
		if str(entry.get("id", "")) != item_id:
			continue
		var room := max_stack - int(entry.get("qty", 0))
		if qty > room:
			return {"ok": false, "reason": "stack_full", "added": 0}
		entry["qty"] = int(entry.get("qty", 0)) + qty
		inventory_changed.emit(get_inventory())
		return {"ok": true, "reason": "ok", "added": qty}
	if inventory.size() >= inventory_slots:
		return {"ok": false, "reason": "full", "added": 0}
	if qty > max_stack:
		return {"ok": false, "reason": "stack_full", "added": 0}
	inventory.append({"id": item_id, "qty": qty})
	inventory_changed.emit(get_inventory())
	return {"ok": true, "reason": "ok", "added": qty}

## 从背包移除物品（数量不足返回 false，不做部分扣除）
func remove_item(item_id: String, qty: int = 1) -> bool:
	if qty <= 0 or count_item(item_id) < qty:
		return false
	var left := qty
	var kept: Array = []
	for entry in inventory:
		if left > 0 and str(entry.get("id", "")) == item_id:
			var have := int(entry.get("qty", 0))
			var take := mini(have, left)
			have -= take
			left -= take
			if have > 0:
				entry["qty"] = have
				kept.append(entry)
		else:
			kept.append(entry)
	inventory = kept
	inventory_changed.emit(get_inventory())
	return true

## 某物品在背包里的总数
func count_item(item_id: String) -> int:
	var total := 0
	for entry in inventory:
		if str(entry.get("id", "")) == item_id:
			total += int(entry.get("qty", 0))
	return total

## 是否持有某物品（语义化入口，内部走 count_item）
func has_item(item_id: String) -> bool:
	return count_item(item_id) > 0

## 背包内容副本
func get_inventory() -> Array:
	return inventory.duplicate(true)

## 整体替换背包（读档用）：只收合法条目，最多 inventory_slots 种；旧档缺这个键时传空数组即可，不报错
func set_inventory(items) -> void:
	inventory = []
	if items is Array:
		for entry in items:
			if inventory.size() >= inventory_slots:
				break
			if not (entry is Dictionary):
				continue
			var item_id := str(entry.get("id", ""))
			var qty := int(entry.get("qty", 0))
			if not item_id.is_empty() and qty > 0:
				inventory.append({"id": item_id, "qty": qty})
	inventory_changed.emit(get_inventory())


## ========== 成长：升级奖励 / 战斗胜利结算（壳子） ==========

var _level_rewards_table: Dictionary = {}
var _drops_table: Dictionary = {}
var _growth_tables_loaded := false

## 读 data/level_rewards.json + data/drops.json（只读一次；缺文件按空表处理，不报错）
func _load_growth_tables() -> void:
	if _growth_tables_loaded:
		return
	_level_rewards_table = _read_json_dict("res://data/level_rewards.json")
	_drops_table = _read_json_dict("res://data/drops.json")
	_growth_tables_loaded = true

func _read_json_dict(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var json = JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		push_warning("GameData: 解析失败 %s" % path)
		return {}
	return json.data if json.data is Dictionary else {}

## [待启用] 升级奖励：default 对每级生效，levels 里的等级键覆盖同名项；未知字段忽略
## 目前**没有调用点**：用户要求"升级先只显示，不执行奖励"，data/level_rewards.json 留着待启用
func apply_level_rewards(level: int) -> void:
	_load_growth_tables()
	var reward: Dictionary = {}
	var default_reward = _level_rewards_table.get("default", {})
	if default_reward is Dictionary:
		reward.merge(default_reward)
	var per_level = _level_rewards_table.get("levels", {})
	if per_level is Dictionary:
		var override = per_level.get(str(level), {})
		if override is Dictionary:
			reward.merge(override)
	if int(reward.get("max_hp", 0)) != 0:
		player_max_hp += int(reward["max_hp"])
		# 只抬上限，当前血量不动（按文档字面：每级 max_hp +5）
		hp_changed.emit(player_current_hp, player_max_hp)

## 战斗胜利结算（§4）：固定 +10 经验（占位）→ gain_exp()；+10 金币（占位，不进背包）；按 drops.json 掉落 → 进背包
## 返回 {"exp": int, "gold": int, "items": [{"id": String, "qty": int}, ...]}，供结算 UI / 测试读取
func grant_victory_rewards(enemy_ids: Array) -> Dictionary:
	_load_growth_tables()
	var gained: Array = []
	var drops = _drops_table.get("drops", {})
	if drops is Dictionary:
		for enemy_id in enemy_ids:
			var entries = drops.get(str(enemy_id), [])
			if not (entries is Array):
				continue
			for entry in entries:
				if not (entry is Dictionary):
					continue
				var chance := float(entry.get("chance", 1.0))
				# 固定 1.0 时不消耗随机数，保证壳子阶段完全可复现
				if chance < 1.0 and BattleRules.rng.randf() >= chance:
					continue
				var lo := maxi(int(entry.get("min", 1)), 1)
				var hi := maxi(int(entry.get("max", lo)), lo)
				var qty := BattleRules.rng.randi_range(lo, hi)
				var item_id := str(entry.get("item_id", ""))
				if item_id.is_empty():
					continue
				var add_result: Dictionary = add_item(item_id, qty)
				if bool(add_result.get("ok", false)):
					gained.append({"id": item_id, "qty": int(add_result.get("added", qty))})
				else:
					# 壳子：背包满了就放弃这件，不阻塞胜利结算
					print("[REWARD] 背包加不进 %s ×%d（%s）" % [item_id, qty, str(add_result.get("reason", ""))])
	var level_before := player_level
	gain_exp(SHELL_VICTORY_EXP)
	# 金币不进背包：直接加到 GameData.gold（沿用已有 add_gold）
	add_gold(SHELL_VICTORY_GOLD)
	last_victory_rewards = {
		"exp": SHELL_VICTORY_EXP,
		"gold": SHELL_VICTORY_GOLD,
		"items": gained,
		# 升级了就在结算里显示一行（升级奖励暂不生效，见 §3）
		"level_up": player_level if player_level > level_before else 0,
	}
	return last_victory_rewards

## 取走"最近一次战斗胜利的结算内容"并清空（结算悬浮窗读一次就消费掉）
## 返回 {"exp": int, "items": [{"id", "qty"}...]}；没有未展示的结算时返回 {}
func take_victory_rewards() -> Dictionary:
	var rewards := last_victory_rewards
	last_victory_rewards = {}
	return rewards

## 随机获取一个敌人用于战斗
func get_random_enemy_for_battle() -> EnemyData:
	var all_enemies = enemy_database.get_all_enemy_ids()
	if all_enemies.is_empty():
		return null
	# 走玩法随机流（BattleRules.rng），固定 seed 可复现
	var enemy_id = all_enemies[BattleRules.rng.randi_range(0, all_enemies.size() - 1)]
	return enemy_database.get_enemy(enemy_id)
