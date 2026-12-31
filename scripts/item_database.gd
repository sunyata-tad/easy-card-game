## 物品数据库：从 data/items/ 加载所有物品配置（和 CardDatabase 同一套习惯）。
## 壳子版：物品只是纯数据（Dictionary），没有 ItemData 类；数值全是占位。
## 注意：headless 运行时不保证 class_name 已进类缓存，外部引用走 preload（同 TimingBus）。
class_name ItemDatabase

const ITEMS_PATH := "res://data/items/"

var _items: Dictionary = {}  ## { item_id: dict }

func _init():
	_load_all_items()

func _load_all_items() -> void:
	var dir = DirAccess.open(ITEMS_PATH)
	if dir == null:
		# 目录不存在 = 还没做物品，按空表处理（不报错，壳子阶段允许）
		return
	dir.list_dir_begin()
	var file_name = dir.get_next()
	while file_name != "":
		if not dir.current_is_dir() and file_name.ends_with(".json"):
			var file_path = ITEMS_PATH + file_name
			var json = JSON.new()
			if json.parse(FileAccess.get_file_as_string(file_path)) == OK:
				var item_id = json.data.get("id", "")
				if item_id != "":
					_items[item_id] = json.data
		file_name = dir.get_next()
	dir.list_dir_end()

## 取物品配置（返回副本，调用方改了不影响数据库）；没有该物品返回空字典
func get_item(item_id: String) -> Dictionary:
	if not _items.has(item_id):
		return {}
	return _items[item_id].duplicate(true)

func has_item(item_id: String) -> bool:
	return _items.has(item_id)

func get_all_item_ids() -> Array:
	return _items.keys()
