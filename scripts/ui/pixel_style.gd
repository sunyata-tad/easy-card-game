## 像素 UI 常量模块（只放常量，不做单例、不持有节点）。
## 来源：doc/ui_kit_spec.md §9（像素规则）。改这里 = 改全局像素 UI 口径。
class_name PixelStyle
extends RefCounted

## 总开关：false = 所有像素绘制退回默认主题外观（用于快速回退排查）
const ENABLED := true

## 1 设计像素 = 2 屏幕像素
const GRID := 2

# ---- 8 色调色板（与 assets/pixel/ui_kit/palette.json 一致）----
const INK := Color8(12, 11, 16)        ## #0C0B10 描边暗 / 最暗阶 / 厚度
const PANEL := Color8(20, 18, 26)      ## #14121A 面暗阶 / 面板底
const FACE := Color8(44, 38, 58)       ## #2C263A 面主体
const FACE_L := Color8(64, 54, 80)     ## #403650 面亮阶
const GOLD_D := Color8(110, 92, 54)    ## #6E5C36 描边暗 / 禁用
const GOLD := Color8(200, 165, 90)     ## #C8A55A 强调 / 正文
const GOLD_L := Color8(255, 225, 140)  ## #FFE18C 描边亮 / 数值
const BLOOD := Color8(210, 60, 64)     ## #D23C40 血条

## 线宽与厚度（屏幕像素，必须偶数：2 或 4）
const BORDER := 2
const THICKNESS := 2
const CORNER := 0

## 次要文字色：灰紫，能压在暗底上看清（标签/说明用；**别拿 FACE / FACE_L 当文字色**，太暗）
const TEXT_DIM := Color8(0x9A, 0x93, 0xA3)   ## #9A93A3（旧 #8A8298 略暗，提亮一档）
## 文字色分级（暗底可读性；2026-12-06 全场景统一，别再各处写死灰）
const TEXT_PRIMARY := Color8(0xE6, 0xE2, 0xDA)    ## #E6E2DA 标题/重点：地点名、弹窗标题
const TEXT_BODY := Color8(0xD6, 0xD0, 0xC4)       ## #D6D0C4 正文/默认 Label：描述、日志、说明
const TEXT_SECONDARY := Color8(0xC4, 0xBE, 0xB4)  ## #C4BEB4 次要：小节标签、提示
const TEXT_HINT := Color8(0xA8, 0x9F, 0x92)       ## #A89F92 弱化：占位、不可达、辅助
const TEXT_BUTTON := Color8(0xE9, 0xC9, 0x7E)     ## #E9C97E 可点击按钮（金黄，和正文区分开）
const TEXT_DANGER := Color8(0xF0, 0x7A, 0x6E)     ## #F07A6E 危险/掉血/失败（比 BLOOD 亮，暗底可读）
const TEXT_SUCCESS := Color8(0x9A, 0xD4, 0x8F)    ## #9AD48F 成功/治疗/正收益
const TEXT_INFO := Color8(0x8F, 0xC7, 0xE8)       ## #8FC7E8 信息/蓝紫标签

## 字号：**只允许 12 的整数倍**。
## zpix 原生就是 12px，其余尺寸是把 12px 栅格去重采样 → 必然出灰边（8~48 实测见
## assets/draft/font_scale_check_v2.png，只有 12/24/36/48 的 AA 像素为 0）。
## 要中间档（16/18/20）的正确解法是再引入一套 16px 原生的像素字体，不是拉伸 12px。
const FONT_BODY := 12       ## 正文：说明、卡名下的小字、血条数字、buff 数字、按钮
const FONT_TITLE := 24      ## 标题：卡名、伤害飘字
const FONT_HEADING := 36    ## 章节/横幅/状态大字
const FONT_DISPLAY := 48    ## 全屏大字（战斗屏暂未使用，留给结算）

## 像素部件贴图（不存在时的调用方要自己兜底）
## *_w = 白色系版本：箭头靠 modulate 上色，贴图必须是无色的，否则会被乘成别的色
## （原金色瓦片 × 蓝 = 青绿，见 tools/art/gen_arrow_tiles.py）。原文件保留给别处用。
const TEX_TILE := "res://assets/ui/pixel_kit/rune_tile_w.png"
const TEX_TIP := "res://assets/ui/pixel_kit/arrow_tip_w.png"

# ---- 箭头：按"谁发起"分色（场上可能同时有"我要打的"和"要打我的"）----
const ARROW_BLUE := Color(0.4, 0.7, 1.0, 0.9)    ## 我方发起（含拖卡选目标）
const ARROW_RED := Color(1.0, 0.45, 0.45, 0.9)   ## 敌方发起
const ARROW_SPARK := Color(255, 225, 140)        ## 迸发粒子：暖金
const ARROW_SPARK_CORE := Color(1, 1, 1)         ## 粒子高光：亮白

# ---- 目标锁定框（PixelArrow / 对拼箭头 共用，只有这一份实现）----
const BRACKET_GAP := 4.0            ## 锁定框离六边形外缘的间隙
const BRACKET_ARM := 10.0           ## 每个角的臂长
const BRACKET_W := 2.0              ## 线宽（偶数）
const BRACKET_COLOR := Color(1, 1, 1, 0.9)      ## 亮白：骰子自己用金框表示"选中"，两者不能同色
const BRACKET_EDGE := Color(0, 0, 0, 0.85)      ## 1px 暗边，保证在任何底色上都读得出来

## 画四角括号锁定框：只在 hex 外围，不接触 hex 边缘。
## 传 hex 的中心与外接框尺寸；canvas 传调用方的 CanvasItem（self）。
static func draw_target_bracket(canvas: CanvasItem, center: Vector2, hex_size: Vector2) -> void:
	if hex_size.x <= 0.0 or hex_size.y <= 0.0:
		return
	var half := hex_size * 0.5 + Vector2(BRACKET_GAP, BRACKET_GAP)
	var r := Rect2(Vector2(round(center.x - half.x), round(center.y - half.y)),
			Vector2(round(half.x * 2.0), round(half.y * 2.0)))
	var bars := [
		Rect2(r.position.x, r.position.y, BRACKET_ARM, BRACKET_W),                       # 左上横
		Rect2(r.position.x, r.position.y, BRACKET_W, BRACKET_ARM),                       # 左上竖
		Rect2(r.end.x - BRACKET_ARM, r.position.y, BRACKET_ARM, BRACKET_W),              # 右上横
		Rect2(r.end.x - BRACKET_W, r.position.y, BRACKET_W, BRACKET_ARM),                # 右上竖
		Rect2(r.position.x, r.end.y - BRACKET_W, BRACKET_ARM, BRACKET_W),                 # 左下横
		Rect2(r.position.x, r.end.y - BRACKET_ARM, BRACKET_W, BRACKET_ARM),               # 左下竖
		Rect2(r.end.x - BRACKET_ARM, r.end.y - BRACKET_W, BRACKET_ARM, BRACKET_W),        # 右下横
		Rect2(r.end.x - BRACKET_W, r.end.y - BRACKET_ARM, BRACKET_W, BRACKET_ARM),        # 右下竖
	]
	for b in bars:                                    # 先铺 1px 暗边
		canvas.draw_rect((b as Rect2).grow(1.0), BRACKET_EDGE, true)
	for b in bars:                                    # 再压亮白
		canvas.draw_rect(b as Rect2, BRACKET_COLOR, true)
