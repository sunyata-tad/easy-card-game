## 战斗 UI 控制器：管理所有战斗界面的显示和交互（手牌布局、拖拽、目标选择、伤害数字、buff 显示等）。
## Godot 特色：
## - PackedScene 是可实例化的场景资源（类似 Unity 的 Prefab）
## - Control 是所有 UI 元素的基类，HBoxContainer / VBoxContainer 是布局容器
## - static var 是类级别变量（类似 Python 的类变量 / Java 的 static 字段），所有实例共享
## - create_tween() 创建动画插值对象，用于平滑过渡效果
## - %s % [args] 格式化字符串（类似 Python 的 %-format）
## - .call_deferred() 延迟到下一帧执行（确保节点树已就绪）
## - is_instance_valid(node) 检查节点是否仍有效（未被 queue_free 释放）
class_name UIController

## 对拼三段演出的实现（独立文件：本文件已 >500 行，见 doc/coding-principles.md 刹车 1）
## 用 preload 不用 class_name：headless 下新类的 class_name 可能还没进类缓存
const ClashShowScript := preload("res://scripts/ui/clash_show.gd")

var root_node: Control              ## 战斗场景的根节点
var card_scene: PackedScene         ## 卡牌 UI 场景（Card.tscn）
var actor_slot_scene: PackedScene   ## 统一角色槽位场景（ActorSlot.tscn）
var player_manager: PlayerManager = null  ## 玩家状态引用
var battle_controller = null              ## 战斗控制器引用（由 setup_battle 注入，避免每次遍历场景树查找）
var screen_shake: Node = null             ## 屏幕震动器（由 battle.gd 注入）
var _player_flash_tween: Tween = null     ## 玩家受击闪红 tween（防止叠加）
var _player_slot: Control = null          ## 玩家 ActorSlot 实例

## B4: 骰子UI（玩家）
var _dice_bar: HBoxContainer = null        ## 玩家骰子栏
var _dice_nodes: Array = []                ## 玩家骰子节点数组
var _dice_cards: Array = []                ## 骰子装载的卡牌数据数组
var _dice_card_nodes: Array = []           ## 骰子装载的卡牌UI节点数组（保留同一对象）
var _dice_speeds: Array = []               ## 骰子速度值数组
var _active_dice_index: int = -1           ## 当前激活的骰子索引（等待装载）
var _dice_targets: Array = []              ## 玩家骰子指向的敌方骰子（DiceSlotRef或null），索引对应骰子槽位
var _awaiting_dice_target: int = -1        ## 正在等待选敌方骰子的玩家骰子索引（-1=未等待）
var _dice_target_arrows: Array = []        ## 玩家骰子指向连线（DragArrow实例或null），索引对应骰子槽位


## 敌人骰子栏 {enemy_idx: {"bar":Node, "nodes":Array, "cards":Array, "speeds":Array}}
var _enemy_dice_bars: Dictionary = {}
## 敌人意图连线 {enemy_idx: Array[DragArrow]}，敌人骰子→玩家骰子
var _enemy_intent_arrows: Dictionary = {}
## 对拼连线 {player_slot: 对拼箭头}，双方互指或拦截时用一整条抛物线替代DragArrow
var _clash_arrows: Dictionary = {}
## 当前悬浮的骰子 {"is_enemy":bool,"enemy_idx":int,"slot":int} 或 null
var _hovered_dice: Variant = null

## UI 节点引用（从场景中查找获取）
var hand_container: Node       ## 手牌区域的容器节点
var enemy_container: Node      ## 敌人区域的容器节点
var player_area: Node          ## 玩家区域节点
var end_turn_button: Button    ## 结束回合按钮
var deck_info_node: Node       ## 牌堆信息节点
var state_display_label: Label = null  ## 状态提示文字（淡出效果）


## 玩家信息面板

var drag_arrow: DragArrow = null               ## 拖拽箭头

## 详细信息框（点击角色弹出，半透明，含完整属性+buff详情，可滚动）
## 双侧独立：玩家侧/敌人侧各至多1个窗口，不同侧可同时存在
var _detail_panels: Dictionary = {"player": null, "enemy": null}
var _detail_tweens: Dictionary = {"player": null, "enemy": null}


## 卡牌选择模式相关（用于"选择 X 张卡牌"类型的效果）
var _card_select_active: bool = false        ## 是否处于卡牌选择模式
var _card_select_min: int = 0               ## 最少选择数量
var _card_select_max: int = 1               ## 最多选择数量
var _card_selected_cards: Array = []        ## 已选中的卡牌列表
var _card_select_staging: Control = null    ## 选择模式 UI 容器
var _card_select_confirm_btn: Button = null ## 确认按钮
var _card_select_auto_confirm: bool = false ## 选中即确认（不显示确认按钮，用于弃牌攻击）
var _card_select_info_label: Label = null   ## 提示文字
var _card_select_callback: Callable = Callable()  ## 选择完成后的回调


## 拖拽状态
var is_dragging: bool = false             ## 是否正在拖拽
var dragging_card: CardData = null        ## 正在拖拽的卡牌
var drag_card_node: Control = null        ## 拖拽中卡牌的 UI 节点
var last_hand: Array = []                 ## 上一次的手牌列表（用于恢复布局）

## 手牌轮盘（扇形窗口）滚动状态
var _hand_scroll: int = 0                    ## 最左可见卡牌在手牌中的索引
var _hand_scroll_timer: Timer = null         ## 边缘悬浮滚动计时器
var _edge_left_hint: Label = null            ## 左边缘"还有更多"提示
var _edge_right_hint: Label = null           ## 右边缘提示
var _hand_drag_scroll_active: bool = false   ## 手牌区左键拖动滚动中
var _hand_drag_scroll_last_x: float = 0.0    ## 拖动滚动上次鼠标 x
var _hand_drag_scroll_accum: float = 0.0     ## 拖动滚动累积移动量

## 当前手牌 UI 节点映射 { CardData: Control }
var current_hand_cards: Dictionary = {}
## 当前敌人 UI 节点映射 { EnemyUnit: Control }
var current_enemy_nodes: Dictionary = {}
var selected_target = null          ## 当前选中的目标
var current_target_index: int = 0  ## 当前目标索引

## 交互信号
signal card_clicked(card: CardData, card_node: Control)  ## 卡牌被点击
signal card_cancelled(card: CardData)                    ## 卡牌操作取消
signal card_dropped(card: CardData, target)              ## 卡牌被拖放到目标上
signal card_played(card: CardData, target)               ## 卡牌被打出
signal enemy_selected(enemy: EnemyUnit)                  ## 敌人被选中
signal end_turn_clicked()                                ## 结束回合按钮被点击


## 构造函数：接收战斗场景的根节点，初始化所有 UI
func _init(root: Control):
	root_node = root
	_find_ui_nodes()
	_setup_signals()
	_load_card_scene()
	_setup_state_display()
	_setup_drag_arrow()


	_setup_hand_scroll()


## 创建状态显示标签（用于浮动提示文字）
func _setup_state_display() -> void:
	state_display_label = Label.new()
	state_display_label.name = "StateDisplay"
	state_display_label.add_theme_font_size_override("font_size", PixelStyle.FONT_HEADING)
	state_display_label.add_theme_color_override("font_color", PixelStyle.GOLD_L)
	state_display_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	state_display_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	state_display_label.set_anchors_preset(Control.PRESET_CENTER)
	state_display_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	state_display_label.grow_vertical = Control.GROW_DIRECTION_BOTH
	state_display_label.visible = false
	root_node.add_child(state_display_label)

## 创建拖拽箭头 UI
func _setup_drag_arrow() -> void:
	drag_arrow = PixelArrow.new()
	drag_arrow.name = "DragArrow"
	root_node.add_child(drag_arrow)


## 更新目标标记位置
func update_target_marker(enemy: EnemyUnit) -> void:
	pass


var _state_tween: Tween = null

func show_state_message(message: String, duration: float = 1.0) -> void:
	if state_display_label == null:
		return
	
	if _state_tween and _state_tween.is_valid():
		_state_tween.kill()
	
	state_display_label.text = message
	state_display_label.visible = true
	state_display_label.modulate = Color(1, 1, 1, 0)
	
	var fade_in = 0.2
	var stay = duration
	var fade_out = 0.3
	
	_state_tween = root_node.create_tween()
	_state_tween.tween_property(state_display_label, "modulate:a", 1.0, fade_in)
	_state_tween.tween_interval(stay)
	_state_tween.tween_property(state_display_label, "modulate:a", 0.0, fade_out)
	_state_tween.tween_callback(func(): state_display_label.visible = false)

func show_turn_banner(text: String) -> void:
	var banner = Label.new()
	banner.text = text
	banner.add_theme_font_size_override("font_size", PixelStyle.FONT_HEADING)
	banner.add_theme_color_override("font_color", PixelStyle.GOLD_L)
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	banner.set_anchors_preset(Control.PRESET_CENTER)
	banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	banner.grow_vertical = Control.GROW_DIRECTION_BOTH
	banner.z_index = 200
	banner.modulate = Color(1, 1, 1, 0)
	root_node.add_child(banner)
	
	var tween = root_node.create_tween()
	tween.tween_property(banner, "modulate:a", 1.0, 0.3)
	tween.tween_interval(0.5)
	tween.tween_property(banner, "modulate:a", 0.0, 0.3)
	tween.tween_callback(banner.queue_free)

func _find_ui_nodes() -> void:
	hand_container = root_node.get_node_or_null("Background/HandArea")
	if hand_container:
		hand_container.gui_input.connect(_on_hand_area_input)
		hand_container.visible = false
		_hand_visible = false
		_hand_original_pos = hand_container.position
	enemy_container = root_node.get_node_or_null("Background/EnemyArea")
	player_area = root_node.get_node_or_null("Background/PlayerArea")
	end_turn_button = root_node.get_node_or_null("EndTurnButton")
	deck_info_node = root_node.get_node_or_null("DeckInfo")
	
	if player_area:
		pass
	
	root_node.gui_input.connect(_on_root_input_close_detail)

func _setup_signals() -> void:
	if end_turn_button:
		end_turn_button.pressed.connect(_on_end_turn_pressed)
		UIStyle.attach_button_anim(end_turn_button)

func _load_card_scene() -> void:
	card_scene = load("res://scenes/Card.tscn")
	actor_slot_scene = load("res://scenes/ActorSlot.tscn")

func _get_hand_container_width() -> float:
	if hand_container:
		var w: float = hand_container.size.x
		if w > 0:
			return maxf(w, 200.0)
	return 800.0

## 建立手牌边缘滚动计时器与左右提示箭头
func _setup_hand_scroll() -> void:
	_hand_scroll_timer = Timer.new()
	_hand_scroll_timer.wait_time = 0.13
	_hand_scroll_timer.timeout.connect(_on_hand_scroll_tick)
	root_node.add_child(_hand_scroll_timer)
	_hand_scroll_timer.start()

	if hand_container:
		_edge_left_hint = _make_edge_hint("←")
		hand_container.add_child(_edge_left_hint)
		_edge_right_hint = _make_edge_hint("→")
		hand_container.add_child(_edge_right_hint)

func _make_edge_hint(text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", PixelStyle.FONT_HEADING)
	lbl.add_theme_color_override("font_color", PixelStyle.GOLD_L)
	lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	lbl.add_theme_constant_override("outline_size", 4)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.z_index = 60
	lbl.visible = false
	return lbl

## 定时检测鼠标是否悬浮在手牌区左右边缘，若是则滚动窗口（轮盘旋转）
func _on_hand_area_input(event: InputEvent) -> void:
	if last_hand.size() <= HandLayoutPresets.MAX_VISIBLE:
		return
	if _card_select_active or is_dragging:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_hand_drag_scroll_active = true
				_hand_drag_scroll_last_x = mb.global_position.x
				_hand_drag_scroll_accum = 0.0
			else:
				_hand_drag_scroll_active = false
	elif event is InputEventMouseMotion and _hand_drag_scroll_active:
		var mm := event as InputEventMouseMotion
		var dx: float = mm.global_position.x - _hand_drag_scroll_last_x
		_hand_drag_scroll_last_x = mm.global_position.x
		_hand_drag_scroll_accum += dx
		var threshold := 60.0
		while absf(_hand_drag_scroll_accum) >= threshold:
			if _hand_drag_scroll_accum > 0:
				_scroll_hand(-1)
				_hand_drag_scroll_accum -= threshold
			else:
				_scroll_hand(1)
				_hand_drag_scroll_accum += threshold

func _on_hand_scroll_tick() -> void:
	if last_hand.size() <= HandLayoutPresets.MAX_VISIBLE:
		return
	if _card_select_active or is_dragging:
		return
	if hand_container == null or not (hand_container is Control):
		return
	var hc := hand_container as Control
	var rect: Rect2 = hc.get_global_rect()
	var mouse: Vector2 = hc.get_global_mouse_position()
	if not rect.has_point(mouse):
		return
	var edge: float = rect.size.x * 0.16
	if mouse.x < rect.position.x + edge:
		_scroll_hand(-1)
	elif mouse.x > rect.position.x + rect.size.x - edge:
		_scroll_hand(1)

func _scroll_hand(dir: int) -> void:
	if last_hand.is_empty():
		return
	_hand_scroll = wrapi(_hand_scroll + dir, 0, last_hand.size())
	update_hand_display(last_hand)

func _update_hand_edge_hints(hand_size: int, visible_count: int) -> void:
	var can_scroll := hand_size > visible_count
	if _edge_left_hint:
		_edge_left_hint.visible = can_scroll
		if can_scroll and hand_container:
			_edge_left_hint.position = Vector2(6, hand_container.size.y / 2.0 - 20)
			_edge_left_hint.size = Vector2(32, 40)
	if _edge_right_hint:
		_edge_right_hint.visible = can_scroll
		if can_scroll and hand_container:
			_edge_right_hint.position = Vector2(hand_container.size.x - 38, hand_container.size.y / 2.0 - 20)
			_edge_right_hint.size = Vector2(32, 40)

func update_hand_display(hand: Array) -> void:
	last_hand = hand.duplicate()
	var newly_created: Array = []
	var hand_size := hand.size()
	if hand_size == 0:
		_clear_hand()
		_update_hand_edge_hints(0, 0)
		return

	var container_width := _get_hand_container_width()
	# 视觉居中：扇形中心 = 屏幕中线（换算到手牌容器的本地坐标）
	var screen_center_x: float = root_node.get_viewport_rect().size.x * 0.5
	var container_left: float = (hand_container as Control).global_position.x if hand_container is Control else 0.0
	var center_local_x: float = screen_center_x - container_left
	var visible_count := mini(hand_size, HandLayoutPresets.MAX_VISIBLE)
	_hand_scroll = wrapi(_hand_scroll, 0, hand_size)

	# 移除已不在手牌的卡牌节点
	for card in current_hand_cards.keys():
		if not hand.has(card):
			var node = current_hand_cards[card]
			node.queue_free()
			current_hand_cards.erase(card)

	# 计算可见槽位：card -> 槽位下标（窗口外的卡牌不在此表中）
	var slot_of := {}
	for i in range(visible_count):
		var card = hand[(_hand_scroll + i) % hand_size]
		slot_of[card] = i

	for i in range(hand_size):
		var card = hand[i]
		var card_node = current_hand_cards.get(card)
		if card_node == null:
			# 优先从骰子节点池回收复用，避免额外实例化
			card_node = _reclaim_card_node_from_dice(card)
			if card_node:
				current_hand_cards[card] = card_node
			else:
				card_node = _create_card_node(card)
				if card_node == null:
					continue
				hand_container.add_child(card_node)
				current_hand_cards[card] = card_node
				newly_created.append(card)
				_setup_card_interaction(card_node, card)

		# 卡牌选择模式中已选中的卡保持在屏幕中央，不参与扇形重排
		if _card_select_active and card in _card_selected_cards:
			card_node.visible = true
			continue

		# 窗口外（隐藏）的卡牌
		if not slot_of.has(card):
			card_node.visible = false
			continue

		card_node.visible = true
		var slot := int(slot_of[card])
		var layout := HandLayoutPresets.get_card_position(slot, visible_count, container_width, center_local_x)

		# 拖拽中 / 选目标中 / 悬停 / 选中的卡牌保持原状，不参与重排
		if (card_node.has_method("is_in_target_mode") and card_node.is_in_target_mode()) \
			or (card_node.has_method("is_dragging_card") and card_node.is_dragging_card()) \
			or (card_node.has_method("is_hovered_card") and card_node.is_hovered_card()) \
			or (card_node.has_method("is_selected_card") and card_node.is_selected_card()):
			continue

		# 首次创建的卡牌直接就位，已存在的卡牌用 tween 平滑移动
		if card in newly_created:
			card_node.position = layout.position
			card_node.rotation_degrees = layout.rotation
		else:
			var tween = card_node.create_tween()
			tween.set_parallel(true)
			tween.tween_property(card_node, "position", layout.position, 0.18).set_ease(Tween.EASE_OUT)
			tween.tween_property(card_node, "rotation_degrees", layout.rotation, 0.18).set_ease(Tween.EASE_OUT)
		card_node.modulate.a = 1.0
		if card_node.has_method("set_original_position"):
			card_node.call("set_original_position", layout.position)
		if "original_rotation" in card_node:
			card_node.original_rotation = layout.rotation
		if "original_scale" in card_node:
			card_node.original_scale = Vector2(HandLayoutPresets.CARD_SCALE, HandLayoutPresets.CARD_SCALE)

	_update_hand_edge_hints(hand_size, visible_count)

func _clear_hand() -> void:
	for card_node in current_hand_cards.values():
		card_node.queue_free()
	current_hand_cards.clear()

func _create_card_node(card: CardData) -> Control:
	if card_scene == null:
		return null
	
	var card_node = card_scene.instantiate() as Control
	if card_node and card_node.has_method("setup"):
		card_node.setup(card, player_manager)
		card_node.card_clicked.connect(_on_card_ui_clicked)
	return card_node

## 从骰子卡牌节点池中回收指定卡牌的 UI 节点，reparent 回手牌区复用（避免额外实例化）
func _reclaim_card_node_from_dice(card: CardData) -> Control:
	for i in _dice_card_nodes.size():
		var node = _dice_card_nodes[i]
		if node and is_instance_valid(node) and node.get("card_data") == card:
			_dice_card_nodes[i] = null
			_dice_cards[i] = null
			_dice_targets[i] = null
			if _awaiting_dice_target == i:
				_awaiting_dice_target = -1
				_unhighlight_enemy_dice()
			_update_dice_target_arrow(i)
			node.reparent(hand_container, true)
			node.visible = true
			node.mouse_filter = Control.MOUSE_FILTER_STOP
			if node.has_method("reset_state_only"):
				node.reset_state_only()
			elif node.has_method("reset_position"):
				node.reset_position()
			return node
	return null

func _setup_card_interaction(card_node: Control, card: CardData) -> void:
	if card_node.has_signal("drag_started"):
		card_node.drag_started.connect(_on_card_drag_started.bind(card_node))
		card_node.drag_updated.connect(_on_card_drag_updated)
		card_node.drag_ended.connect(_on_card_drag_ended)

	if card_node.has_signal("card_cancelled"):
		card_node.card_cancelled.connect(_on_card_cancelled)
	if card_node.has_signal("target_mode_started"):
		card_node.target_mode_started.connect(_on_target_mode_started)
	if card_node.has_signal("target_mode_ended"):
		card_node.target_mode_ended.connect(_on_target_mode_ended)
	if card_node.has_signal("target_mode_paused"):
		card_node.target_mode_paused.connect(_on_target_mode_paused)
	if card_node.has_signal("card_play_requested"):
		card_node.card_play_requested.connect(_on_card_play_requested)


func _on_card_ui_clicked(card: CardData) -> void:
	if _card_select_active:
		return
	card_clicked.emit(card, null)

func _on_card_play_requested(card: CardData) -> void:
	if _card_select_active:
		return
	_clear_drag_state()
	card_played.emit(card, null)

func update_enemy_display(enemies: Array) -> void:
	_clear_enemies()
	# 立即释放旧节点（用 free 而非 queue_free，避免同帧内 get_child 获取到即将释放的节点）
	for child in enemy_container.get_children():
		child.free()
	if enemies.is_empty():
		return
	# 坐标驱动：每个敌人按其 position_x/position_y 放置
	for enemy in enemies:
		var enemy_node = _create_enemy_node(enemy)
		if enemy_node:
			enemy_node.position = Vector2(enemy.position_x, enemy.position_y)
			enemy_container.add_child(enemy_node)
			current_enemy_nodes[enemy] = enemy_node
	if current_target_index >= enemies.size():
		current_target_index = 0


func _clear_enemies() -> void:
	for enemy_node in current_enemy_nodes.values():
		enemy_node.queue_free()
	current_enemy_nodes.clear()

func _create_enemy_node(enemy: EnemyUnit) -> Control:
	if actor_slot_scene == null:
		return null
	var node = actor_slot_scene.instantiate() as Control
	if node.has_method("setup"):
		node.setup(enemy, false)
		node.actor_clicked.connect(_on_actor_clicked)
	node.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	node.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	return node

func _on_actor_clicked(actor) -> void:
	if actor is EnemyUnit:
		selected_target = actor
		enemy_selected.emit(actor)
		if is_dragging and dragging_card:
			if drag_card_node and drag_card_node.has_method("clear_interaction_state"):
				drag_card_node.clear_interaction_state()
			card_dropped.emit(dragging_card, actor)
			_clear_drag_state()
		else:
			var node = current_enemy_nodes.get(actor)
			if node and is_instance_valid(node):
				_open_actor_detail(actor, node, false)
	elif actor is PlayerManager:
		_open_actor_detail(actor, _player_slot, true)

func update_single_enemy(enemy: EnemyUnit) -> void:
	if current_enemy_nodes.has(enemy):
		var node = current_enemy_nodes[enemy]
		if node and is_instance_valid(node) and node.has_method("_update_buff_bar"):
			node._update_buff_bar()


func _ensure_player_slot() -> void:
	if _player_slot != null and is_instance_valid(_player_slot):
		return
	if player_area == null or player_manager == null or actor_slot_scene == null:
		return
	_player_slot = actor_slot_scene.instantiate() as Control
	_player_slot.setup(player_manager, true)
	_player_slot.actor_clicked.connect(_on_actor_clicked)
	_player_slot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_player_slot.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_player_slot.position = Vector2(220.0, 90.0)
	player_area.add_child(_player_slot)
	# UI 模拟多角色（只摆位置，不接战斗系统）：伪 3D 斜列，越靠前越往下


func update_player_display(hp: int, max_hp: int, block: int) -> void:
	_ensure_player_slot()
	if _player_slot == null:
		return
	# ActorSlot 内部通过信号自动更新血条，这里兜底首次设置
	if _player_slot.hp_bar:
		_player_slot.hp_bar.max_value = max_hp
		_player_slot.hp_bar.value = hp

func update_deck_info(draw_count: int, discard_count: int) -> void:
	if deck_info_node == null:
		return
	
	var draw_label = deck_info_node.get_node_or_null("DrawPile")
	var discard_label = deck_info_node.get_node_or_null("DiscardPile")
	
	if draw_label:
		draw_label.text = "牌库: %d" % draw_count
	if discard_label:
		# 新流程只有手牌+牌库，隐藏弃牌堆显示
		discard_label.visible = false

func update_player_stats_info(pm: PlayerManager) -> void:
	pass

func update_player_buff_bar(pm: PlayerManager) -> void:
	_ensure_player_slot()
	if _player_slot and is_instance_valid(_player_slot):
		_player_slot._update_buff_bar()

func _position_bar_above(bar: HBoxContainer, target: Control) -> void:
	if not is_instance_valid(bar) or not is_instance_valid(target):
		return
	var t_rect = target.get_global_rect()
	var bar_w = bar.size.x if bar.size.x > 0 else bar.get_combined_minimum_size().x
	var bar_h = bar.size.y if bar.size.y > 0 else bar.get_combined_minimum_size().y
	var vp_size = root_node.get_viewport_rect().size
	var x: float = t_rect.position.x + t_rect.size.x / 2.0 - bar_w / 2.0
	x = clampf(x, 4.0, maxf(4.0, vp_size.x - bar_w - 4.0))
	bar.global_position = Vector2(x, t_rect.position.y - bar_h - 8)

## B4: 创建玩家骰子栏（按速度降序排列便于对比）
func create_dice_bar(slots: int, speeds: Array, unknown: bool = false) -> void:

	_dice_speeds = speeds.duplicate()
	_dice_speeds.sort()
	_dice_speeds.reverse()
	_dice_cards.clear()
	_dice_cards.resize(slots)
	_dice_targets.clear()
	_dice_targets.resize(slots)
	_dice_target_arrows.clear()
	_dice_target_arrows.resize(slots)
	_dice_card_nodes.clear()
	_dice_card_nodes.resize(slots)
	_dice_nodes.clear()
	_active_dice_index = -1
	_awaiting_dice_target = -1
	_unhighlight_enemy_dice()
	if _dice_bar and is_instance_valid(_dice_bar):
		_dice_bar.queue_free()
	_dice_bar = HBoxContainer.new()
	_dice_bar.name = "DiceBar"
	_dice_bar.add_theme_constant_override("separation", 0)
	for i in slots:
		var dice = _create_dice_node(i, _dice_speeds[i] if i < _dice_speeds.size() else 1, false, -1, unknown)
		_dice_nodes.append(dice)
		_dice_bar.add_child(dice)
	root_node.add_child(_dice_bar)
	_dice_bar.z_index = 40
	if _player_slot and is_instance_valid(_player_slot):
		_position_bar_above.call_deferred(_dice_bar, _player_slot)

## 揭示玩家骰子速度（回合准备后调用，按速度降序排列）
func reveal_player_dice(speeds: Array = []) -> void:
	if speeds.size() > 0:
		_dice_speeds = speeds.duplicate()
		_dice_speeds.sort()
		_dice_speeds.reverse()
	for i in _dice_nodes.size():
		_set_dice_value(_dice_nodes[i], _dice_speeds[i] if i < _dice_speeds.size() else 1)

## 设置骰子显示的速度值（无限速度显示 ∞，见 BattleRules.speed_text）
func _set_dice_value(node: Control, speed: int) -> void:
	var text := BattleRules.speed_text(speed)
	if node is DiceHex:
		node.set_value(text)
	elif node.has_node("DiceLabel"):
		node.get_node("DiceLabel").text = text

## B4: 创建敌人骰子栏
func create_enemy_dice_bar(enemy_idx: int, slots: int, speeds: Array, unknown: bool = false) -> void:
	var sorted_speeds = speeds.duplicate()
	sorted_speeds.sort()
	sorted_speeds.reverse()
	var bar = HBoxContainer.new()
	bar.name = "EnemyDiceBar_%d" % enemy_idx
	bar.add_theme_constant_override("separation", 0)
	var nodes: Array = []
	var cards: Array = []
	cards.resize(slots)
	for i in slots:
		var dice = _create_dice_node(i, sorted_speeds[i] if i < sorted_speeds.size() else 1, true, enemy_idx, unknown)
		nodes.append(dice)
		bar.add_child(dice)
	# 定位到对应敌人正上方
	root_node.add_child(bar)
	bar.z_index = 20
	# 定位到对应敌人正上方：多列布局后角色不是 enemy_container 直接子节点，需从 current_enemy_nodes 查
	var enemy_nodes := current_enemy_nodes.values()
	if enemy_idx < enemy_nodes.size() and is_instance_valid(enemy_nodes[enemy_idx]):
		_position_bar_above.call_deferred(bar, enemy_nodes[enemy_idx])
	_enemy_dice_bars[enemy_idx] = {"bar": bar, "nodes": nodes, "cards": cards, "card_nodes": [], "speeds": sorted_speeds}


## B4: 创建单个骰子节点（六边形，只显示速度）
func _create_dice_node(index: int, speed: int, is_enemy: bool, enemy_idx: int, unknown: bool = false) -> DiceHex:
	var dice = DiceHex.new()
	dice.custom_minimum_size = Vector2(24, 28)
	dice.name = "Dice_%s_%d" % ["E" if is_enemy else "P", index]
	dice.dice_value = "?" if unknown else BattleRules.speed_text(speed)
	dice.set_state_colors(false, false)
	dice.gui_input.connect(_on_dice_input.bind(index, is_enemy, enemy_idx))
	dice.mouse_entered.connect(_on_dice_hover.bind(index, is_enemy, enemy_idx))
	dice.mouse_exited.connect(_on_dice_unhover.bind(index, is_enemy, enemy_idx))
	return dice

## 应用骰子样式（active=激活金色, filled=已装填正常色, 空=灰色）
func _apply_dice_style(panel: Control, active: bool, filled: bool = false) -> void:
	if panel is DiceHex:
		panel.set_state_colors(filled, active)


## ==== 玩家动作规范入口（UI 点击与 harness act 共用同一条链）====
## 这些函数只改 UI 状态，不决定"现在该不该做"（相位校验在 battle_controller / 动作层）。

## 选中/切换激活骰子（等价旧 _on_dice_input 左键点击玩家骰子）
func request_select_dice(index: int) -> Dictionary:
	if index < 0 or index >= _dice_nodes.size():
		return {"ok": false, "code": "not_found"}
	var node = _dice_nodes[index]
	if node == null or not is_instance_valid(node):
		return {"ok": false, "code": "not_found"}
	if _active_dice_index == index:
		# 再次点击同一骰子：取消选中 → 手牌消失
		deactivate_dice_and_hide_hand()
	else:
		# 激活该骰子，显示对应手牌
		if _active_dice_index >= 0 and _active_dice_index < _dice_nodes.size():
			_apply_dice_style(_dice_nodes[_active_dice_index], false, _dice_cards[_active_dice_index] != null)
		_apply_dice_style(node, true, _dice_cards[index] != null)
		_active_dice_index = index
		if node is DiceHex:
			node.set_hover_scale(1.15)
		set_hand_visible(true)
		_update_arrow_visibility()
	return {"ok": true, "code": "ok"}

## 把激活骰子指向敌方骰子（等价旧 _on_dice_input 点击敌方骰子）
func request_select_target(enemy_idx: int, slot_idx: int) -> Dictionary:
	if _awaiting_dice_target < 0:
		return {"ok": false, "code": "wrong_state"}
	# 残留状态清除：对应骰子没有卡牌时，状态已过期（与旧点击行为一致）
	if _awaiting_dice_target >= _dice_cards.size() or _dice_cards[_awaiting_dice_target] == null:
		_awaiting_dice_target = -1
		_unhighlight_enemy_dice()
		return {"ok": false, "code": "wrong_state"}
	var bar_data = _enemy_dice_bars.get(enemy_idx)
	if bar_data == null:
		return {"ok": false, "code": "not_found"}
	var nodes: Array = bar_data.get("nodes", [])
	if slot_idx < 0 or slot_idx >= nodes.size():
		return {"ok": false, "code": "not_found"}
	if nodes[slot_idx] == null or not is_instance_valid(nodes[slot_idx]):
		return {"ok": false, "code": "not_found"}
	_set_dice_target(_awaiting_dice_target, enemy_idx, slot_idx)
	# 目标确认后收起卡牌拖拽箭头：它从手牌指向落点、不是"骰子→骰子"的意图箭头，
	# 留着会看起来像多了一条没指到骰子的线。
	if drag_arrow and drag_arrow.is_visible:
		drag_arrow.hide_arrow()
	return {"ok": true, "code": "ok"}

## 卸载骰子装载的卡（玩家骰子；is_enemy 仅保留旧 UI 右键对敌方骰子的行为）
func request_unload_dice(index: int, is_enemy: bool = false, enemy_idx: int = -1) -> Dictionary:
	if is_enemy:
		var bar_data = _enemy_dice_bars.get(enemy_idx)
		if bar_data == null or index < 0 or index >= bar_data.cards.size():
			return {"ok": false, "code": "not_found"}
		if bar_data.cards[index] == null:
			return {"ok": false, "code": "not_found"}
		_unload_dice_card(index, true, enemy_idx)
		return {"ok": true, "code": "ok"}
	if index < 0 or index >= _dice_cards.size():
		return {"ok": false, "code": "not_found"}
	if _dice_cards[index] == null:
		return {"ok": false, "code": "not_found"}
	_unload_dice_card(index, false, -1)
	return {"ok": true, "code": "ok"}

## B4: 骰子交互（左键激活/取消，右键卸载）
func _on_dice_input(event: InputEvent, index: int, is_enemy: bool, enemy_idx: int) -> void:
	if not (event is InputEventMouseButton and event.pressed):
		return
	if event.button_index == MOUSE_BUTTON_LEFT:
		if is_enemy:
			request_select_target(enemy_idx, index)
		else:
			request_select_dice(index)
	elif event.button_index == MOUSE_BUTTON_RIGHT:
		request_unload_dice(index, is_enemy, enemy_idx)

## B4: 取消骰子选中并隐藏手牌（点击空白/再次点击骰子/阶段切换时调用）
## 设计意图：解除骰子选中是原因，手牌消失是结果
func deactivate_dice_and_hide_hand() -> void:

	if _active_dice_index >= 0 and _active_dice_index < _dice_nodes.size():
		_apply_dice_style(_dice_nodes[_active_dice_index], false, _dice_cards[_active_dice_index] != null)
	_active_dice_index = -1
	_awaiting_dice_target = -1
	_unhighlight_enemy_dice()
	set_hand_visible(false)
	_update_arrow_visibility()

## B4: 是否有激活的骰子（等待装载）
func has_active_dice() -> bool:
	return _active_dice_index >= 0 and _active_dice_index < _dice_cards.size()

## B4: 装载卡牌到骰子（由出牌流程调用，含飞入动画）
func load_card_to_dice(card: CardData, card_node = null) -> bool:

	if _active_dice_index < 0 or _active_dice_index >= _dice_cards.size():
		return false
	if _dice_cards[_active_dice_index] != null:
		return false
	var bc = _get_battle_controller()
	if bc:
		var remaining_energy = bc.player_manager.energy
		for p in get_loaded_plays():
			remaining_energy -= p.card.cost
		if remaining_energy < card.cost:
			show_state_message("能量不足", 0.8)
			if card_node and is_instance_valid(card_node):
				_shake_card(card_node)
			return false
	var dice_index = _active_dice_index
	_dice_cards[dice_index] = card
	# 从手牌移除
	if bc:
		bc.card_system.hand.erase(card)
	# 从current_hand_cards移除引用但不释放节点（节点保留在_dice_card_nodes中供骰子悬浮/结算复用）
	current_hand_cards.erase(card)
	# 卡牌飞入骰子动画
	var dice_node = _dice_nodes[dice_index]
	if card_node and is_instance_valid(card_node) and dice_node:
		_dice_card_nodes[dice_index] = card_node
		_fly_card_to_dice(card_node, dice_node, dice_index)
	else:
		_update_dice_display(dice_index, false, -1)
		if bc:
			update_hand_display(bc.card_system.get_hand())
	_apply_dice_style(_dice_nodes[dice_index], false)
	_active_dice_index = -1
	# 同步更新 last_hand，防止后续 ensure_cards_layout_state 用过时数据
	# 触发 _reclaim_card_node_from_dice 回收刚装载到骰子的卡牌（吞牌根因）
	if bc:
		last_hand = bc.card_system.get_hand().duplicate()
	# 需要指向的卡牌：进入选敌方骰子模式
	if card.target_type == "single_enemy":
		_awaiting_dice_target = dice_index
		_highlight_enemy_dice_for_targeting()
	return true

## 高亮敌方骰子提示选择目标
func _highlight_enemy_dice_for_targeting() -> void:
	for enemy_idx in _enemy_dice_bars.keys():
		var bar_data = _enemy_dice_bars[enemy_idx]
		var nodes: Array = bar_data.get("nodes", [])
		for node in nodes:
			if node and is_instance_valid(node):
				node.modulate = Color(1.2, 1.0, 0.6)  ## 金色高亮

## 取消敌方骰子高亮
func _unhighlight_enemy_dice() -> void:
	for enemy_idx in _enemy_dice_bars.keys():
		var bar_data = _enemy_dice_bars[enemy_idx]
		var nodes: Array = bar_data.get("nodes", [])
		for node in nodes:
			if node and is_instance_valid(node):
				node.modulate = Color.WHITE

## 设置玩家骰子的对拼指向（玩家骰子→敌方骰子连线）
func _set_dice_target(player_slot: int, enemy_idx: int, enemy_slot: int) -> void:
	if player_slot < 0 or player_slot >= _dice_targets.size():
		return
	_dice_targets[player_slot] = {"is_player": false, "enemy_index": enemy_idx, "slot_index": enemy_slot}
	_awaiting_dice_target = -1
	_unhighlight_enemy_dice()
	_update_dice_target_arrow(player_slot)
	show_state_message("", 0.1)

## 箭头端点离骰子六边形外缘的间隙（屏幕 px）
const ARROW_HEX_GAP := 4.0
## 同一目标多个箭头时的车道间距（屏幕 px）

var _arrow_layer_node: Control = null

## 箭头专用层：挂在 Background 里、Overlay 之后 —— 画在地面之上、骰子/角色之下。
## 端点算错也压不住骰子（z 保险），且不会盖住背景之外的 UI。
func _arrow_layer() -> Node:
	if _arrow_layer_node and is_instance_valid(_arrow_layer_node):
		return _arrow_layer_node
	# 箭头挂在 root 上、高 z：要盖过敌人的卡牌预览（预览在 root UI 层，比 Background 高；
	# 放 Background 里时箭头尾会被预览挡住，看起来不像从骰子出发）。
	_arrow_layer_node = Control.new()
	_arrow_layer_node.name = "ArrowLayer"
	_arrow_layer_node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_arrow_layer_node.z_index = 90
	root_node.add_child(_arrow_layer_node)
	return _arrow_layer_node

## 从 center 朝 toward 方向、离开六边形外缘 gap 的点（六边形近似成半径 = 短边/2 的圆）
func _hex_gap_point(center: Vector2, box: Vector2, toward: Vector2, gap: float) -> Vector2:
	var dir := toward - center
	if dir.length() < 0.001:
		return center
	var r: float = minf(box.x, box.y) * 0.5
	return center + dir.normalized() * (r + gap)

## 连线上若有第三颗骰子挡着，把弧顶抬到它上方；没有挡路的就保持默认弧度
## 数学部分在 PixelArrow.arc_ratio_clearing()（纯函数，画廊的构造验证用的也是同一份）
func _arc_ratio_clearing(start_pos: Vector2, end_pos: Vector2, a_center: Vector2, b_center: Vector2) -> float:
	var centers: Array = []
	for n in _dice_nodes:
		if n and is_instance_valid(n):
			centers.append(n.global_position + n.size * 0.5)
	for bar in _enemy_dice_bars.values():
		for n in bar.get("nodes", []):
			if n and is_instance_valid(n):
				centers.append(n.global_position + n.size * 0.5)
	return PixelArrow.arc_ratio_clearing(start_pos, end_pos, a_center, b_center, centers)

## 更新玩家骰子的对拼连线箭头
## 同一颗敌方骰只允许一个对拼：新对拼（最后一次目标/拦截）覆盖旧对拼，
## 旧的那颗骰恢复普通箭头（_clear_clash_arrow 会恢复被隐藏的 DragArrow）。
## 重新创建某颗玩家骰的普通蓝色目标箭头（对拼被覆盖后要恢复它）。
func _rebuild_player_normal_arrow(player_slot: int) -> void:
	if player_slot < 0 or player_slot >= _dice_targets.size() or player_slot >= _dice_target_arrows.size():
		return
	var target_ref = _dice_targets[player_slot]
	if target_ref == null:
		return
	if player_slot >= _dice_nodes.size() or not is_instance_valid(_dice_nodes[player_slot]):
		return
	var bar = _enemy_dice_bars.get(target_ref.enemy_index)
	if bar == null:
		return
	var nodes: Array = bar.get("nodes", [])
	if target_ref.slot_index < 0 or target_ref.slot_index >= nodes.size() or not is_instance_valid(nodes[target_ref.slot_index]):
		return
	var p_node = _dice_nodes[player_slot]
	var e_node = nodes[target_ref.slot_index]
	var p_center: Vector2 = p_node.global_position + p_node.size * 0.5
	var e_center: Vector2 = e_node.global_position + e_node.size * 0.5
	var arrow = PixelArrow.new()
	_arrow_layer().add_child(arrow)
	arrow.start_pos = p_center
	arrow.end_pos = e_center
	arrow.end_center = e_center
	arrow.end_size = e_node.size
	arrow.arc_ratio = 0.30
	arrow.set_color(PixelStyle.ARROW_BLUE)
	arrow.is_visible = true
	arrow.set_meta("player_slot", player_slot)
	arrow.set_meta("enemy_idx", target_ref.enemy_index)
	arrow.set_meta("enemy_slot", target_ref.slot_index)
	arrow.visible = true
	_dice_target_arrows[player_slot] = arrow
	arrow.queue_redraw()
	_rebuild_arrows()


func _clear_other_clashes_on(enemy_idx: int, enemy_slot: int, keep_slot: int) -> void:
	for ps in _clash_arrows.keys():
		if int(ps) == keep_slot:
			continue
		var c = _clash_arrows.get(ps)
		if c and is_instance_valid(c) and int(c.get_meta("enemy_idx", -1)) == enemy_idx and int(c.get_meta("enemy_slot", -1)) == enemy_slot:
			_clear_clash_arrow(int(ps))
			# 被覆盖的那颗骰恢复普通箭头（对拼创建时没有建普通箭头，这里补上）
			if int(ps) < _dice_target_arrows.size() and (_dice_target_arrows[int(ps)] == null or not is_instance_valid(_dice_target_arrows[int(ps)])):
				_rebuild_player_normal_arrow(int(ps))


func _update_dice_target_arrow(player_slot: int) -> void:
	if player_slot < 0 or player_slot >= _dice_target_arrows.size():
		return
	# 清除旧箭头
	var old_arrow = _dice_target_arrows[player_slot]
	if old_arrow and is_instance_valid(old_arrow):
		old_arrow.queue_free()
	_dice_target_arrows[player_slot] = null
	_clear_clash_arrow(player_slot)
	var target_ref = _dice_targets[player_slot]
	if target_ref == null:
		_update_arrow_visibility()
		return
	if player_slot >= _dice_nodes.size() or not is_instance_valid(_dice_nodes[player_slot]):
		return
	var enemy_bar = _enemy_dice_bars.get(target_ref.enemy_index)
	if enemy_bar == null:
		return
	var enemy_nodes: Array = enemy_bar.get("nodes", [])
	if target_ref.slot_index >= enemy_nodes.size() or not is_instance_valid(enemy_nodes[target_ref.slot_index]):
		return
	var p_node = _dice_nodes[player_slot]
	var e_node = enemy_nodes[target_ref.slot_index]
	var p_center: Vector2 = p_node.global_position + p_node.size * 0.5
	var e_center: Vector2 = e_node.global_position + e_node.size * 0.5
	# 起点/终点都退到六边形外缘 + 4px：箭头不再压在骰子上
	var start_pos := _hex_gap_point(p_center, p_node.size, e_center, ARROW_HEX_GAP)
	var end_pos := _hex_gap_point(e_center, e_node.size, p_center, ARROW_HEX_GAP)
	var e_idx: int = target_ref.enemy_index
	var e_slot: int = target_ref.slot_index
	# 检测双向对拼：敌方骰子也指向此玩家骰子 → 对拼箭头
	var enemy_arrows = _enemy_intent_arrows.get(e_idx, [])

	var is_clash := false
	for ea in enemy_arrows:
		if not ea or not is_instance_valid(ea):
			continue
		if ea.get_meta("player_slot", -1) == player_slot and ea.get_meta("enemy_slot", -1) == e_slot:
			is_clash = true
			ea.set_meta("hidden_by_clash", true)
			break
	if is_clash:
		_clear_other_clashes_on(e_idx, e_slot, player_slot)
		var clash = PixelArrow.new()
		clash.set_clash(true, PixelStyle.ARROW_BLUE, PixelStyle.ARROW_RED)
		_arrow_layer().add_child(clash)
		clash.set_points(start_pos, end_pos)
		clash.set_target(e_center, e_node.size)
		clash.set_meta("player_slot", player_slot)
		clash.set_meta("enemy_idx", e_idx)
		clash.set_meta("enemy_slot", e_slot)
		clash.set_meta("clash", true)
		clash.set_meta("ends_at_player", false)
		_clash_arrows[player_slot] = clash
		_update_arrow_visibility()
		return
	# 检测单向拦截：玩家骰子A指向敌人骰子B，敌人骰子B指向另一玩家骰子C，且A速度>B速度
	var is_intercept := false
	for ea in enemy_arrows:
		if not ea or not is_instance_valid(ea):
			continue
		if ea.get_meta("enemy_slot", -1) == e_slot and ea.get_meta("player_slot", -1) != player_slot:
			var p_speed: int = _dice_speeds[player_slot] if player_slot < _dice_speeds.size() else 1
			var e_speeds: Array = enemy_bar.get("speeds", [])
			var e_speed: int = e_speeds[e_slot] if e_slot < e_speeds.size() else 1
			if p_speed > e_speed:
				is_intercept = true
				break
	if is_intercept:
		_clear_other_clashes_on(e_idx, e_slot, player_slot)
		# 隐藏被拦截的敌人意图连线 B→C（B转火打A后，B→C不再显示）
		for ea in enemy_arrows:
			if not ea or not is_instance_valid(ea):
				continue
			if ea.get_meta("enemy_slot", -1) == e_slot and ea.get_meta("player_slot", -1) != player_slot:
				ea.visible = false
				ea.set_meta("hidden_by_clash", true)
		var clash = PixelArrow.new()
		clash.set_clash(true, PixelStyle.ARROW_BLUE, PixelStyle.ARROW_RED)
		_arrow_layer().add_child(clash)
		clash.set_points(start_pos, end_pos)
		clash.set_target(e_center, e_node.size)
		clash.set_meta("player_slot", player_slot)
		clash.set_meta("enemy_idx", e_idx)
		clash.set_meta("enemy_slot", e_slot)
		clash.set_meta("clash", true)
		clash.set_meta("ends_at_player", false)
		_clash_arrows[player_slot] = clash
		_update_arrow_visibility()
		return
	# 单向指向：创建玩家DragArrow（蓝色）
	var arrow = PixelArrow.new()
	_arrow_layer().add_child(arrow)
	arrow.start_pos = start_pos
	arrow.end_pos = end_pos
	arrow.end_center = e_center
	arrow.end_size = e_node.size
	arrow.arc_ratio = _arc_ratio_clearing(start_pos, end_pos, p_center, e_center)
	arrow.set_color(PixelStyle.ARROW_BLUE)
	arrow.is_visible = true
	arrow.set_meta("player_slot", player_slot)
	arrow.set_meta("enemy_idx", e_idx)
	arrow.set_meta("enemy_slot", e_slot)
	arrow.set_meta("ends_at_player", false)
	arrow.queue_redraw()
	_dice_target_arrows[player_slot] = arrow
	_update_arrow_visibility()

## B4: 卡牌缩小飞入骰子动画
func _fly_card_to_dice(card_node: Control, dice_node: Control, dice_index: int) -> void:
	# reparent 到 root_node，避免 hand_container 变换导致后续定位错位
	var gp = card_node.global_position
	var old_parent = card_node.get_parent()
	if old_parent and old_parent != root_node:
		old_parent.remove_child(card_node)
		root_node.add_child(card_node)
		card_node.global_position = gp
	card_node.z_index = 100
	card_node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var target_center = dice_node.global_position + dice_node.size / 2
	var tween = root_node.create_tween()
	tween.set_parallel(true)
	tween.tween_property(card_node, "global_position", target_center - card_node.size * 0.5, 0.3) \
		.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_CUBIC)
	tween.tween_property(card_node, "scale", Vector2(0.15, 0.15), 0.3)
	tween.tween_property(card_node, "modulate:a", 0.3, 0.3)
	tween.set_parallel(false)
	tween.tween_callback(func():
		if is_instance_valid(card_node):
			card_node.visible = false
			card_node.modulate.a = 1.0  # 恢复透明度供悬浮/结算复用
		_update_dice_display(dice_index, false, -1)
		var bc = _get_battle_controller()
		if bc:
			update_hand_display(bc.card_system.get_hand())
	)

## B4: 卸载骰子卡牌
func _unload_dice_card(index: int, is_enemy: bool, enemy_idx: int) -> void:
	if is_enemy:
		var bar_data = _enemy_dice_bars.get(enemy_idx)
		if bar_data and bar_data.cards[index] != null:
			bar_data.cards[index] = null
			_update_dice_display(index, true, enemy_idx)
		return
	if index < 0 or index >= _dice_cards.size():
		return
	var card: CardData = _dice_cards[index]
	if card == null:
		return
	# 不释放节点，让 update_hand_display 中 _reclaim_card_node_from_dice 回收复用
	# 卡牌回手牌
	var bc = _get_battle_controller()
	if bc:
		bc.card_system.add_to_hand(card)
		if bc.ui_controller:
			bc.ui_controller.update_hand_display(bc.card_system.get_hand())
	_dice_cards[index] = null
	_dice_targets[index] = null
	_awaiting_dice_target = -1
	_unhighlight_enemy_dice()
	_update_dice_target_arrow(index)
	_update_dice_display(index, false, -1)

## B4: 更新骰子显示（仅更新边框装填状态，卡牌悬浮时显示）
func _update_dice_display(index: int, is_enemy: bool, enemy_idx: int) -> void:
	var nodes: Array = []
	var cards: Array = []
	if is_enemy:
		var bar_data = _enemy_dice_bars.get(enemy_idx)
		if not bar_data:
			return
		nodes = bar_data.nodes
		cards = bar_data.cards
	else:
		nodes = _dice_nodes
		cards = _dice_cards
	if index >= nodes.size():
		return
	var card: CardData = cards[index]
	_apply_dice_style(nodes[index], false, card != null)

## B4: 敌方骰子装载卡牌（AI结算时调用，仅作显示）
func place_enemy_dice_card(enemy_idx: int, index: int, card: CardData) -> void:
	var bar_data = _enemy_dice_bars.get(enemy_idx)
	if not bar_data:
		return
	if index < 0 or index >= bar_data.cards.size():
		return
	bar_data.cards[index] = card
	_update_dice_display(index, true, enemy_idx)

## B4: 骰子悬浮——显示对应卡牌（从骰子冒出）+ 缩放反馈
func _on_dice_hover(index: int, is_enemy: bool, enemy_idx: int) -> void:
	var node: Control = null
	var card: CardData = null
	var card_node: Control = null
	if is_enemy:
		var bar_data = _enemy_dice_bars.get(enemy_idx)
		if bar_data:
			if index < bar_data.nodes.size():
				node = bar_data.nodes[index]
			if index < bar_data.cards.size():
				card = bar_data.cards[index]
			if card and node:
				# 敌人卡牌：复用已存储的节点或实例化
				if index < bar_data.card_nodes.size() and bar_data.card_nodes[index] and is_instance_valid(bar_data.card_nodes[index]):
					card_node = bar_data.card_nodes[index]
				else:
					card_node = _create_card_node(card)
					if card_node:
						root_node.add_child(card_node)
						while index >= bar_data.card_nodes.size():
							bar_data.card_nodes.append(null)
						bar_data.card_nodes[index] = card_node
	else:
		if index < _dice_nodes.size():
			node = _dice_nodes[index]
		if index < _dice_cards.size():
			card = _dice_cards[index]
		if index < _dice_card_nodes.size():
			card_node = _dice_card_nodes[index]
	if node is DiceHex:
		node.set_hover_scale(1.12)
	if card_node and is_instance_valid(card_node) and node:
		_show_dice_card_preview(card_node, node)
	_hovered_dice = {"is_enemy": is_enemy, "enemy_idx": enemy_idx, "slot": index}
	_update_arrow_visibility()

## B4: 骰子取消悬浮
func _on_dice_unhover(index: int = -1, is_enemy: bool = false, enemy_idx: int = -1) -> void:
	var node: Control = null
	var card_node: Control = null
	if is_enemy:
		var bar_data = _enemy_dice_bars.get(enemy_idx)
		if bar_data and index >= 0 and index < bar_data.nodes.size():
			node = bar_data.nodes[index]
		if bar_data and index >= 0 and index < bar_data.card_nodes.size():
			card_node = bar_data.card_nodes[index]
	else:
		if index >= 0 and index < _dice_nodes.size():
			node = _dice_nodes[index]
		if index >= 0 and index < _dice_card_nodes.size():
			card_node = _dice_card_nodes[index]
	if node is DiceHex:
		node.set_hover_scale(1.0)
	if card_node and is_instance_valid(card_node):
		card_node.visible = false
	_hovered_dice = null
	_update_arrow_visibility()

## B4: 显示卡牌节点从骰子位置冒出（从小到大缩放）
## 悬浮预览的终态缩放：1.0 = 130×170（0.5 的整数倍）。原来 0.5 太小，卡名和数值都读不出来。
const DICE_PREVIEW_SCALE := 1.0
func _show_dice_card_preview(card_node: Control, dice_node: Control) -> void:
	card_node.visible = true
	card_node.modulate.a = 1.0  # 恢复透明度（飞入骰子时降到了0.3）
	card_node.z_index = 500
	card_node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# pivot_offset=ZERO: global_position 即渲染左上角，不受 scale 影响
	card_node.pivot_offset = Vector2.ZERO
	var dice_center = dice_node.global_position + dice_node.size / 2
	# 起始：scale=0, 位置=骰子中心（从骰子冒出）
	card_node.scale = Vector2.ZERO
	card_node.global_position = dice_center
	# 结束：scale=DICE_PREVIEW_SCALE（能读出卡名和主要数值）, 位置=骰子上方居中
	var card_w = card_node.size.x * DICE_PREVIEW_SCALE
	var card_h = card_node.size.y * DICE_PREVIEW_SCALE
	var target_pos = Vector2(dice_center.x - card_w / 2, dice_node.global_position.y - card_h - 8)
	var vp_size = root_node.get_viewport_rect().size
	if target_pos.x < 0:
		target_pos.x = 0
	if target_pos.x + card_w > vp_size.x:
		target_pos.x = vp_size.x - card_w
	if target_pos.y < 0:
		target_pos.y = dice_node.global_position.y + dice_node.size.y + 8
	var tw = root_node.create_tween()
	tw.set_parallel(true)
	tw.tween_property(card_node, "scale", Vector2(DICE_PREVIEW_SCALE, DICE_PREVIEW_SCALE), 0.2) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	tw.tween_property(card_node, "global_position", target_pos, 0.2) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)

## B4: 卡牌能量不足反馈——红色闪烁+左右抖动
func _shake_card(card_node: Control) -> void:
	if not is_instance_valid(card_node):
		return
	var orig_pos = card_node.position
	var tw = card_node.create_tween()
	tw.tween_property(card_node, "modulate", Color(1.6, 0.3, 0.3, 1.0), 0.08)
	tw.tween_property(card_node, "modulate", Color(1, 1, 1, 1.0), 0.15)
	tw.parallel().tween_property(card_node, "position:x", orig_pos.x + 8, 0.04).set_trans(Tween.TRANS_SINE)
	tw.tween_property(card_node, "position:x", orig_pos.x - 8, 0.08).set_trans(Tween.TRANS_SINE)
	tw.tween_property(card_node, "position:x", orig_pos.x, 0.06).set_trans(Tween.TRANS_SINE)

## B4: 显示状态提示（简化）
func _show_state_hint(text: String) -> void:
	show_state_message(text, 1.0)

## 检查是否有攻击卡未选择对拼目标（single_enemy 卡的 _dice_targets 为空）
func has_unresolved_dice_targets() -> bool:
	for i in _dice_cards.size():
		var card: CardData = _dice_cards[i]
		if card == null:
			continue
		if card.target_type == "single_enemy":
			var td = _dice_targets[i] if i < _dice_targets.size() else null
			if td == null:
				return true
	return false

## B4: 获取玩家装载的出牌列表
func get_loaded_plays() -> Array:
	var plays: Array = []
	for i in _dice_cards.size():
		var card: CardData = _dice_cards[i]
		if card != null:
			var target = null
			var target_dice = _dice_targets[i] if i < _dice_targets.size() else null
			var bc = _get_battle_controller()
			if bc:
				if card.target_type == "self":
					target = bc.player_manager
				elif card.target_type == "single_enemy":
					if target_dice != null and not target_dice.is_player:
						var e_idx = target_dice.enemy_index
						var enemies = bc.enemy_system.get_all_enemies()
						if e_idx >= 0 and e_idx < enemies.size() and not enemies[e_idx].is_dead:
							target = enemies[e_idx]

			plays.append({"card": card, "target": target, "target_dice": target_dice, "slot_index": i, "speed": _dice_speeds[i] if i < _dice_speeds.size() else 1})
	return plays

## B4: 隐藏骰子栏（结算前调用，保留卡牌节点供结算动画复用）
func hide_dice_bar_ui() -> void:
	if _dice_bar and is_instance_valid(_dice_bar):
		_dice_bar.queue_free()
	_dice_bar = null
	_dice_nodes.clear()
	_active_dice_index = -1
	for enemy_idx in _enemy_dice_bars.keys():
		var bar_data = _enemy_dice_bars[enemy_idx]
		if bar_data.bar and is_instance_valid(bar_data.bar):
			bar_data.bar.queue_free()

## B4: 释放骰子卡牌节点并清空数据（结算后调用）
func clear_dice_card_nodes() -> void:
	for node in _dice_card_nodes:
		if node and is_instance_valid(node):
			node.queue_free()
	_dice_cards.clear()
	_dice_targets.clear()
	_awaiting_dice_target = -1
	_unhighlight_enemy_dice()
	for arrow in _dice_target_arrows:
		if arrow and is_instance_valid(arrow):
			arrow.queue_free()
	_dice_target_arrows.clear()
	_dice_card_nodes.clear()
	_clear_all_clash_arrows()
	clear_all_enemy_intents()
	for enemy_idx in _enemy_dice_bars.keys():
		var bar_data = _enemy_dice_bars[enemy_idx]
		for cnode in bar_data.get("card_nodes", []):
			if cnode and is_instance_valid(cnode):
				cnode.queue_free()
	_enemy_dice_bars.clear()

## B4: 清理骰子UI（隐藏骰子栏+释放卡牌节点）
func clear_dice_ui() -> void:
	hide_dice_bar_ui()
	clear_dice_card_nodes()

## B4: 获取BattleController（优先使用注入的引用，否则遍历场景树兜底查找）
func _get_battle_controller():
	if battle_controller and is_instance_valid(battle_controller):
		return battle_controller
	var root = root_node.get_tree().root
	for child in root.get_children():
		if child.name == "BattleScene":
			battle_controller = child.get("battle_controller")
			return battle_controller
	return null



## 弹出飘字：kind = "damage"(红) / "heal"(绿) / "block"(蓝)
## 飘字挂到 root_node（稳定层），避免目标节点被销毁时飘字一同消失（修复击杀飘字 bug）
func show_damage_number(target, amount: int, kind: String = "damage") -> void:
	if amount <= 0:
		return
	# 受击屏幕震动（仅伤害类型，按 amount 分档强度）
	if kind == "damage" and screen_shake:
		var params := ImpactConfig.get_params(amount)
		screen_shake.shake(params.shake_amp, params.shake_dur)
	var target_node := _resolve_floating_target(target)
	if target_node == null:
		return
	var text: String
	var color: Color
	match kind:
		"heal":
			text = "+%d" % amount
			color = Color(0.35, 0.9, 0.45)
		"block":
			text = "+%d" % amount
			color = Color(0.45, 0.75, 1.0)
		_:
			text = "-%d" % amount
			color = Color.RED
	var center := target_node.get_global_rect().get_center()
	_spawn_floating_label(text, color, center, PixelStyle.FONT_TITLE, amount if kind == "damage" else 0)

## 解析飘字/特效要挂靠的目标 ActorSlot 节点
func _resolve_floating_target(target) -> Control:
	if target is EnemyUnit and current_enemy_nodes.has(target):
		return current_enemy_nodes[target]
	elif target is PlayerManager and _player_slot and is_instance_valid(_player_slot):
		return _player_slot
	return null

## 在 root_node 上生成一个浮动文字，位置对齐 global_center，上飘+淡出后释放
func _spawn_floating_label(text: String, color: Color, global_center: Vector2, font_size: int, impact_amount: int) -> void:
	var label = Label.new()
	label.text = text
	label.add_theme_color_override("font_color", color)
	label.add_theme_font_size_override("font_size", font_size)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.z_index = 50
	root_node.add_child(label)
	var sz := label.get_combined_minimum_size()
	label.global_position = global_center - sz * 0.5
	if impact_amount > 0:
		ImpactConfig.apply_text_effect(label, impact_amount, root_node)
	var start_y: float = label.position.y
	var tween = root_node.create_tween()
	tween.tween_property(label, "position:y", start_y - 24, 1.8)
	tween.parallel().tween_property(label, "modulate:a", 0.0, 0.3).set_delay(1.5)
	tween.tween_callback(label.queue_free)

## 格挡特效：以受击点为中心扩散一圈蓝色像素环 + 轻微震屏
func show_block_effect(target, amount: int) -> void:
	if amount <= 0:
		return
	var target_node := _resolve_floating_target(target)
	if target_node == null:
		return
	if screen_shake:
		screen_shake.shake(3.0, 0.12)
	var center := target_node.get_global_rect().get_center()
	var ring := BlockRing.new()
	root_node.add_child(ring)
	ring.global_position = center
	var tween = root_node.create_tween()
	tween.tween_property(ring, "radius", 20.0, 0.28).set_trans(Tween.TRANS_SINE)
	tween.parallel().tween_property(ring, "alpha", 0.0, 0.32).set_delay(0.04)
	tween.tween_callback(ring.queue_free)

## 蓝色冲击波环（格挡特效载体）：_draw 画圆环，radius/alpha 由 Tween 驱动
class BlockRing extends Node2D:
	var radius: float = 6.0:
		set(v):
			radius = v
			queue_redraw()
	var alpha: float = 1.0:
		set(v):
			alpha = v
			queue_redraw()
	const RING_COLOR := Color(0.45, 0.75, 1.0)
	func _draw():
		draw_arc(Vector2.ZERO, radius, 0.0, TAU, 28, Color(RING_COLOR.r, RING_COLOR.g, RING_COLOR.b, alpha), 2.5, true)

## 玩家受击闪红：按伤害分档决定闪红强度，叠加在 _player_slot 上
func flash_player_area(amount: int) -> void:
	if _player_slot == null or not is_instance_valid(_player_slot):
		return
	if _player_flash_tween and _player_flash_tween.is_valid():
		_player_flash_tween.kill()
	var params := ImpactConfig.get_params(amount)
	var red_intensity := clampf((params.scale_peak - 1.0) * 2.0, 0.3, 1.0)
	var flash_color := Color(1.0 + red_intensity * 0.5, 1.0 - red_intensity * 0.7, 1.0 - red_intensity * 0.7)
	_player_flash_tween = _player_slot.create_tween()
	_player_flash_tween.tween_property(_player_slot, "modulate", flash_color, 0.05)
	_player_flash_tween.tween_property(_player_slot, "modulate", Color.WHITE, 0.15)

func remove_card_from_hand(card: CardData) -> void:
	if current_hand_cards.has(card):
		var node = current_hand_cards[card]
		node.queue_free()
		current_hand_cards.erase(card)

func set_interactive(enabled: bool) -> void:
	for card_node in current_hand_cards.values():
		card_node.mouse_filter = Control.MOUSE_FILTER_STOP if enabled else Control.MOUSE_FILTER_IGNORE

## 控制手牌区显隐（点击骰子后才显示）— 带滑入滑出动效
var _hand_visible: bool = false
var _hand_tween: Tween = null
var _hand_original_pos: Vector2 = Vector2.ZERO
func set_hand_visible(vis: bool) -> void:
	if hand_container == null:
		return
	if _hand_visible == vis:
		return
	_hand_visible = vis
	if _hand_tween and _hand_tween.is_valid():
		_hand_tween.kill()
	var slide_offset := 280.0
	if vis:
		hand_container.visible = true
		hand_container.position = _hand_original_pos + Vector2(0, slide_offset)
		_hand_tween = hand_container.create_tween()
		_hand_tween.tween_property(hand_container, "position", _hand_original_pos, 0.4) \
			.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	else:
		_hand_tween = hand_container.create_tween()
		_hand_tween.tween_property(hand_container, "position", _hand_original_pos + Vector2(0, slide_offset), 0.35) \
			.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_CUBIC)
		_hand_tween.tween_callback(func(): hand_container.visible = false)

func _on_end_turn_pressed() -> void:
	end_turn_clicked.emit()


## 点击空白（穿透到根节点）时关闭所有详细信息框+解除骰子选中→手牌消失
func _on_root_input_close_detail(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_close_detail_panel()
		deactivate_dice_and_hide_hand()

## 关闭详细信息框：side 为空则关闭两侧，否则只关指定侧。
## immediate=true 时立即 free（用于点击角色替换旧窗口，避免动画期间多窗口并存）；
## immediate=false 时滑出动画（用于点击空白关闭）。
## 无论哪种模式，都清理该 side 所有孤儿 panel（meta 标记），防止快速连续点击积累。
func _close_detail_panel(side: String = "", immediate: bool = false) -> void:
	var sides: Array = [side] if side != "" else ["player", "enemy"]
	for s in sides:
		var panel = _detail_panels.get(s)
		if panel != null and is_instance_valid(panel):
			var tw = _detail_tweens.get(s)
			if tw and tw.is_valid():
				tw.kill()
			if immediate:
				panel.queue_free()
			else:
				var vp = root_node.get_viewport_rect().size
				var slide_x: float = -panel.size.x - 20.0 if s == "player" else vp.x + 20.0
				var close_tw = panel.create_tween()
				close_tw.tween_property(panel, "global_position:x", slide_x, 0.3) \
					.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_CUBIC)
				close_tw.tween_callback(panel.queue_free)
				_detail_tweens[s] = close_tw
			_detail_panels[s] = null
		# 清理该 side 所有孤儿 panel（之前滑出动画未完成遗留的）
		for child in root_node.get_children():
			if child is PanelContainer and child.has_meta("detail_side") and child.get_meta("detail_side") == s:
				if not child.is_queued_for_deletion():
					child.queue_free()

## 构建半透明可滚动的详细信息框，返回面板（内容容器为 Scroll/VBox）
func _build_detail_panel() -> PanelContainer:
	var panel = PanelContainer.new()
	var style = StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.05, 0.1, 0.92)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(10)
	style.border_color = Color(0.5, 0.5, 0.65, 0.9)
	style.border_width_top = 1
	style.border_width_bottom = 1
	style.border_width_left = 1
	style.border_width_right = 1
	panel.add_theme_stylebox_override("panel", style)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	
	var scroll = ScrollContainer.new()
	scroll.name = "Scroll"
	scroll.custom_minimum_size = Vector2(190, 220)
	scroll.size_flags_vertical = Control.SIZE_FILL
	panel.add_child(scroll)
	
	var vbox = VBoxContainer.new()
	vbox.name = "VBox"
	vbox.add_theme_constant_override("separation", 5)
	vbox.size_flags_horizontal = Control.SIZE_FILL
	scroll.add_child(vbox)
	
	return panel

func _add_detail_line(container: VBoxContainer, text: String, color: Color = Color(0.88, 0.88, 0.92), size: int = PixelStyle.FONT_BODY) -> void:
	var lbl = Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", size)
	lbl.add_theme_color_override("font_color", color)
	lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	lbl.add_theme_constant_override("outline_size", 2)
	container.add_child(lbl)

func _add_detail_sprite(container: VBoxContainer, texture: Texture2D, w: int = 80, h: int = 64) -> void:
	if texture == null:
		return
	var tex = TextureRect.new()
	tex.texture = texture
	tex.custom_minimum_size = Vector2(w, h)
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	container.add_child(tex)

## 详情框内加血条+数字
func _add_detail_hp_bar(container: VBoxContainer, current: int, maximum: int) -> void:
	var hbox = HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 6)
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	var bar = ProgressBar.new()
	bar.custom_minimum_size = Vector2(120, 14)
	bar.max_value = maximum
	bar.value = current
	bar.show_percentage = false
	var style = StyleBoxFlat.new()
	style.bg_color = Color(0.85, 0.25, 0.25, 1)
	style.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("fill", style)
	hbox.add_child(bar)
	var lbl = Label.new()
	lbl.text = "%d / %d" % [current, maximum]
	lbl.add_theme_font_size_override("font_size", PixelStyle.FONT_BODY)
	lbl.add_theme_color_override("font_color", PixelStyle.TEXT_DANGER)
	hbox.add_child(lbl)
	container.add_child(hbox)

## 详情框内加能量圆点+数字
func _add_detail_energy_dots(container: VBoxContainer, available: int, maximum: int, used: int = 0) -> void:
	var vbox = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 3)
	var dots = HBoxContainer.new()
	dots.add_theme_constant_override("separation", 4)
	dots.alignment = BoxContainer.ALIGNMENT_CENTER
	var unavailable = maxi(maximum - available - used, 0)
	for i in available:
		dots.add_child(_create_energy_dot("lit"))
	for i in used:
		dots.add_child(_create_energy_dot("used"))
	for i in unavailable:
		dots.add_child(_create_energy_dot("dark"))
	vbox.add_child(dots)
	var lbl = Label.new()
	lbl.text = "能量 %d / %d" % [available, maximum]
	lbl.add_theme_font_size_override("font_size", PixelStyle.FONT_BODY)
	lbl.add_theme_color_override("font_color", PixelStyle.TEXT_INFO)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(lbl)
	container.add_child(vbox)

func _buff_detail_text(buff) -> String:
	var stacks := 1
	var duration := 0
	var buff_name := ""
	var buff_id := ""
	if buff is BuffData:
		stacks = buff.stacks
		duration = buff.duration
		buff_name = buff.name
		buff_id = buff.id
	elif buff is Dictionary:
		stacks = buff.get("stacks", 1)
		duration = buff.get("duration", 0)
		buff_name = buff.get("name", "")
		buff_id = buff.get("id", buff.get("buff_id", ""))
	else:
		return ""
	var line = buff_name if buff_name != "" else buff_id
	if stacks > 1:
		line += " x%d" % stacks
	if duration > 0:
		line += " (%d回合)" % duration
	elif duration == -1:
		line += " (永久)"
	return line

## 定位详情框并滑入（玩家=左侧, 敌人=右侧），垂直居中
func _position_detail_panel(panel: PanelContainer, side: String) -> void:
	if panel == null or not is_instance_valid(panel):
		return
	panel.z_index = 300
	await root_node.get_tree().process_frame
	if not is_instance_valid(panel):
		return
	var tw = _detail_tweens.get(side)
	if tw and tw.is_valid():
		tw.kill()
	var ps = panel.size
	var vp = root_node.get_viewport_rect().size
	var px: float = 10.0 if side == "player" else vp.x - ps.x - 10.0
	var py: float = 10.0
	var start_x: float = -ps.x - 20.0 if side == "player" else vp.x + 20.0
	panel.global_position = Vector2(start_x, py)
	var open_tw = panel.create_tween()
	open_tw.tween_property(panel, "global_position:x", px, 0.35) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	_detail_tweens[side] = open_tw

func _open_actor_detail(actor, node: Control, is_player: bool) -> void:
	var side: String = "player" if is_player else "enemy"
	# 同侧至多1个：点击新角色立即关闭同侧旧窗口（不同侧保留），避免动画期间多窗口并存
	_close_detail_panel(side, true)
	if actor == null:
		return
	var panel = _build_detail_panel()
	panel.set_meta("detail_side", side)
	root_node.add_child(panel)
	_detail_panels[side] = panel
	var content: VBoxContainer = panel.get_node("Scroll/VBox")
	var title = "玩家" if is_player else actor.get_name()
	_add_detail_line(content, title, Color(1, 0.9, 0.5), 16)
	var sprite = node.get_node_or_null("Sprite") if node else null
	if sprite and sprite.texture:
		_add_detail_sprite(content, sprite.texture)
	_add_detail_hp_bar(content, actor.current_hp, actor.max_hp)
	_add_detail_line(content, "护甲: %d" % actor.block, Color(0.45, 0.75, 1.0))
	_add_detail_energy_dots(content, actor.energy, actor.max_energy)
	_add_detail_line(content, "槽位: %d" % actor.slots)
	_add_detail_line(content, "速度: %d~%d" % [actor.speed_min, actor.speed_max])
	# 力量显示，敌人无该属性则取 0
	var strength: int = actor.get_strength() if actor.has_method("get_strength") else 0
	_add_detail_line(content, "力量: %d" % strength)
	if actor.buff_manager:
		_add_detail_line(content, "—— 增益/减益 ——", Color(0.75, 0.75, 0.82), 12)
		if actor.buff_manager.buffs.is_empty():
			_add_detail_line(content, "（无）", Color(0.6, 0.6, 0.6), 12)
		for buff in actor.buff_manager.buffs:
			var t = _buff_detail_text(buff)
			if t != "":
				_add_detail_line(content, t)
	_position_detail_panel(panel, side)

func highlight_valid_targets(card: CardData) -> void:
	clear_target_highlights()
	
	if card == null:
		return
	
	var target_type = card.target_type
	
	if target_type == "single_enemy":
		# 高亮敌方骰子（卡牌指向骰子，不是角色）
		_highlight_enemy_dice_for_targeting()
	elif target_type == "all_enemies":
		for enemy_node in current_enemy_nodes.values():
			if enemy_node.has_method("set_highlight_for_target"):
				enemy_node.set_highlight_for_target(true)

func clear_target_highlights() -> void:
	for enemy_node in current_enemy_nodes.values():
		if enemy_node.has_method("set_highlight_for_target"):
			enemy_node.set_highlight_for_target(false)
	
	if _player_slot and _player_slot.has_method("set_highlight_for_target"):
		_player_slot.set_highlight_for_target(false)


## 将卡牌节点从手牌映射中摘出（不释放），交给打出动画接管；避免 hand_changed 重排时释放它
func detach_card_node(card: CardData) -> Control:
	var node = current_hand_cards.get(card)
	if node:
		current_hand_cards.erase(card)
	return node

## 打出失败时把节点放回手牌映射，供后续重排恢复
func reattach_card_node(card: CardData, card_node: Control) -> void:
	current_hand_cards[card] = card_node

## 获取弃牌堆标签的屏幕中心位置（卡牌打出后飞向的终点）
func get_discard_pile_global_pos() -> Vector2:
	if deck_info_node:
		var discard = deck_info_node.get_node_or_null("DiscardPile")
		if discard:
			return discard.get_global_rect().get_center()
	# 兜底：屏幕左下角
	return Vector2(120, root_node.get_viewport_rect().size.y - 60)

func _on_card_drag_started(card: CardData, start_pos: Vector2, card_node: Control) -> void:
	is_dragging = true
	dragging_card = card
	drag_card_node = card_node
	# 新行为：箭头与目标高亮只在 target_mode_started（需要目标的卡牌拖出手牌区后）时显示
	# 拖拽开始时不显示箭头，让卡牌自由跟随鼠标
	clear_target_highlights()
	drag_arrow.hide_arrow()

func _on_card_drag_updated(card: CardData, current_pos: Vector2) -> void:
	if not is_dragging or drag_card_node == null:
		return
	# 只在目标瞄准模式（箭头已可见）时更新箭头与悬停高亮
	# 避免普通拖拽时 set_points 重新显示箭头
	if drag_arrow.is_visible:
		# 起点取卡片**上沿中点**：从正中心出发会压过卡面文字
		var card_top = drag_card_node.global_position + Vector2(drag_card_node.size.x * 0.5, 0)
		drag_arrow.set_points(card_top, current_pos)
		var hover_target = _get_target_at_position(current_pos)
		_apply_drag_arrow_target(hover_target)
		_update_hover_highlight(hover_target)

## 拖卡瞄准态：把锁定框套到当前悬停目标的外缘 +4px。
## 绘制只用 PixelStyle.draw_target_bracket() 那一份实现（和骰子箭头同源）。
func _apply_drag_arrow_target(hover_target) -> void:
	var node: Control = null
	if hover_target is Dictionary and hover_target.get("type") == "enemy_dice":
		var bar = _enemy_dice_bars.get(hover_target.get("enemy_index"))
		if bar:
			var nodes: Array = bar.get("nodes", [])
			var si: int = hover_target.get("slot_index", -1)
			if si >= 0 and si < nodes.size() and nodes[si] and is_instance_valid(nodes[si]):
				node = nodes[si]
	elif hover_target is Object:
		node = current_enemy_nodes.get(hover_target)
		if node == null and hover_target == player_manager:
			node = _player_slot
	if node == null:
		drag_arrow.set_target(Vector2.INF, Vector2.ZERO)
		return
	drag_arrow.set_target(node.global_position + node.size * 0.5, node.size)

func _on_card_drag_ended(card: CardData, end_pos: Vector2) -> void:
	# 即使非拖拽（如选中→瞄准→释放），也先检查目标并装载
	var target = _get_target_at_position(end_pos)
	if target:
		# 拖拽到敌方骰子：装载到玩家骰子 + 选敌方骰子作为目标
		if target is Dictionary and target.get("type") == "enemy_dice":
			var bc = _get_battle_controller()
			if bc and bc.state_machine.is_player_select() and has_active_dice():
				var play_result: Dictionary = bc.request_play_card(card, -1, drag_card_node)
				if play_result.get("ok", false):
					if _awaiting_dice_target >= 0:
						bc.request_select_target(target.enemy_index, target.slot_index)
			else:
				if drag_card_node and drag_card_node.has_method("reset_position"):
					drag_card_node.reset_position()
			_clear_drag_state()
			return
		card_dropped.emit(card, target)
		_clear_drag_state()
		return
	if not is_dragging:
		# 非拖拽且无目标：恢复卡牌位置
		if drag_card_node and is_instance_valid(drag_card_node) and drag_card_node.has_method("reset_position"):
			drag_card_node.reset_position()
		_clear_drag_state()
		ensure_cards_layout_state()
		return
	# 拖拽释放且无目标
	if dragging_card and not _card_select_active:
		var needs_target = dragging_card.target_type == "single_enemy" or dragging_card.target_type == "single_ally"
		if not needs_target and drag_card_node and drag_card_node.drag_exited_hand:
			card_played.emit(card, null)
		if drag_card_node and drag_card_node.has_method("reset_position"):
			drag_card_node.reset_position()
		_clear_drag_state()
		ensure_cards_layout_state()
	else:
		if drag_card_node and drag_card_node.has_method("reset_position"):
			drag_card_node.reset_position()
		_clear_drag_state()
		ensure_cards_layout_state()

## 统一清理拖拽状态：隐藏箭头、取消高亮、清空拖拽引用
func _clear_drag_state() -> void:
	is_dragging = false
	drag_arrow.hide_arrow()
	clear_target_highlights()
	dragging_card = null
	drag_card_node = null

func _get_target_at_position(pos: Vector2):
	# 先检查敌方骰子（卡牌指向骰子）
	for enemy_idx in _enemy_dice_bars.keys():
		var bar_data = _enemy_dice_bars[enemy_idx]
		var nodes: Array = bar_data.get("nodes", [])
		for slot_idx in nodes.size():
			var dice_node = nodes[slot_idx]
			if dice_node and is_instance_valid(dice_node):
				var rect = Rect2(dice_node.global_position, dice_node.size)
				if rect.has_point(pos):
					return {"type": "enemy_dice", "enemy_index": enemy_idx, "slot_index": slot_idx}
	for enemy in current_enemy_nodes:
		var enemy_node = current_enemy_nodes[enemy]
		var rect = Rect2(enemy_node.global_position, enemy_node.size)
		if rect.has_point(pos):
			return enemy
	
	if _player_slot and is_instance_valid(_player_slot):
		var player_rect = Rect2(_player_slot.global_position, _player_slot.size)
		if player_rect.has_point(pos):
			return player_manager
	
	return null

func _update_hover_highlight(hover_target) -> void:
	# hover_target 可能是 Dictionary（敌方骰子）、Object（EnemyUnit/PlayerManager）或 null
	# Dictionary 类型时不与 Object 比较（避免 Invalid operands 'Object' and 'Dictionary' 错误）
	var target_is_obj: bool = hover_target is Object
	for enemy in current_enemy_nodes:
		var enemy_node = current_enemy_nodes[enemy]
		if enemy_node.has_method("set_highlight_for_target"):
			enemy_node.set_highlight_for_target(target_is_obj and enemy == hover_target)
	
	if _player_slot and _player_slot.has_method("set_highlight_for_target"):
		_player_slot.set_highlight_for_target(target_is_obj and hover_target == player_manager)


func _on_card_cancelled(card: CardData) -> void:
	if is_dragging:
		_clear_drag_state()
	
	card_cancelled.emit(card)
	ensure_cards_layout_state()

func _on_target_mode_started(card: CardData) -> void:
	is_dragging = true
	dragging_card = card
	drag_card_node = current_hand_cards.get(card)
	
	highlight_valid_targets(card)
	drag_arrow.show_arrow()

func _on_target_mode_ended(_card: CardData) -> void:
	_clear_drag_state()
	ensure_cards_layout_state()

## 目标瞄准模式暂停：鼠标回到手牌区域，恢复为拖拽模式
## 隐藏箭头与高亮，但保持 is_dragging=true 和 dragging_card 不变（不重排手牌）
func _on_target_mode_paused(_card: CardData) -> void:
	drag_arrow.hide_arrow()
	clear_target_highlights()

func ensure_cards_layout_state() -> void:
	for card in current_hand_cards:
		var card_node = current_hand_cards[card]
		if card_node and card_node.has_method("restore_to_layout_state"):
			card_node.restore_to_layout_state()
	
	if last_hand.size() > 0:
		update_hand_display(last_hand)


func is_card_select_active() -> bool:
	return _card_select_active

func get_card_node(card: CardData) -> Control:
	return current_hand_cards.get(card)

func enter_card_select_mode(prompt: String, min_select: int, max_select: int, callback: Callable, show_cancel: bool = true, auto_confirm: bool = false) -> void:
	_card_select_active = true
	_card_select_min = min_select
	_card_select_max = max_select
	_card_selected_cards.clear()
	_card_select_callback = callback
	_card_select_auto_confirm = auto_confirm
	
	var bar = HBoxContainer.new()
	bar.name = "CardSelectBar"
	bar.add_theme_constant_override("separation", 12)
	bar.alignment = BoxContainer.ALIGNMENT_CENTER
	bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	bar.offset_top = 10
	bar.offset_bottom = 50
	root_node.add_child(bar)
	_card_select_staging = bar
	
	var bg = ColorRect.new()
	bg.color = Color(0, 0, 0, 0.5)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bar.add_child(bg)
	
	var inner = HBoxContainer.new()
	inner.name = "InnerHBox"
	inner.set_anchors_preset(Control.PRESET_FULL_RECT)
	inner.add_theme_constant_override("separation", 12)
	inner.alignment = BoxContainer.ALIGNMENT_CENTER
	bar.add_child(inner)
	
	_card_select_info_label = Label.new()
	_card_select_info_label.text = prompt
	_card_select_info_label.add_theme_font_size_override("font_size", PixelStyle.FONT_BODY)
	_card_select_info_label.add_theme_color_override("font_color", PixelStyle.GOLD_L)
	inner.add_child(_card_select_info_label)
	
	if not auto_confirm:
		_card_select_confirm_btn = Button.new()
		_card_select_confirm_btn.text = "确认"
		_card_select_confirm_btn.custom_minimum_size = Vector2(100, 32)
		_card_select_confirm_btn.pressed.connect(_on_card_select_confirm)
		inner.add_child(_card_select_confirm_btn)
		UIStyle.attach_button_anim(_card_select_confirm_btn)
	
	if show_cancel:
		var cancel_btn = Button.new()
		cancel_btn.name = "CancelBtn"
		cancel_btn.text = "跳过"
		cancel_btn.custom_minimum_size = Vector2(100, 32)
		cancel_btn.pressed.connect(_on_card_select_cancel)
		inner.add_child(cancel_btn)
		UIStyle.attach_button_anim(cancel_btn)
	
	_update_card_select_ui()
	
	if end_turn_button:
		end_turn_button.disabled = true
	
	for card in current_hand_cards:
		var card_node = current_hand_cards[card]
		if card_node:
			if card_node.has_signal("card_clicked") and not card_node.card_clicked.is_connected(_on_card_select_card_clicked):
				card_node.card_clicked.connect(_on_card_select_card_clicked)
			if card_node.has_method("set") and "is_select_mode" in card_node:
				card_node.is_select_mode = true
			card_node.mouse_filter = Control.MOUSE_FILTER_STOP



func _on_card_select_card_clicked(card: CardData) -> void:
	if not _card_select_active:
		return
	_toggle_card_selection(card)

func _toggle_card_selection(card: CardData) -> void:
	if card in _card_selected_cards:
		_card_selected_cards.erase(card)
		_deselect_card(card)
	else:
		if _card_selected_cards.size() >= _card_select_max:
			return
		_card_selected_cards.append(card)
		_select_card(card)
	_update_card_select_ui()
	# 选中即确认：达到最少选择数立即提交（弃牌攻击选中 1 张即弃）
	if _card_select_auto_confirm and _card_selected_cards.size() >= _card_select_min:
		_on_card_select_confirm()

func _select_card(card: CardData) -> void:
	var card_node = current_hand_cards.get(card)
	if card_node == null:
		return
	# 位置由 _reposition_selected_cards 统一重排，这里只负责选中态的视觉反馈
	var tween = card_node.create_tween()
	tween.set_parallel(true)
	tween.tween_property(card_node, "modulate", Color(1, 0.88, 0.5, 1), 0.15)
	tween.tween_property(card_node, "scale", Vector2(1.1, 1.1), 0.15).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	tween.tween_property(card_node, "rotation_degrees", 0.0, 0.15)
	tween.tween_property(card_node, "z_index", 50, 0.0)
	_reposition_selected_cards()

func _reposition_selected_cards() -> void:
	if _card_selected_cards.size() == 0:
		return
	var first_node = current_hand_cards.get(_card_selected_cards[0])
	if first_node == null:
		return
	var vp_size = first_node.get_viewport_rect().size
	var parent = first_node.get_parent()
	var total = _card_selected_cards.size()
	var card_w = first_node.size.x
	var spacing = card_w + 20
	var total_width = total * spacing
	var center_y = vp_size.y * 0.65 - first_node.size.y / 2.0
	
	for i in range(total):
		var card = _card_selected_cards[i]
		var card_node = current_hand_cards.get(card)
		if card_node == null:
			continue
		var offset_x = -total_width / 2.0 + i * spacing + spacing / 2.0 - card_node.size.x / 2.0
		var center_x = vp_size.x / 2.0 + offset_x
		var center_local: Vector2
		if parent:
			center_local = Vector2(center_x - parent.global_position.x, center_y - parent.global_position.y)
		else:
			center_local = Vector2(center_x, center_y)
		var tween = card_node.create_tween()
		tween.set_parallel(true)
		tween.tween_property(card_node, "position", center_local, 0.15).set_ease(Tween.EASE_OUT)
		tween.tween_property(card_node, "rotation_degrees", 0.0, 0.1)

func _deselect_card(card: CardData) -> void:
	var card_node = current_hand_cards.get(card)
	if card_node == null:
		return
	var target_rotation = card_node.original_rotation if "original_rotation" in card_node else 0.0
	var tween = card_node.create_tween()
	tween.set_parallel(true)
	tween.tween_property(card_node, "position", card_node.original_position, 0.2).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	tween.tween_property(card_node, "modulate", Color.WHITE, 0.2)
	tween.tween_property(card_node, "scale", card_node.original_scale, 0.2).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	tween.tween_property(card_node, "rotation_degrees", target_rotation, 0.2)
	tween.tween_property(card_node, "z_index", 0, 0.0)
	_reposition_selected_cards()

func _update_card_select_ui() -> void:
	if _card_select_info_label:
		var count = _card_selected_cards.size()
		_card_select_info_label.text = "已选 %d / %d（至少%d张）" % [count, _card_select_max, _card_select_min]
	
	if _card_select_confirm_btn:
		_card_select_confirm_btn.disabled = _card_selected_cards.size() < _card_select_min

func _on_card_select_confirm() -> void:
	if _card_selected_cards.size() < _card_select_min:
		return
	
	var selected = _card_selected_cards.duplicate()
	_exit_card_select_mode()
	
	if _card_select_callback.is_valid():
		_card_select_callback.call(selected)


func _on_card_select_cancel() -> void:
	_card_selected_cards.clear()
	for card in current_hand_cards:
		_deselect_card(card)
	
	if _card_select_min == 0:
		_on_card_select_confirm()
	else:
		_exit_card_select_mode()

func _exit_card_select_mode() -> void:
	_card_select_active = false
	

	if end_turn_button:
		end_turn_button.disabled = false
	
	for card in current_hand_cards:
		var card_node = current_hand_cards[card]
		if card_node:
			if card_node.has_signal("card_clicked") and card_node.card_clicked.is_connected(_on_card_select_card_clicked):
				card_node.card_clicked.disconnect(_on_card_select_card_clicked)
			if card_node.has_method("set") and "is_select_mode" in card_node:
				card_node.is_select_mode = false
	
	if _card_select_staging and is_instance_valid(_card_select_staging):
		_card_select_staging.queue_free()
	_card_select_staging = null
	_card_select_confirm_btn = null
	_card_select_auto_confirm = false
	_card_select_info_label = null
	_card_selected_cards.clear()
## ==========================================
## B4: 新流程UI方法
## ==========================================


## 设置回合按钮文字和可用状态（新流程用）
func show_end_turn_button(text: String, enabled: bool) -> void:
	if end_turn_button:
		end_turn_button.text = text
		end_turn_button.disabled = not enabled

## 对拼演出（三段）入口：段1 拼点 / 段2 判定 / 段3 伤害落地。
## 返回演出句柄，由 battle_controller._resolve_clash_pair() 按段 await —— 段间要插
## clash.main / 护甲 / 伤害 / 相减，不能在 UI 里一次演完（结算顺序不许动）。
## clash_entries：调用方先算后播预演好的面板条目（空 = 不建对拼面板）。
## 实现见 scripts/ui/clash_show.gd（本文件 >500 行，不再往里加新功能）。
func begin_clash_resolve_animation(card_a: CardData, card_b: CardData, is_player_a: bool, is_player_b: bool, slot_a: int, slot_b: int, enemy_idx_a: int = -1, enemy_idx_b: int = -1, clash_entries: Array = []):
	var show = ClashShowScript.new(self)
	show.setup(card_a, card_b, is_player_a, is_player_b, slot_a, slot_b, enemy_idx_a, enemy_idx_b, clash_entries)
	return show

## 单张结算动画：卡牌从骰子飞入屏幕中央、停一拍、淡出。
## 来源不再贴卡（旧的散来源框已删，见 doc/ui-design-concerns.md C-25）；来源统一由对拼的右侧钩子面板显示。
func show_resolve_animation(card: CardData, is_player: bool, slot_index: int, enemy_index: int = -1) -> void:
	var card_node: Control = null
	var is_temp = false
	if is_player and slot_index >= 0 and slot_index < _dice_card_nodes.size():
		card_node = _dice_card_nodes[slot_index]
	if card_node == null or not is_instance_valid(card_node):
		if not is_player and enemy_index >= 0:
			var bar_data = _enemy_dice_bars.get(enemy_index)
			if bar_data and slot_index >= 0 and slot_index < bar_data.card_nodes.size():
				card_node = bar_data.card_nodes[slot_index]
	if card_node == null or not is_instance_valid(card_node):
		card_node = _create_card_node(card)
		if card_node:
			root_node.add_child(card_node)
			is_temp = true
	if card_node == null or not is_instance_valid(card_node):
		return

	card_node.visible = true
	card_node.z_index = 500
	card_node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card_node.rotation_degrees = 0.0
	if card_node.size.x < 1 or card_node.size.y < 1:
		card_node.size = card_node.get_combined_minimum_size()
	if card_node.size.x < 1 or card_node.size.y < 1:
		card_node.size = Vector2(160, 210)
	var vp = root_node.get_viewport_rect().size
	var card_scale := HandLayoutPresets.RESOLVE_SINGLE_SCALE   # 0.5 的整数倍（口径在 hand_layout_presets.gd）
	var card_size = card_node.size * card_scale
	card_node.pivot_offset = Vector2(card_node.size.x / 2, card_node.size.y / 2)
	var desired_pos = Vector2(vp.x * 0.5 - card_size.x / 2, vp.y * 0.5 - card_size.y / 2)
	var target_gp = desired_pos


	# 飞入动画起点：卡牌当前位置（骰子上），若无效则从屏幕底部飞入
	var start_gp = card_node.global_position
	if start_gp.distance_to(target_gp) < 10:
		start_gp = Vector2(vp.x * 0.5 - card_node.size.x * 0.075, vp.y + 50)
	var start_scale = card_node.scale if card_node.scale.x > 0.01 else Vector2(0.15, 0.15)
	card_node.global_position = start_gp
	card_node.scale = start_scale
	card_node.modulate.a = 0.0

	# 飞入 + 停留 + 淡出
	var tw = root_node.create_tween()
	tw.set_parallel(true)
	tw.tween_property(card_node, "global_position", target_gp, 0.3).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(card_node, "scale", Vector2(card_scale, card_scale), 0.3).set_ease(Tween.EASE_OUT)
	tw.tween_property(card_node, "modulate:a", 1.0, 0.2)
	tw.set_parallel(false)
	tw.tween_interval(0.8)
	tw.tween_property(card_node, "modulate:a", 0.0, 0.15)
	await tw.finished
	if is_temp and is_instance_valid(card_node):
		card_node.queue_free()
	elif is_instance_valid(card_node):
		card_node.visible = false

## 像素小框（深底 + 金色描边）：钩子日志面板用（旧的散来源框已删，见 C-25）
func create_pixel_panel() -> PanelContainer:
	var panel = PanelContainer.new()
	var style = StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.09, 0.13, 0.95)
	style.border_width_left = 2
	style.border_width_top = 2
	style.border_width_right = 2
	style.border_width_bottom = 2
	style.border_color = Color(0.7, 0.6, 0.3, 0.9)
	style.set_corner_radius_all(6)
	style.content_margin_left = 8
	style.content_margin_top = 6
	style.content_margin_right = 8
	style.content_margin_bottom = 6
	panel.add_theme_stylebox_override("panel", style)
	return panel


## 显示敌人出牌意图（同时出牌模式下）
## 已取消底部意图卡牌显示（不适配多个骰子情形），敌人出牌通过骰子装载的卡牌悬浮预览查看
func show_enemy_intent(enemy_idx: int, plays: Array) -> void:
	# 先清除该敌人旧的意图箭头
	_clear_enemy_intent_arrows(enemy_idx)
	# 等待两帧让骰子栏布局完成后再创建箭头，避免global_position为(0,0)
	await root_node.get_tree().process_frame
	await root_node.get_tree().process_frame
	var arrows: Array = []
	for play in plays:
		var td = play.get("target_dice", null)
		if td == null or not td.get("is_player", false):
			continue
		var enemy_slot: int = play.slot_index
		var player_slot: int = td.slot_index
		var arrow = _create_enemy_intent_arrow(enemy_idx, enemy_slot, player_slot)
		if arrow:
			arrows.append(arrow)
	_enemy_intent_arrows[enemy_idx] = arrows


## 清除所有敌人意图显示
func clear_all_enemy_intents() -> void:
	for enemy_idx in _enemy_intent_arrows.keys():
		_clear_enemy_intent_arrows(enemy_idx)
	_enemy_intent_arrows.clear()
	_clear_all_clash_arrows()

## 清除指定敌人的意图箭头
func _clear_enemy_intent_arrows(enemy_idx: int) -> void:
	var arrows = _enemy_intent_arrows.get(enemy_idx)
	if arrows:
		for arrow in arrows:
			if arrow and is_instance_valid(arrow):
				arrow.queue_free()
	_enemy_intent_arrows.erase(enemy_idx)

## 清除指定玩家骰子的对拼连线，并恢复被隐藏的DragArrow
func _clear_clash_arrow(player_slot: int) -> void:
	var clash = _clash_arrows.get(player_slot)
	if clash and is_instance_valid(clash):
		clash.queue_free()
	_clash_arrows.erase(player_slot)
	# 恢复被此对拼隐藏的玩家DragArrow
	var p_arrow = _dice_target_arrows[player_slot] if player_slot < _dice_target_arrows.size() else null
	if p_arrow and is_instance_valid(p_arrow) and p_arrow.get_meta("hidden_by_clash", false):
		p_arrow.visible = true
		p_arrow.set_meta("hidden_by_clash", false)
	# 恢复被此对拼隐藏的敌方DragArrow
	for enemy_idx in _enemy_intent_arrows.keys():
		var arrows = _enemy_intent_arrows[enemy_idx]
		for ea in arrows:
			if ea and is_instance_valid(ea) and ea.get_meta("hidden_by_clash", false) and ea.get_meta("player_slot", -1) == player_slot:
				ea.visible = true
				ea.set_meta("hidden_by_clash", false)

## 清除所有对拼连线
func _clear_all_clash_arrows() -> void:
	for ps in _clash_arrows.keys():
		var clash = _clash_arrows[ps]
		if clash and is_instance_valid(clash):
			clash.queue_free()
	_clash_arrows.clear()

## 收集所有连线节点（DragArrow + 对拼箭头）
func _get_all_arrows() -> Array:
	var arrows: Array = []
	for a in _dice_target_arrows:
		if a and is_instance_valid(a):
			arrows.append(a)
	for enemy_idx in _enemy_intent_arrows:
		for a in _enemy_intent_arrows[enemy_idx]:
			if a and is_instance_valid(a):
				arrows.append(a)
	for ps in _clash_arrows:
		var c = _clash_arrows[ps]
		if c and is_instance_valid(c):
			arrows.append(c)
	return arrows

## 判断连线是否与指定骰子相关
func _is_arrow_related_to_dice(arrow: Control, is_enemy: bool, enemy_idx: int, slot: int) -> bool:
	if not arrow or not is_instance_valid(arrow):
		return false
	var a_player_slot: int = arrow.get_meta("player_slot", -1)
	var a_enemy_idx: int = arrow.get_meta("enemy_idx", -1)
	var a_enemy_slot: int = arrow.get_meta("enemy_slot", -1)
	if is_enemy:
		return a_enemy_idx == enemy_idx and a_enemy_slot == slot
	else:
		return a_player_slot == slot

## 更新所有连线可见性：平时隐藏，悬浮/选中骰子时显示相关连线
func _update_arrow_visibility() -> void:
	for arrow in _get_all_arrows():
		if arrow.get_meta("hidden_by_clash", false):
			arrow.visible = false
			continue
		var show := false
		if _hovered_dice != null:
			if _is_arrow_related_to_dice(arrow, _hovered_dice.is_enemy, _hovered_dice.enemy_idx, _hovered_dice.slot):
				show = true
		if not show and _active_dice_index >= 0:
			if _is_arrow_related_to_dice(arrow, false, -1, _active_dice_index):
				show = true
		arrow.visible = show
	_rebuild_arrows()

## 箭头子系统唯一几何入口：每帧从"来源骰子/目标骰子节点"重建所有箭头。
## 端点和起点统一到骰子六边形最上方顶点（同点收束、无间隔）；箭头头沿曲线切线。
## 同目标按 (来源 y 近→远, 同 y 按 x 升序) 分 lane；曲率 fan 随 x 单调，曲线嵌套不交叉。
## lane 排序：按来源 x 升序（同 x 时按 y）。
## 来源点单侧时，fan 偏移随 x 单调 → 曲线嵌套、不交叉；按 y 排会在混合深度时交叉。
func _arrow_lane_less(a, b) -> bool:
	var ax: float = Vector2(a[1]).x
	var bx: float = Vector2(b[1]).x
	if absf(ax - bx) > 0.5:
		return ax < bx
	return Vector2(a[1]).y < Vector2(b[1]).y


func _rebuild_arrows() -> void:
	var groups := {}
	for arrow in _get_all_arrows():
		if arrow == null or not is_instance_valid(arrow):
			continue
		var info := _resolve_arrow(arrow)
		if info.is_empty():
			continue
		var key: String = info.key
		if not groups.has(key):
			groups[key] = {"target": info.target, "size": info.size, "arrows": []}
		groups[key].arrows.append([arrow, info.source, info.source_size])
	for key in groups.keys():
		var g = groups[key]
		var arr: Array = g.arrows
		var target: Vector2 = g.target
		var tsize: Vector2 = g.size
		var n := arr.size()
		# lane 顺序：按来源 x 升序——fan 随 x 单调，曲线嵌套不交叉（按 y 排会在混合深度时交叉）
		arr.sort_custom(func(x, y): return _arrow_lane_less(x, y))
		var avg := Vector2.ZERO
		for it in arr:
			avg += Vector2(it[1])
		avg /= float(n)
		for i in n:
			var a = arr[i][0]
			var src: Vector2 = arr[i][1]
			var ssize: Vector2 = arr[i][2]
			# 起点/终点统一到六边形最上方顶点：所有箭头在同一点重合，不留间隔
			a.start_pos = src + Vector2(0.0, -ssize.y * 0.5)
			a.end_pos = target + Vector2(0.0, -tsize.y * 0.5)
			# 箭头头始终指向骰子中心
			a.head_dir = Vector2.ZERO   # 头沿曲线切线：线指到哪、头就朝哪，不再单独扭一个角度
			# 曲率：近的更低、远的更高；和端口同向，形成扇形而不是平移
			# 扇形方向：x 升序的 lane 里，最左的来源弧最高（控制点更靠上），最右的弧最低——嵌套不交叉
			a.fan_offset = Vector2(0.0, (float(i) - (n - 1) * 0.5) * 36.0)
			a.queue_redraw()


## 解析一条箭头的来源/目标骰子：返回 {key,target,size,source,source_size}
func _resolve_arrow(arrow) -> Dictionary:
	var ps := int(arrow.get_meta("player_slot", -1))
	var ei := int(arrow.get_meta("enemy_idx", -1))
	var es := int(arrow.get_meta("enemy_slot", -1))
	var bar = _enemy_dice_bars.get(ei)
	if bar == null:
		return {}
	var nodes: Array = bar.get("nodes", [])
	if es < 0 or es >= nodes.size() or not is_instance_valid(nodes[es]):
		return {}
	var e_node = nodes[es]
	var e_center: Vector2 = e_node.global_position + e_node.size * 0.5
	if arrow.get_meta("ends_at_player", false):
		if ps < 0 or ps >= _dice_nodes.size() or not is_instance_valid(_dice_nodes[ps]):
			return {}
		var p_node = _dice_nodes[ps]
		return {
			"key": "P:%d" % ps,
			"target": p_node.global_position + p_node.size * 0.5,
			"size": p_node.size,
			"source": e_center,
			"source_size": e_node.size,
		}
	if ps < 0 or ps >= _dice_nodes.size() or not is_instance_valid(_dice_nodes[ps]):
		return {}
	var p2 = _dice_nodes[ps]
	return {
		"key": "E:%d:%d" % [ei, es],
		"target": e_center,
		"size": e_node.size,
		"source": p2.global_position + p2.size * 0.5,
		"source_size": p2.size,
	}

## 创建敌人骰子→玩家骰子的意图连线
func _create_enemy_intent_arrow(enemy_idx: int, enemy_slot: int, player_slot: int) -> DragArrow:
	var bar_data = _enemy_dice_bars.get(enemy_idx)
	if bar_data == null:
		return null
	var enemy_nodes: Array = bar_data.get("nodes", [])
	if enemy_slot >= enemy_nodes.size() or not is_instance_valid(enemy_nodes[enemy_slot]):
		return null
	if player_slot < 0 or player_slot >= _dice_nodes.size() or not is_instance_valid(_dice_nodes[player_slot]):
		return null
	var e_node = enemy_nodes[enemy_slot]
	var p_node = _dice_nodes[player_slot]
	var e_center: Vector2 = e_node.global_position + e_node.size * 0.5
	var p_center: Vector2 = p_node.global_position + p_node.size * 0.5
	# 敌方意图箭头同样退到六边形外缘 + 4px
	var start_pos := _hex_gap_point(e_center, e_node.size, p_center, ARROW_HEX_GAP)
	var end_pos := _hex_gap_point(p_center, p_node.size, e_center, ARROW_HEX_GAP)
	var e_speeds: Array = bar_data.get("speeds", [])
	var e_speed: int = e_speeds[enemy_slot] if enemy_slot < e_speeds.size() else 1
	# 检测双向对拼：玩家骰子也指向此敌方骰子 → 用一整条对拼箭头替代两个DragArrow
	var p_target = _dice_targets[player_slot] if player_slot < _dice_targets.size() else null
	if p_target != null and p_target.get("enemy_index") == enemy_idx and p_target.get("slot_index") == enemy_slot:
		# 隐藏已存在的玩家DragArrow（不销毁，对拼箭头清除后可恢复）
		var p_arrow = _dice_target_arrows[player_slot] if player_slot < _dice_target_arrows.size() else null
		if p_arrow and is_instance_valid(p_arrow):
			p_arrow.visible = false
			p_arrow.set_meta("hidden_by_clash", true)
		_clear_clash_arrow(player_slot)
		var clash = PixelArrow.new()
		clash.set_clash(true, PixelStyle.ARROW_BLUE, PixelStyle.ARROW_RED)
		_arrow_layer().add_child(clash)
		clash.set_points(end_pos, start_pos)
		clash.set_target(p_center, p_node.size)
		clash.set_meta("player_slot", player_slot)
		clash.set_meta("enemy_idx", enemy_idx)
		clash.set_meta("enemy_slot", enemy_slot)
		clash.set_meta("clash", true)
		_clash_arrows[player_slot] = clash
		# 仍创建敌方DragArrow但隐藏（保留引用，对拼箭头清除后恢复显示）
		var arrow_hidden = PixelArrow.new()
		_arrow_layer().add_child(arrow_hidden)
		arrow_hidden.start_pos = start_pos
		arrow_hidden.end_pos = end_pos
		arrow_hidden.end_center = p_center
		arrow_hidden.end_size = p_node.size
		arrow_hidden.is_visible = true
		arrow_hidden.set_color(PixelStyle.ARROW_RED)
		arrow_hidden.is_dashed = true        ## 敌方箭头 = 静态虚线（替代旧的 1px 脉动，不闪）
		arrow_hidden.set_meta("enemy_idx", enemy_idx)
		arrow_hidden.set_meta("enemy_slot", enemy_slot)
		arrow_hidden.set_meta("player_slot", player_slot)
		arrow_hidden.set_meta("ends_at_player", true)
		arrow_hidden.set_meta("hidden_by_clash", true)
		arrow_hidden.visible = false
		arrow_hidden.queue_redraw()
		_update_arrow_visibility()
		return arrow_hidden
	# 检测单向拦截：敌人骰子B指向玩家骰子C，存在另一玩家骰子A（A≠C）指向敌人骰子B，且A速度>B速度
	# 拦截时B转火打A，B→C连线隐藏，A↔B对拼连线由_update_dice_target_arrow(A)或此处负责创建
	var interceptor_slot: int = -1
	for a_slot in range(_dice_targets.size()):
		if a_slot == player_slot:
			continue
		var a_target = _dice_targets[a_slot]
		if a_target == null:
			continue
		if a_target.get("enemy_index") == enemy_idx and a_target.get("slot_index") == enemy_slot:
			var a_speed: int = _dice_speeds[a_slot] if a_slot < _dice_speeds.size() else 1
			if a_speed > e_speed:
				interceptor_slot = a_slot
				break
	if interceptor_slot >= 0:
		# 确保A↔B的对拼箭头存在（可能已由_update_dice_target_arrow(A)创建）
		var existing_clash = _clash_arrows.get(interceptor_slot)
		if not existing_clash or not is_instance_valid(existing_clash):
			var a_start_pos = _dice_nodes[interceptor_slot].global_position + _dice_nodes[interceptor_slot].size * 0.5
			var clash = PixelArrow.new()
			clash.set_clash(true, PixelStyle.ARROW_BLUE, PixelStyle.ARROW_RED)
			_arrow_layer().add_child(clash)
			clash.set_points(a_start_pos, start_pos)
			clash.set_target(e_center, e_node.size)
			clash.set_meta("player_slot", interceptor_slot)
			clash.set_meta("enemy_idx", enemy_idx)
			clash.set_meta("enemy_slot", enemy_slot)
			clash.set_meta("clash", true)
			_clash_arrows[interceptor_slot] = clash
		# 创建B→C的DragArrow但隐藏（B转火后B→C不显示，保留引用以便拦截解除时恢复）
		var arrow_i = PixelArrow.new()
		_arrow_layer().add_child(arrow_i)
		arrow_i.start_pos = start_pos
		arrow_i.end_pos = end_pos
		arrow_i.end_center = p_center
		arrow_i.end_size = p_node.size
		arrow_i.is_visible = true
		arrow_i.set_color(PixelStyle.ARROW_RED)
		arrow_i.is_dashed = true
		arrow_i.set_meta("enemy_idx", enemy_idx)
		arrow_i.set_meta("enemy_slot", enemy_slot)
		arrow_i.set_meta("player_slot", player_slot)
		arrow_i.set_meta("ends_at_player", true)
		arrow_i.set_meta("hidden_by_clash", true)
		arrow_i.visible = false
		arrow_i.queue_redraw()
		_update_arrow_visibility()
		return arrow_i
	# 单向指向：创建敌方DragArrow（红色 + 静态虚线）
	var arrow = PixelArrow.new()
	_arrow_layer().add_child(arrow)
	arrow.start_pos = start_pos
	arrow.end_pos = end_pos
	arrow.end_center = p_center
	arrow.end_size = p_node.size
	arrow.arc_ratio = _arc_ratio_clearing(start_pos, end_pos, e_center, p_center)
	arrow.is_visible = true
	arrow.set_color(PixelStyle.ARROW_RED)
	arrow.is_dashed = true
	arrow.set_meta("enemy_idx", enemy_idx)
	arrow.set_meta("enemy_slot", enemy_slot)
	arrow.set_meta("player_slot", player_slot)
	arrow.set_meta("ends_at_player", true)
	arrow.queue_redraw()
	_update_arrow_visibility()
	return arrow

## 更新能量显示（圆点UI：亮=可用, 灰=本回合已用, 暗=不可用）
func update_energy_display(available: int, maximum: int, used: int = 0) -> void:
	_ensure_player_slot()
	if _player_slot and is_instance_valid(_player_slot):
		_player_slot.update_energy(available, maximum, used)

func _create_energy_dot(state: String) -> Control:
	var dot = Panel.new()
	var style = StyleBoxFlat.new()
	match state:
		"lit":
			style.bg_color = Color(0.95, 0.8, 0.3, 1.0)
			style.border_color = Color(1.0, 0.9, 0.5, 0.8)
		"used":
			style.bg_color = Color(0.4, 0.4, 0.45, 1.0)
		"dark":
			style.bg_color = Color(0.15, 0.15, 0.2, 1.0)
	style.set_corner_radius_all(3)
	style.border_width_top = 1
	style.border_width_bottom = 1
	style.border_width_left = 1
	style.border_width_right = 1
	dot.add_theme_stylebox_override("panel", style)
	dot.custom_minimum_size = Vector2(7, 7)
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return dot

## 更新槽位/速度显示（常态不显示，仅详细信息框使用）
func update_slots_display(slots: int, speeds: Array) -> void:
	pass
