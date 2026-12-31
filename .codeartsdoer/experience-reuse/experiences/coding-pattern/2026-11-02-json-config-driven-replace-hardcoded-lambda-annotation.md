---
id: 2026-11-02-json-config-driven-replace-hardcoded-lambda-annotation
title: JSON 配置字段驱动替代代码内硬编码 lambda 标注
category: coding-pattern
nature: technique
created_at: 2026-11-02T21:08:29
updated_at: 2026-11-02T21:08:29
tags: [data-driven, config-vs-code, lambda, annotation, buff-system]
keywords: [数据驱动, JSON 配置, 硬编码 lambda, 来源标注, buffs.json, source_annotation, 配置字段替代代码, register-from-json]
problem_patterns: [hardcoded-lambda-per-item-in-code, config-driven-skeleton-but-text-hardcoded, add-new-item-requires-code-change]
source_sessions: [ses_e63d9057cffefeVlw7B3mi3s5Y]
project: card
severity: medium
quality_score: 81
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-30-source-annotation-callback-separated-from-numeric-hook, 2026-10-30-data-driven-field-chain-audit-no-hardcode, 2026-11-02-emergent-hook-refactor-five-patterns-hardcode-to-hook]
---

# JSON 配置字段驱动替代代码内硬编码 lambda 标注

## Scenario

系统已有"数据驱动骨架"（如 buff_manager 有 `_register_source_annotation` 回调注册机制），但每个 buff 的标注文本是**代码内硬编码 lambda**（`_register_buff_hook` 里 match buff.id 每个 case 写一个 lambda 返回固定文本）。新增 buff 必须改代码加一个 case + lambda，而非只改 JSON。

这是"伪数据驱动"：机制是数据驱动的（注册回调），但内容是硬编码的（lambda 文本）。10 个 buff 只有 5 个注册了标注，剩下 5 个要加就得改代码。

## Key Signals

- 数据加载从 JSON（`data/buffs.json`）读取，但某类行为文本（如来源标注）在代码里 `match buff.id: "strength": lambda: return "伤害+2"`
- 新增一个条目需要同时改 JSON（加数据）和代码（加 match case）——真数据驱动只需改 JSON
- 覆盖不全：部分条目有标注部分没有，且补齐需要改代码
- 代码里有"每个条目一个 lambda/分支"的列表式硬编码

## Essence

数据驱动的完整含义是"**数据字段决定行为**"，而非"数据加载 + 行为硬编码"。若行为可参数化为字段（如标注文本 + 适用条件），就应放 JSON 字段，代码只写一个通用的"从字段生成 lambda"逻辑。

关键判断：标注文本是否能用几个布尔/字符串字段完全描述？若能（如 `text="伤害+{stacks}"`, `is_source=true`, `requires_damage=true`），就该放 JSON；若涉及复杂条件逻辑（如"当且仅当目标有某 buff 时"），才留代码。

## Approach

1. **审计现有硬编码 lambda**：grep 所有 `_register_source_annotation` 调用，列出每个 lambda 的文本和隐含条件。
2. **抽象字段集**：把 lambda 文本和条件归纳为 JSON 字段。本次案例归纳出：
   ```json
   "source_annotation": {
     "text": "伤害+{stacks}",
     "is_source": true,
     "is_target": false,
     "requires_damage": true,
     "requires_nonzero_stacks": true
   }
   ```
3. **在 JSON 每个条目加字段**：把所有硬编码 lambda 的内容迁到对应条目的 `source_annotation` 字段。无标注的条目不加（或加 null）。
4. **写一个通用的"从字段生成 lambda"函数**：
   ```gdscript
   func _register_source_annotation_from_json(buff: BuffData) -> void:
       var ann = _buff_json.get(buff.id, {}).get("source_annotation")
       if ann == null: return
       _source_annotations.append({
           "buff_id": buff.id,
           "generator": func(has_damage, has_block, is_source):
               if ann.get("requires_damage") and not has_damage: return null
               if ann.get("is_source") != is_source: return null
               var text = ann.get("text", "").replace("{stacks}", str(buff.stacks))
               return text
       })
   ```
5. **删除所有硬编码 lambda**：`_register_buff_hook` 的 match case 里移除标注注册，`apply_buff` 新 buff 注册后调 `_register_source_annotation_from_json`。
6. **验证**：新增一个 buff 只改 JSON（加 `source_annotation` 字段）不改代码，标注应自动生效。

## Faster Next Time

- **看到"数据驱动骨架 + 内容硬编码"立即识别为伪数据驱动**：检查加载来自 JSON 但行为文本在代码 match case 里。
- **判断字段化可行性**：lambda 文本能用 ≤5 个字段（text + 几个布尔条件）描述 → 放 JSON；涉及复杂跨条目逻辑 → 留代码。
- **字段命名要自描述**：`is_source`/`requires_damage`/`requires_nonzero_stacks` 比 `flag1`/`flag2` 可读，JSON 配置者不需查代码。
- **模板变量用占位符**：`{stacks}` 在代码里 replace，比拼字符串清晰。
- **覆盖不全即信号**：N 个条目只有 M 个有标注（M<N），且补齐要改代码 → 伪数据驱动。

## Applicability Boundaries

- **适用**：
  - 行为文本可参数化为少量字段（text + 布尔条件）
  - 条目数量多且会增长（新增不应改代码）
  - 已有 JSON 数据源，只需加字段
- **不适用**：
  - 标注逻辑涉及复杂跨条目条件（如"当目标有 A buff 且源有 B buff 时显示 C"）——留代码
  - 标注需要访问运行时大量上下文（如遍历所有敌人）——lambda 闭包更合适
  - 条目数量固定且极少（2-3 个）——硬编码更直接
- **迁移注意**：删除硬编码 lambda 前确认所有条目的 JSON 字段已补齐，否则部分条目丢失标注。

## Evidence or Examples

本项目 `scripts/effects/buff_manager.gd` + `data/buffs.json`：
- 改造前：`_register_buff_hook` 里 `match buff.id: "strength": ... _register_source_annotation("strength", func(has_dmg, has_blk, is_src): return "伤害+%d" % buff.stacks if has_dmg and is_src else null)` —— 5 个 buff 各一个硬编码 lambda，其余 5 个无标注
- 改造后：`buffs.json` 每个 buff 加 `source_annotation` 字段（text/is_source/is_target/requires_damage/requires_nonzero_stacks）；`buff_manager.gd` 删除所有硬编码标注 lambda，新增 `_register_source_annotation_from_json` 从 JSON 读取生成 lambda；`apply_buff` 新 buff 注册后调数据驱动标注
- 补齐 `after_image` 标注（"扣除最大生命"）只需在 JSON 加字段，不改代码
- 遗物来源标注未做（仅 1 个 immortal_cycle 遗物，条件式觉醒效果，字段化收益低）