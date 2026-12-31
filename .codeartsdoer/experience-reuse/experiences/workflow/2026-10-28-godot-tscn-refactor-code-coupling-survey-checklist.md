---
id: 2026-10-28-godot-tscn-refactor-code-coupling-survey-checklist
title: 重构 Godot .tscn 场景前的代码耦合调研清单
category: workflow
nature: methodology
created_at: 2026-10-28T22:41:41
updated_at: 2026-10-28T22:41:41
tags: [godot, tscn-refactor, code-coupling, dead-node, get_node]
keywords: [tscn, 场景重构, 代码耦合, 死节点, get_node_or_null, 硬编码路径, 动态创建节点, HBoxContainer, 容器布局, 节点路径同步]
problem_patterns: [tscn-node-path-mismatch, dead-node-in-scene, hardcoded-get-node-path]
source_sessions: [ses_e7d141d25ffeuWVj3w3py3NMV6]
project: card
severity: medium
quality_score: 86
hit_count: 2
last_hit_at: 2026-11-23T22:23:49
low_quality_hit_count: 0
tier: S
related_experiences:
  - 2026-10-28-pixel-ui-refactor-three-approach-tradeoff-and-incremental-rollout
  - 2026-10-22-godot-control-property-assignment-silent-failure
---

# 重构 Godot .tscn 场景前的代码耦合调研清单

## Scenario

需要重构一个 Godot `.tscn` 场景文件（调整节点树结构、改名、删除/合并节点、改变容器类型）时，场景中节点的路径和名称被 `.gd` 脚本通过 `get_node()` / `get_node_or_null()` 以字符串字面量硬编码引用。直接改 `.tscn` 而不同步改代码，运行时会得到 `null` 引用或找不到节点的静默失败。

典型触发条件：UI 改版、像素风重构、布局调整、清理场景中遗留的模板节点。本经验产生于调研战斗界面 `BattleScene.tscn` 重构前的代码耦合关系。

## Key Signals

重构 `.tscn` 前若出现以下信号，必须先做耦合调研再动手：

1. 脚本中存在大量 `get_node("...")` / `get_node_or_null("...")` 字符串字面量路径（如 `"Background/HandArea"`）。
2. 场景中存在看似模板的节点（如 `EnemySlot`、`CardTemplate`），但不确定代码是否实例化它们。
3. 同一区域既有 `.tscn` 里静态定义的子节点，又有代码动态 `add_child()` 创建的节点，父子关系混杂。
4. 容器节点（`HBoxContainer`/`VBoxContainer`）与非容器 `Control` 混用，布局行为不一致。
5. 重构目标涉及改名、改路径、删除节点或改变容器类型中的任意一项。

## Essence

重构 `.tscn` 的风险完全来自"代码以字符串路径硬编码引用了场景节点"。安全重构的关键不是凭记忆改代码，而是先用静态搜索把所有耦合点枚举出来，再按"高风险 / 中风险 / 可安全删除 / 动态创建不受影响"四类分类，生成一份代码同步修改清单。其中最易漏的是**死节点**（`.tscn` 里定义但代码运行时 `free()` 掉或从不引用的节点）——它们看起来要同步改，实际可直接删除。

## Approach

### 1. 枚举所有硬编码节点路径（高风险清单）

在项目脚本目录执行：

```bash
grep -rn "get_node\|get_node_or_null" --include="*.gd" scripts/
```

重点关注形如 `root_node.get_node_or_null("Background/HandArea")` 的**字符串字面量路径**（非变量拼接）。每条记录：文件、行号、路径字符串、目标节点。这些是"改 `.tscn` 节点路径或名称必须同步改代码"的高风险点。

### 2. 枚举子节点名引用（中风险清单）

同样在 `get_node` / `get_node_or_null` 结果里，筛选**相对子节点名**（如 `get_node_or_null("HPLabel")`，无 `/`）。这些是"改子节点名必须同步改代码"的中风险点。还要检查 `@onready var x = $ChildName` 的 `$` 简写引用。

### 3. 识别死节点（可安全删除清单）

对 `.tscn` 中每个节点，判断是否为死节点：

1. **静态搜索**：`grep -rn "<NodeName>" --include="*.gd" scripts/`，若代码中完全无引用，候选死节点。
2. **运行时销毁分析**：搜索 `for child in <container>.get_children(): child.free()` / `queue_free()` 模式。若容器在 `update_*` / `_clear_*` 方法里会清空所有子节点，则 `.tscn` 里该容器的模板子节点运行时必被销毁，是死节点。
3. **替代实例确认**：若代码用 `load("res://scenes/X.tscn").instantiate()` + `add_child()` 动态创建同类节点，则 `.tscn` 里的静态模板节点是死节点。

死节点可直接从 `.tscn` 删除，无需同步改代码。

### 4. 识别动态创建节点（不受 `.tscn` 重构影响清单）

搜索以下模式，这些节点不在 `.tscn` 中，重构 `.tscn` 不影响它们：

- `XxxContainer.new()` / `Control.new()` / `Label.new()` 后 `add_child()`
- `load("res://scenes/X.tscn").instantiate()` 后 `add_child()`
- `set_script(load(...))` 动态附加脚本

但要记录它们的**父节点**（`add_child` 的接收方），因为父节点若在 `.tscn` 中被改名/删除，动态节点的挂载点会失效。

### 5. 区分容器自动布局 vs 手动定位

检查 `.tscn` 中节点 `type`：

- `HBoxContainer` / `VBoxContainer` / `GridContainer`：子节点位置由容器自动排列，代码只需 `add_child()`，不要手动设 `position`。
- `Control`（非容器）：子节点位置需代码手动计算（如 `HandLayoutPresets.get_card_position(...)`），`add_child()` 后还要设 `global_position`。

重构时若要把容器改成 `Control` 或反之，必须同步调整代码里的定位逻辑。

### 6. 输出四类清单

把以上结果整理成表：

| 类别 | 含义 | 重构动作 |
|------|------|---------|
| 高风险 | 路径硬编码，改路径必改代码 | 改 `.tscn` 时逐条同步改 `.gd` |
| 中风险 | 子节点名硬编码，改名必改代码 | 改名时逐条同步改 `.gd` |
| 可安全删除 | 死节点，代码不引用或运行时销毁 | 直接从 `.tscn` 删除 |
| 动态创建 | 不在 `.tscn` 中，代码运行时创建 | 重构 `.tscn` 不影响，但需检查其挂载父节点 |

## Faster Next Time

- **先 grep 再动手**：重构 `.tscn` 前第一步永远是 `grep -rn "get_node\|get_node_or_null" --include="*.gd"`，不要凭记忆和直觉改代码。
- **死节点优先识别**：`.tscn` 里那些"看起来像模板"的节点（带 Sprite/Label/Bar 子节点的完整结构）最可能是死节点，优先用 `free()` / `instantiate()` 模式确认，确认后大胆删除可大幅缩小重构面。
- **动态创建节点不进 `.tscn`**：若发现某类节点（如骰子栏、信息面板、目标标记）全是代码动态创建，重构 `.tscn` 时可完全忽略它们，只关注其挂载父节点路径。
- **容器类型决定定位代码**：改容器类型（Container ↔ Control）是高风险操作，必须同步检查代码里是否有手动 `position` / `global_position` 赋值或 `HandLayoutPresets` 类的布局计算。
- **父节点挂载点差异**：动态节点 `add_child` 的接收方可能不同（有的加到 `root_node`，有的加到 `player_area.get_parent()`），重构父节点路径时要逐个核对动态节点的挂载点。

## Applicability Boundaries

**适用**：
- Godot 3.x / 4.x 项目重构 `.tscn` 场景文件。
- 节点引用以 `get_node` / `get_node_or_null` / `$` 字符串路径为主的项目。
- UI 改版、布局调整、清理模板节点的重构。

**不适用**：
- 新建场景（无历史代码耦合）。
- 使用唯一节点名（`%NodeName` / `unique_name_in_owner`）全量引用的项目——这类引用与节点路径解耦，改路径不影响代码，只需保证节点名唯一性。
- 非 Godot 项目。
- 仅改节点属性（如 `offset_top`、`custom_minimum_size`）而不改节点树结构/名称的重构——属性改动通常不涉及代码耦合。

**注意事项**：
- `@onready var x = $ChildName` 的 `$` 简写也是硬编码引用，grep 时要包含 `$` 模式。
- `call("set_target", node)` 等字符串方法名调用不涉及节点路径耦合，无需纳入清单。
- 经验 `2026-10-22-godot-control-property-assignment-silent-failure` 提醒：代码中动态创建节点时应用 `set_anchors_preset()` 而非直接赋值 `anchors_preset`，重构时新增动态节点需保持此模式。

## Evidence or Examples

以 `card` 项目 `BattleScene.tscn` 重构调研为例（session `ses_e7d141d25ffeuWVj3w3py3NMV6`）：

**高风险（5 条路径硬编码）** — `scripts/battle/ui_controller.gd` 第 188-194 行：
```gdscript
hand_container = root_node.get_node_or_null("Background/HandArea")      # 188
enemy_container = root_node.get_node_or_null("Background/EnemyArea")    # 191
player_area = root_node.get_node_or_null("Background/PlayerArea")       # 192
end_turn_button = root_node.get_node_or_null("EndTurnButton")           # 193
deck_info_node = root_node.get_node_or_null("DeckInfo")                 # 194
```
`scripts/battle.gd` 第 28/148/152 行：`get_node_or_null("ExitButton")`。

**中风险（子节点名硬编码）** — `ui_controller.gd` 第 479-480、502-504、518-519、1231、1650、1678 行：`"HPLabel"` / `"HPBar"` / `"BlockLabel"` / `"DrawPile"` / `"DiscardPile"` / `"IntentLabel"` 等。`enemy_ui.gd` 第 4-7 行 `@onready var name_label: Label = $NameLabel` 等。

**可安全删除（死节点）**：
- `Background/EnemyArea/EnemySlot`（含 EnemySprite/EnemyName/HPBar/HPLabel，`BattleScene.tscn` 第 49-85 行）：`ui_controller.gd` 第 435-436 行 `for child in enemy_container.get_children(): child.free()` 运行时销毁，由 `EnemyUI.tscn` 实例替代。
- `Background/HandArea/CardTemplate`（含 CardFrame/CardName/CardDesc/CardType，`BattleScene.tscn` 第 161-185 行）：`grep "CardTemplate" *.gd` 无任何匹配，卡牌实际用 `scenes/Card.tscn`。

**动态创建（不受 `.tscn` 重构影响）**：`PlayerInfoVBox`（`ui_controller.gd` 第 531-544 行）、`DiceBar`（第 565-573 行）、`EnemyDiceBar_*`（第 600-611 行）、`TargetMarker`（第 127-130 行）、`StateDisplay`、`DragArrow`、`CardSelectBar`、`EnergyLabel`/`SlotsLabel`（第 1689-1694、1706-1710 行）。挂载父节点差异：玩家骰子栏加到 `player_area.get_parent()`（=Background），敌人骰子栏加到 `root_node`。

**容器类型差异**：`EnemyArea` 是 `HBoxContainer`（`tscn` 第 39 行，`separation=80`，代码只 `add_child`）；`HandArea` 是 `Control`（`tscn` 第 149 行，卡牌位置由 `HandLayoutPresets.get_card_position()` 手动计算，`ui_controller.gd` 第 359 行）。