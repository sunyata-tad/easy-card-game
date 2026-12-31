## 遗物数据库：从 data/relics.json 加载遗物定义。
## ⚠ 已迁移，待删（2026-12-04）：终末轮回已改走被动数据 data/passives/terminal_cycle.json，本文件仅保留对照。
class_name RelicDatabase

var _relics: Dictionary = {}

func _init():
	_load()

func _load() -> void:
	var file = FileAccess.open("res://data/relics.json", FileAccess.READ)
	if file:
		var json = JSON.parse_string(file.get_as_text())
		if json and json.has("relics"):
			for rid in json["relics"]:
				var data = json["relics"][rid]
				data["id"] = rid
				_relics[rid] = RelicData.new(data)
		file.close()

func get_relic(id: String) -> RelicData:
	return _relics.get(id, null)

func has_relic(id: String) -> bool:
	return _relics.has(id)

## 获取所有遗物 id 列表
func get_all_relic_ids() -> Array:
	return _relics.keys()

