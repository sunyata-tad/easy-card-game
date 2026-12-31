## 敌人数据模型：存储单个敌人的静态配置（来自 JSON）。
class_name EnemyData

var id: String              ## 敌人唯一 id
var name: String            ## 显示名称
var max_hp: int             ## 最大血量
var ai_class: String = ""   ## AI 脚本路径（空=通用 EnemyAI；填则 load 该脚本实例化）

var description: String     ## 描述文本
var art: String = ""        ## 美术资源路径
## 新流程字段
## deck 两种写法：
##   "basic"（字符串，缺省）= 用 battle_controller 里的默认卡组
##   [{"card_id": "斩击", "count": 2}, ...]（数组）= 敌人专属卡组，走 CardDatabase.create_deck()
var deck = "basic"          ## 卡组：预设名（String）或卡组配置（Array）
var energy: int = 3         ## 初始能量
var energy_regen: int = 1   ## 每回合能量恢复
var slots: int = 1          ## 槽位数量
var speed_min: int = 1      ## 速度区间下限（每槽在此区间内均匀取整数）
var speed_max: int = 1      ## 速度区间上限

func _init(data: Dictionary):
	id = data.get("id", "")
	name = data.get("name", "未知敌人")
	max_hp = data.get("max_hp", 50)
	ai_class = data.get("ai_class", "")

	description = data.get("description", "")
	art = data.get("art", "")
	# 新流程字段
	deck = data.get("deck", "basic")
	energy = data.get("energy", 3)
	energy_regen = data.get("energy_regen", 1)
	slots = data.get("slots", 1)
	# 速度：新数据用区间；老数据只有 speed 时兜底成 [max(1, s-1), s+1]
	if data.has("speed_min") or data.has("speed_max"):
		speed_min = int(data.get("speed_min", data.get("speed_max", 1)))
		speed_max = int(data.get("speed_max", speed_min))
	else:
		var legacy_speed: int = int(data.get("speed", 1))
		speed_min = maxi(1, legacy_speed - 1)
		speed_max = legacy_speed + 1
	speed_min = clampi(speed_min, 1, 99)
	speed_max = clampi(maxi(speed_max, speed_min), 1, 99)

func duplicate() -> EnemyData:
	return EnemyData.new({
		"id": id,
		"name": name,
		"max_hp": max_hp,
		"ai_class": ai_class,

		"description": description,
		"art": art,
		"deck": deck,
		"energy": energy,
		"energy_regen": energy_regen,
		"slots": slots,
		"speed_min": speed_min,
		"speed_max": speed_max
	})
