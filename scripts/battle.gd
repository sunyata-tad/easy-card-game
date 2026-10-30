## 战斗场景脚本：挂载到 BattleScene.tscn 的根 Control 节点上。
## 负责创建 BattleController、接收数据、处理战斗结束和弃牌阶段。
extends Control

const RELIC_LIST_PANEL := preload("res://scenes/RelicListPanel.tscn")
const ScreenShakeScript := preload("res://scripts/battle/screen_shake.gd")

var battle_controller: BattleController  ## 战斗核心控制器
var screen_shake: Node = null             ## 屏幕震动器
var battle_stats: Dictionary = {         ## 本场战斗统计
	"damage_dealt": 0,
	"cards_played": 0
}
var is_initialized: bool = false         ## 是否已初始化（防止重复初始化）
var _victory_continue_btn: Button = null   ## 战斗胜利继续按钮（过渡用）
var _defeat_retry_btn: Button = null      ## 战斗失败重试按钮（过渡用）

func _ready():
	_setup_exit_button()
	_setup_screen_shake()

func _setup_screen_shake():
	screen_shake = ScreenShakeScript.new()
	screen_shake.setup(self)
	add_child(screen_shake)

func _setup_exit_button():
	var exit_button = get_node_or_null("ExitButton")
	if exit_button:
		exit_button.pressed.connect(_on_exit_pressed)
		UIStyle.attach_button_anim(exit_button)

## 测试辅助：秒杀敌人按钮（仅 test_mode 战斗显示）
func _setup_kill_enemies_button():
	var kill_btn := Button.new()
	kill_btn.name = "KillEnemiesButton"
	kill_btn.text = "秒杀敌人"
	kill_btn.position = Vector2(10, 10)
	kill_btn.custom_minimum_size = Vector2(100, 30)
	kill_btn.pressed.connect(_on_kill_enemies_pressed)
	add_child(kill_btn)
	UIStyle.attach_button_anim(kill_btn)

func _on_kill_enemies_pressed():
	if battle_controller and battle_controller.enemy_system:
		for enemy in battle_controller.enemy_system.get_alive_enemies():
			enemy.take_damage(99999)

## 遗物按钮：点击弹出持有遗物列表，悬浮查看详细效果（替代直接显示遗物名字）
func _setup_relic_button():
	var relic_btn := Button.new()
	relic_btn.name = "RelicButton"
	relic_btn.text = "遗物"
	relic_btn.position = Vector2(120, 10)
	relic_btn.custom_minimum_size = Vector2(100, 30)
	relic_btn.pressed.connect(_show_relic_popup)
	add_child(relic_btn)
	UIStyle.attach_button_anim(relic_btn)

## 弹出持有遗物列表：悬浮查看详细效果（复用通用面板，适配任意数量遗物）
func _show_relic_popup():
	if battle_controller == null or battle_controller.player_manager == null:
		return
	var rm = battle_controller.player_manager.relic_manager
	if rm == null:
		return

	var popup := PopupPanel.new()
	popup.name = "RelicPopup"
	var panel: Control = RELIC_LIST_PANEL.instantiate()
	popup.add_child(panel)
	add_child(popup)
	panel.setup(rm.relics)
	popup.popup_hide.connect(popup.queue_free)
	popup.popup_centered()

## 接收 GameManager.change_scene 传入的数据
func receive_data(data: Dictionary) -> void:
	if not is_initialized:
		is_initialized = true
		_initialize_battle(data)

## 初始化战斗：创建 BattleController，加载牌组和敌人
func _initialize_battle(data: Dictionary = {}):
	battle_controller = BattleController.new()
	battle_controller.use_new_flow = true  ## 启用同时出牌新流程
	battle_controller.battle_ended.connect(_on_battle_ended)
	battle_controller.turn_changed.connect(_on_turn_changed)
	battle_controller.discard_phase_started.connect(_on_discard_phase_started)

	var enemies_data: Array = data.get("enemies", [])
	var deck_data: Array = []

	if GameData:
		if enemies_data.is_empty():
			var enemy = GameData.get_random_enemy_for_battle()
			if enemy:
				enemies_data = [enemy]
		deck_data = GameData.get_deck()

	battle_controller.setup_battle(self, deck_data, enemies_data)
	if battle_controller.ui_controller and screen_shake:
		battle_controller.ui_controller.screen_shake = screen_shake
	battle_controller.start_battle()

	# 仅测试入口战斗显示秒杀按钮
	if data.get("test_mode", false):
		_setup_kill_enemies_button()
	# 遗物按钮：点击查看持有遗物（悬浮查看详细效果）
	_setup_relic_button()

func _on_exit_pressed():
	_show_exit_confirmation()

## 显示退出确认对话框
func _show_exit_confirmation():
	var confirmation = ConfirmationDialog.new()
	confirmation.title = "退出战斗"
	confirmation.dialog_text = "确定要退出战斗吗？\n当前进度将会保存。"
	confirmation.ok_button_text = "保存并退出"
	confirmation.cancel_button_text = "取消"
	add_child(confirmation)

	confirmation.confirmed.connect(_save_and_exit)
	confirmation.popup_centered()

## 保存当前地图状态并返回地图
func _save_and_exit():
	var save_info = SaveManager.load_game()
	var map_id = save_info.get("map_id", "endless")
	var additional = save_info.get("additional", {})
	var is_test = additional.get("is_test_mode", false)
	var cached = SaveManager.get_cached_map_state()
	
	# 记录战斗中存活的敌人（用于回到地图后删除已死敌人的交互物）
	if battle_controller and battle_controller.enemy_system:
		var alive_ids: Array = []
		for unit in battle_controller.enemy_system.get_alive_enemies():
			if unit.data:
				alive_ids.append(unit.data.id)
		if not cached.is_empty():
			cached["alive_enemy_ids"] = alive_ids
			cached["survived_battle"] = true
			SaveManager._cached_map_state = cached
	
	# 测试模式下不保存，直接返回测试地图
	if is_test:
		TransitionManager.transition(GameManager.go_to_map.bind("test", SaveManager.get_cached_map_state()), get_node_or_null("ExitButton"))
		return
	
	SaveManager.save_map_state()
	TransitionManager.transition(GameManager.go_to_map.bind(map_id, SaveManager.get_cached_map_state()), get_node_or_null("ExitButton"))

## 战斗结束时：胜利 → 地图 / 失败 → 结束画面
func _on_battle_ended(victory: bool):
	GameManager.battle_ended.emit(victory)
	battle_stats.victory = victory

	if victory:
		await get_tree().create_timer(0.5).timeout
		if GameData:
			GameData.record_battle_won()
			var cached = SaveManager.get_cached_map_state()
			var is_test = cached.get("test_mode", false)
			
			# 战斗胜利获得经验：普通层30 + 层数×5，Boss层额外+50
			var save_info = SaveManager.load_game()
			var additional = save_info.get("additional", {})
			var endless_layer = int(additional.get("endless_layer", 0))
			if endless_layer > 0:
				var exp_gain = 30 + endless_layer * 5
				if endless_layer % 10 == 0:
					exp_gain += 50  ## Boss层额外奖励
				GameData.gain_exp(exp_gain)
				print("获得 %d 经验值（第%d层）" % [exp_gain, endless_layer])
			
			# 胜利后标记楼层已清除（在返回地图前）
			if endless_layer > 0:
				if not cached.is_empty():
					cached["endless_layer_cleared"] = endless_layer
					SaveManager._cached_map_state = cached
			
			# 确定返回的地图ID
			var return_map_id = "test" if is_test else "endless"
			
			# 测试模式下不存档
			if not is_test:
				SaveManager.save_map_state()
			
			if endless_layer > 0:
				if endless_layer % 10 == 0 or additional.get("is_boss", false):
					# Boss 战后：遗物三选一
					TransitionManager.transition(GameManager.go_to_relic_reward, null)
				else:
					TransitionManager.transition(GameManager.go_to_map.bind(return_map_id, SaveManager.get_cached_map_state()), null)
			else:
				TransitionManager.transition(GameManager.go_to_reward.bind(battle_stats), null)
		else:
			_show_victory_screen()
	else:
		await get_tree().create_timer(0.5).timeout
		if GameData:
			var stats = GameData.get_battle_stats()
			stats.victory = false
			TransitionManager.transition(GameManager.go_to_game_over.bind(stats), null)
		else:
			_show_defeat_screen()

func _on_turn_changed(is_player_turn: bool):
	if is_player_turn:
		print("玩家回合")
	else:
		print("敌人回合")

## 弃牌阶段：进入卡牌选择模式，让玩家选择要弃掉的牌
func _on_discard_phase_started(cards_to_discard: int) -> void:
	if battle_controller and battle_controller.ui_controller:
		battle_controller.ui_controller.enter_card_select_mode(
			"弃牌阶段：选择至多 %d 张牌弃掉" % cards_to_discard,
			0, cards_to_discard,
			_on_discard_select_done
		)

func _on_discard_select_done(selected_cards: Array) -> void:
	battle_controller.confirm_discard_cards(selected_cards)

func _show_victory_screen():
	var victory_label = Label.new()
	victory_label.text = "战斗胜利!"
	victory_label.add_theme_font_size_override("font_size", 48)
	victory_label.add_theme_color_override("font_color", Color.GREEN)
	victory_label.set_anchors_preset(Control.PRESET_CENTER)
	victory_label.position = Vector2(-100, -24)
	add_child(victory_label)

	var continue_button = Button.new()
	continue_button.text = "继续"
	continue_button.add_theme_font_size_override("font_size", 24)
	continue_button.set_anchors_preset(Control.PRESET_CENTER)
	continue_button.position = Vector2(-40, 30)
	continue_button.pressed.connect(_on_continue_pressed)
	add_child(continue_button)
	UIStyle.attach_button_anim(continue_button)
	_victory_continue_btn = continue_button

func _show_defeat_screen():
	var defeat_label = Label.new()
	defeat_label.text = "战斗失败..."
	defeat_label.add_theme_font_size_override("font_size", 48)
	defeat_label.add_theme_color_override("font_color", Color.RED)
	defeat_label.set_anchors_preset(Control.PRESET_CENTER)
	defeat_label.position = Vector2(-120, -24)
	add_child(defeat_label)

	var retry_button = Button.new()
	retry_button.text = "重试"
	retry_button.add_theme_font_size_override("font_size", 24)
	retry_button.set_anchors_preset(Control.PRESET_CENTER)
	retry_button.position = Vector2(-40, 30)
	retry_button.pressed.connect(_on_retry_pressed)
	add_child(retry_button)
	UIStyle.attach_button_anim(retry_button)
	_defeat_retry_btn = retry_button

func _on_continue_pressed():
	if GameData:
		GameData.record_battle_won()
		SaveManager.save_map_state()
		TransitionManager.transition(GameManager.go_to_map.bind("test_map", SaveManager.get_cached_map_state()), _victory_continue_btn)

func _on_retry_pressed():
	if GameData:
		SaveManager.delete_save()
		GameData.initialize_new_run()
		TransitionManager.transition(GameManager.go_to_main_menu, _defeat_retry_btn)


func record_damage_dealt(amount: int):
	battle_stats.damage_dealt += amount
	if GameData:
		GameData.record_damage_dealt(amount)

func record_card_played():
	battle_stats.cards_played += 1
	if GameData:
		GameData.record_card_played()
