## 时点总线（§6.6）：把"声明了 timing 的效果 / 回调"挂到指定时点，到点一次性执行。
## ----------------------------------------------------------------------------
## 与 HookChain 的分工：
##   - HookChain：同一个时点内的**数值修正链**（接收上一个回调的返回值，可叠加）
##   - TimingBus：同一个时点的**广播**（执行副作用，不参与数值链）
## 两者由 HookRegistry.trigger_timing() 按顺序驱动：先 hook_chain，再 TimingBus.emit()。
##
## 为什么要单独的类：HookChain 的语义是"值从上一个回调流到下一个"，而"到点做一件事"
## （例如"伤害命中后抽 1 张牌"）不需要也不该参与数值链；混在一条链里会让返回值语义失真。
class_name TimingBus

## 监听者：key(时点名) -> [{cb: Callable, once: bool}]
static var _listeners: Dictionary = {}
## 正在发射的时点（防重入：同一条链路内同一个时点不再重入，见 emit()）
static var _emitting: Dictionary = {}

## 注册回调到某个时点
## @param once: true（默认）= 触发一次后自动注销；false = 持续监听
## 同一个时点可注册多个回调，按注册顺序执行
static func on(key: String, cb: Callable, once: bool = true) -> void:
	if not cb.is_valid():
		push_warning("TimingBus.on: 无效回调，忽略 key=%s" % key)
		return
	if not _listeners.has(key):
		_listeners[key] = []
	_listeners[key].append({"cb": cb, "once": once})

## 触发某时点的所有回调（按注册顺序）
## - once 的回调**先摘掉再执行**：回调内部即使再次触发同一时点，也不会重复执行自己
## - 单个回调出错不中断其余回调（GDScript 没有 try/catch：被调函数里的运行期错误由引擎
##   打印并结束那一层，本函数继续执行下一个回调）
## - 防重入：同一条链路内同一个时点只走一层（见 _emitting）
static func emit(key: String, ctx: Dictionary = {}) -> void:
	if _emitting.has(key):
		return  # 防重入：正在发射这个时点，链路内的再次触发直接忽略
	if not _listeners.has(key):
		return
	var snapshot: Array = _listeners[key].duplicate()
	# 先把 once 的摘掉：保证"只执行一次"，也避免回调里再触发同一时点造成重复
	for entry in snapshot:
		if entry.once:
			_remove_listener(key, entry)
	_emitting[key] = true
	for entry in snapshot:
		var cb: Callable = entry.cb
		if not cb.is_valid():
			push_warning("TimingBus.emit: 回调已失效，跳过 key=%s" % key)
			continue
		cb.call(ctx)
	_emitting.erase(key)

## 摘掉一个已注册的回调（once 的由 emit 自动调用）
static func _remove_listener(key: String, entry: Dictionary) -> void:
	if not _listeners.has(key):
		return
	_listeners[key] = _listeners[key].filter(func(e): return e != entry)
	if _listeners[key].is_empty():
		_listeners.erase(key)

## 该时点当前注册的回调数（0 = 没有监听者）
static func count(key: String) -> int:
	return _listeners[key].size() if _listeners.has(key) else 0

## 清空监听者（不传 key 清全部）；给测试与跨战斗清理用
static func clear(key: String = "") -> void:
	if key.is_empty():
		_listeners.clear()
		_emitting.clear()
	else:
		_listeners.erase(key)
