## SettingsScene —— 主界面设置场景
## 包装 SettingsContent(SCENE)，"返回"按钮通过 TransitionManager 切回主菜单。
extends Control

const SettingsContent = preload("res://scripts/ui/settings_content.gd")

func _ready() -> void:
	PixelScreenKit.apply_pixel_bg(self, "res://assets/draft/settings_bg_px.png")
	var content = SettingsContent.new()
	content.setup(SettingsContent.Mode.SCENE)
	content.back_requested.connect(func(): TransitionManager.transition(GameManager.go_to_main_menu))
	# 统一内边距：左 40 / 上 24（只加边距，不改结构）
	content.set_anchors_preset(Control.PRESET_FULL_RECT)
	content.offset_left = 40
	content.offset_right = -40
	content.offset_top = 24
	content.offset_bottom = -24
	add_child(content)
	# 换皮：统一像素牌（只改样式）
	PixelScreenKit.skin_tree(content, 280.0, 40.0)
	if TransitionManager == null or not TransitionManager.is_transitioning():
		call_deferred("play_entry_animation")

func play_entry_animation() -> void:
	modulate.a = 0.0
	var tween = create_tween()
	tween.tween_property(self, "modulate:a", 1.0, 0.3)