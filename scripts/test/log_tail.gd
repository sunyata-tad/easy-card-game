## 引擎日志尾部读取器 —— get_errors 的唯一真实来源
## ----------------------------------------------------------------------------
## 为什么不做内存错误通道：GDScript 没有全局错误回调，"在战斗代码里手工 append"
## 等于给每条错误埋点，那是假检测器（AGENTS.md「测试验证强制规则」同理）。
## 引擎运行时错误唯一可靠的来源 = 引擎自己写的日志文件。
##
## 契约：
## - open(path)：把偏移量定在文件末尾 → 之后 read_new_lines() 只返回"从现在起"的新行
## - read_new_lines()：只消费完整行（末尾没有 \n 的半行留到下次），避免半行误判/丢行
## - 文件被截断/轮转（长度小于偏移量）时自动回到文件头
## - is_engine_error(line)：行首前缀判定（不再用 "error:" in lower 那种误报写法）
##
## 不用 class_name：新脚本的全局类名依赖 .godot 类缓存，headless 直接跑场景时可能未扫到。
extends RefCounted

## 日志文件绝对路径（或 user:// / res:// 路径）
var path: String = ""

var _pos: int = 0  ## 已消费到的字节偏移

## 解析引擎日志路径（统一给 TestDriver 与 Gate 用）
## 顺序：显式参数 → 项目设置 debug/file_logging/log_path → user://logs 下最新的 .log
## （run_gate.ps1 用 --log-file 把日志写到可读位置，并把同一路径 --log-path= 传进来）
func resolve_path(explicit_path: String = "") -> String:
	if not explicit_path.is_empty():
		if FileAccess.file_exists(explicit_path):
			return explicit_path
	# 引擎命令行 --log-file：引擎实际写的那份（run_gate.ps1 用它把日志写到可读位置）
	var cmd_args := OS.get_cmdline_args()
	for i in cmd_args.size():
		if cmd_args[i] == "--log-file" and i + 1 < cmd_args.size():
			var from_pair := str(cmd_args[i + 1])
			if FileAccess.file_exists(from_pair):
				return from_pair
		elif cmd_args[i].begins_with("--log-file="):
			var from_eq := str(cmd_args[i]).substr("--log-file=".length())
			if FileAccess.file_exists(from_eq):
				return from_eq
	var setting := str(ProjectSettings.get_setting("debug/file_logging/log_path", ""))
	if not setting.is_empty():
		var globalized := ProjectSettings.globalize_path(setting)
		if FileAccess.file_exists(globalized):
			return globalized
	var latest := ""
	var latest_time := -1
	var dir := DirAccess.open("user://logs/")
	if dir != null:
		dir.list_dir_begin()
		var fname := dir.get_next()
		while fname != "":
			if not dir.current_is_dir() and fname.ends_with(".log"):
				var full := "user://logs/" + fname
				var mod_time := FileAccess.get_modified_time(full)
				if mod_time >= latest_time:
					latest_time = mod_time
					latest = ProjectSettings.globalize_path(full)
			fname = dir.get_next()
		dir.list_dir_end()
	return latest

## 打开日志并把基线定在末尾；返回 false 表示"读不到日志"（检测器没有输入）
func open(log_path: String) -> bool:
	path = log_path
	_pos = 0
	if path.is_empty() or not FileAccess.file_exists(path):
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	_pos = f.get_length()
	f.close()
	return true

## 日志此时是否可读（每次调用都重新检查，文件被删也能发现）
func is_readable() -> bool:
	return not path.is_empty() and FileAccess.file_exists(path)

## 读取自上次调用以来新增的**完整行**（不含空行）
func read_new_lines() -> PackedStringArray:
	var out := PackedStringArray()
	if not is_readable():
		return out
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return out
	var size := f.get_length()
	if size < _pos:
		# 被截断 / 轮转：从头开始，别把偏移量留在文件外
		_pos = 0
	if size == _pos:
		f.close()
		return out
	f.seek(_pos)
	var chunk := f.get_buffer(size - _pos)
	f.close()
	if chunk.is_empty():
		return out
	var text := chunk.get_string_from_utf8()
	var last_nl := text.rfind("\n")
	if last_nl < 0:
		# 只有半行：一个字节都不消费，等它写完整
		return out
	var consumed := text.substr(0, last_nl + 1)
	_pos += consumed.to_utf8_buffer().size()
	var body := text.substr(0, last_nl)
	for line in body.split("\n"):
		if not line.strip_edges().is_empty():
			out.append(line)
	return out

## 从一批日志行里筛出引擎运行时错误
func filter_engine_errors(lines: PackedStringArray) -> PackedStringArray:
	var out := PackedStringArray()
	for line in lines:
		if is_engine_error(line):
			out.append(line)
	return out

## 读一批新行并直接返回其中的引擎错误
func read_new_errors() -> PackedStringArray:
	return filter_engine_errors(read_new_lines())

## 判断日志行是否为引擎运行时错误
## 规则：行首前缀。旧实现用 "error:" in lower，会把
## "[TestDriver] Failed to listen on port 9876: error 5" 这类普通输出误判成引擎错误。
const ERROR_PREFIXES := [
	"ERROR:",
	"SCRIPT ERROR:",
	"USER ERROR:",
	"USER SCRIPT ERROR:",
	"SHADER ERROR:",
	"Invalid",
	"Attempt to",
	"Cannot convert",
	"Cannot call",
	"Trying to",
	"Parser Error",
]

static func is_engine_error(line: String) -> bool:
	var s := line.strip_edges()
	if s.is_empty():
		return false
	for p in ERROR_PREFIXES:
		if s.begins_with(p):
			return true
	return false
