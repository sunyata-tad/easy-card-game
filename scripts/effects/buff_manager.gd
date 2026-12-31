## Buff 管理器，负责 buff 的增减、钩子注册/注销、层数衰减等生命周期管理。
## 核心设计：每个 buff 通过 HookChain 在攻击计算的特定阶段插入数值修改逻辑。
## Godot 特色：
## - signal 是 Godot 的事件系统（类似 UnityEvent / Python 的信号机制），通过 .emit() 触发
## - match 是模式匹配语句（类似 Python 3.10+ 的 match-case / Java 的 switch）
## - 匿名函数 func(v, c): ... 直接作为回调传入（类似 Python 的 lambda / Java 的箭头函数）
## - const 的值在脚本加载时确定，不可变（类似 Java 的 static final / Python 的模块级常量）
class_name BuffManager

## 效果注册表（headless 下 class_name 类缓存可能没刷新，按项目惯例用 preload 引用）
const BuffEffectsScript := preload("res://scripts/effects/buff_effects.gd")
## 伤害来源三态：残像只认单位来源（中毒/tick 的 source_kind != "unit"）
const DamageSource := preload("res://scripts/effects/damage_source.gd")

## 当前持有的所有 buff 列表
var buffs: Array = []
## 关联的钩子链，用于将 buff 效果注入攻击计算流程
var hook_chain: HookChain = null
## 战斗上下文（流程级效果要用敌方/状态机；由 BattleController 注入，见 doc/passives.md §8.6）
var battle_controller = null
## 流程级钩子链（BattleController.hook_chain）：数据声明里属于流程钩子的条目注册到这里
var flow_hook_chain: HookChain = null

## 钩子名称统一引用 HookRegistry（唯一来源，勿在此重复定义）
## 完整钩子列表（名字 + 注释）见 scripts/effects/hook_registry.gd

## buff 变化相关信号
## [未连接] buff应用通知。若已连接接收方，请删除此标记注释。
signal buff_applied(buff: BuffData)   ## buff 被应用时触发
## [未连接] buff移除通知。若已连接接收方，请删除此标记注释。
signal buff_removed(buff: BuffData)   ## buff 被移除时触发
## [未连接] buff到期通知。若已连接接收方，请删除此标记注释。
signal buff_expired(buff: BuffData)   ## buff 到期时触发
signal buffs_changed()               ## 任何 buff 变化时触发

## 走持续时间叠加（而非层数叠加）的 buff 列表
## 这些 buff 重复施加时会延长持续时间而不是增加层数
var DURATION_STACK_BUFFS: Array = ["weak", "vulnerable"]

## 数据声明的 hooks 注册记录：buff_id -> [[hook_name, hook_id], ...]（注销时按它摘）
var _dynamic_hook_ids: Dictionary = {}

## buff 来源标注配置缓存（从 buffs.json 加载，数据驱动）
static var _buff_source_configs: Dictionary = {}
static var _configs_loaded: bool = false

static func _load_source_configs() -> void:
	if _configs_loaded:
		return
	var bf = load("res://data/buffs.json")
	if bf:
		var bd: Dictionary = bf.data if bf is JSON else bf
		for bid in bd.get("buffs", {}):
			var binfo = bd["buffs"][bid]
			if binfo.has("source_annotation"):
				_buff_source_configs[bid] = binfo["source_annotation"]
	_configs_loaded = true

func _init(target_hook_chain: HookChain = null):
	hook_chain = target_hook_chain

## 生成钩子的唯一标识 ID，格式："buff_<buff_id>_<suffix>"
func _hook_id(buff_id: String, suffix: String = "") -> String:
	return "buff_" + buff_id + ("_" + suffix if suffix != "" else "")

## 根据 buff 类型在 HookChain 中注册对应的攻击计算回调
## 各个 buff 的计算阶段和公式在这里定义
## 钩子日志的"生效效果"文本从 buffs.json 的 source_annotation.text 取（见 effect_text_for）
func _register_buff_hook(buff: BuffData) -> void:
	if hook_chain == null: return
	var owner := _owner_of(buff)
	# ① 数据声明的 hooks 先注册（新 buff / 被动走这条；见 doc/passives.md §8）
	_register_declared_hooks(buff, owner)
	# ② 再走现有 if 链（现有 6 个 buff 行为不变；两边都有就都注册）
	match buff.id:
		"strength":
			hook_chain.register(HookRegistry.HOOK_CALC_ADD, func(v, _c): return v + buff.stacks, 10, _hook_id("strength"), owner, true)
		"weak":
			hook_chain.register(HookRegistry.HOOK_CALC_FINAL, func(v, _c): return maxi(1, int(v * 0.75)), 20, _hook_id("weak"), owner, true)
		"vulnerable":
			hook_chain.register(HookRegistry.HOOK_ON_DAMAGE_TAKEN, func(v, _c): return maxi(1, int(v * 1.5)), 20, _hook_id("vulnerable"), owner, true)
		"ignore_block":
			hook_chain.register(HookRegistry.HOOK_ON_ATTACK_START, func(v, c): c["ignore_block"] = true; return v, 50, _hook_id("ignore_block"), owner, true)
		"no_discard":
			hook_chain.register(HookRegistry.HOOK_CHECK_DISCARD, func(v, c): c["block_discard"] = true; return v, 100, _hook_id("no_discard"), owner)
		"after_image":
			# 残像只认"单位来源"的伤害：中毒/tick（source_kind != "unit"）不降最大生命
			hook_chain.register(HookRegistry.HOOK_ON_DAMAGE_RECEIVED, func(v, c):
				if not DamageSource.ctx_has_unit_source(c):
					return v
				c["max_hp_reduction"] = v
				return v, 10, _hook_id("after_image"), owner, true)
		"thin_burial":
			hook_chain.register(HookRegistry.HOOK_ON_ATTACK_HIT, func(v, c): c["prevent_target_death"] = true; return v, 60, _hook_id("thin_burial"), owner, true)

## 钩子日志用的"生效效果"一句话：优先 buffs.json 的 source_annotation.text（数据驱动），
## 没有就用 description 的第一句；{stacks} 已替换，去换行，最长 24 字。
static func effect_text_for(buff: BuffData) -> String:
	if buff == null:
		return ""
	_load_source_configs()
	var cfg = _buff_source_configs.get(buff.id, {})
	var text: String = ""
	if cfg is Dictionary:
		text = str(cfg.get("text", ""))
	if text.is_empty() or text == buff.name:
		text = buff.description
	text = text.replace("{stacks}", str(buff.stacks)).replace("\n", " ").strip_edges()
	var cut := text.find("。")
	if cut > 0:
		text = text.substr(0, cut)
	if text.length() > 24:
		text = text.substr(0, 23) + "…"
	return text

## 注册钩子时带上的来源信息（本次结算的钩子调用面板显示用）
## effect_fn 在记录时再取，层数变化（力量叠层）也会显示当前值
func _owner_of(buff: BuffData) -> Dictionary:
	return {
		"label": buff.name,
		"kind": "passive" if buff.permanent else "buff",
		"effect_fn": func() -> String: return effect_text_for(buff),
	}

## 注册 buff.hooks 里声明的效果（数据驱动）：{hook, effect, priority, params}
## 注册记录存进 _dynamic_hook_ids，注销时按它逐条摘
func _register_declared_hooks(buff: BuffData, owner: Dictionary = {}) -> void:
	if buff.hooks.is_empty():
		return
	var registered: Array = []
	for entry in buff.hooks:
		if not (entry is Dictionary):
			push_warning("BuffManager: buff '%s' 的 hooks 条目不是对象：%s" % [buff.id, str(entry)])
			continue
		var hook_name := str(entry.get("hook", ""))
		var effect_name := str(entry.get("effect", ""))
		if hook_name.is_empty() or effect_name.is_empty():
			push_warning("BuffManager: buff '%s' 的 hooks 条目缺 hook/effect：%s" % [buff.id, str(entry)])
			continue
		var cb: Callable = BuffEffectsScript.build(effect_name, entry.get("params", {}), self, buff)
		if not cb.is_valid():
			continue
		# 流程钩子（抽牌数/牌组耗尽/胜利等）挂在 BattleController.hook_chain 上；单位钩子挂在本 Manager 的链上
		var is_flow := HookRegistry.is_flow_hook(hook_name)
		var target_chain: HookChain = flow_hook_chain if is_flow else hook_chain
		if target_chain == null:
			push_warning("BuffManager: buff '%s' 的 hook '%s' 找不到目标链（is_flow=%s），跳过" % [
				buff.id, hook_name, str(is_flow)])
			continue
		var hook_id := _hook_id(buff.id, effect_name)
		# 数据里可以给单条 hook 一个显示标签（label）：同一个被动有多个钩子时，
		# 钩子日志里才不会出现两行一模一样的"来源：同一句描述"
		var hook_owner: Dictionary = owner
		var hook_label := str(entry.get("label", ""))
		if not hook_label.is_empty():
			hook_owner = owner.duplicate()
			hook_owner["effect"] = hook_label
			hook_owner.erase("effect_fn")
		target_chain.register(hook_name, cb, int(entry.get("priority", 0)), hook_id, hook_owner,
			BuffEffectsScript.can_preview(effect_name))
		registered.append([hook_name, hook_id, is_flow])
	if not registered.is_empty():
		_dynamic_hook_ids[buff.id] = registered

## 注销指定 buff 在所有钩子阶段注册的回调
## 不知道 buff 注册了哪个阶段，所以一次性注销所有可能的阶段（多余的 unregister 会安全忽略）
func _unregister_buff_hook(buff_id: String) -> void:
	if hook_chain == null: return
	# 先摘掉数据声明的 hooks（按注册时记下的 hook/id/链 对）
	for entry in _dynamic_hook_ids.get(buff_id, []):
		var chain: HookChain = flow_hook_chain if bool(entry[2]) else hook_chain
		if chain != null:
			chain.unregister(entry[0], entry[1])
	_dynamic_hook_ids.erase(buff_id)
	hook_chain.unregister(HookRegistry.HOOK_CALC_BASE, _hook_id(buff_id))
	hook_chain.unregister(HookRegistry.HOOK_CALC_ADD, _hook_id(buff_id))

	hook_chain.unregister(HookRegistry.HOOK_CALC_MULT, _hook_id(buff_id))
	hook_chain.unregister(HookRegistry.HOOK_CALC_FINAL, _hook_id(buff_id))
	hook_chain.unregister(HookRegistry.HOOK_ON_DAMAGE_TAKEN, _hook_id(buff_id))
	hook_chain.unregister(HookRegistry.HOOK_ON_ATTACK_START, _hook_id(buff_id))
	hook_chain.unregister(HookRegistry.HOOK_ON_ATTACK_HIT, _hook_id(buff_id))
	hook_chain.unregister(HookRegistry.HOOK_CHECK_DISCARD, _hook_id(buff_id))
	hook_chain.unregister(HookRegistry.HOOK_ON_DAMAGE_RECEIVED, _hook_id(buff_id))
	hook_chain.unregister(HookRegistry.HOOK_ON_BLOCKED, _hook_id(buff_id))
	hook_chain.unregister(HookRegistry.HOOK_CALC_BLOCK, _hook_id(buff_id))

## 应用一个 buff 到当前单位
## 已有同类型 buff 时：DURATION_STACK_BUFFS 类型的叠加持续时间，其他类型叠加层数
func apply_buff(buff: BuffData) -> void:
	var existing = get_buff_by_id(buff.id)
	if existing != null:
		if DURATION_STACK_BUFFS.has(buff.id):
			# 虚弱/易伤类：叠加持续时间
			if buff.duration > 0: existing.duration += buff.duration
		else:
			# 力量/敏捷类：叠加层数，取较长持续时间
			existing.add_stacks(buff.stacks)
			if buff.duration > 0 and existing.duration < buff.duration: existing.duration = buff.duration
			# 钩子闭包捕获 buff 对象引用，stacks 变化自动反映，无需重建钩子
	else:
		# 新的 buff：先深拷贝一份再存储，避免外部修改影响内部状态
		var new_buff = buff.duplicate(); buffs.append(new_buff); _register_buff_hook(new_buff)
	buff_applied.emit(buff); buffs_changed.emit()

## 移除指定 buff
## [未调用] 移除buff。若已实现调用方，请删除此标记注释。
func remove_buff(buff_id: String) -> void:
	var buff = get_buff_by_id(buff_id)
	if buff != null: _unregister_buff_hook(buff_id); buffs.erase(buff); buff_removed.emit(buff); buffs_changed.emit()

## 按 id 查找 buff，返回 BuffData 或 null
func get_buff_by_id(buff_id: String) -> BuffData:
	for buff in buffs: if buff.id == buff_id: return buff
	return null

## 检查是否拥有指定 buff
func has_buff(buff_id: String) -> bool: return get_buff_by_id(buff_id) != null

## 计算所有 buff 对指定属性的倍率加成之积
## 例如 stat_name="damage" 时读取 modifiers["damage_mult"]
func get_mult(stat_name: String) -> float:
	var total: float = 1.0
	for buff in buffs: if buff.modifiers.has(stat_name + "_mult"): total *= buff.modifiers[stat_name + "_mult"]
	return total

## 触发指定时机的持续效果（tick），返回触发的效果列表
## @param timing: 触发时机，如 "on_turn_start"
func tick_buffs(timing: String) -> Array:
	var triggered: Array = []
	for buff in buffs:
		if buff.trigger_timing == timing and buff.tick_effect.size() > 0:
			var e = buff.tick_effect.duplicate(); e.buff_id = buff.id; e.stacks = buff.stacks; triggered.append(e)
	return triggered

## 回合结束时更新所有 buff 的持续时间和层数衰减
func decrease_durations() -> void:
	var expired: Array = []
	for buff in buffs:
		# 常驻（被动）：不衰减、不层数衰减、不到期（doc/passives.md §8）
		if buff.permanent:
			continue
		buff.decrease_duration()
		# 处理层数衰减：固定值衰减或百分比衰减
		if buff.stack_decay.has("on_turn_end"): buff.remove_stacks(buff.stack_decay["on_turn_end"])
		elif buff.stack_decay.has("on_turn_end_pct"): buff.remove_stacks(max(int(buff.stacks * buff.stack_decay["on_turn_end_pct"]), 1))
		if buff.is_expired(): expired.append(buff)
	for buff in expired: _unregister_buff_hook(buff.id); buffs.erase(buff); buff_expired.emit(buff)
	if expired.size() > 0: buffs_changed.emit()

## 移除标记为"回合结束时移除"的 buff（trigger_timing == "on_turn_end_remove"）
func remove_at_turn_end() -> void:
	var to_remove: Array = []
	for buff in buffs:
		# 常驻（被动）不受"回合结束移除"影响
		if buff.trigger_timing == "on_turn_end_remove" and not buff.permanent:
			to_remove.append(buff)
	for buff in to_remove: _unregister_buff_hook(buff.id); buffs.erase(buff); buff_expired.emit(buff)
	if to_remove.size() > 0: buffs_changed.emit()
