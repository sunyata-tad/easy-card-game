## 被动数据库：从 data/passives/ 加载所有被动配置，构造为**常驻 BuffData**。
## 口径见 doc/passives.md §8：被动 = 常驻的 buff（无层数、不到期、回合结束不衰减）。
## 和 ItemDatabase 同一套写法：目录不存在 = 空表，不报错。
## 注意：headless 运行时不保证 class_name 已进类缓存，外部引用走 preload（同 TimingBus）。
class_name PassiveDatabase

const PASSIVES_PATH := "res://data/passives/"
## BuffData 定义（headless 下 class_name 类缓存可能没刷新，按项目惯例用 preload 引用）
const BuffDataScript := preload("res://scripts/effects/buff_data.gd")

## { passive_id: BuffData }（Dictionary 保序：get_all() 按载入顺序返回）
var _passives: Dictionary = {}

func _init():
	_load_all_passives()

func _load_all_passives() -> void:
	var dir = DirAccess.open(PASSIVES_PATH)
	if dir == null:
		# 目录不存在 = 还没做被动，按空表处理（不报错）
		return
	dir.list_dir_begin()
	var file_name = dir.get_next()
	while file_name != "":
		if not dir.current_is_dir() and file_name.ends_with(".json"):
			_load_one_passive(PASSIVES_PATH + file_name)
		file_name = dir.get_next()
	dir.list_dir_end()

func _load_one_passive(file_path: String) -> void:
	var json = JSON.new()
	if json.parse(FileAccess.get_file_as_string(file_path)) != OK:
		push_error("PassiveDatabase: 解析失败 %s（第 %d 行）" % [file_path, json.get_error_line()])
		return
	if not (json.data is Dictionary):
		push_error("PassiveDatabase: %s 顶层不是对象" % file_path)
		return
	var data: Dictionary = json.data.duplicate(true)
	var passive_id := str(data.get("id", ""))
	if passive_id.is_empty():
		push_error("PassiveDatabase: %s 缺 id" % file_path)
		return
	if _passives.has(passive_id):
		push_error("PassiveDatabase: 被动 id '%s' 重复（%s）" % [passive_id, file_path])
		return
	# 被动 = 常驻 buff：这几项由数据库强制，数据里写错会被覆盖（见 doc/passives.md §8.1）
	data["permanent"] = true
	data["duration"] = -1
	data["stacks"] = 1
	_passives[passive_id] = BuffDataScript.new(data)

## 取被动（BuffData，常驻标记已强制）；没有该被动返回 null
## 返回的是库里的实例：apply_buff() 自己会先深拷贝再存，调用方不要原地改它
func get_passive(passive_id: String):
	return _passives.get(passive_id, null)

## 全部被动（BuffData 列表，按载入顺序）；给被动列表 UI / 调试用
func get_all() -> Array:
	return _passives.values()
