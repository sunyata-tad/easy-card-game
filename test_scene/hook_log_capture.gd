## 钩子调用面板取证截图（只用于人工看画面；test_scene/ 不进 git）。
## ============================================================================
## 运行（非 headless，要真渲染）：
##   <godot> --fixed-fps 60 --log-file <临时日志> --path <项目根> res://test_scene/hook_log_capture.tscn
## 产出：$HOOKLOG_SHOT_DIR/01-clash.png / 02-damage.png（默认 %TEMP%/card-hook-log）
##
## 走真实 battle_controller._resolve_clash_pair()：来源、钩子记录、面板、伤害都是真的；
## 只在"面板完全显示且已有内容"时截一张，所以截图时间点由面板自己决定。
extends Control

const BATTLE_SCENE_PATH := "res://scenes/BattleScene.tscn"
const BuffDataScript := preload("res://scripts/effects/buff_data.gd")

var _bc = null
var _player = null
var _enemy = null

func _ready() -> void:
	await _assemble()
	await _capture()
	get_tree().quit()

func _assemble() -> void:
	var packed = load(BATTLE_SCENE_PATH)
	if packed == null:
		push_error("[hooklog] 加载 BattleScene 失败")
		return
	var scene = packed.instantiate()
	add_child(scene)
	scene.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var deck: Array = GameData.card_database.create_deck([{"card_id": "斩击", "count": 2}])
	var goblin_data = GameData.enemy_database.get_enemy("哥布林")
	_bc = BattleController.new()
	_bc.setup_battle(scene, deck, [goblin_data])
	scene.battle_controller = _bc
	if _bc.ui_controller and scene.screen_shake:
		_bc.ui_controller.screen_shake = scene.screen_shake
	_player = _bc.player_manager
	var enemies: Array = _bc.enemy_system.get_all_enemies()
	if enemies.is_empty():
		push_error("[hooklog] 没有敌人")
		return
	_enemy = enemies[0]
	_bc.start_battle()
	for i in 8:
		await get_tree().process_frame

func _capture() -> void:
	if _bc == null or _enemy == null:
		return
	# 攻击侧（玩家/赢方）：力量 +5、薄葬；被动「护甲 +1」在护甲步触发
	_player.buff_manager.apply_buff(BuffDataScript.new({
		"id": "strength", "name": "力量", "stacks": 5, "duration": -1}))
	_player.buff_manager.apply_buff(BuffDataScript.new({
		"id": "thin_burial", "name": "薄葬",
		"description": "攻击不会杀死敌人，改为保留1点血量", "duration": 1}))
	# 受击侧（敌人/输方）：虚弱、易伤、残像；被动「终末轮回」在受伤时触发
	_enemy.buff_manager.apply_buff(BuffDataScript.new({
		"id": "weak", "name": "虚弱", "duration": 2}))
	_enemy.buff_manager.apply_buff(BuffDataScript.new({
		"id": "vulnerable", "name": "易伤", "duration": 2}))
	_enemy.buff_manager.apply_buff(BuffDataScript.new({
		"id": "after_image", "name": "残像", "duration": 2}))
	if GameData.passive_database:
		var guard = GameData.passive_database.get_passive("guard_plus")
		if guard:
			_player.buff_manager.apply_buff(guard)
		var terminal = GameData.passive_database.get_passive("terminal_cycle")
		if terminal:
			# 敌人没有流程链注入；先补上，避免流程钩子注册时告警（本场景不会抽牌/胜利）
			_enemy.buff_manager.battle_controller = _bc
			_enemy.buff_manager.flow_hook_chain = _bc.hook_chain
			_enemy.buff_manager.apply_buff(terminal)

	var card_player = GameData.card_database.get_card("攻守兼备")  # 10 伤害 + 10 护甲
	var card_enemy = GameData.card_database.get_card("重斩")      # 14 伤害
	if card_player == null or card_enemy == null:
		push_error("[hooklog] 卡牌缺失：攻守兼备 / 重斩")
		return
	var play_a: Dictionary = {
		"card": card_player, "source": _player, "target": _enemy,
		"slot_index": 0, "enemy_index": -1, "speed": 3, "is_player": true, "target_dice": null}
	var play_b: Dictionary = {
		"card": card_enemy, "source": _enemy, "target": _player,
		"slot_index": 0, "enemy_index": 0, "speed": 5, "is_player": false, "target_dice": null}
	# 不 await：让真实结算协程跑，主循环按面板状态截图
	_bc._resolve_clash_pair(play_a, play_b)
	var card_single = GameData.card_database.get_card("斩击")
	var play_single: Dictionary = {
		"card": card_single, "source": _player, "target": _enemy,
		"slot_index": 0, "enemy_index": -1, "speed": 3, "is_player": true, "target_dice": null}

	var clash_shot := false
	var single_started := false
	var single_shot := false
	for i in 2400:
		await get_tree().process_frame
		if not clash_shot:
			var cp = _find_named(self, "ClashHookLog")
			# 真实对拼内容在段1 结束才填入；左右两侧都有行 = 不是占位行
			if cp and cp.visible and cp.modulate.a > 0.99 and _both_sides(cp):
				var cl = cp.get_child(0)
				var cr = cp.get_child(1)
				print("[hooklog] clash panel L x=%.1f w=%.1f R x=%.1f w=%.1f" % [
					cl.position.x, cl.size.x, cr.position.x, cr.size.x])
				await _save("01-clash.png")
				clash_shot = true
		elif not single_started:
			# 等对拼收尾播完，再跑一次单张结算（普通攻击）
			await get_tree().create_timer(1.2).timeout
			_bc._resolve_single_play(play_single)
			single_started = true
			# 等卡牌飞到中央（0.3 飞入 + 停留），此时面板已并行淡入、还是占位行
			await get_tree().create_timer(0.55).timeout
		elif not single_shot:
			var sp = _find_named(self, "SingleHookLog")
			# 单张占位 = 左右各 1 行（共 2 行）；卡还在场时截
			if sp and sp.visible and sp.modulate.a > 0.99 and sp.row_count() == 2:
				var sl = sp.get_child(0)
				var sr = sp.get_child(1)
				print("[hooklog] single panel L x=%.1f w=%.1f R x=%.1f w=%.1f" % [
					sl.position.x, sl.size.x, sr.position.x, sr.size.x])
				await _save("02-single.png")
				single_shot = true
		else:
			# 卡和面板都消失后截一帧，证明确实"同灭"
			if _find_named(self, "SingleHookLog") == null:
				await _save("03-gone.png")
				break
	# 等收尾动画播完再退出
	await get_tree().create_timer(1.2).timeout

func _both_sides(p: Node) -> bool:
	if p.get_child_count() < 2:
		return false
	var left = p.get_child(0)
	var right = p.get_child(1)
	return left.row_count() > 0 and right.row_count() > 0

func _find_named(node: Node, wanted: String) -> Node:
	if node.name == wanted:
		return node
	for child in node.get_children():
		var found = _find_named(child, wanted)
		if found != null:
			return found
	return null

func _save(file_name: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	var dir := OS.get_environment("HOOKLOG_SHOT_DIR")
	if dir.is_empty():
		dir = OS.get_environment("TEMP").path_join("card-hook-log")
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir.path_join(file_name)
	var err: int = img.save_png(path)
	print("[hooklog] save %s err=%d" % [path, err])
