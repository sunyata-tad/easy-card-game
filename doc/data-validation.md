# 数据校验（data-validation）

> **来源**：代笔（2026-12-04）。口径按主人要求：JSON 写错字段要在**载入时**就报，而不是等运行时炸。
> 校验器**只读**，绝不改数据。

## 1. 什么时候跑

- **游戏启动时**：`GameData._ready()` 载完数据库后跑一次（`_run_data_validation()`）
  - errors → 一条 `push_error`（多行汇总）；warnings → 一条 `push_warning`
  - **只报不改、不阻塞启动**：数据有问题游戏照样进得去，但日志里立刻能看到
  - 副作用：数据真有 error 时门禁（`run_gate.ps1`）会因"引擎错误数 ≠ 0"而 FAIL —— 这是想要的
- **手动 / CI**：

  ```
  powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check\check_data.ps1
  ```

  退出码：`0` 无 error ｜ `10` 有 error ｜ `30` 没拿到 SUMMARY（崩溃/超时）｜ `40` 环境错（找不到 godot / 场景）

## 2. 校验了什么

| 对象 | 检查项 |
|---|---|
| 卡牌 `data/cards/*.json` | `id` 非空且与文件名一致；`type` ∈ attack/skill/power；`rarity` ∈ 五档；`target_type` ∈ self/single_enemy/single_ally/all_enemies；每个 effect 的 `effect_type` 必须在 `EffectResolver` 的注册表里（直接读 handler 字典，不手抄）；`timing` 非空时必须是 `HookRegistry` 的合法时点；`apply_buff`/`apply_debuff`/`damage_if_debuff` 的 `buff_id` 必须存在于 `data/buffs.json`；`art` 非空时必须存在（只警告） |
| 物品 `data/items/*.json` | `id` 与文件名一致；`max_stack >= 1`；`actions` 是数组且每项有 `id`/`label`/`enabled`（`enabled` 必须是布尔） |
| 敌人 `data/enemies/*.json` | `id` 与文件名一致；`speed_min`/`speed_max` 在 1..99 且 `min <= max`；`slots >= 1`；`deck` 写成数组时检查卡牌 ID 和 `count >= 1`，预设名跳过 |
| 被动 `data/passives/*.json` | `id` 与文件名一致；`hooks` 是非空数组；每条 `hook` 必须是 `HookRegistry` 的已知钩子/时点；`effect` 必须在 `BuffEffects.get_effect_names()` 里（直接读注册表，不手抄） |
| 掉落 `data/drops.json` | 每个 `item_id` 必须在物品表里；结构（敌人 → 数组 → 对象）合法 |
| 等级表 `data/level_rewards.json` | 结构合法：`default`/`levels` 是对象、`levels` 的键是整数等级；**不校验奖励内容** |

## 3. 报错怎么读

每条格式：`对象 文件[或位置]：问题`，例如：

```
卡牌 斩击 第 1 个 effect：effect_type '不存在的效果' 没有注册处理器
卡牌 斩击：rarity 'xxx' 不在 ["basic", "common", "rare", "epic", "unique"]
drops.json 敌人 哥布林 第 1 项：item_id '金币' 不在 data/items/ 里
```

按消息里的文件/字段去改 JSON 即可；校验器不会自动修。改完再跑一次 `check_data.ps1`，看到
`[data] SUMMARY errors=0` 就干净了。

## 4. 已知口径（别误报成 bug）

- **`_` 开头的 JSON 当模板跳过**（如 `data/cards/_模板_卡牌名.json`，它的 id 故意叫"模板示例"），只出一条 warning。
- **缺美术只算 warning**：`assets/` 会被清理重建，不能因此判数据错。
- 2026-12-31：敌人 `deck` 既有预设也有专属数组（见 [腐化法师](framework-gaps.md)）。载入检查不替代 AI 选牌时对 `NoDice` 的拒绝，也不等同于玩家出战校验。
- 校验只看 `data/cards/`、`data/items/`、`data/enemies/`、`data/passives/` 四个目录；`data/cards_draft/` 是草稿，不校验。
