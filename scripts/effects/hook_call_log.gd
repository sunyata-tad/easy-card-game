## 本次结算的钩子调用缓冲（不是全局日志）。
## ============================================================================
## HookChain.trigger() 每真正调用一个回调就追加一条；battle_controller 在每次结算开始时
## begin()（清空 + 开始记录），结算结束时 end()（停止记录）。
##
## 为什么不做成全局日志：它只在一次结算里有效，下一次结算会被清空；面板拿的是 snapshot()，
## 不读这个活缓冲，所以"对拼阶段"和"伤害阶段"各自一份内容、互不污染。
##
## 只记真正被调用到的回调：没有注册回调的钩子根本进不了 trigger 的循环；
## 纯流程步骤（如护甲吸收）本身不触发 HookChain，所以不会出现在记录里。
##
## 为什么不用 class_name：headless 下新脚本的全局类名可能还没进类缓存（项目惯例用 preload）。
extends RefCounted

## 记录条目（按触发顺序）：
## {hook, owner_label, owner_kind, owner_side, effect, before, after}
##   owner_kind: passive / buff / other（见 HookChain.register 的 owner 参数）
##   owner_side: player / enemy / ""（取 HookChain.owner_side，给被动图标分色）
##   effect:     "生效效果"一句话（注册时带的 effect / effect_fn；没有就由 UI 用 before→after）
static var _entries: Array = []
static var _recording: bool = false

## 结算开始：清空 + 开始记录
static func begin() -> void:
	_entries.clear()
	_recording = true

## 结算结束：停止记录（缓冲内容保留到下一次 begin，方便调用方最后取一次）
static func end() -> void:
	_recording = false

## HookChain.trigger() 每次调用回调后调用这里
## @param hook: 注册表里的条目 {callback, priority, id, owner}
## @param side: 触发这条链的单位阵营（HookChain.owner_side）
static func add(hook_name: String, hook: Dictionary, before, after, side: String) -> void:
	if not _recording:
		return
	var owner: Dictionary = hook.get("owner", {})
	var effect := str(owner.get("effect", ""))
	# 动态效果文本（层数会变的力量/虚弱等）：注册时存的是 Callable，记录时再取
	var effect_fn = owner.get("effect_fn")
	if effect_fn is Callable and effect_fn.is_valid():
		effect = str(effect_fn.call())
	_entries.append({
		"hook": hook_name,
		"owner_label": str(owner.get("label", hook.get("id", "未知来源"))),
		"owner_kind": str(owner.get("kind", "other")),
		"owner_side": side if not side.is_empty() else str(owner.get("side", "")),
		"effect": effect,
		"before": before,
		"after": after,
	})

static func snapshot() -> Array:
	return _entries.duplicate(true)

## 清空并停止记录（跨战斗清理用）
static func clear() -> void:
	_entries.clear()
	_recording = false
