## 伤害来源三态（goal ③）：unit（真实单位）/ none（中毒、环境、规则等无来源）。
## ----------------------------------------------------------------------------
## 为什么需要：`HOOK_ON_DAMAGE_TAKEN` / `HOOK_ON_DAMAGE_DEALT` / `HOOK_ON_DAMAGE_RECEIVED`
## 的 ctx 里现在带 `{source, source_kind}`。之前 `PlayerManager.take_damage()` 把
## `source_type` 写死成 `"enemy"`，导致中毒这种 tick 伤害也被当成"敌人造成"。
##
## 判定口径（强制）：任何"我方/敌方造成伤害"类条件都走 `damage_is_from()`；
## `source == null`（无来源）时一律为假。不要各处自己写 `source is PlayerManager`。
##
## 不用 class_name（headless 下新脚本的全局类名可能还没进类缓存，项目惯例用 preload）。
extends RefCounted

## 来源种类："unit"（有效单位）/ "none"（无来源）
static func kind(source) -> String:
	if source != null and is_instance_valid(source):
		return "unit"
	return "none"

## 统一判定：这条伤害是否由 side（"player" / "enemy"）造成。
## source 为 null / 已释放 / 不是单位 / side 不认识 → 一律 false。
static func damage_is_from(source, side: String) -> bool:
	if kind(source) == "none":
		return false
	if side == "player":
		return source is PlayerManager
	if side == "enemy":
		return source is EnemyUnit
	return false

## 伤害 ctx 的标准来源字段：{source, source_kind}
## take_damage / 受击钩子 / 伤害落地都用这一份，别手拼。
static func ctx(source) -> Dictionary:
	return {"source": source, "source_kind": kind(source)}

## 受击 ctx 里是否有真实单位来源（读 ctx.source_kind；中毒/tick/环境为 false）
## 给"只对单位伤害生效"的受击效果用（如残像），别在调用方自己比较字符串。
static func ctx_has_unit_source(ctx: Dictionary) -> bool:
	return str(ctx.get("source_kind", "none")) == "unit"
