## 可重复运行时验收门禁（Gate）—— 进程内跑一场真战斗并断言
## ============================================================================
## 入口：pwsh -File .\scripts\test\run_gate.ps1
## 裸命令：
##   <godot> --headless --fixed-fps 60 --quit-after 3600 --path <项目根> \
##           res://scripts/test/gate_battle.tscn -- --harness --seed=20261124 --case=all
##
## 为什么是"进程内断言"而不是走 socket 的 TestDriver：
##   需要在回合中途断言（手牌数/能量/敌方剩余血量），socket 往返有竞态与超时，
##   而且 JSON 化会丢类型。TestDriver 的 socket 保留给人工复现。
##
## 输出契约（AC1/AC3/AC4）：
##   [gate] ...            过程行（start / turn / SUMMARY）
##   [case] PASS|FAIL ...  每条用例一行，失败行固定含 用例/期望/实际
##   [gate] SUMMARY pass=N fail=N result=PASS|FAIL|ERROR seed=N   ← 真值只认这一行
## 退出码（设计卡 §3，进程码只做诊断）：
##   0 全 PASS ｜ 10 有 FAIL ｜ 20 harness 自错（组装/数据/驱动失败）
##   30/40 由 run_gate.ps1 判定（没拿到 SUMMARY / 环境错）
##
## 不用 class_name（依赖 .godot 类缓存），全部 preload。
extends Control

const BATTLE_SCENE_PATH := "res://scenes/BattleScene.tscn"
const GOLDEN_PATH := "res://scripts/test/golden/battle_baseline.json"
const HarnessAssert := preload("res://scripts/test/harness_assert.gd")
const LogTail := preload("res://scripts/test/log_tail.gd")

const DEFAULT_SEED := 20261124
## 硬上限（设计卡 §4）：本例期望 2 回合结束，超限即 FAIL"未在 N 回合内结束"
const MAX_TURNS := 10
## 等相位的帧数上限（--fixed-fps 60 下 900 帧 = 15 秒模拟时间，够跑完所有动画）
const PHASE_WAIT_FRAMES := 900

const EXIT_PASS := 0
const EXIT_FAIL := 10
const EXIT_HARNESS_ERROR := 20

const GATE_PREFIX := "[gate]"

var _assert = HarnessAssert.new()
var _log = LogTail.new()

var _seed: int = DEFAULT_SEED
var _case: String = "all"
var _golden_mode: String = "compare"
var _explicit_log_path: String = ""

var _bc: BattleController = null
var _battle_scene: Control = null
var _goblin = null

var _phase_log: Array = []          ## 状态机进入过哪些状态（按时间序）
var _turn_rows: Array = []          ## 每回合的关键结果（AC2/AC3/黄金基线对象）
var _player_turns: int = 0          ## 门禁自己数玩家回合（turn_manager.turn_count 在本流程不自增）
var _ended_count: int = 0           ## battle_ended 信号次数（必须恰好 1）
var _ended_victory: bool = false
var _player_damage_taken: int = 0   ## 敌方实际打到玩家身上的伤害合计
var _harness_aborted: bool = false  ## harness 自错（组装/数据驱动失败），对应退出码 20

func _ready() -> void:
	_parse_args()
	var log_path := _resolve_log_path()
	var log_ok := _log.open(log_path)
	_gate("start seed=%d godot=%s case=%s golden=%s" % [
		_seed, str(Engine.get_version_info().get("string", "?")), _case, _golden_mode])
	_gate("engine-log readable=%s" % str(log_ok))
	if not log_ok:
		# 没有日志 = 错误检测器没有输入。不能当"0 错误"（AGENTS.md 验证纪律）
		_harness_abort("错误检测器没有输入：读不到引擎日志 %s" % log_path)
		_finish()
		return
	# 固定玩法随机种子：必须在建战斗之前（洗牌/掷骰都从这条流取数）
	BattleRules.seed_rng(_seed)
	if _case == "error_probe":
		await _run_error_probe()
	else:
		await _run_battle_baseline()
	_finish()

# ============================================================================
# 参数与日志路径
# ============================================================================

func _parse_args() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="):
			_seed = int(arg.substr("--seed=".length()))
		elif arg.begins_with("--case="):
			_case = arg.substr("--case=".length())
		elif arg.begins_with("--golden="):
			_golden_mode = arg.substr("--golden=".length())
		elif arg.begins_with("--log-path="):
			_explicit_log_path = arg.substr("--log-path=".length())
	if _explicit_log_path.is_empty():
		_explicit_log_path = OS.get_environment("HARNESS_LOG_PATH")

## 日志路径：显式参数 → 项目设置 log_path → user://logs 里最新的 .log
## （run_gate.ps1 会用 --log-file 把引擎日志写到可读位置，并把同一路径传进来）
func _resolve_log_path() -> String:
	return _log.resolve_path(_explicit_log_path)

# ============================================================================
# 用例：battle_baseline（设计卡 §9）
# ============================================================================

func _run_battle_baseline() -> void:
	if not _assemble_battle():
		return
	# 驱动到战斗结束或回合上限
	while _bc.state_machine.is_battle_active() and _player_turns < MAX_TURNS:
		var reached_prepare := await _wait_until(
			func(): return _bc.state_machine.is_turn_prepare() or not _bc.state_machine.is_battle_active(),
			PHASE_WAIT_FRAMES)
		if not reached_prepare:
			_assert.ok("回合%d 进入 TURN_PREPARE" % (_player_turns + 1), false,
				"TURN_PREPARE", _state_name())
			_harness_abort("等待 TURN_PREPARE 超时（%d 帧）" % PHASE_WAIT_FRAMES)
			return
		if not _bc.state_machine.is_battle_active():
			break
		_player_turns += 1
		var row: Dictionary = await _play_one_turn()
		if row.is_empty():
			_harness_abort("回合%d 驱动失败（见上面的 [case] FAIL）" % _player_turns)
			return
		_turn_rows.append(row)
		_gate("turn=%d player_hp=%d player_energy=%d goblin_hp=%d plays=%s enemy_plays=%s" % [
			_player_turns, row["player_hp"], row["player_energy"], row["goblin_hp"],
			row["plays"], row["enemy_plays"]])
	await _assert_battle_result()
	await _assert_no_engine_errors()
	_check_golden()

## 组装：等价 battle.gd::_initialize_battle（去掉导航/存档/切场景）
## 真实 BattleScene.tscn 作 root —— 因为 battle_controller.setup_battle 内部
## 硬编码 UIController.new(root)，真 UI 树是唯一不碰 WIP 文件的真实路径。
func _assemble_battle() -> bool:
	var packed := load(BATTLE_SCENE_PATH)
	if packed == null:
		_harness_abort("加载 %s 失败" % BATTLE_SCENE_PATH)
		return false
	_battle_scene = packed.instantiate()
	if _battle_scene == null:
		_harness_abort("实例化 %s 失败" % BATTLE_SCENE_PATH)
		return false
	add_child(_battle_scene)
	_battle_scene.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	if GameData == null or GameData.card_database == null or GameData.enemy_database == null:
		_harness_abort("GameData 未就绪（autoload 没加载？）")
		return false
	var deck: Array = GameData.card_database.create_deck([{"card_id": "斩击", "count": 6}])
	if deck.size() != 6:
		_harness_abort("牌组构造失败：期望 6 张斩击，实际 %d 张" % deck.size())
		return false
	var goblin_data = GameData.enemy_database.get_enemy("哥布林")
	if goblin_data == null:
		_harness_abort("敌人数据缺失：哥布林")
		return false

	_bc = BattleController.new()
	_bc.battle_ended.connect(_on_battle_ended)
	_bc.player_manager.player_damaged.connect(_on_player_damaged)
	_bc.setup_battle(_battle_scene, deck, [goblin_data])
	# 与 battle.gd:100-101 对齐：真实路径要给 UI 注入屏幕震动器
	_battle_scene.battle_controller = _bc
	if _bc.ui_controller != null and _battle_scene.screen_shake != null:
		_bc.ui_controller.screen_shake = _battle_scene.screen_shake
	var enemies: Array = _bc.enemy_system.get_all_enemies()
	if enemies.is_empty():
		_harness_abort("敌人没有加入战斗")
		return false
	_goblin = enemies[0]
	_bc.start_battle()
	_note_phase()
	return true

## 打一个玩家回合（纯 API，不点 UI）
func _play_one_turn() -> Dictionary:
	var hand_before: int = _bc.card_system.get_hand().size()
	var draw_before: int = _bc.card_system.get_draw_pile_count()
	var hp_before: int = int(_goblin.current_hp)
	var player_hp_before: int = int(_bc.player_manager.current_hp)

	if _player_turns == 1:
		# 2026-12-03 起手规则改为战斗开始各抽 5 + 每回合抽 1，敌人 AI 选牌随之变化，期望值同步更新
		# 首回合手牌 = initial_draw_count 5 + 本回合 turn_draw_count 1 = 6；6 张牌组全在手上，抽牌堆 0
		_assert.eq("首回合手牌数", 6, hand_before)
		_assert.eq("首回合抽牌堆", 0, draw_before)
		_assert.eq("首回合玩家血量", 50, player_hp_before)

	# 1) 回合准备（投骰+揭示速度）→ 2) 敌人选牌 → 3) 玩家选牌
	_bc.on_turn_prepare_clicked()
	_note_phase()
	var reached_select := await _wait_until(
		func(): return _bc.state_machine.is_player_select() or not _bc.state_machine.is_battle_active(),
		PHASE_WAIT_FRAMES)
	if not reached_select or not _bc.state_machine.is_player_select():
		_assert.ok("回合%d 进入 PLAYER_SELECT" % _player_turns, false, "PLAYER_SELECT", _state_name())
		return {}
	if _player_turns == 1:
		# 设计卡 §9.2：相位顺序 TURN_PREPARE → ENEMY_SELECT → PLAYER_SELECT 依次到达
		# （在这里断言而不是在回合开头：开头时后面两个相位还没发生）
		_assert.eq("首回合相位顺序", ["TURN_PREPARE", "ENEMY_SELECT", "PLAYER_SELECT"],
			_phase_log.slice(0, 3))
	var enemy_plays := _collect_pending_enemy_plays()
	# 4) 组牌并确认（显式传数组绕开 ui_controller.get_loaded_plays 的 UI 依赖）
	var plays: Array = _build_player_plays()
	await _bc.confirm_player_plays(plays)

	var player_hp: int = int(_bc.player_manager.current_hp)
	var enemy_hp: int = int(_goblin.current_hp)
	var damage_dealt: int = hp_before - enemy_hp
	if _player_turns == 1:
		# 设计卡 §9.3：2 张斩击（各 5 伤害）
		_assert.eq("首回合出牌数", 2, plays.size())
		# 2026-12-03 起手规则改为战斗开始各抽 5 + 每回合抽 1，敌人 AI 选牌随之变化，期望值同步更新
		# 2026-12-03 拼点重写 §5.3：单张按自己速度排（防御牌不再强制抢先），两张斩击先于「攻守兼备」落地
		_assert.eq("首回合对敌伤害", 10, damage_dealt)
		# 2026-12-03 起手规则改为战斗开始各抽 5 + 每回合抽 1，敌人 AI 选牌随之变化，期望值同步更新
		_assert.eq("首回合结束敌方血量", 2, enemy_hp)
		_assert.eq("首回合玩家能量", 5, int(_bc.player_manager.energy))
	else:
		_assert.ok("回合%d 至少打出 1 张伤害牌" % _player_turns, plays.size() >= 1,
			">=1", str(plays.size()))
		_assert.ok("回合%d 对敌伤害为正" % _player_turns, damage_dealt > 0,
			">0", str(damage_dealt))
	return {
		"turn": _player_turns,
		"player_hp": player_hp,
		"player_energy": int(_bc.player_manager.energy),
		"goblin_hp": enemy_hp,
		"plays": _join_card_names(plays),
		"enemy_plays": _join_card_names_from_names(enemy_plays),
	}

## 战斗结束后的结果断言（设计卡 §9.4/§9.5）
func _assert_battle_result() -> void:
	_assert.ok("战斗在 %d 回合内结束" % MAX_TURNS, _player_turns < MAX_TURNS,
		"<%d 回合" % MAX_TURNS, "%d 回合" % _player_turns)
	_assert.ok("敌方已死亡", bool(_goblin.is_dead), "is_dead=true", "is_dead=%s" % str(_goblin.is_dead))
	_assert.eq("最终战斗状态", "VICTORY", _state_name())
	_assert.eq("battle_ended 信号次数", 1, _ended_count)
	_assert.ok("battle_ended 为胜利", _ended_victory, "victory=true",
		"victory=%s" % str(_ended_victory))
	# 2026-12-03 起手规则改为战斗开始各抽 5 + 每回合抽 1，敌人 AI 选牌随之变化，期望值同步更新
	# 2026-12-03 拼点重写 §5.3：防御单张不再强制抢先 → 首回合打满 10 伤害，2 回合结束
	_assert.eq("总回合数", 2, _player_turns)
	# 玩家 HP：≤ 上限，且等于"上限 - 敌方实际造成伤害"（不多扣也不少扣）
	var player_hp: int = int(_bc.player_manager.current_hp)
	var player_max_hp: int = int(_bc.player_manager.max_hp)
	_assert.ok("玩家 HP 不超过上限", player_hp <= player_max_hp,
		"<=%d" % player_max_hp, str(player_hp))
	_assert.eq("玩家 HP 与承受伤害一致", player_max_hp - _player_damage_taken, player_hp)

## 引擎错误数为 0（附带收益：证明错误检测器有输入且在读）
func _assert_no_engine_errors() -> void:
	# 让引擎把缓冲写进日志
	for i in 3:
		await get_tree().process_frame
	# 路径不进 stdout：两次运行要能逐字 diff（设计卡 §3）
	_assert.ok("引擎日志可读（检测器有输入）", _log.is_readable(), "日志文件存在",
		"可读" if _log.is_readable() else "读不到")
	var lines := _log.read_new_lines()
	var errors := _log.filter_engine_errors(lines)
	_assert.eq("本次运行引擎错误数", 0, errors.size())
	if errors.size() > 0:
		for err in errors:
			_gate("engine-error: %s" % err)

# ============================================================================
# 用例：error_probe（AC7 —— 证明 get_errors 的检测器真的能捕获引擎错误）
# ============================================================================

func _run_error_probe() -> void:
	_assert.ok("引擎日志可读（检测器有输入）", _log.is_readable(), "日志文件存在",
		"可读" if _log.is_readable() else "读不到")
	if not _log.is_readable():
		_harness_abort("检测器坏了：读不到引擎日志")
		return
	for i in 3:
		await get_tree().process_frame
	var before := _log.read_new_errors()
	_assert.eq("注入前引擎错误数", 0, before.size())

	# 注入 1：push_error → USER ERROR 行
	push_error("[HARNESS_PROBE] injected by push_error")
	await get_tree().process_frame
	# 注入 2：真引擎运行期错误（Invalid operands）——放在独立函数里，
	# 让 GDScript 的运行期错误只中断那一层，不打断本用例
	_inject_runtime_error()
	for i in 4:
		await get_tree().process_frame

	var captured := _log.read_new_errors()
	var has_probe := false
	for line in captured:
		if "HARNESS_PROBE" in line:
			has_probe = true
	_assert.ge("注入后捕获到引擎错误", 2, captured.size())
	_assert.ok("捕获到 push_error 注入行", has_probe, "含 HARNESS_PROBE",
		"%d 条：%s" % [captured.size(), " | ".join(captured)])
	if captured.size() == 0:
		# 这是"检测器坏了"，不是"没有错误"（AGENTS.md 测试验证强制规则）
		_harness_abort("检测器坏了：注入后仍读不到任何引擎错误")
		return
	for line in captured:
		_gate("captured: %s" % line)

## 故意制造一条真引擎运行期错误（对 null 实例调用方法 → Invalid call / Attempt to call）
## 放在独立函数里：GDScript 的运行期错误只中断这一层，回调方继续执行。
func _inject_runtime_error() -> void:
	var probe = null
	probe.call("harness_probe_method")  # 运行期：Attempt to call ... on a null instance
	_gate("inject-runtime-error returned")

# ============================================================================
# 黄金基线（设计卡 §9：不变量现在就有意义，精确值走 golden）
# ============================================================================

func _check_golden() -> void:
	var actual_rows: Array = []
	for row in _turn_rows:
		actual_rows.append("%d:%s" % [int(row["turn"]), _row_signature(row)])
	# 无论哪种模式都把本次的关键值打出来：证据里能直接看到"这次跑出了什么"
	_gate("golden %s" % JSON.stringify({"seed": _seed, "turns": actual_rows}))
	if _golden_mode == "off":
		return
	if _golden_mode == "write":
		var payload := {"seed": _seed, "turns": actual_rows}
		var f := FileAccess.open(GOLDEN_PATH, FileAccess.WRITE)
		if f == null:
			_assert.ok("黄金基线写入", false, "可写 %s" % GOLDEN_PATH, "打开文件失败")
			return
		f.store_string(JSON.stringify(payload, "\t") + "\n")
		f.close()
		_gate("golden-write %s %s" % [GOLDEN_PATH, JSON.stringify(payload)])
		_assert.ok("黄金基线写入", FileAccess.file_exists(GOLDEN_PATH), "文件存在", GOLDEN_PATH)
		return
	# compare
	if not FileAccess.file_exists(GOLDEN_PATH):
		# 基线缺失 ≠ 通过：显式 FAIL 并说明怎么生成
		_assert.ok("黄金基线存在", false, GOLDEN_PATH, "缺失（先跑 --golden=write 生成）")
		return
	var text := FileAccess.get_file_as_string(GOLDEN_PATH)
	var parsed = JSON.parse_string(text)
	if parsed == null or typeof(parsed) != TYPE_DICTIONARY:
		_assert.ok("黄金基线可解析", false, "JSON 对象", "解析失败")
		return
	var expected: Array = []
	for item in parsed.get("turns", []):
		expected.append(str(item))
	if expected == actual_rows:
		_assert.eq("黄金基线(逐回合关键值)", expected, actual_rows)
		return
	_assert.ok("黄金基线(逐回合关键值)", false, "与 %s 一致" % GOLDEN_PATH,
		"不一致（%d vs %d 回合）" % [expected.size(), actual_rows.size()])
	for i in maxi(expected.size(), actual_rows.size()):
		var e: String = expected[i] if i < expected.size() else "<无>"
		var a: String = actual_rows[i] if i < actual_rows.size() else "<无>"
		if e != a:
			_gate("golden-diff turn=%d expected=%s actual=%s" % [i + 1, e, a])

## 黄金基线里存的单回合签名（去掉 turn 前缀）：血量/能量/敌方血量/双方出牌顺序
func _row_signature(row: Dictionary) -> String:
	return "player_hp=%d player_energy=%d goblin_hp=%d plays=%s enemy_plays=%s" % [
		row["player_hp"], row["player_energy"], row["goblin_hp"], row["plays"], row["enemy_plays"]]

# ============================================================================
# 驱动辅助
# ============================================================================

## 等条件成立，最多等 max_frames 帧（不用"睡一会儿"：--fixed-fps 下按帧推进）
## 每帧顺手记一次相位：状态机存在同步级联（进状态即进下一状态），只能轮询观测
func _wait_until(predicate: Callable, max_frames: int) -> bool:
	for i in max_frames:
		_note_phase()
		if predicate.call():
			return true
		await get_tree().process_frame
	_note_phase()
	return predicate.call()

## 记录一次"当前相位"（值变化才记，保持序列紧凑）
## 为什么不用 state_enter 信号：实测其入参在同步级联时会被后一次 emit 覆盖
## （DRAW_PHASE / TURN_END 都被读成 TURN_PREPARE），不能作为断言依据。
func _note_phase() -> void:
	if _bc == null or _bc.state_machine == null:
		return
	var current := _state_name()
	if _phase_log.is_empty() or str(_phase_log[_phase_log.size() - 1]) != current:
		_phase_log.append(current)

## 组牌：手牌中「能量够 + 有伤害效果」的牌，按手牌顺序取满槽位
## 纯 API 驱动（设计卡 §4.3），不点 UI、不装载骰子
func _build_player_plays() -> Array:
	var plays: Array = []
	var target = _first_alive_enemy()
	if target == null:
		return plays
	var hand: Array = _bc.card_system.get_hand()
	var energy: int = int(_bc.player_manager.energy)
	var slots: int = int(_bc.player_manager.slots)
	var slot_index := 0
	for card in hand:
		if slot_index >= slots:
			break
		if card == null:
			continue
		if int(card.cost) > energy:
			continue
		if _card_damage_value(card) <= 0:
			continue
		plays.append({
			"card": card,
			"target": target,
			"slot_index": slot_index,
			"target_dice": null,
		})
		energy -= int(card.cost)
		slot_index += 1
	return plays

func _first_alive_enemy():
	for enemy in _bc.enemy_system.get_all_enemies():
		if not enemy.is_dead:
			return enemy
	return null

## 取卡牌第一个 damage 效果的数值（用于筛"能造成伤害的牌"）
func _card_damage_value(card) -> int:
	if card == null:
		return 0
	for effect in card.effects:
		if effect is Dictionary and str(effect.get("effect_type", "")) == "damage":
			return int(effect.get("value", 0))
	return 0

## 敌人本回合准备出的牌（只读：ENEMY_SELECT 阶段写进 _pending_plays 的敌方项）
## 读私有字段是为了在输出里给出"双方出牌顺序"（AC2/AC3 的 diff 对象），不写它。
func _collect_pending_enemy_plays() -> PackedStringArray:
	var names := PackedStringArray()
	var pending = _bc.get("_pending_plays")
	if pending is Array:
		for play in pending:
			if play is Dictionary and not bool(play.get("is_player", true)):
				var card = play.get("card")
				if card != null:
					names.append(str(card.name))
	return names

func _join_card_names(plays: Array) -> String:
	var names := PackedStringArray()
	for play in plays:
		var card = play.get("card")
		if card != null:
			names.append(str(card.name))
	return ",".join(names)

func _join_card_names_from_names(names: PackedStringArray) -> String:
	return ",".join(names)

func _state_name() -> String:
	return _bc.state_machine.get_state_name(_bc.state_machine.current_state)

# ============================================================================
# 信号回调（只记录，不断言；断言在用例里集中做）
# ============================================================================

func _on_battle_ended(victory: bool) -> void:
	_ended_count += 1
	_ended_victory = victory

func _on_player_damaged(amount: int) -> void:
	_player_damage_taken += amount

# ============================================================================
# 输出与收尾
# ============================================================================

func _gate(message: String) -> void:
	print("%s %s" % [GATE_PREFIX, message])

func _harness_abort(reason: String) -> void:
	_harness_aborted = true
	_gate("HARNESS-ERROR %s" % reason)

func _finish() -> void:
	var result := "PASS"
	if _harness_aborted:
		result = "ERROR"
	elif _assert.fail_count() > 0:
		result = "FAIL"
	print("%s SUMMARY pass=%d fail=%d result=%s seed=%d" % [
		GATE_PREFIX, _assert.pass_count(), _assert.fail_count(), result, _seed])
	if result == "PASS":
		get_tree().quit(EXIT_PASS)
	elif result == "ERROR":
		get_tree().quit(EXIT_HARNESS_ERROR)
	else:
		get_tree().quit(EXIT_FAIL)
