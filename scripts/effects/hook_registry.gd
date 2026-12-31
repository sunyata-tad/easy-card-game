## ============================================================================
## 钩子注册表（HookRegistry）
## ----------------------------------------------------------------------------
## 全项目唯一的钩子名称定义 + 文档来源（Single Source of Truth）。
## 目标：让效果的"调用"与"实现"清晰可查。复用旧效果时遵循标准流程：
##
##       调用钩子（trigger / register） → 实现效果（回调内写逻辑）
##
## 为什么需要它：
##   - 此前钩子名是散落在各文件的魔法字符串，拼错只在运行时静默失败
##   - 现在所有钩子名统一定义为常量，编辑器可补全、可跳转、可查错
##   - _HOOK_DOCS 提供"钩子列表（名字 + 注释）"，供查阅与调试
##
## 使用方式：
##   - 触发钩子：  unit.hook_chain.trigger(HookRegistry.HOOK_CALC_BASE, v, ctx)
##   - 注册回调：  unit.hook_chain.register(HookRegistry.HOOK_CALC_ADD, 回调, priority, id)
##
## 新增一个钩子（或复用已有钩子实现新效果）的标准流程：
##   1. 先查 _HOOK_DOCS 确认钩子是否已存在（能复用就不新建）
##   2. 若不存在：在此定义常量 + 在 _HOOK_DOCS 补一条 {name, stage, value, desc, ctx}
##   3. 在效果实现处 register 回调（生效时机由 priority 决定，数值越小越先执行）
##   4. 在流程控制处 trigger 触发（值由前一个回调的返回值传入下一个）
##
## 运行顺序与扩展边界：doc/architecture.md §5–7
## ============================================================================
class_name HookRegistry

## 时点总线（headless 下 class_name 类缓存可能没刷新，按项目惯例用 preload 引用，见 gate_battle.gd 头注释）
const TimingBusScript := preload("res://scripts/effects/timing_bus.gd")
const SettlePreviewScript := preload("res://scripts/effects/settle_preview.gd")

## ==================== 攻击链钩子（攻击发起方流程） ====================
## 攻击开始时触发。value=0；回调可写 ctx 标记以改变本次攻击行为
const HOOK_ON_ATTACK_START: String = "on_attack_start"
## 基础攻击力计算阶段。value=基础攻击力，回调返回修正后的攻击力
## （temp_damage_boost 临时力量钩子注入点）
const HOOK_CALC_BASE: String = "calc_attack_base"
## 攻击力倍率阶段。value=当前攻击力，回调返回 × 倍率后的值
const HOOK_CALC_MULT: String = "calc_attack_mult"
## 攻击力加算阶段。value=0（额外伤害从此累加），蓄力 _pending_stored 钩子注入点
const HOOK_CALC_ADD: String = "calc_attack_damage"
## 最终伤害倍率阶段。value=合并后的原始伤害，回调返回最终伤害（weak ×0.75 注入点）
const HOOK_CALC_FINAL: String = "calc_attack_final"
## 攻击命中时触发。value=最终伤害，回调可写 ctx 记录命中附加效果
## ctx 带 source / target（被动要"对目标做事"必须有，见 passives.md §7.3）
const HOOK_ON_ATTACK_HIT: String = "on_attack_hit"
## 实际造成伤害之后触发（目标 take_damage() 返回 > 0 才算；护甲全挡住/被抵消 = 0 不触发）
## value=实际扣血量；ctx 带 target / source / source_kind（"unit" / "none"）/ amount
const HOOK_ON_DAMAGE_DEALT: String = "on_damage_dealt"
## 攻击结束时触发。value=0，用于收尾/清理
const HOOK_ON_ATTACK_END: String = "on_attack_end"

## ==================== 受击链钩子（防守方流程） ====================
## 受击最开始触发（格挡/减伤之前）。value=原始伤害，回调可写 ctx 标记附加效果
## （after_image 残像钩子注入点：写 ctx["max_hp_reduction"] 永久降上限）
## ctx 带 source / source_kind（"unit" / "none"）：中毒等 tick 伤害 source=null
const HOOK_ON_DAMAGE_RECEIVED: String = "on_damage_received"
## 格挡值计算阶段。value=基础格挡，回调返回修正后的格挡
const HOOK_CALC_BLOCK: String = "calc_attack_block"
## 受到伤害时触发。value=伤害值，回调返回修正后的伤害（vulnerable 易伤 ×1.5 注入点）
## ctx 带 source / source_kind（"unit" / "none"）：中毒等 tick 伤害 source=null
const HOOK_ON_DAMAGE_TAKEN: String = "on_damage_taken"
## 格挡抵消伤害时触发。value=被格挡的伤害，回调可写 ctx 记录格挡反应效果
const HOOK_ON_BLOCKED: String = "on_blocked"
## 死亡前触发。value=致死伤害，回调写 ctx["can_die"]=false 可阻止死亡（保 1 血）
const HOOK_ON_BEFORE_DEATH: String = "before_death"
## 击杀敌人时触发。value=致死伤害，回调可写 ctx（贪食/契约 max_hp 奖惩注入点）
const HOOK_ON_KILL_ENEMY: String = "on_kill_enemy"
## 治疗完成后触发。value=实际治疗量，回调可写 ctx 记录附加效果（治疗反应注入点）
const HOOK_ON_HEAL: String = "on_heal"

## ==================== 规则门钩子（全局判定流程） ====================
## 弃牌规则门。value=需弃牌数；回调写 ctx["block_discard"]=true 阻止弃牌（no_discard 注入点）
const HOOK_CHECK_DISCARD: String = "check_discard"
## 战斗结束判定。value=0；回调可改写 ctx（should_end / result / reason）
const HOOK_CHECK_BATTLE_END: String = "check_battle_end"

## ==================== 流程钩子（战斗流程级，挂在 BattleController.hook_chain） ====================
## 战斗开始时触发（只一次，在回合循环之外）。value=0；回调可写 ctx 做开局效果
const HOOK_BATTLE_START: String = "battle_start"
## 抽牌数计算阶段。value=默认抽牌数，回调返回修正后的抽牌数（终末轮回觉醒后抽到满手注入点）
const HOOK_ON_DRAW_COUNT: String = "on_draw_count"
## 牌组耗尽时触发。value=0，回调可写 ctx["should_die"]=true 改写死亡条件（终末轮回觉醒后牌组空死亡注入点）
const HOOK_ON_DECK_EXHAUSTED: String = "on_deck_exhausted"
## 战斗胜利时触发。value=0，回调可写 ctx（终末轮回觉醒后生命设为上限50%注入点）
const HOOK_ON_BATTLE_VICTORY: String = "on_battle_victory"

## ==================== 敌人 AI 钩子（挂在 EnemyUnit.hook_chain） ====================
## 出牌资格判定。value=true(可出)；回调返回 false 阻止该槽位出牌（眩晕/沉默/冻结注入点）
const HOOK_AI_CAN_PLAY: String = "ai_can_play"
## 强制选牌。value=null；回调返回 CardData 则强制出该牌，返回 null 交还通用逻辑（"下回合必出 X"计划注入点）
const HOOK_AI_PICK_CARD_OVERRIDE: String = "ai_pick_card_override"
## 选牌权重。value=1.0；回调返回修正后的权重，通用逻辑按权重抽样（牌组优先级/低血偏防御注入点）
const HOOK_AI_CARD_WEIGHT: String = "ai_card_weight"
## 强制目标骰子。value=null；回调返回 {slot_index} 则强制指向该玩家骰子，返回 null 交还通用逻辑（集火注入点）
const HOOK_AI_TARGET_DICE_OVERRIDE: String = "ai_target_dice_override"
## 目标骰子权重。value=1.0；回调返回修正后的权重，通用逻辑按权重抽样（嘲讽吸引/恐惧驱散注入点）
const HOOK_AI_TARGET_DICE_WEIGHT: String = "ai_target_dice_weight"
## 敌人出牌后事件。value=0；回调可读 ctx 记录状态/触发条件（条件触发器注入点）
const HOOK_AI_ON_PLAYED: String = "ai_on_played"

## ==================== 时点框架（§6.1 / §6.4） ====================
## 命名规则：层级.对象.段（段 = pre 前 / main 时 / post 后）。
## 时点名同时就是钩子名：用 trigger_timing() 触发，注册回调走 hook_chain.register(时点名, ...)。
## 时点表（谁在这一刻能做事）见 doc/battle-rules.md §6.1。

## 战斗：战斗开始（前 = 注入属性之前；时 = 抽初始手牌、遗物生效；后 = 进第一次回合开始）
const TIMING_BATTLE_START_PRE: String = "battle.start.pre"
const TIMING_BATTLE_START_MAIN: String = "battle.start.main"
const TIMING_BATTLE_START_POST: String = "battle.start.post"
## 战斗：胜利（前 = 判定之前；时 = 结算；后 = 之后）
const TIMING_BATTLE_VICTORY_PRE: String = "battle.victory.pre"
const TIMING_BATTLE_VICTORY_MAIN: String = "battle.victory.main"
const TIMING_BATTLE_VICTORY_POST: String = "battle.victory.post"
## 战斗：失败（前 = 判定之前；时 = 结算；后 = 之后）
const TIMING_BATTLE_DEFEAT_PRE: String = "battle.defeat.pre"
const TIMING_BATTLE_DEFEAT_MAIN: String = "battle.defeat.main"
const TIMING_BATTLE_DEFEAT_POST: String = "battle.defeat.post"

## 回合：回合开始（前 = 回能量之前；时 = 回能量 + 结算下回合队列；后 = 回能量之后、行动规划之前）
const TIMING_ROUND_START_PRE: String = "round.start.pre"
const TIMING_ROUND_START_MAIN: String = "round.start.main"
const TIMING_ROUND_START_POST: String = "round.start.post"
## 回合：回合结束（前 = 回合结束 buff 之前；时 = 回合结束 buff；后 = 清临时钩子）
const TIMING_ROUND_END_PRE: String = "round.end.pre"
const TIMING_ROUND_END_MAIN: String = "round.end.main"
const TIMING_ROUND_END_POST: String = "round.end.post"

## 行动：行动开始（前 = 确认初检通过、扣能量之前；时 = 扣费、锁定出牌；后 = 进入结算排序，沿用准备时速度）
const TIMING_ACT_START_PRE: String = "act.start.pre"
const TIMING_ACT_START_MAIN: String = "act.start.main"
const TIMING_ACT_START_POST: String = "act.start.post"

## 分叉：出牌（非拼点分支；前 = 确定要出；时 = 效果结算；后 = 出的后续（回收卡））
const TIMING_PLAY_PRE: String = "play.pre"
const TIMING_PLAY_MAIN: String = "play.main"
const TIMING_PLAY_POST: String = "play.post"
## 分叉：拼点（前 = 配对确定；时 = 护甲→伤害加成→相减；后 = 拼点结果之后）
const TIMING_CLASH_PRE: String = "clash.pre"
const TIMING_CLASH_MAIN: String = "clash.main"
const TIMING_CLASH_POST: String = "clash.post"

## 效果：效果生效（前 = 某个 effect 开始前；时 = 该 effect 执行；后 = 该 effect 之后）
const TIMING_EFFECT_PRE: String = "effect.pre"
const TIMING_EFFECT_MAIN: String = "effect.main"
const TIMING_EFFECT_POST: String = "effect.post"
## 数值：造成伤害（前 = 伤害值确定之前；时 = 走伤害管线；后 = 命中之后）
const TIMING_DAMAGE_PRE: String = "damage.pre"
const TIMING_DAMAGE_MAIN: String = "damage.main"
const TIMING_DAMAGE_POST: String = "damage.post"
## 数值：获得护甲（前 = 护甲值确定之前；时 = 加护甲；后 = 之后）
const TIMING_BLOCK_PRE: String = "block.pre"
const TIMING_BLOCK_MAIN: String = "block.main"
const TIMING_BLOCK_POST: String = "block.post"
## 单位：死亡（前 = 判定之前（可阻止）；时 = 死亡；后 = 之后）
const TIMING_DEATH_PRE: String = "death.pre"
const TIMING_DEATH_MAIN: String = "death.main"
const TIMING_DEATH_POST: String = "death.post"

## 牌堆：抽牌（前 = 开始抽之前；时 = 留空；后 = 抽完之后）
const TIMING_DRAW_PRE: String = "draw.pre"
const TIMING_DRAW_MAIN: String = "draw.main"
const TIMING_DRAW_POST: String = "draw.post"
## 牌堆：洗牌（前 = 洗之前；时 = 留空；后 = 洗之后）
const TIMING_SHUFFLE_PRE: String = "shuffle.pre"
const TIMING_SHUFFLE_MAIN: String = "shuffle.main"
const TIMING_SHUFFLE_POST: String = "shuffle.post"
## 牌堆：弃牌 / 丢手牌（前 = 弃之前；时 = 留空；后 = 弃之后）
const TIMING_DISCARD_PRE: String = "discard.pre"
const TIMING_DISCARD_MAIN: String = "discard.main"
const TIMING_DISCARD_POST: String = "discard.post"
## 牌堆：回收（打出的牌回牌堆；前 = 回收之前；时 = 留空；后 = 回收之后）
const TIMING_RECYCLE_PRE: String = "recycle.pre"
const TIMING_RECYCLE_MAIN: String = "recycle.main"
const TIMING_RECYCLE_POST: String = "recycle.post"

## 全部合法时点（校验用；新增时点必须同时加进这里 + §6.1 的表）
static var _TIMINGS: Array = [
	TIMING_BATTLE_START_PRE, TIMING_BATTLE_START_MAIN, TIMING_BATTLE_START_POST,
	TIMING_BATTLE_VICTORY_PRE, TIMING_BATTLE_VICTORY_MAIN, TIMING_BATTLE_VICTORY_POST,
	TIMING_BATTLE_DEFEAT_PRE, TIMING_BATTLE_DEFEAT_MAIN, TIMING_BATTLE_DEFEAT_POST,
	TIMING_ROUND_START_PRE, TIMING_ROUND_START_MAIN, TIMING_ROUND_START_POST,
	TIMING_ROUND_END_PRE, TIMING_ROUND_END_MAIN, TIMING_ROUND_END_POST,
	TIMING_ACT_START_PRE, TIMING_ACT_START_MAIN, TIMING_ACT_START_POST,
	TIMING_PLAY_PRE, TIMING_PLAY_MAIN, TIMING_PLAY_POST,
	TIMING_CLASH_PRE, TIMING_CLASH_MAIN, TIMING_CLASH_POST,
	TIMING_EFFECT_PRE, TIMING_EFFECT_MAIN, TIMING_EFFECT_POST,
	TIMING_DAMAGE_PRE, TIMING_DAMAGE_MAIN, TIMING_DAMAGE_POST,
	TIMING_BLOCK_PRE, TIMING_BLOCK_MAIN, TIMING_BLOCK_POST,
	TIMING_DEATH_PRE, TIMING_DEATH_MAIN, TIMING_DEATH_POST,
	TIMING_DRAW_PRE, TIMING_DRAW_MAIN, TIMING_DRAW_POST,
	TIMING_SHUFFLE_PRE, TIMING_SHUFFLE_MAIN, TIMING_SHUFFLE_POST,
	TIMING_DISCARD_PRE, TIMING_DISCARD_MAIN, TIMING_DISCARD_POST,
	TIMING_RECYCLE_PRE, TIMING_RECYCLE_MAIN, TIMING_RECYCLE_POST,
]

## 全部合法时点名（副本，供测试/调试列出）
static func get_timings() -> Array:
	return _TIMINGS.duplicate()

## 是否合法时点
static func is_known_timing(timing: String) -> bool:
	return _TIMINGS.has(timing)

## 统一入口：在时点触发 —— 先走原来的钩子链（数值修正），再广播到 TimingBus（一次性回调）
## @param hook_chain: 触发哪条链（战斗/回合/行动级用 BattleController.hook_chain；单位级用该单位的 hook_chain）
## 没有监听者时原样返回 value —— 所以只加触发点不改行为
static func trigger_timing(hook_chain, timing: String, value: Variant = 0, ctx: Dictionary = {}) -> Variant:
	if not is_known_timing(timing):
		push_error("HookRegistry.trigger_timing: 未知时点 '%s'（合法值见 doc/battle-rules.md §6.4）" % timing)
		return value
	var result: Variant = value
	if hook_chain != null:
		result = hook_chain.trigger(timing, value, ctx)
	# 面板也走攻击数值链，但不能提前消费真实结算的一次性效果。
	if not SettlePreviewScript.is_active():
		TimingBusScript.emit(timing, ctx)
	return result

## ==================== 钩子文档列表（名字 + 注释） ====================
## 每条字段：name(钩子名) / stage(所属阶段) / value(传入值) / desc(注释) / ctx(可写上下文标记)
static var _HOOK_DOCS: Array = [
	{"name": HOOK_ON_ATTACK_START, "stage": "攻击链", "value": "0",
	 "desc": "攻击开始。可写 ctx 标记改变本次攻击（skip_attack 跳过攻击 / ignore_block 无视格挡）",
	 "ctx": "skip_attack, ignore_block, source, target"},
	{"name": HOOK_CALC_BASE, "stage": "攻击链", "value": "基础攻击力",
	 "desc": "基础攻击力计算，返回修正后的攻击力（临时力量钩子注入点）",
	 "ctx": "source, target"},
	{"name": HOOK_CALC_MULT, "stage": "攻击链", "value": "当前攻击力",
	 "desc": "攻击力倍率，返回 × 倍率后的值",
	 "ctx": "source, target"},
	{"name": HOOK_CALC_ADD, "stage": "攻击链", "value": "0",
	 "desc": "攻击力加算，额外伤害从此累加（蓄力钩子注入点）",
	 "ctx": "source, target"},
	{"name": HOOK_CALC_FINAL, "stage": "攻击链", "value": "原始伤害",
	 "desc": "最终伤害倍率，返回最终伤害（虚弱 ×0.75 注入点）",
	 "ctx": "source, target"},
	{"name": HOOK_ON_ATTACK_HIT, "stage": "攻击链", "value": "最终伤害",
	 "desc": "攻击命中（**扣血之前**），可写 ctx 记录命中附加效果",
	 "ctx": "source, target, hit_index"},
	{"name": HOOK_ON_DAMAGE_DEALT, "stage": "攻击链", "value": "实际扣血量",
	 "desc": "实际造成伤害之后（目标 take_damage() 返回 > 0 才触发；护甲全挡住/被抵消 = 0 不触发）",
	 "ctx": "target, source, source_kind, amount"},
	{"name": HOOK_ON_ATTACK_END, "stage": "攻击链", "value": "0",
	 "desc": "攻击结束，用于收尾/清理",
	 "ctx": "source, target"},
	{"name": HOOK_ON_DAMAGE_RECEIVED, "stage": "受击链", "value": "原始伤害",
	 "desc": "受击最开始（格挡/减伤前），可写 ctx 标记附加效果（残像永久降上限注入点）",
	 "ctx": "source, source_kind, max_hp_reduction"},
	{"name": HOOK_CALC_BLOCK, "stage": "受击链", "value": "基础格挡",
	 "desc": "格挡值计算，返回修正后的格挡",
	 "ctx": "-"},
	{"name": HOOK_ON_DAMAGE_TAKEN, "stage": "受击链", "value": "伤害值",
	 "desc": "受到伤害，返回修正后的伤害（易伤 ×1.5 注入点）",
	 "ctx": "source, source_kind"},
	{"name": HOOK_ON_BLOCKED, "stage": "受击链", "value": "被格挡伤害",
	 "desc": "格挡抵消时触发，可写 ctx 记录格挡反应效果",
	 "ctx": "-"},
	{"name": HOOK_ON_BEFORE_DEATH, "stage": "受击链", "value": "致死伤害",
	 "desc": "死亡前判定，写 ctx.can_die=false 可阻止死亡",
	 "ctx": "can_die"},
	{"name": HOOK_ON_KILL_ENEMY, "stage": "攻击链", "value": "致死伤害",
	 "desc": "击杀敌人时触发，可写 ctx 记录奖惩（贪食/契约 max_hp 奖惩注入点）",
	 "ctx": "source, target, killed, max_hp_gain（有符号变化量）"},
	{"name": HOOK_ON_HEAL, "stage": "受击链", "value": "实际治疗量",
	 "desc": "治疗完成后触发，可写 ctx 记录附加效果（治疗反应注入点）",
	 "ctx": "source_type"},
	{"name": HOOK_CHECK_DISCARD, "stage": "规则门", "value": "需弃牌数",
	 "desc": "弃牌规则门，写 ctx.block_discard=true 阻止弃牌（不弃注入点）",
	 "ctx": "block_discard"},
	{"name": HOOK_CHECK_BATTLE_END, "stage": "规则门", "value": "0",
	 "desc": "战斗结束判定，可改写结束条件与结果",
	 "ctx": "should_end, result, reason"},
	{"name": HOOK_ON_DRAW_COUNT, "stage": "流程", "value": "默认抽牌数",
	 "desc": "抽牌数计算，返回修正后的抽牌数（终末轮回觉醒后抽到满手注入点）",
	 "ctx": "-"},
	{"name": HOOK_BATTLE_START, "stage": "流程", "value": "0",
	 "desc": "战斗开始时触发（只一次，在回合循环之外），可写 ctx 做开局效果",
	 "ctx": "-"},
	{"name": HOOK_ON_DECK_EXHAUSTED, "stage": "流程", "value": "0",
	 "desc": "牌组耗尽时触发，写 ctx.should_die=true 改写死亡条件（终末轮回觉醒后牌组空死亡注入点）",
	 "ctx": "should_die"},
	{"name": HOOK_ON_BATTLE_VICTORY, "stage": "流程", "value": "0",
	 "desc": "战斗胜利时触发，可写 ctx 执行胜利时效果（终末轮回觉醒后生命设为上限50%注入点）",
	 "ctx": "hp_set_ratio"},
	{"name": HOOK_AI_CAN_PLAY, "stage": "敌人AI", "value": "true",
	 "desc": "出牌资格判定，返回 false 阻止该槽位出牌（眩晕/沉默注入点）",
	 "ctx": "enemy, slot_index"},
	{"name": HOOK_AI_PICK_CARD_OVERRIDE, "stage": "敌人AI", "value": "null",
	 "desc": "强制选牌，返回 CardData 则强制出该牌，返回 null 交还通用逻辑（下回合必出X计划注入点）",
	 "ctx": "enemy, hand, available_energy, slot_index"},
	{"name": HOOK_AI_CARD_WEIGHT, "stage": "敌人AI", "value": "1.0",
	 "desc": "选牌权重，返回修正后的权重，通用逻辑按权重抽样（牌组优先级注入点）",
	 "ctx": "enemy, card, slot_index"},
	{"name": HOOK_AI_TARGET_DICE_OVERRIDE, "stage": "敌人AI", "value": "null",
	 "desc": "强制目标骰子，返回 {slot_index} 则强制指向，返回 null 交还通用逻辑（集火注入点）",
	 "ctx": "enemy, card, slot_index, player_slots"},
	{"name": HOOK_AI_TARGET_DICE_WEIGHT, "stage": "敌人AI", "value": "1.0",
	 "desc": "目标骰子权重，返回修正后的权重，通用逻辑按权重抽样（嘲讽吸引注入点）",
	 "ctx": "enemy, card, slot_index, player_slot"},
	{"name": HOOK_AI_ON_PLAYED, "stage": "敌人AI", "value": "0",
	 "desc": "敌人出牌后事件，可读 ctx 记录状态/触发条件（条件触发器注入点）",
	 "ctx": "enemy, card, slot_index, target_dice"},
]

## 流程级钩子：挂在 BattleController.hook_chain 上（不在单位 HookChain 上）。
## 数据声明（buff/被动的 hooks）里出现这些名字时，BuffManager 会注册到流程链（见 doc/passives.md §8.6）。
static var _FLOW_HOOKS: Array = [
	HOOK_BATTLE_START,
	HOOK_ON_DRAW_COUNT,
	HOOK_ON_DECK_EXHAUSTED,
	HOOK_ON_BATTLE_VICTORY,
]

## 是否流程级钩子（决定注册到哪条链）
static func is_flow_hook(hook_name: String) -> bool:
	return _FLOW_HOOKS.has(hook_name)

## 判断钩子名是否为已注册/已文档化的钩子（用于 HookChain 调用前校验）
## 时点名（§6.4）也算已文档化：时点名就是钩子名
static func is_known_hook(hook_name: String) -> bool:
	for doc in _HOOK_DOCS:
		if doc.name == hook_name:
			return true
	return is_known_timing(hook_name)
