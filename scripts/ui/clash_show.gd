## 对拼演出（三段）：段1 拼点 → 段2 判定 → 段3 伤害落地。
## ============================================================================
## 纯视觉：不改结算顺序、不改目标、不改数值（结算仍由
## battle_controller._resolve_clash_pair() 驱动，段与段之间 await）。
##
## 为什么单独成文件：ui_controller.gd 已 >500 行（doc/coding-principles.md 刹车 1）。
##
## 用法（battle_controller._resolve_clash_pair）：
##   var entries = SettlePreview.preview_clash(...)  # 先算后播：只算不应用，面板内容先定
##   var fx = ui.begin_clash_resolve_animation(..., entries)  # 建卡牌节点/钩子面板（内容已就位）
##   await fx.fly_in()                               # 段1：两卡按原始尺寸并排飞入
##   ...拼点结算（clash.main / 护甲 / 伤害 / 相减）...（真实结算，位置不变）
##   await fx.play_judge(winner)                     # 段2：判定（面板内容不改）
##   ...差值落地（伤害数字/震屏走原有命中演出）...
##   await fx.finish()                               # 段3 收尾（段3 没有面板，见下）
##
## 面板没有占位行：内容由调用方预演好后传进来（**只含修正**，卡自身效果不显示），
## 第一帧就是完整内容；一条修正都没有就不建面板。
## 段3 不弹面板：受击侧的修正如易伤/残像要真扣血才知道，预演不出来（见 settle_preview.gd）。
## 来源只由钩子面板显示（doc/ui-design-concerns.md C-24 / C-25）：玩家来源在左、敌方来源在右；
## 旧的散来源框、卡上"攻击 N"框、卡下"A vs B → 差 D"框已全部删除。
##
## 时长（正常速度）：段1 ≈0.24s + 段2 0.62s + 段3 ≈0.92s（含伤害面板 0.65s 阅读停留）≈ 1.78s。
## headless 直接跳过（门禁不等待）；--harness 非 headless 时 0.5 倍。
extends RefCounted

const HookLogPanelScript := preload("res://scripts/ui/hook_log_panel.gd")

## 卡牌显示缩放：口径在 hand_layout_presets.gd（2026-12-06 从 1.0 放大到 1.5 = 195×255）
const CARD_SCALE := HandLayoutPresets.RESOLVE_CLASH_SCALE
## 两卡之间的空隙（屏幕 px）
const GAP := 24.0

## 段1：飞入 / 卡牌淡入
const T_FLY_IN := 0.22
const T_CARD_IN := 0.16
## 段2：赢方压过去 / 撞击反馈 / 回原位 / 淡出（淡出与回位并行，0.30 决定本段长度）
const T_PRESS := 0.20
const T_IMPACT := 0.12
const T_RETURN := 0.20
const T_FADE_OUT := 0.30
## 段3：收尾淡出（与卡一起消失，不额外停留）
const T_FINISH_FADE := 0.15
## 钩子日志面板：对拼阶段淡入 / 伤害落地阶段淡入
const T_PANEL_IN := 0.15
const T_DAMAGE_PANEL_IN := 0.12

## 赢方压到输方卡"前面"时的重叠比例（占输方卡宽）
const PRESS_OVERLAP := 0.45
## --harness（非 headless）下的时长倍率
const HARNESS_SPEED := 0.5

var _ui                       ## UIController：只借用卡片节点
var _root: Control
var _skip: bool = true        ## headless：整段跳过
var _speed: float = 1.0
var _visual_ok: bool = false  ## 两个卡牌节点都拿到才演；缺一个就整段不演（结算照常）

var _node_a: Control = null   ## 左：玩家卡
var _node_b: Control = null   ## 右：敌方卡
var _info_a: Dictionary = {}
var _info_b: Dictionary = {}
var _target_a: Vector2 = Vector2.ZERO
var _target_b: Vector2 = Vector2.ZERO
var _size_a: Vector2 = Vector2.ZERO
var _size_b: Vector2 = Vector2.ZERO

var _clash_panel = null    ## 对拼阶段的钩子面板（左右两块：玩家左 / 敌方右；只显示修正，空则不建）
var _damage_panel = null   ## 伤害落地阶段的钩子面板（受击侧修正；空则不建）

func _init(ui) -> void:
	_ui = ui
	_root = ui.root_node
	# headless 下没有渲染，演了也看不见，还拖门禁；--harness 有窗口时只加速不跳过
	_skip = DisplayServer.get_name() == "headless"
	if not _skip and OS.get_cmdline_user_args().has("--harness"):
		_speed = HARNESS_SPEED

## 时长：按倍率缩放（headless 不调用）
func _dur(seconds: float) -> float:
	return seconds * _speed

func _hold(seconds: float) -> void:
	if _skip:
		return
	await _root.get_tree().create_timer(_dur(seconds)).timeout

## 段1 的布景：拿两张卡节点、按原始尺寸（1.0）摆成并排。
## 右侧给钩子面板留出空间（面板宽 + 右边距 + 一个 GAP）；放不下时整体左移，不压面板。
func setup(card_a, card_b, is_player_a: bool, is_player_b: bool, slot_a: int, slot_b: int, enemy_idx_a: int, enemy_idx_b: int, clash_entries: Array = []) -> void:
	# 玩家卡固定放左（传入顺序不符就交换卡/槽位）
	if not is_player_a and is_player_b:
		var tmp_card = card_a; card_a = card_b; card_b = tmp_card
		var tmp_slot = slot_a; slot_a = slot_b; slot_b = tmp_slot
		var tmp_ei = enemy_idx_a; enemy_idx_a = enemy_idx_b; enemy_idx_b = tmp_ei
	if _skip:
		return
	_info_a = _get_card_node(card_a, true, slot_a, enemy_idx_a)
	_info_b = _get_card_node(card_b, false, slot_b, enemy_idx_b)
	_node_a = _info_a.get("node")
	_node_b = _info_b.get("node")
	if _node_a == null or not is_instance_valid(_node_a) or _node_b == null or not is_instance_valid(_node_b):
		_free_temp_nodes()
		return
	_ensure_card_size(_node_a)
	_ensure_card_size(_node_b)
	_size_a = _node_a.size * CARD_SCALE
	_size_b = _node_b.size * CARD_SCALE
	var vp := _root.get_viewport_rect().size
	var total_w: float = _size_a.x + GAP + _size_b.x
	# 屏幕居中；左右两侧都要给钩子面板留空间（面板宽 + 边距 + 一个 GAP），放不下就取可用的中间
	var reserved: float = HookLogPanelScript.reserved_side_width()
	var min_center: float = reserved + GAP + total_w * 0.5
	var max_center: float = vp.x - reserved - GAP - total_w * 0.5
	var center_x: float = vp.x * 0.5
	if min_center > max_center:
		center_x = (min_center + max_center) * 0.5
	else:
		center_x = clampf(center_x, min_center, max_center)
	var left_x: float = center_x - total_w * 0.5
	_target_a = Vector2(left_x, vp.y * 0.5 - _size_a.y * 0.5)
	_target_b = Vector2(left_x + _size_a.x + GAP, vp.y * 0.5 - _size_b.y * 0.5)
	_prep_card(_node_a, _target_a)
	_prep_card(_node_b, _target_b)
	# 钩子日志面板（对拼阶段）：内容由调用方预演好后传进来，第一帧就是完整的一组行；
	# 没有内容就不建面板（不是建了再隐藏）。
	if not clash_entries.is_empty():
		_clash_panel = HookLogPanelScript.new(_ui)
		_clash_panel.name = "ClashHookLog"
		_root.add_child(_clash_panel)
		_clash_panel.set_card_bounds(Rect2(_target_a, _size_a), Rect2(_target_b, _size_b))
		_clash_panel.set_entries(clash_entries)
	_visual_ok = true

## 段1：两张卡按原始尺寸并排飞入；钩子面板同时淡入（先用占位行，判定时换真实内容）
func fly_in() -> void:
	if _skip or not _visual_ok:
		return
	_fade_in_clash_panel()
	var tw := _root.create_tween()
	tw.set_parallel(true)
	for pair in [[_node_a, _target_a], [_node_b, _target_b]]:
		if pair[0] == null or not is_instance_valid(pair[0]):
			continue
		tw.tween_property(pair[0], "global_position", pair[1], _dur(T_FLY_IN)) \
			.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
		tw.tween_property(pair[0], "scale", Vector2(CARD_SCALE, CARD_SCALE), _dur(T_FLY_IN)) \
			.set_ease(Tween.EASE_OUT)
		tw.tween_property(pair[0], "modulate:a", 1.0, _dur(T_CARD_IN))
	await tw.finished

## 段2（判定）+ 对拼阶段钩子面板。
## winner_side："player" / "enemy" / "tie"。
## 面板内容在 setup() 时就已按预演结果填好（先算后播），这里不再改内容。
func play_judge(winner_side: String) -> void:
	if _skip or not _visual_ok:
		return
	if winner_side == "tie":
		await _judge_tie()
	else:
		await _judge_win(winner_side == "player")

## 段3 前置：伤害落地阶段的面板（受击侧修正）—— 命中演出开始前先淡入。
## entries 由调用方预演好（settle_preview.preview_landing）；空数组 = 不建面板。
func prepare_damage_log(entries: Array = []) -> void:
	if _skip or not _visual_ok or entries.is_empty():
		return
	_damage_panel = HookLogPanelScript.new(_ui)
	_damage_panel.name = "DamageHookLog"
	_root.add_child(_damage_panel)
	_damage_panel.set_card_bounds(Rect2(_target_a, _size_a), Rect2(_target_b, _size_b))
	_damage_panel.set_entries(entries)
	_damage_panel.visible = true
	_damage_panel.modulate.a = 0.0
	var tw := _root.create_tween()
	tw.tween_property(_damage_panel, "modulate:a", 1.0, _dur(T_DAMAGE_PANEL_IN))
	await tw.finished

## 段3 收尾：不再额外停留；卡与面板一起淡出（同生同灭）→ 清节点
func finish() -> void:
	if _skip or not _visual_ok:
		return
	var tw := _root.create_tween()
	tw.set_parallel(true)
	for info in [_info_a, _info_b]:
		var n = info.get("node")
		if n and is_instance_valid(n):
			tw.tween_property(n, "modulate:a", 0.0, _dur(T_FINISH_FADE))
	if _damage_panel and is_instance_valid(_damage_panel):
		tw.tween_property(_damage_panel, "modulate:a", 0.0, _dur(T_FINISH_FADE))
	await tw.finished
	_cleanup()

# ============================================================================
# 段2 的两种判定
# ============================================================================

## 非平局：只有赢方动 —— 压到输方卡前面 → 撞一下 → 回原位；输方全程不动，原地淡出
func _judge_win(winner_is_left: bool) -> void:
	var winner: Control = _node_a if winner_is_left else _node_b
	var loser: Control = _node_b if winner_is_left else _node_a
	var loser_target: Vector2 = _target_b if winner_is_left else _target_a
	var loser_size: Vector2 = _size_b if winner_is_left else _size_a
	if winner == null or not is_instance_valid(winner) or loser == null or not is_instance_valid(loser):
		return
	# 钩子面板已在段1 随卡一起淡入，这里只做压/撞/淡出
	# 赢方压到输方卡"前面"：位移量 = 卡间隙 + 输方卡宽 × 重叠比例（方向随左右）
	var press_x: float = (GAP + loser_size.x * PRESS_OVERLAP) * (1.0 if winner_is_left else -1.0)
	winner.z_index = 505
	await _tween_offset(winner, Vector2(press_x, 0.0), T_PRESS, Tween.EASE_IN)
	# 撞击反馈：2 帧冲击环打在输方卡中心
	_spawn_impact_ring(loser_target + loser_size * 0.5)
	await _hold(T_IMPACT)
	# 赢方回原位；输方原地淡出（不回位）；钩子日志跟着输方一起收掉（对拼结束消失）
	var tw := _root.create_tween()
	tw.set_parallel(true)
	tw.tween_property(winner, "offset_transform_position", Vector2.ZERO, _dur(T_RETURN)) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(loser, "modulate:a", 0.0, _dur(T_FADE_OUT))
	if _clash_panel and is_instance_valid(_clash_panel):
		tw.tween_property(_clash_panel, "modulate:a", 0.0, _dur(T_FADE_OUT))
	await tw.finished

## 平局：两张卡一起往中间动 → 一起消失（都不回原位）
func _judge_tie() -> void:
	if _node_a == null or not is_instance_valid(_node_a) or _node_b == null or not is_instance_valid(_node_b):
		return
	var half: float = GAP * 0.5 + 2.0
	var tw := _root.create_tween()
	tw.set_parallel(true)
	tw.tween_property(_node_a, "offset_transform_position", Vector2(half, 0.0), _dur(T_PRESS)) \
		.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(_node_b, "offset_transform_position", Vector2(-half, 0.0), _dur(T_PRESS)) \
		.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	await tw.finished
	_spawn_impact_ring(Vector2(_target_a.x + _size_a.x + GAP * 0.5,
		_target_a.y + _size_a.y * 0.5))
	await _hold(T_IMPACT)
	var fade := _root.create_tween()
	fade.set_parallel(true)
	fade.tween_property(_node_a, "modulate:a", 0.0, _dur(T_FADE_OUT))
	fade.tween_property(_node_b, "modulate:a", 0.0, _dur(T_FADE_OUT))
	if _clash_panel and is_instance_valid(_clash_panel):
		fade.tween_property(_clash_panel, "modulate:a", 0.0, _dur(T_FADE_OUT))
	await fade.finished

## 对拼阶段钩子日志淡入：不 await（与卡牌移动并行）；没有记录就不显示
func _fade_in_clash_panel() -> void:
	if _clash_panel == null or not is_instance_valid(_clash_panel):
		return
	if _clash_panel.row_count() == 0:
		return
	_clash_panel.visible = true
	_clash_panel.modulate.a = 0.0
	var tw := _root.create_tween()
	tw.tween_property(_clash_panel, "modulate:a", 1.0, _dur(T_PANEL_IN))

## 纯视觉位移：offset_transform_visual_only=true（默认 true）只改渲染，不动布局/命中/结算
func _tween_offset(node: Control, to: Vector2, seconds: float, ease_mode: int) -> void:
	node.offset_transform_enabled = true
	node.offset_transform_visual_only = true
	var tw := _root.create_tween()
	tw.tween_property(node, "offset_transform_position", to, _dur(seconds)) \
		.set_ease(ease_mode).set_trans(Tween.TRANS_QUAD)
	await tw.finished

## 2 帧冲击环：暖金圆环从小扩到 34px 同时淡出
func _spawn_impact_ring(center: Vector2) -> void:
	if _skip or not _visual_ok:
		return
	var ring := ImpactRing.new()
	_root.add_child(ring)
	ring.position = center
	ring.z_index = 506
	var tw := _root.create_tween()
	tw.tween_property(ring, "radius", 34.0, _dur(T_IMPACT) * 0.7).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(ring, "alpha", 0.0, _dur(T_IMPACT))
	tw.tween_callback(ring.queue_free)

# ============================================================================
# 节点 / 样式 / 清理
# ============================================================================

## 取结算动画用的卡牌节点（优先复用骰子上的卡牌节点，否则临时创建）
func _get_card_node(card, is_player: bool, slot_index: int, enemy_index: int) -> Dictionary:
	var card_node: Control = null
	var is_temp := false
	if is_player and slot_index >= 0 and slot_index < _ui._dice_card_nodes.size():
		card_node = _ui._dice_card_nodes[slot_index]
	if card_node == null or not is_instance_valid(card_node):
		if not is_player and enemy_index >= 0:
			var bar_data = _ui._enemy_dice_bars.get(enemy_index)
			if bar_data and slot_index >= 0 and slot_index < bar_data.card_nodes.size():
				card_node = bar_data.card_nodes[slot_index]
	if card_node == null or not is_instance_valid(card_node):
		card_node = _ui._create_card_node(card)
		if card_node:
			_root.add_child(card_node)
			is_temp = true
	return {"node": card_node, "is_temp": is_temp}

func _ensure_card_size(node: Control) -> void:
	if node.size.x < 1 or node.size.y < 1:
		node.size = node.get_combined_minimum_size()
	if node.size.x < 1 or node.size.y < 1:
		node.size = Vector2(160, 210)

## 准备卡牌节点用于演出显示（可见/置顶/居中缩放起点）
func _prep_card(card_node: Control, target_gp: Vector2) -> void:
	card_node.visible = true
	card_node.z_index = 500
	card_node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card_node.rotation_degrees = 0.0
	card_node.offset_transform_enabled = false
	card_node.offset_transform_visual_only = true
	card_node.offset_transform_position = Vector2.ZERO
	card_node.pivot_offset = Vector2(card_node.size.x / 2, card_node.size.y / 2)
	var start_gp: Vector2 = card_node.global_position
	var vp := _root.get_viewport_rect().size
	if start_gp.distance_to(target_gp) < 10.0:
		start_gp = Vector2(vp.x * 0.5 - card_node.size.x * 0.075, vp.y + 50)
	var start_scale: Vector2 = card_node.scale if card_node.scale.x > 0.01 else Vector2(0.15, 0.15)
	card_node.global_position = start_gp
	card_node.scale = start_scale
	card_node.modulate.a = 0.0

func _free_temp_nodes() -> void:
	for info in [_info_a, _info_b]:
		var n = info.get("node")
		if n and is_instance_valid(n) and bool(info.get("is_temp", false)):
			n.queue_free()
	_info_a = {}
	_info_b = {}

func _cleanup() -> void:
	for info in [_info_a, _info_b]:
		var n = info.get("node")
		if n == null or not is_instance_valid(n):
			continue
		n.offset_transform_position = Vector2.ZERO
		n.offset_transform_enabled = false
		if bool(info.get("is_temp", false)):
			n.queue_free()
		else:
			n.visible = false
			n.modulate.a = 1.0
	if _clash_panel and is_instance_valid(_clash_panel):
		_clash_panel.queue_free()
	if _damage_panel and is_instance_valid(_damage_panel):
		_damage_panel.queue_free()
	_clash_panel = null
	_damage_panel = null

## 2 帧冲击环载体：_draw 画两圈，radius/alpha 由 Tween 驱动
class ImpactRing extends Node2D:
	var radius: float = 8.0:
		set(v):
			radius = v
			queue_redraw()
	var alpha: float = 1.0:
		set(v):
			alpha = v
			queue_redraw()
	func _draw() -> void:
		draw_arc(Vector2.ZERO, radius, 0.0, TAU, 24,
			Color(1.0, 0.88, 0.55, alpha), 3.0, true)
		draw_arc(Vector2.ZERO, radius * 0.55, 0.0, TAU, 16,
			Color(1.0, 1.0, 1.0, alpha * 0.9), 2.0, true)
