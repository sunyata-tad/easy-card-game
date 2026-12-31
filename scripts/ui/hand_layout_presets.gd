## 手牌布局预设：扇形（轻微弧度）摆放。
## - 中间卡牌最靠上（突出），向两侧逐渐下沉并轻微旋转，像手持牌。
## - 手牌超过 MAX_VISIBLE 时，由 ui_controller 只显示一个窗口；窗口外的卡牌隐藏，
##   悬浮在手牌区左右边缘可"旋转"窗口（滚动查看）。
##
## 本文件里的数字不是拍脑袋：它们由三条硬约束反推（见 doc/card-face-spec.md）：
##   ① 卡下沿不能掉出屏幕：最外侧卡转 9° 后下角还会再沉 ~12.5px
##   ② 右下「回合开始」按钮占屏幕 220×80（x 932..1152），手牌不许压进去
##   ③ 缩放只能是 0.5 的倍数（整数倍），否则 2px 像素块会被重采样
class_name HandLayoutPresets

## ---- 缩放：只改这里，card_ui / ui_controller 都读它 ----
const CARD_SCALE := 1.0                  ## 只能是 0.5 / 1.0 / 1.5 / 2.0
const CARD_WIDTH := 130.0 * CARD_SCALE
const CARD_HEIGHT := 170.0 * CARD_SCALE

## ---- 结算演出缩放（也必须是 0.5 的整数倍）----
## 单张结算：屏幕中央那张卡（面板贴在它左右，见 battle_controller._resolve_single_play）
const RESOLVE_SINGLE_SCALE := 1.0
## 对拼：两张卡并排（clash_show 读它；1152 宽下 1.5 = 195×255×2 + 24 间隙 + 两侧 320 面板刚好放得下）
const RESOLVE_CLASH_SCALE := 1.5

## ---- 场地约束 ----
const AREA_HEIGHT := 200.0               ## BattleScene 的 Background/HandArea 高度（屏幕底往上 200；2026-12-07 从 240 收小，给战场留高度）
const BOTTOM_MARGIN := 8.0               ## 卡下沿离屏幕底至少 8px：保住稀有度色带与「基础」二字
const RIGHT_RESERVE := 40.0              ## 按钮占屏幕 x 932+；容器右边界在 972 → 容器内留 40

## ---- 扇形横向中心（视觉居中，2026-12-06 第二次修正） ----
## 主人明确：手牌是**视觉问题**，不按"可用位置"算中点——扇形中心 = 屏幕中线（屏幕 x=576）。
## 调用方把屏幕中线换算成容器本地坐标传进来（center_local_x）；9 张时最右卡右缘约 1005，
## 与「结束回合」按钮左缘 1002 只擦到 3px，视觉上仍居中（按钮是独立面板，不遮挡卡面内容）。
## 容器宽度只用来算间距（step），不再决定中心。


## ---- 扇形 ----
const MAX_ROTATION_SMALL := 9.0          ## n ≤ 5 时的边缘旋转（度）
const MAX_ROTATION_LARGE := 6.0          ## n ≥ 9 时的边缘旋转（度）：张数多了要收，否则最左/最右卡会甩出屏幕
const ARC_DROP := 26.0                   ## 边缘卡相对中间卡的下沉量（弧深）
const MAX_VISIBLE := 12                  ## 扇形同时显示的最大卡牌数
const MIN_STEP := 44.0                   ## 卡牌最小间距
const MAX_STEP := 150.0                  ## 卡牌最大间距
const VISIBLE_RATIO := 0.7               ## 目标：每张卡至少露出自身宽度的 70%（放不下时自动压缩）

## 旋转角度按张数插值：n≤5 → 9°，n≥9 → 6°，中间线性；两侧对称收
static func max_rotation(n: int) -> float:
	if n <= 5:
		return MAX_ROTATION_SMALL
	if n >= 9:
		return MAX_ROTATION_LARGE
	return lerpf(MAX_ROTATION_SMALL, MAX_ROTATION_LARGE, float(n - 5) / 4.0)

## 旋转绕底边中心：左右下角各再下沉 CARD_WIDTH/2 * sin(rot)
## 按下限约束算（9°，最坏情况），这样任何 n 都不会把卡底顶出屏幕
static func rotation_dip() -> float:
	return (CARD_WIDTH * 0.5) * sin(deg_to_rad(MAX_ROTATION_SMALL))

## 最外侧卡的 y：让它的下沿（含旋转下探）正好落在「屏幕底 - BOTTOM_MARGIN」
static func edge_y() -> float:
	return AREA_HEIGHT - BOTTOM_MARGIN - CARD_HEIGHT - rotation_dip()

## 中间卡的 y：比最外侧高出一个弧深（可能为负 = 卡顶伸到手牌区上方，没关系，只是矩形外）
static func base_y() -> float:
	return edge_y() - ARC_DROP

## 计算可见窗口内第 slot_index 张卡牌的位置与旋转。
## slot_index ∈ [0, visible_count)，0 为最左，visible_count-1 为最右。
## center_local_x = 屏幕中线换到容器本地坐标（视觉居中；见文件头"扇形横向中心"）。
static func get_card_position(slot_index: int, visible_count: int, container_width: float,
		center_local_x: float) -> Dictionary:
	var n := maxi(visible_count, 1)
	var usable := maxf(container_width - RIGHT_RESERVE, CARD_WIDTH)
	var center := center_local_x
	var half := (n - 1) / 2.0

	# 水平间距：先按「露出 70%」算；n 大时压到可用宽度内（重叠变多），但不低于 MIN_STEP
	var step := CARD_WIDTH * VISIBLE_RATIO
	if n > 1:
		step = minf(step, (usable - CARD_WIDTH) / float(n - 1))
	step = clampf(step, MIN_STEP, MAX_STEP)

	var offset := float(slot_index) - half     # 负数=左，0=中间，正数=右
	var x := center + offset * step - CARD_WIDTH / 2.0

	# 弧形：中间最靠上，向两侧逐渐下沉（二次曲线）
	var norm := offset / maxf(half, 0.5)
	var y := base_y() + ARC_DROP * norm * norm

	# 旋转：左负右正，幅度随张数收窄（两侧对称）
	var rotation := max_rotation(n) * norm

	return {"position": Vector2(x, y), "rotation": rotation}
