## 战斗背景装配：像素场景 = 固定骨架 + 可换皮（576x324 原生，最近邻 2x）。
##
## 骨架在生成器里是常量（tools/art/gen_bg.py 的 SKELETON），三张皮共用：
##   stone（默认）/ forest / frost  ->  assets/bg/battle_<名字>_px.png
## 还没定世界观，所以皮做成可切：Inspector 里改 pixel_bg_scene，或 .tscn 里改一行。
##
## 一步回退旧背景：Inspector 里取消 Background 的 use_pixel_bg
## （或把 DEFAULT_USE_PIXEL_BG 改成 false），回退到 assets/bg/battle_stone_px.png（AI 占位图已删，2026-12-04）。
## 不动 ui/theme.tres，也不影响主菜单/地图/结算（那几处走 UIStyle.SCREEN_BG）。
extends TextureRect

const PIXEL_BG_FMT := "res://assets/bg/battle_%s_px.png"          ## 程序生成的像素场景（1x 原生）
const LEGACY_BG := "res://assets/bg/battle_stone_px.png"  ## 回退背景（AI 占位图已删；用自产像素背景兜底）
const SCENES := ["stone", "forest", "frost"]                     ## 三张皮（骨架相同）

const DEFAULT_USE_PIXEL_BG := true
const DEFAULT_SCENE := "stone"

## true = 像素场景；false = 旧写实背景（一步回退）
@export var use_pixel_bg: bool = DEFAULT_USE_PIXEL_BG:
	set(value):
		use_pixel_bg = value
		if is_node_ready():
			_apply()

## 用哪张皮（stone / forest / frost）
@export_enum("stone", "forest", "frost") var pixel_bg_scene: String = DEFAULT_SCENE:
	set(value):
		pixel_bg_scene = value
		if is_node_ready():
			_apply()


func _ready() -> void:
	_apply()


func _apply() -> void:
	if not use_pixel_bg:
		_apply_legacy()
		return
	var path := PIXEL_BG_FMT % pixel_bg_scene
	var tex := load(path) as Texture2D
	if tex == null:
		push_warning("BattleBG: 像素场景缺失 %s，回退旧背景" % path)
		_apply_legacy()
		return
	texture = tex
	# 576x324 -> 1152x648 必须最近邻，否则糊掉就不在 2px 网格上了
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _apply_legacy() -> void:
	texture = load(LEGACY_BG) as Texture2D
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
