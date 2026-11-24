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

## 速度掷骰：掷s个d6取最高，s<=0时返回1
static func roll_speed(speed_attr: int) -> int:
	if speed_attr <= 0:
		return 1
	var best := 1
	for i in speed_attr:
		best = maxi(best, rng.randi_range(1, 6))
	return best
