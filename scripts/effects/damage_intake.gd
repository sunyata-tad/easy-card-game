## 受击侧数值计算（纯）：钩子修正 → 护甲拆分。
## ============================================================================
## 为什么单独成文件：`PlayerManager.take_damage()` / `EnemyUnit.take_damage()` 里都有一段
## "先过 on_damage_taken 钩子、再按 block 拆分"的算法。结算预演（settle_preview.gd）要算同一个
## 东西但不能扣血，所以抽成纯函数放在这里，两边单位 + 预演都调它，避免"同一条规则写两遍"
## （doc/coding-principles.md 刹车 2）。
##
## 这里只做数值：**不扣血、不发信号、不触发 on_blocked / 死亡钩子**。
## 真正的扣血/发信号/死亡判定仍在各单位自己的 take_damage() 里。
##
## 不用 class_name（headless 下新脚本的全局类名可能还没进类缓存，项目惯例用 preload）。
extends RefCounted

const DamageSource := preload("res://scripts/effects/damage_source.gd")

## 受击侧钩子修正（on_damage_taken，易伤这类）→ 返回修正后的伤害值
static func apply_taken_hooks(unit, amount: int, source) -> int:
	if unit == null or unit.hook_chain == null:
		return amount
	return int(unit.hook_chain.trigger(HookRegistry.HOOK_ON_DAMAGE_TAKEN, amount, DamageSource.ctx(source)))

## 护甲拆分（纯算术）：返回 {modified, blocked, actual}
## ignore_block = true 时护甲不参与（破甲）
static func split_block(unit, modified: int, ignore_block: bool = false) -> Dictionary:
	var blocked := 0
	if not ignore_block and unit != null and int(unit.block) > 0:
		blocked = mini(int(unit.block), modified)
	return {"modified": modified, "blocked": blocked, "actual": modified - blocked}
