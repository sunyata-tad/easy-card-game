## 战斗配置：从 data/battles/ 加载战斗配置（敌人组合+坐标），替代算法排列。
## 每个配置是一个JSON文件，包含 id/name/type/enemies[{id,x,y}]。
class_name BattleConfig

const BATTLES_PATH := "res://data/battles/"
var _configs: Dictionary = {}  # { config_id: dict }

func _init():
	_load_all_configs()

func _load_all_configs() -> void:
	var dir = DirAccess.open(BATTLES_PATH)
	if dir == null:
		push_error("BattleConfig: Cannot open battles directory")
		return
	dir.list_dir_begin()
	var file_name = dir.get_next()
	while file_name != "":
		if not dir.current_is_dir() and file_name.ends_with(".json"):
			var json_text: String = FileAccess.get_file_as_string(BATTLES_PATH + file_name)
			var json = JSON.new()
			if json.parse(json_text) == OK:
				var cid = json.data.get("id", "")
				if cid != "":
					_configs[cid] = json.data
		file_name = dir.get_next()
	dir.list_dir_end()

func get_config(config_id: String) -> Dictionary:
	return _configs.get(config_id, {})

func get_configs_by_type(type: String) -> Array:
	var result: Array = []
	for cfg in _configs.values():
		if cfg.get("type", "") == type:
			result.append(cfg)
	return result

func get_random_elite_config() -> Dictionary:
	var elites = get_configs_by_type("elite")
	if elites.is_empty():
		return {}
	return elites[randi() % elites.size()]

func get_all_config_ids() -> Array:
	return _configs.keys()