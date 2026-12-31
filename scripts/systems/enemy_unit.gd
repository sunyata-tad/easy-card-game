## 敌方单位：代表战场上单个敌人的完整状态（血量、格挡、buff、意图等）。
## 每个 EnemyUnit 由 EnemyData 创建，拥有独立的 HookChain 和 BuffManager。
## Godot 特色：
## - EnemyUnit.new(enemy_data) 创建一个新实例并自动调用 _init(enemy_data) 构造函数
## - Dictionary 是键值对容器（类似 Python 的 dict / Java 的 Map）
class_name EnemyUnit

## 伤害来源三态（ctx 的 {source, source_kind} 与统一判定）
const DamageSource := preload("res://scripts/effects/damage_source.gd")
## 受击侧数值（钩子修正 + 护甲拆分）：真实扣血与结算预演共用同一份口径
const DamageIntakeScript := preload("res://scripts/effects/damage_intake.gd")

var data: EnemyData              ## 敌人配置数据（来自 JSON 的静态属性）
var current_hp: int              ## 当前血量
var max_hp: int                  ## 最大血量
var block: int = 0               ## 当前格挡值
var energy: int = 0              ## 当前能量
var max_energy: int = 3          ## 能量上限
var energy_regen: int = 1        ## 每回合能量恢复
var speed_min: int = 1           ## 速度区间下限（掷骰时在区间内取整数）
var speed_max: int = 1           ## 速度区间上限
var slots: int = 1               ## 槽位数量（每回合出卡次数）
var buff_manager: BuffManager    ## buff 管理器
var hook_chain: HookChain        ## 钩子链（处理伤害计算修正）
var is_dead: bool = false        ## 是否已死亡
var current_intent: Dictionary = {}  ## 当前意图，如 {"type": "attack", "damage": 10}
var position_x: float = 0.0      ## 战斗场景中的x坐标（相对于EnemyArea）
var position_y: float = 0.0      ## 战斗场景中的y坐标（相对于EnemyArea）
var ai_memory: Dictionary = {}   ## AI 记忆，钩子可跨回合读写（如"下回合必出X"计划、阶段标记等）

signal hp_changed(current: int, maximum: int)    ## 血量变化
signal block_changed(amount: int)                ## 格挡值变化
signal energy_changed(current: int, maximum: int) ## 能量变化
signal enemy_died()                              ## 敌人死亡
signal enemy_damaged(amount: int)                ## 敌人受到伤害（发出实际伤害值）
signal blocked(amount: int)                      ## 格挡抵消了伤害（发出被抵消的量，供格挡特效/反应注入）


## 构造函数：从 EnemyData 创建敌人，初始化血量、能量、槽位、速度等
func _init(enemy_data: EnemyData):
	data = enemy_data
	max_hp = enemy_data.max_hp
	current_hp = max_hp
	# 新流程属性：从 EnemyData 读取
	energy = enemy_data.energy
	max_energy = enemy_data.energy
	energy_regen = enemy_data.energy_regen
	slots = enemy_data.slots
	speed_min = enemy_data.speed_min
	speed_max = enemy_data.speed_max
	# 每个敌人独立拥有钩子链和 buff 管理器
	hook_chain = HookChain.new()
	hook_chain.owner_side = "enemy"    # 钩子日志给被动图标分色用
	buff_manager = BuffManager.new(hook_chain)

## 受到伤害，返回实际造成的伤害值
## @param ignore_target_block: true 时无视格挡直接扣血
## @param prevent_death: true 时不会死亡（薄葬效果），保留1点血量
## @param source: 造成伤害的真实单位（PlayerManager / EnemyUnit）；中毒、环境、规则等没有来源时为 null
## @param receipt: 本次命中独有的击杀回执；嵌套伤害不能把击杀记给外层。
func take_damage(amount: int, ignore_target_block: bool = false, prevent_death: bool = false, source = null, receipt: Dictionary = {}) -> int:
	receipt["killed"] = false
	if amount <= 0 or is_dead:
		return 0
	
	# 受击最开始：触发 HOOK_ON_DAMAGE_RECEIVED 钩子（after_image 永久降上限等注入点）
	# ctx 带真实来源：source / source_kind（"unit" / "none"）
	var recv_ctx: Dictionary = DamageSource.ctx(source)
	hook_chain.trigger(HookRegistry.HOOK_ON_DAMAGE_RECEIVED, amount, recv_ctx)
	if recv_ctx.has("max_hp_reduction"):
		var reduction = int(recv_ctx["max_hp_reduction"])
		max_hp = maxi(max_hp - reduction, 1)
		if current_hp > max_hp:
			current_hp = max_hp
		hp_changed.emit(current_hp, max_hp)
	
	# 先经过钩子链处理（如易伤 buff 会增加伤害）
	# 受击侧数值（钩子修正 + 护甲拆分）口径在 damage_intake.gd：真实扣血与结算预演共用同一份
	var intake: Dictionary = DamageIntakeScript.split_block(
		self, DamageIntakeScript.apply_taken_hooks(self, amount, source), ignore_target_block)
	var actual_damage: int = int(intake.actual)

	# 格挡抵消伤害（除非被标记为无视格挡）：发信号 + 触发格挡钩子（纯数值部分已在上面算好）
	var blocked_amt: int = int(intake.blocked)
	if blocked_amt > 0:
		block -= blocked_amt
		block_changed.emit(block)
		blocked.emit(blocked_amt)
		# 格挡抵消 / 部分破盾：触发 HOOK_ON_BLOCKED 钩子（供未来格挡反应效果注入）
		hook_chain.trigger(HookRegistry.HOOK_ON_BLOCKED, blocked_amt, {})
	if actual_damage <= 0:
		return 0
	
	# 扣除血量，不低于 0
	current_hp = maxi(current_hp - actual_damage, 0)
	hp_changed.emit(current_hp, max_hp)
	enemy_damaged.emit(actual_damage)

	# 死亡判定：通过钩子链允许阻止死亡（实现"生命归零不会死亡"等效果）
	if current_hp <= 0 and not is_dead:
		var death_ctx: Dictionary = {"can_die": true, "source_type": "damage"}
		if prevent_death:
			death_ctx["can_die"] = false
		hook_chain.trigger(HookRegistry.HOOK_ON_BEFORE_DEATH, actual_damage, death_ctx)
		if is_dead:
			return actual_damage
		if death_ctx.get("can_die", true):
			is_dead = true
			receipt["killed"] = true
			clear_intent()
			enemy_died.emit()
		else:
			# 阻止死亡：保留 1 点血量
			current_hp = 1
			hp_changed.emit(current_hp, max_hp)

	return actual_damage

## 结算预演用：只算"这一下会打成什么样"，不扣血、不改上限、不发信号、不触发 on_blocked / 死亡钩子。
## 与 take_damage() 共用 damage_intake.gd 的同一份口径（钩子修正 + 护甲拆分）。
## on_damage_received（残像"扣最大生命"这类）只触发一次让它的**条目**能进面板，写进 ctx 的效果一律丢弃。
func preview_damage_taken(amount: int, source = null, ignore_block: bool = false) -> Dictionary:
	if is_dead or amount <= 0:
		return {"failed": true, "modified": 0, "blocked": 0, "actual": 0}
	var recv_ctx: Dictionary = DamageSource.ctx(source)
	hook_chain.trigger(HookRegistry.HOOK_ON_DAMAGE_RECEIVED, amount, recv_ctx)
	return DamageIntakeScript.split_block(
		self, DamageIntakeScript.apply_taken_hooks(self, amount, source), ignore_block)

## 获得格挡值（经过 HOOK_CALC_BLOCK 钩子链修正，敏捷等 buff 注入点）
func gain_block(amount: int) -> void:
	if amount <= 0:
		return
	var final_block = int(hook_chain.trigger(HookRegistry.HOOK_CALC_BLOCK, amount, {}))
	if final_block <= 0:
		return
	block += final_block
	block_changed.emit(block)

## 回复血量，返回实际回复值
func heal(amount: int) -> int:
	if amount <= 0:
		return 0
	var old_hp = current_hp
	current_hp = mini(current_hp + amount, max_hp)
	var healed = current_hp - old_hp
	if healed > 0:
		hp_changed.emit(current_hp, max_hp)
		hook_chain.trigger(HookRegistry.HOOK_ON_HEAL, healed, {"source_type": "heal"})
	return healed

## 重置格挡值为 0
func reset_block() -> void:
	block = 0
	block_changed.emit(block)

## 消耗能量
func spend_energy(amount: int, notify: bool = true) -> bool:
	if amount < 0 or energy < amount:
		return false
	energy -= amount
	if notify:
		energy_changed.emit(energy, max_energy)
	return true

## 恢复能量
func restore_energy(amount: int, notify: bool = true) -> void:
	energy = mini(energy + amount, max_energy)
	if notify:
		energy_changed.emit(energy, max_energy)

## 回合开始恢复能量
func regen_energy() -> void:
	restore_energy(energy_regen)

## 检查是否有足够能量
func can_afford(cost: int) -> bool:
	return energy >= cost

## 设置敌人意图（卡牌效果如截除可能使用）
func set_intent(intent: Dictionary) -> void:
	current_intent = intent

## 清除意图
func clear_intent() -> void:
	current_intent = {}

func is_alive() -> bool:
	return not is_dead and current_hp > 0

func get_name() -> String:
	return data.name

## 给敌人施加 buff
func apply_buff(buff: BuffData) -> void:
	buff_manager.apply_buff(buff)
