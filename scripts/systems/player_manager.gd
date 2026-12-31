## 玩家管理器：代表玩家角色在战斗中的所有状态（血量、格挡、属性、buff 等）。
## 与 EnemyUnit 结构对称，但多了"选择目标"等玩家特有机制。
## Godot 特色：
## - 信号参数类型声明（如 current: int, maximum: int）是可选但推荐的做法
## - int() / float() 是类型转换函数
class_name PlayerManager

## 伤害来源三态（ctx 的 {source, source_kind} 与统一判定）
const DamageSource := preload("res://scripts/effects/damage_source.gd")
## 受击侧数值（钩子修正 + 护甲拆分）：真实扣血与结算预演共用同一份口径
const DamageIntakeScript := preload("res://scripts/effects/damage_intake.gd")

var current_hp: int            ## 当前血量
var max_hp: int                ## 最大血量
var block: int = 0             ## 当前格挡值

var energy: int = 5            ## 当前能量
var max_energy: int = 5        ## 能量上限（可成长）
var energy_regen: int = 1      ## 每回合能量恢复
var speed_min: int = 2         ## 速度区间下限（每槽在区间内均匀取整数）
var speed_max: int = 4         ## 速度区间上限
var slots: int = 2             ## 槽位数量（每回合出卡次数）
var buff_manager: BuffManager  ## buff 管理器
var hook_chain: HookChain      ## 钩子链
var relic_manager: RelicManager ## 遗物管理器（规则改变来源）

var is_dead: bool = false      ## 是否已死亡

signal hp_changed(current: int, maximum: int)    ## 血量变化
signal block_changed(amount: int)                ## 格挡值变化
signal energy_changed(current: int, maximum: int) ## 能量变化
signal max_hp_changed(old_max: int, new_max: int) ## 最大血量变化（涌现点：max_hp 增减时触发反应）
signal player_died()                             ## 玩家死亡
signal player_damaged(amount: int)               ## 玩家受到伤害
signal blocked(amount: int)                      ## 格挡抵消了伤害（发出被抵消的量，供格挡特效/反应注入）
## [未连接] 玩家治疗通知。若已连接接收方，请删除此标记注释。
signal player_healed(amount: int)                ## 玩家受到治疗


func _init(initial_max_hp: int = 80):
	max_hp = initial_max_hp
	current_hp = max_hp
	hook_chain = HookChain.new()
	hook_chain.owner_side = "player"   # 钩子日志给被动图标分色用
	hook_chain.register(HookRegistry.HOOK_ON_KILL_ENEMY, _on_kill_enemy, 100, "kill_max_hp")
	buff_manager = BuffManager.new(hook_chain)
	relic_manager = RelicManager.new(self)

func _on_kill_enemy(value, ctx: Dictionary):
	increase_max_hp(int(ctx.get("max_hp_gain", 0)))
	return value

## 获取当前力量值 = 力量 buff 的层数
## 力量属性已删除（见 doc/battle-rules.md §2）：没有裸属性，只剩这个纯 buff。
func get_strength() -> int:
	var buff = buff_manager.get_buff_by_id("strength")
	return buff.stacks if buff else 0

## 受到伤害，返回实际伤害值
## @param source: 造成伤害的真实单位（PlayerManager / EnemyUnit）；中毒、环境、规则等没有来源时为 null
## 被格挡的伤害会触发 HOOK_ON_BLOCKED 钩子（供格挡反应效果注入）
func take_damage(amount: int, source = null) -> int:
	if is_dead or amount <= 0: return 0
	# 受击侧数值：钩子修正（易伤这类）+ 护甲拆分，口径在 damage_intake.gd（预演调同一份）
	var intake: Dictionary = DamageIntakeScript.split_block(
		self, DamageIntakeScript.apply_taken_hooks(self, amount, source))
	var actual_damage: int = int(intake.actual)
	var blocked_amt: int = int(intake.blocked)
	if blocked_amt > 0:
		block -= blocked_amt
		block_changed.emit(block)
		blocked.emit(blocked_amt)
		# 格挡抵消：触发 HOOK_ON_BLOCKED 钩子（供格挡反应效果注入）
		hook_chain.trigger(HookRegistry.HOOK_ON_BLOCKED, blocked_amt, {})
	if actual_damage <= 0:
		return 0
	current_hp -= actual_damage
	hp_changed.emit(current_hp, max_hp); player_damaged.emit(actual_damage)
	# 死亡判定：通过钩子链允许阻止死亡 / 允许生命为负（遗物觉醒态）
	if current_hp <= 0:
		var death_ctx: Dictionary = {"can_die": true, "allow_negative": false}
		hook_chain.trigger(HookRegistry.HOOK_ON_BEFORE_DEATH, actual_damage, death_ctx)
		if death_ctx.get("can_die", true):
			die()
		elif not death_ctx.get("allow_negative", false):
			# 归零不死亡：保持 0（不设为 1）
			current_hp = maxi(current_hp, 0)
			hp_changed.emit(current_hp, max_hp)
	return actual_damage

## 结算预演用：只算"这一下会打成什么样"，不扣血、不发信号、不触发 on_blocked / 死亡钩子。
## 与 take_damage() 共用 damage_intake.gd 的同一份口径（钩子修正 + 护甲拆分）。
## 返回 {modified, blocked, actual}；failed = true 表示这次不该算（已死 / 伤害 ≤ 0）。
func preview_damage_taken(amount: int, source = null) -> Dictionary:
	if is_dead or amount <= 0:
		return {"failed": true, "modified": 0, "blocked": 0, "actual": 0}
	return DamageIntakeScript.split_block(
		self, DamageIntakeScript.apply_taken_hooks(self, amount, source))

## 获得格挡值（经过 HOOK_CALC_BLOCK 钩子链修正，敏捷等 buff 注入点）
func gain_block(amount: int) -> void:
	if amount <= 0: return
	var final_block = int(hook_chain.trigger(HookRegistry.HOOK_CALC_BLOCK, amount, {}))
	if final_block <= 0: return
	block += final_block; block_changed.emit(block)

## 回复血量，受 heal_mult 倍率加成，返回实际回复值
func heal(amount: int) -> int:
	if amount <= 0: return 0
	var heal_mult = buff_manager.get_mult("heal")
	var actual_heal = int(amount * heal_mult)
	var old_hp = current_hp
	current_hp = mini(current_hp + actual_heal, max_hp)
	var healed = current_hp - old_hp
	if healed > 0:
		hp_changed.emit(current_hp, max_hp)
		player_healed.emit(healed)
		hook_chain.trigger(HookRegistry.HOOK_ON_HEAL, healed, {"source_type": "heal"})
	return healed

func reset_block() -> void: block = 0; block_changed.emit(block)

## 消耗能量，不足时返回false
func spend_energy(amount: int, notify: bool = true) -> bool:
	if amount < 0 or energy < amount:
		return false
	energy -= amount
	if notify:
		energy_changed.emit(energy, max_energy)
	return true

## 恢复能量（不超过上限）
func restore_energy(amount: int, notify: bool = true) -> void:
	energy = mini(energy + amount, max_energy)
	if notify:
		energy_changed.emit(energy, max_energy)

## 回合开始恢复能量
func regen_energy() -> void:
	restore_energy(energy_regen)

## 检查是否有足够能量打出卡牌
func can_afford(cost: int) -> bool:
	return energy >= cost

## 直接判定死亡（如遗物规则：抽空牌组时抽卡）
func die() -> void:
	if is_dead: return
	is_dead = true
	player_died.emit()

## 支付生命：直接扣 HP，不被护盾格挡 / 不被伤害转移 / 不走 on_damage_taken。
## 可触发遗物归零判定（配合终末轮回"卖血启动"）。
func pay_life(amount: int) -> bool:
	if is_dead or amount <= 0:
		return amount <= 0
	current_hp -= amount
	hp_changed.emit(current_hp, max_hp)
	if current_hp <= 0:
		# 归零判定：走 before_death 钩子（让终末轮回等遗物接住）
		var death_ctx: Dictionary = {"can_die": true, "allow_negative": false}
		hook_chain.trigger(HookRegistry.HOOK_ON_BEFORE_DEATH, amount, death_ctx)
		if death_ctx.get("can_die", true):
			die()
		elif not death_ctx.get("allow_negative", false):
			current_hp = maxi(current_hp, 0)
			hp_changed.emit(current_hp, max_hp)
	return true

func is_alive() -> bool: return not is_dead  ## 以 is_dead 为准（遗物觉醒后生命可为负，仍算存活）

## 永久改变最大血量（涌现点：触发 max_hp_changed 信号，让其他效果可反应）
## amount 为正增加、为负减少（不低于 1）；current_hp 超过新上限时截断
func increase_max_hp(amount: int) -> void:
	if amount == 0: return
	var old_max = max_hp
	max_hp = maxi(max_hp + amount, 1)
	if current_hp > max_hp:
		current_hp = max_hp
	max_hp_changed.emit(old_max, max_hp)
	hp_changed.emit(current_hp, max_hp)

## 给玩家施加 buff
func apply_buff(buff: BuffData) -> void: buff_manager.apply_buff(buff)
