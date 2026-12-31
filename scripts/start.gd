## 主菜单场景脚本：挂载到 start.tscn 的根 Control 节点上。
## 处理"新游戏"、"继续游戏"、"退出"按钮，检测存档状态并引导玩家进入游戏或恢复进度。
extends Control

var _confirmation_dialog: ConfirmationDialog = null  ## 新游戏确认对话框（覆盖存档提示）

func _ready():
	_apply_pixel_background()
	_setup_buttons()
	_update_continue_button()
	if TransitionManager == null or not TransitionManager.is_transitioning():
		call_deferred("play_entry_animation")






## 连接按钮信号，动态创建测试按钮
func _setup_buttons():
	var start_button = get_node_or_null("MenuCenter/MenuBox/Button_start")
	var continue_button = get_node_or_null("MenuCenter/MenuBox/Button_continue")
	var exit_button = get_node_or_null("MenuCenter/MenuBox/Button_exit")

	if start_button:
		_style_menu_button(start_button)
		if UIStyle:
			UIStyle.attach_button_anim(start_button)
		if not start_button.pressed.is_connected(_on_start_pressed):
			start_button.pressed.connect(_on_start_pressed)

	if continue_button:
		_style_menu_button(continue_button)
		if UIStyle:
			UIStyle.attach_button_anim(continue_button)
		if not continue_button.pressed.is_connected(_on_continue_pressed):
			continue_button.pressed.connect(_on_continue_pressed)

	if exit_button:
		_style_menu_button(exit_button)
		if UIStyle:
			UIStyle.attach_button_anim(exit_button)
		if not exit_button.pressed.is_connected(_on_exit_pressed):
			exit_button.pressed.connect(_on_exit_pressed)

	# 动态创建设置按钮（插在退出按钮前）
	var menu_box = get_node_or_null("MenuCenter/MenuBox")
	if menu_box:
		var settings_btn = Button.new()
		settings_btn.name = "Button_settings"
		settings_btn.text = "设置"
		settings_btn.custom_minimum_size = Vector2(260, 54)
		settings_btn.button_mask = 7
		var exit_btn = menu_box.get_node_or_null("Button_exit")
		if exit_btn:
			var exit_idx = exit_btn.get_index()
			menu_box.add_child(settings_btn)
			menu_box.move_child(settings_btn, exit_idx)
		else:
			menu_box.add_child(settings_btn)
		if UIStyle:
			UIStyle.attach_button_anim(settings_btn)
		_style_menu_button(settings_btn)
		if not settings_btn.pressed.is_connected(_on_settings_pressed):
			settings_btn.pressed.connect(_on_settings_pressed)

		# 动态创建卡组配置按钮（插在设置按钮前）
		var deck_btn = Button.new()
		deck_btn.name = "Button_deck_config"
		deck_btn.text = "卡组配置"
		deck_btn.custom_minimum_size = Vector2(260, 54)
		deck_btn.button_mask = 7
		var settings_idx = settings_btn.get_index()
		menu_box.add_child(deck_btn)
		menu_box.move_child(deck_btn, settings_idx)
		if UIStyle:
			UIStyle.attach_button_anim(deck_btn)
		_style_menu_button(deck_btn)
		if not deck_btn.pressed.is_connected(_on_deck_config_pressed):
			deck_btn.pressed.connect(_on_deck_config_pressed)


## 根据是否有存档更新"继续"按钮的可见性
func _update_continue_button():
	var continue_button = get_node_or_null("MenuCenter/MenuBox/Button_continue")
	if continue_button:
		var has_save = SaveManager.has_save()
		continue_button.visible = has_save
		continue_button.disabled = not has_save

## 主菜单入场：可见按钮从下方错峰滑入并淡入（4.7 Offset Transform）
## 公共方法：供 TransitionManager 切换到本场景后调用；首次启动由 _ready 自播。
func play_entry_animation() -> void:
	var btns: Array = []
	var sb = get_node_or_null("MenuCenter/MenuBox/Button_start")
	var cb = get_node_or_null("MenuCenter/MenuBox/Button_continue")
	var eb = get_node_or_null("MenuCenter/MenuBox/Button_exit")
	if sb:
		btns.append(sb)
	if cb and cb.visible:
		btns.append(cb)
	if eb:
		btns.append(eb)
	var sb_settings = get_node_or_null("MenuCenter/MenuBox/Button_settings")
	if sb_settings:
		btns.append(sb_settings)
	if UIStyle and btns.size() > 0:
		UIStyle.stagger_in(btns)

## 新游戏：有存档时先弹确认框，无存档直接开始
func _on_start_pressed() -> void:
	request_menu_start()

## 语义入口：开始游戏（harness act 与 UI 点击同一条链）
func request_menu_start() -> Dictionary:
	if SaveManager.has_save():
		_show_new_game_confirmation()
		return {"ok": true, "code": "ok"}
	_start_new_game()
	return {"ok": true, "code": "ok"}

func _show_new_game_confirmation():
	if _confirmation_dialog == null:
		_confirmation_dialog = ConfirmationDialog.new()
		_confirmation_dialog.dialog_text = "检测到已有存档！\n\n开始新游戏将覆盖旧存档。"
		_confirmation_dialog.title = "提示"
		_confirmation_dialog.ok_button_text = "确认"
		_confirmation_dialog.cancel_button_text = "取消"
		_confirmation_dialog.confirmed.connect(_start_new_game)
		add_child(_confirmation_dialog)

	_confirmation_dialog.popup_centered()

## 开始新游戏：清除存档，初始化数据，跳转到无尽地图
func _start_new_game():
	if _confirmation_dialog and is_instance_valid(_confirmation_dialog):
		_confirmation_dialog.hide()
	SaveManager.delete_save()
	GameData.initialize_new_run()

	CardPoolManager.unlock_all_cards()
	_load_player_deck()
	var start_button = get_node_or_null("MenuCenter/MenuBox/Button_start")
	TransitionManager.transition(GameManager.go_to_endless_map, start_button)

## 从已保存的卡组加载牌组，无卡组时使用默认 starter deck
func _load_player_deck():
	const DeckManager := preload("res://scripts/deck_manager.gd")
	var dm := DeckManager.new()
	var names = dm.get_all_deck_names()
	var deck_data := dm.load_deck(names[0]) if not names.is_empty() else {}
	dm.free()
	if deck_data.is_empty():
		return
	var check := DeckManager.validate_deck(deck_data.cards)
	if not check.valid:
		push_warning("未使用最近的卡组：%s" % check.error)
		return
	GameData.player_deck = GameData.card_database.create_deck(deck_data.cards)


## 继续游戏：读取存档，根据进度跳转到对应场景
func _on_continue_pressed() -> void:
	request_menu_continue()

## 语义入口：继续游戏
func request_menu_continue() -> Dictionary:
	if not SaveManager.has_save():
		push_warning("No save file found")
		return {"ok": false, "code": "disabled"}

	var save_data = SaveManager.load_game()
	if save_data.is_empty():
		push_error("Failed to load save")
		return {"ok": false, "code": "disabled"}

	SaveManager.apply_game_data(save_data)

	var progress = int(save_data.get("progress", SaveManager.GameProgress.IN_MAP))
	var map_id = save_data.get("map_id", "endless")
	var map_state = save_data.get("map_state", {})
	var continue_button = get_node_or_null("MenuCenter/MenuBox/Button_continue")
	TransitionManager.transition(func(): _continue_to_scene(progress, map_id, map_state), continue_button)
	return {"ok": true, "code": "ok"}

## 语义入口：确认覆盖存档（仅当确认框可见）
func request_menu_confirm() -> Dictionary:
	if _confirmation_dialog == null or not is_instance_valid(_confirmation_dialog) or not _confirmation_dialog.visible:
		return {"ok": false, "code": "wrong_state"}
	_start_new_game()
	return {"ok": true, "code": "ok"}

func _continue_to_scene(progress: int, map_id: String, map_state: Dictionary) -> void:
	match progress:
		SaveManager.GameProgress.IN_MAP:
			if map_id == "endless":
				GameManager.go_to_endless_map(map_state)
			else:
				GameManager.go_to_map(map_id, map_state)
		SaveManager.GameProgress.IN_BATTLE:
			if map_id == "endless":
				GameManager.go_to_endless_map(map_state)
			else:
				GameManager.go_to_map(map_id, map_state)
		SaveManager.GameProgress.GAME_OVER:
			GameManager.go_to_game_over(GameData.get_battle_stats())
		_:
			if map_id == "endless":
				GameManager.go_to_endless_map(map_state)
			else:
				GameManager.go_to_map(map_id, map_state)

func _on_exit_pressed() -> void:
	var exit_button = get_node_or_null("MenuCenter/MenuBox/Button_exit")
	TransitionManager.transition(func(): get_tree().quit(), exit_button)

func _on_settings_pressed() -> void:
	var settings_btn = get_node_or_null("MenuCenter/MenuBox/Button_settings")
	TransitionManager.transition(GameManager.go_to_settings, settings_btn)

func _on_deck_config_pressed() -> void:
	var deck_btn = get_node_or_null("MenuCenter/MenuBox/Button_deck_config")
	TransitionManager.transition(GameManager.go_to_deck_config, deck_btn)

## 背景换成像素版（最近邻、铺满）
func _apply_pixel_background() -> void:
	var bg := get_node_or_null("Background")
	if bg == null:
		return
	var path := "res://assets/draft/menu_bg_px.png"
	if not ResourceLoader.exists(path):
		return
	bg.texture = load(path)
	bg.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	bg.stretch_mode = TextureRect.STRETCH_SCALE


## 菜单按钮：**所有按钮完全同一套样式**（深底 + 2dw 金边 + 12 号字，无主次区分）。
## 没有图标就不占位。
func _style_menu_button(btn: Button) -> void:
	if btn == null or btn.get_meta("px_styled", false):
		return
	btn.set_meta("px_styled", true)
	btn.custom_minimum_size = Vector2(280, btn.custom_minimum_size.y)   # 五个按钮同宽
	var sb := PixelScreenKit.frame(PixelStyle.GOLD_D, Color(PixelStyle.PANEL, 1.0))
	sb.bg_color = Color(PixelStyle.PANEL, 1.0)                         # 不透明，别让背景透出来
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	for st in ["normal", "hover", "pressed", "focus", "disabled"]:
		btn.add_theme_stylebox_override(st, sb)
	btn.add_theme_font_size_override("font_size", PixelStyle.FONT_BODY)
	btn.add_theme_color_override("font_color", PixelStyle.TEXT_BUTTON)
	btn.add_theme_color_override("font_hover_color", PixelStyle.GOLD_L)
	btn.add_theme_color_override("font_pressed_color", PixelStyle.GOLD_L)
	btn.add_theme_color_override("font_focus_color", PixelStyle.GOLD)
	btn.add_theme_color_override("font_disabled_color", PixelStyle.GOLD_D)
