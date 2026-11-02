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
## 完整调用规范文档：项目根目录 EFFECT_HOOKS.md
## ============================================================================
class_name HookRegistry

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
const HOOK_ON_ATTACK_HIT: String = "on_attack_hit"
## 攻击结束时触发。value=0，用于收尾/清理
const HOOK_ON_ATTACK_END: String = "on_attack_end"

## ==================== 受击链钩子（防守方流程） ====================
## 受击最开始触发（格挡/减伤之前）。value=原始伤害，回调可写 ctx 标记附加效果
## （after_image 残像钩子注入点：写 ctx["max_hp_reduction"] 永久降上限）
const HOOK_ON_DAMAGE_RECEIVED: String = "on_damage_received"
## 格挡值计算阶段。value=基础格挡，回调返回修正后的格挡
const HOOK_CALC_BLOCK: String = "calc_attack_block"
## 受到伤害时触发。value=伤害值，回调返回修正后的伤害（vulnerable 易伤 ×1.5 注入点）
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

## ==================== 钩子文档列表（名字 + 注释） ====================
## 每条字段：name(钩子名) / stage(所属阶段) / value(传入值) / desc(注释) / ctx(可写上下文标记)
static var _HOOK_DOCS: Array = [
	{"name": HOOK_ON_ATTACK_START, "stage": "攻击链", "value": "0",
	 "desc": "攻击开始。可写 ctx 标记改变本次攻击（skip_attack 跳过攻击 / ignore_block 无视格挡）",
	 "ctx": "skip_attack, ignore_block"},
	{"name": HOOK_CALC_BASE, "stage": "攻击链", "value": "基础攻击力",
	 "desc": "基础攻击力计算，返回修正后的攻击力（临时力量钩子注入点）",
	 "ctx": "-"},
	{"name": HOOK_CALC_MULT, "stage": "攻击链", "value": "当前攻击力",
	 "desc": "攻击力倍率，返回 × 倍率后的值",
	 "ctx": "-"},
	{"name": HOOK_CALC_ADD, "stage": "攻击链", "value": "0",
	 "desc": "攻击力加算，额外伤害从此累加（蓄力钩子注入点）",
	 "ctx": "-"},
	{"name": HOOK_CALC_FINAL, "stage": "攻击链", "value": "原始伤害",
	 "desc": "最终伤害倍率，返回最终伤害（虚弱 ×0.75 注入点）",
	 "ctx": "-"},
	{"name": HOOK_ON_ATTACK_HIT, "stage": "攻击链", "value": "最终伤害",
	 "desc": "攻击命中，可写 ctx 记录命中附加效果",
	 "ctx": "-"},
	{"name": HOOK_ON_ATTACK_END, "stage": "攻击链", "value": "0",
	 "desc": "攻击结束，用于收尾/清理",
	 "ctx": "-"},
	{"name": HOOK_ON_DAMAGE_RECEIVED, "stage": "受击链", "value": "原始伤害",
	 "desc": "受击最开始（格挡/减伤前），可写 ctx 标记附加效果（残像永久降上限注入点）",
	 "ctx": "max_hp_reduction"},
	{"name": HOOK_CALC_BLOCK, "stage": "受击链", "value": "基础格挡",
	 "desc": "格挡值计算，返回修正后的格挡",
	 "ctx": "-"},
	{"name": HOOK_ON_DAMAGE_TAKEN, "stage": "受击链", "value": "伤害值",
	 "desc": "受到伤害，返回修正后的伤害（易伤 ×1.5 注入点）",
	 "ctx": "source_type"},
	{"name": HOOK_ON_BLOCKED, "stage": "受击链", "value": "被格挡伤害",
	 "desc": "格挡抵消时触发，可写 ctx 记录格挡反应效果",
	 "ctx": "-"},
	{"name": HOOK_ON_BEFORE_DEATH, "stage": "受击链", "value": "致死伤害",
	 "desc": "死亡前判定，写 ctx.can_die=false 可阻止死亡",
	 "ctx": "can_die"},
	{"name": HOOK_ON_KILL_ENEMY, "stage": "受击链", "value": "致死伤害",
	 "desc": "击杀敌人时触发，可写 ctx 记录奖惩（贪食/契约 max_hp 奖惩注入点）",
	 "ctx": "max_hp_gain, max_hp_loss"},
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

## 判断钩子名是否为已注册/已文档化的钩子（用于 HookChain 调用前校验）
static func is_known_hook(hook_name: String) -> bool:
	for doc in _HOOK_DOCS:
		if doc.name == hook_name:
			return true
	return false
