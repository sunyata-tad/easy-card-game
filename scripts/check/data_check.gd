## 数据校验入口（命令行 / CI）：headless 跑一次 DataValidator，有 error 就 exit 1。
## 用法： powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check\check_data.ps1
## 说明：GameData._ready() 也会跑一次校验（游戏内只报不改）；这里是给 CI 用的独立入口。
extends Node

const DataValidatorScript := preload("res://scripts/systems/data_validator.gd")

func _ready() -> void:
	var report: Dictionary = DataValidatorScript.new().validate_all()
	var errs: Array = report.get("errors", [])
	var warns: Array = report.get("warnings", [])
	for w in warns:
		print("[data] WARN  %s" % str(w))
	for e in errs:
		print("[data] ERROR %s" % str(e))
	print("[data] SUMMARY errors=%d warnings=%d" % [errs.size(), warns.size()])
	get_tree().quit(0 if errs.is_empty() else 1)
