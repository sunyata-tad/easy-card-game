## 进程内断言器（门禁用）
## ----------------------------------------------------------------------------
## 为什么不用 GDScript 内建 assert()：
##   1. 首错即中断 → 拿不到"每条用例一行"的输出
##   2. 不打印期望/实际值 → 失败时无法定位
##   3. release 模板下会被剥掉
##
## 契约（AC4）：
##   PASS：[case] PASS <名称> | 期望=<期望> | 实际=<实际>
##   FAIL：[case] FAIL <名称> | 用例=<名称> | 期望=<期望> | 实际=<实际>
##   失败不中途退出：全部跑完，由调用方按 fail_count() 决定退出码。
##
## 不用 class_name（依赖 .godot 类缓存），用 preload。
extends RefCounted

const GATE_PREFIX := "[case]"

var _pass_count: int = 0
var _fail_count: int = 0

func pass_count() -> int:
	return _pass_count

func fail_count() -> int:
	return _fail_count

func total() -> int:
	return _pass_count + _fail_count

## 相等断言：值相等**且**类型相同（避免 5 == 5.0 这类误判）
func eq(name: String, expected, actual) -> bool:
	var same_type: bool = typeof(expected) == typeof(actual)
	var same_value: bool = expected == actual
	return _record(same_type and same_value, name, _fmt(expected), _fmt(actual))

## 布尔/条件断言
## expected_desc / actual_desc 由调用方给出人类可读的期望/实际描述
func ok(name: String, cond: bool, expected_desc: String = "true", actual_desc: String = "") -> bool:
	var actual: String = actual_desc if not actual_desc.is_empty() else ("true" if cond else "false")
	return _record(cond, name, expected_desc, actual)

## 大等于断言（用于"至少 N 条""不少于"这类不变量）
func ge(name: String, expected_min: int, actual: int) -> bool:
	return _record(actual >= expected_min, name, ">=%d" % expected_min, str(actual))

## 不变量断言：字符串数组包含某元素
func contains(name: String, needle: String, haystack: PackedStringArray) -> bool:
	var found := false
	for item in haystack:
		if needle in item:
			found = true
			break
	return _record(found, name, "包含 \"%s\"" % needle, "%d 条：%s" % [haystack.size(), " | ".join(haystack)])

func _record(passed: bool, name: String, expected_desc: String, actual_desc: String) -> bool:
	if passed:
		_pass_count += 1
		print("%s PASS %s | 期望=%s | 实际=%s" % [GATE_PREFIX, name, expected_desc, actual_desc])
	else:
		_fail_count += 1
		print("%s FAIL %s | 用例=%s | 期望=%s | 实际=%s" % [GATE_PREFIX, name, name, expected_desc, actual_desc])
	return passed

## 值转字符串：int 不带小数点，String 原样，其余交给 str()
static func _fmt(v) -> String:
	match typeof(v):
		TYPE_INT:
			return str(v)
		TYPE_FLOAT:
			return str(v)
		TYPE_STRING, TYPE_STRING_NAME:
			return str(v)
		TYPE_BOOL:
			return "true" if v else "false"
		_:
			return str(v)
