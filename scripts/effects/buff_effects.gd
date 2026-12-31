## Buff 效果注册表（2026-12-04）：把"buff 的效果"从 if 链里搬出来，改成数据声明 + 查表。
## ----------------------------------------------------------------------------
## 用法（BuffManager._register_buff_hook 里）：遍历 buff.hooks，每条
##   {"hook": "calc_attack_block", "effect": "add_value", "priority": 0, "params": {"n": 1}}
## 用 BuffEffects.build(effect, params, owner, buff) 得到一个 (value, ctx) → value 的钩子回调。
##
## 为什么要有注册表：`buff_manager._register_buff_hook()` 现在是一条按 buff.id 写死的 if 链，
## 新 buff（尤其"被动 = 常驻 buff"）每加一个就要改一次代码。走注册表之后，新增一类效果
## 只需 register() 一个 builder，数据侧写声明的 hooks 即可（见 doc/passives.md §8）。
##
## builder 签名：func(params, owner, buff) -> Callable(value, ctx) -> value
##   - owner：持有该 buff 的 BuffManager（流程效果可从这里拿 battle_controller / 敌方）
##   - buff：这一条 buff 实例（觉醒态等实例状态读写 buff.state，见 doc/passives.md §6.6）
##
## 命名/形状口径：doc/passives.md §6.3。
class_name BuffEffects
extends RefCounted

## 每个 builder 与自己的预演许可一起注册；数据不能把副作用标为安全。
static var _builders: Dictionary = {}
static var _defaults_registered := false

## 注册一类效果。builder 返回的 Callable 签名必须是 func(value, ctx) -> value
static func register(effect_name: String, builder: Callable, preview_safe: bool = false) -> void:
	if effect_name.is_empty() or not builder.is_valid():
		push_error("BuffEffects.register: 无效的 effect/builder（%s）" % effect_name)
		return
	_builders[effect_name] = {"builder": builder, "preview_safe": preview_safe}

static func can_preview(effect_name: String) -> bool:
	_ensure_defaults()
	return _builders.has(effect_name) and _builders[effect_name].preview_safe

## 查表构造钩子回调；没注册就报错并返回空 Callable（调用方自己跳过）
static func build(effect_name: String, params: Dictionary, owner, buff = null) -> Callable:
	_ensure_defaults()
	if not _builders.has(effect_name):
		push_error("BuffEffects.build: 没有注册的 effect '%s'（已注册：%s）" % [effect_name, str(_builders.keys())])
		return Callable()
	return _builders[effect_name].builder.call(params, owner, buff)

## 已注册的效果名（调试/自检用）
static func get_effect_names() -> Array:
	_ensure_defaults()
	return _builders.keys()

## 内置的通用 handler 懒注册（避免依赖脚本加载顺序）
static func _ensure_defaults() -> void:
	if _defaults_registered:
		return
	_defaults_registered = true
	_register_generic()
	_register_terminal_cycle()

## 通用数值加减：「护甲 +1 / 伤害 +1 / 抽牌 +1 / 治疗 +1」全部复用
static func _register_generic() -> void:
	var add_value := func(params: Dictionary, _owner, _buff) -> Callable:
		var n := int(params.get("n", 0))
		return func(value, _ctx): return value + n
	register("add_value", add_value, true)

## 终末轮回迁移：五个回调都不参与预演，许可由 HookChain 在分派前检查。
## 觉醒态存在 buff.state["awakened"]（原 RelicManager._awakened）；「第一次归零才觉醒」靠它。
static func _register_terminal_cycle() -> void:
	# ① 生命归零时：不因此死亡、允许负数；并进入觉醒态（原 _on_before_death）
	register("immortal_awaken", func(_params: Dictionary, _owner, buff) -> Callable:
		return func(v, ctx):
			if buff != null:
				ctx["can_die"] = false
				ctx["allow_negative"] = true
				buff.state["awakened"] = true
			return v)

	# ② 觉醒后，自己回合内受到的伤害由全体敌方各承担完整伤害（玩家本体不再承受；原 _on_damage_taken_redirect）
	#    转移的是原伤害：来源沿用原来源（ctx.source）；中毒等无来源时仍为 null
	register("redirect_damage_to_all", func(_params: Dictionary, owner, buff) -> Callable:
		return func(v, ctx):
			if buff == null or not bool(buff.state.get("awakened", false)):
				return v
			var bc = owner.battle_controller if owner != null else null
			if bc == null:
				return v
			var sm = bc.state_machine
			if sm == null or not (sm.is_player_turn() or sm.is_resolving()):
				return v
			var alive = bc.enemy_system.get_alive_enemies()
			if alive.is_empty():
				return v
			var src = ctx.get("source") if ctx is Dictionary else null
			for e in alive:
				e.take_damage(v, false, false, src)
			return 0)

	# ② 觉醒后每回合抽卡直到手牌≥上限（原 _on_draw_count_immortal）
	register("fill_hand_when_awakened", func(_params: Dictionary, _owner, buff) -> Callable:
		return func(v, ctx):
			if buff == null or not bool(buff.state.get("awakened", false)):
				return v
			return maxi(int(ctx.get("max_hand_size", 10)) - int(ctx.get("hand_size", 0)), 0))

	# ② 觉醒后失败条件改为"牌组为空时抽卡"（原 _on_deck_exhausted_immortal）
	register("die_when_awakened", func(_params: Dictionary, _owner, buff) -> Callable:
		return func(v, ctx):
			if buff != null and bool(buff.state.get("awakened", false)):
				ctx["should_die"] = true
			return v)

	# ③ 觉醒后战斗胜利：生命设为上限的 ratio（原 _on_victory_immortal，数值走 params）
	register("hp_ratio_when_awakened", func(params: Dictionary, _owner, buff) -> Callable:
		var ratio := float(params.get("ratio", 0.5))
		return func(v, ctx):
			if buff != null and bool(buff.state.get("awakened", false)):
				ctx["hp_set_ratio"] = ratio
			return v)
