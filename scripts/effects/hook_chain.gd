## 钩子链系统，用于在攻击/伤害计算流程中插入可叠加的修改逻辑。
## 工作原理类似"责任链模式"：多个回调按优先级排序后依次执行，每个回调接收上一个的返回值作为输入。
##
## 调用规范（复用旧效果的标准流程）：
##   调用钩子（trigger / register） → 实现效果（回调内写逻辑）
##
## 钩子名必须使用 HookRegistry 中已文档化的常量（本类会自动校验并告警），
## 完整钩子列表（名字 + 注释）见 scripts/effects/hook_registry.gd，
## 运行顺序与预演边界见 doc/architecture.md §5–7。
##
## Godot 特色：
## - class_name 使脚本成为全局可用的类型（类似 Python 中定义一个类）
## - Callable 是可调用对象（类似 Python 的 callable / Java 的 FunctionalInterface）
## - Variant 是 Godot 的万能类型，可以容纳任何值（类似 Python 的 Any）
class_name HookChain

## 本次结算的钩子调用缓冲（记录 / 清空由 battle_controller 控制）
const HookCallLogScript := preload("res://scripts/effects/hook_call_log.gd")
const SettlePreviewScript := preload("res://scripts/effects/settle_preview.gd")

## 存储所有注册的钩子，结构：{ "hook_name": [ {callback, priority, id, owner, preview_safe}, ... ] }
var _hooks: Dictionary = {}

## 这条链属于哪一方："player" / "enemy" / ""（战斗流程链）
## 只给钩子日志的被动图标分色用，不参与任何结算判定
var owner_side: String = ""

## 注册一个钩子回调
## @param hook_name: 钩子名称（建议使用 HookRegistry 常量，未文档化会告警）
## @param callback: 回调函数，签名为 func(current_value: Variant, context: Dictionary) -> Variant
## @param priority: 优先级，数值越小越先执行（类似 Python 的 sorted(key=lambda)）
## @param id: 唯一标识，用于后续取消注册
## @param owner: 来源信息（给"本次结算的钩子调用"面板用）：
##   {label: 显示名, kind: "passive"/"buff"/"other", effect: "生效效果一句话",
##    effect_fn: Callable（可选，层数会变的效果记录时再取）}
## @param preview_safe: 仅纯数值或只写本次临时 ctx 的回调可显式开启。
func register(hook_name: String, callback: Callable, priority: int = 0, id: String = "", owner: Dictionary = {}, preview_safe: bool = false) -> void:
	_validate_hook_name(hook_name, "register")
	if not _hooks.has(hook_name):
		_hooks[hook_name] = []
	_hooks[hook_name].append({
		"callback": callback,
		"priority": priority,
		"id": id,
		"owner": owner,
		"preview_safe": preview_safe,
	})
	# 每次注册后重新排序，确保执行顺序正确
	_hooks[hook_name].sort_custom(func(a, b): return a.priority < b.priority)

## 取消注册指定 id 的钩子（遍历整个钩子列表，过滤掉匹配的 id）
func unregister(hook_name: String, id: String) -> void:
	if not _hooks.has(hook_name):
		return
	# filter 返回新数组，保留 id 不匹配的钩子
	_hooks[hook_name] = _hooks[hook_name].filter(func(h): return h.id != id)

## 触发钩子链：按优先级依次执行所有注册的回调，每个回调的返回值作为下一个的输入
## @param hook_name: 钩子名称（建议使用 HookRegistry 常量，未文档化会告警）
## @param value: 初始值（如基础攻击力）
## @param context: 可变的上下文字典，回调可以在其中读写额外数据（如标记"忽略格挡"）
## @return: 经过所有钩子处理后的最终值
func trigger(hook_name: String, value: Variant = null, context: Dictionary = {}) -> Variant:
	_validate_hook_name(hook_name, "trigger")
	if not _hooks.has(hook_name):
		return value
	var current_value = value
	# 按 priority 从小到大的顺序依次调用
	for hook in _hooks[hook_name]:
		if SettlePreviewScript.is_active() and not hook.preview_safe:
			continue
		# .call() 是 Callable 类型的方法，传入参数并返回结果
		var before_value = current_value
		current_value = hook.callback.call(current_value, context)
		# 只记真正被调用到的回调（没注册回调的钩子根本不会进这个循环）
		HookCallLogScript.add(hook_name, hook, before_value, current_value, owner_side)
	return current_value

## 检查指定钩子是否有注册的回调
## [未调用] 是否有钩子。若已实现调用方，请删除此标记注释。
func has_hooks(hook_name: String) -> bool:
	return _hooks.has(hook_name) and _hooks[hook_name].size() > 0

## 清空所有钩子
func clear() -> void:
	_hooks.clear()

## 校验钩子名是否已文档化（定义在 HookRegistry），未文档化时告警提示
## 这保证了"调用钩子"的钩子名都有据可查，拼写错误会在运行时立即暴露
func _validate_hook_name(hook_name: String, action: String) -> void:
	if not HookRegistry.is_known_hook(hook_name):
		push_warning("HookChain.%s: 未文档化的钩子名 '%s'。请先查看 scripts/effects/hook_registry.gd 确认是否正确" % [action, hook_name])
