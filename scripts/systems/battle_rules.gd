## 战斗规则参数集（Layer 1 基础规则层）
## ----------------------------------------------------------------------------
## 集中所有可配置的战斗参数，替代此前散落在 BattleController / CardSystem /
## PlayerManager 中的硬编码值。默认值 = 原硬编码值，行为完全不变。
##
## 未来扩展：
## - 钩子链可修改这些参数：在关键决策点 trigger("modify_xxx", value, {})
## - 玩家规则修改：修改 BattleRules 的字段值即可实时生效
class_name BattleRules
extends RefCounted

## 战斗开始时抽牌数
var initial_draw_count: int = 5
## 每回合抽牌数
var turn_draw_count: int = 1
## 手牌上限
var max_hand_size: int = 10
## 初始血量
var initial_max_hp: int = 80

## 玩法随机源（独立实例）
## ----------------------------------------------------------------------------
## 为什么不用全局 RNG：screen_shake / impact_config 等表现层逐帧消耗全局 RNG，
## 帧数一变就会插队改变抽牌/掷骰结果，同 seed 无法复现。
## 所以玩法随机全部走这条独立流；正常游玩 randomize() 仍每局不同，测试用 seed_rng() 固定。
static var rng := RandomNumberGenerator.new()

static func _static_init() -> void:
	rng.randomize()

## 固定玩法随机种子（测试/复现用）。之后所有玩法随机都从这条流取数。
static func seed_rng(s: int) -> void:
	rng.seed = s

## 速度掷骰：在 [min_v, max_v] 闭区间内均匀取一个整数（上下限先夹到 1..SPEED_CAP，min>max 时自动交换）
static func roll_speed(min_v: int, max_v: int) -> int:
	var lo := clampi(min_v, 1, SPEED_CAP)
	var hi := clampi(max_v, 1, SPEED_CAP)
	if hi < lo:
		var t := lo
		lo = hi
		hi = t
	return rng.randi_range(lo, hi)

## ============================ 速度的比较级别 ============================
## 有限速度只占 1..SPEED_CAP；无限速度用大整数编码，阶数越高数值越大。
## 这样**不用重写任何比较逻辑**：现有的 `>` / `sort_custom` 按整数比就自然对了。
const SPEED_CAP := 99
const SPEED_INF_BASE := 100000
const SPEED_INF_STEP := 100000      ## 一阶 = 100000，二阶 = 200000，留出扩阶空间

## 第 order 阶无穷的速度编码（order=1 即一阶 ∞）
static func speed_inf(order: int = 1) -> int:
	return SPEED_INF_BASE + (maxi(order, 1) - 1) * SPEED_INF_STEP

## 该速度是否是无限速度（一阶 ∞ 及以上）
static func speed_is_infinite(v: int) -> bool:
	return v >= SPEED_INF_BASE

## 速度的无穷阶数：0 = 有限，1 = 一阶 ∞，2 = 二阶 ∞ …
static func speed_order(v: int) -> int:
	if v < SPEED_INF_BASE:
		return 0
	return int((v - SPEED_INF_BASE) / SPEED_INF_STEP) + 1

## 速度的显示文本：有限显示数字；一阶 ∞ 显示 "∞"；更高阶显示 "∞²"（再高阶退化成 "∞3"，避免上标字形不够）
static func speed_text(v: int) -> String:
	var ord := speed_order(v)
	if ord <= 0:
		return str(v)
	if ord == 1:
		return "∞"
	if ord == 2:
		return "∞²"
	return "∞" + str(ord)
