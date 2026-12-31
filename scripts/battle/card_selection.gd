## 效果等待的是一批真实牌实例，不是手牌控件的选中标志。
extends RefCounted

signal opened
signal closed

var prompt: String
var minimum: int
var maximum: int
var _pool: Array = []
var _resume: Callable

func is_active() -> bool:
	return _resume.is_valid()

func options() -> Array:
	return _pool.duplicate()

func open(text: String, pool: Array, low: int, high: int, resume: Callable) -> bool:
	if is_active() or not resume.is_valid() or low > pool.size():
		push_error("CardSelection: 无法开始选牌：%s" % text)
		return false
	prompt = text
	minimum = low
	maximum = high
	_pool = pool
	_resume = resume
	opened.emit()
	return true

## 空数组是显式「跳过」。先摘掉这一步，回调才可以打开下一步。
func submit(cards: Array) -> Dictionary:
	if not is_active():
		return {"ok": false, "code": "wrong_state"}
	if not cards.is_empty() and (cards.size() < minimum or cards.size() > maximum):
		return {"ok": false, "code": "disabled"}
	var seen := {}
	for card in cards:
		if not _pool.has(card) or seen.has(card):
			return {"ok": false, "code": "not_found"}
		seen[card] = true
	var selected := cards.duplicate()
	var resume := _resume
	_resume = Callable()
	_pool = []
	closed.emit()
	resume.call(selected)
	return {"ok": true, "code": "ok"}
