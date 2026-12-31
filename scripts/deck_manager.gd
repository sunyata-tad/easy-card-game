## 卡组存取：`user://decks/<卡组名>.json`。
## 口径（2026-12-06，见 .dsh/work/T-20261206-ux-polish/design.md §2.1）：
## - 卡组名就是文件名：保存前必须过 `name_error()`；非法字符/空名/超长直接拒绝。
## - 存盘校验 = 出战校验 = 正好 9 张（主人拍板，不拆两条规则）。
## - `get_all_deck_names()` 按修改时间**倒序**（最新在前）：start.gd 用 names[0] 当默认卡组。
extends Node

const DECKS_DIR := "user://decks/"
const MIN_DECK_SIZE := 9
const MAX_DECK_SIZE := 9
const MAX_CARD_COPIES := 3
const NAME_MAX_LEN := 20
const FORBIDDEN_CHARS := ["/", "\\", ":", "*", "?", "\"", "<", ">", "|"]

func _ready():
	_ensure_decks_dir()

func _ensure_decks_dir() -> void:
	var dir = DirAccess.open("user://")
	if dir and not dir.dir_exists("decks"):
		dir.make_dir("decks")

## 卡组名（同时是文件名）是否可用；返回 "" = 可用，否则是给玩家看的错误文案
func name_error(deck_name: String) -> String:
	var n := deck_name.strip_edges()
	if n.is_empty():
		return "卡组名不能为空"
	if n.length() > NAME_MAX_LEN:
		return "卡组名最多 %d 个字" % NAME_MAX_LEN
	for c in FORBIDDEN_CHARS:
		if n.contains(c):
			return "卡组名不能包含字符 %s" % c
	return ""

func deck_exists(deck_name: String) -> bool:
	var n := deck_name.strip_edges()
	if n.is_empty():
		return false
	return FileAccess.file_exists(DECKS_DIR + n + ".json")

## 默认名：卡组 1、卡组 2…（取最小未占用；给"新建时不输入名字"兜底）
func next_default_name() -> String:
	var i := 1
	while deck_exists("卡组 %d" % i):
		i += 1
	return "卡组 %d" % i

## 保存；返回 {ok: bool, error: String}
func save_deck(deck_name: String, cards: Array) -> Dictionary:
	var err := name_error(deck_name)
	if err != "":
		return {"ok": false, "error": err}
	var n := deck_name.strip_edges()
	var deck_data = {"name": n, "cards": cards}
	var path = DECKS_DIR + n + ".json"
	var file = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return {"ok": false, "error": "无法写入卡组文件"}
	file.store_string(JSON.stringify(deck_data, "\t"))
	file.close()
	return {"ok": true, "error": ""}

func load_deck(deck_name: String) -> Dictionary:
	var path = DECKS_DIR + deck_name.strip_edges() + ".json"
	if not FileAccess.file_exists(path):
		return {}
	var text = FileAccess.get_file_as_string(path)
	var json = JSON.new()
	if json.parse(text) == OK:
		return json.data
	return {}

## 已保存卡组名：按修改时间倒序（最新在前）。沙箱/无权限时退回按名字排序。
func get_all_deck_names() -> Array:
	var entries: Array = []
	var dir = DirAccess.open(DECKS_DIR)
	if dir == null:
		return []
	dir.list_dir_begin()
	var file_name = dir.get_next()
	while file_name != "":
		if not dir.current_is_dir() and file_name.ends_with(".json"):
			var base := file_name.get_basename()
			var t := FileAccess.get_modified_time(DECKS_DIR + file_name)
			entries.append({"name": base, "time": t})
		file_name = dir.get_next()
	dir.list_dir_end()
	entries.sort_custom(func(a, b):
		if a["time"] != b["time"]:
			return a["time"] > b["time"]
		return a["name"] < b["name"])
	var names: Array = []
	for e in entries:
		names.append(e["name"])
	return names

func delete_deck(deck_name: String) -> bool:
	var n := deck_name.strip_edges()
	if n.is_empty():
		return false
	var path = DECKS_DIR + n + ".json"
	return DirAccess.remove_absolute(path) == OK

## 卡组能否保存 / 能否出战：同一条规则 —— 正好 9 张、每卡 ≤3、史诗（唯一）≤1
func validate_deck(cards: Array) -> Dictionary:
	var total := 0
	var card_db = GameData.card_database
	for entry in cards:
		var count = entry.get("count", 0)
		var card_id = entry.get("card_id", "")
		if count > MAX_CARD_COPIES:
			return {"valid": false, "error": "每张卡至多放入%d张" % MAX_CARD_COPIES}
		var card = card_db.get_card(card_id)
		if card and card.rarity == "epic" and count > 1:
			return {"valid": false, "error": "唯一卡牌「%s」只能放入1张" % card.name}
		total += count
	if total < MIN_DECK_SIZE:
		return {"valid": false, "error": "卡组需要%d张卡（当前%d张，还差%d张）" % [MIN_DECK_SIZE, total, MIN_DECK_SIZE - total]}
	if total > MAX_DECK_SIZE:
		return {"valid": false, "error": "卡组至多%d张卡（当前%d张）" % [MAX_DECK_SIZE, total]}
	return {"valid": true, "error": ""}

func get_deck_total(cards: Array) -> int:
	var total := 0
	for entry in cards:
		total += entry.get("count", 0)
	return total
