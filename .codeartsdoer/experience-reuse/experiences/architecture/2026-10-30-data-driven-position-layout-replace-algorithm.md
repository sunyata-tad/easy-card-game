---
id: 2026-10-30-data-driven-position-layout-replace-algorithm
title: 数据坐标驱动布局替代算法排列——当敌人数量可变时用 JSON 配置坐标取代分布算法
category: architecture
nature: decision
created_at: 2026-10-30T23:42:26
updated_at: 2026-10-30T23:42:26
tags: [data-driven-layout, position-config, algorithm-vs-data, godot, battle-ui, json-config]
keywords: 数据坐标驱动, 算法排列, 蜂窝分布, 多列布局, BattleConfig, position_x, position_y, EnemyUnit, JSON配置, Control手动position, 敌人数量可变, 布局重构
problem_patterns: 算法排列在敌人数量变化时遮挡或溢出, 布局算法参数难调且脆弱, 分布算法与UI元素尺寸耦合
source_sessions: [ses_e728fbf8dffel3XR0PEobTSiRr]
project: card
severity: high
quality_score: 88
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences:
  - 2026-10-28-battle-ui-left-right-layout-multi-character-slot
  - 2026-10-30-godot-container-separation-dynamic-ui-occlusion
  - 2026-10-30-battle-ui-multi-character-landing-audit
---

# 数据坐标驱动布局替代算法排列——当敌人数量可变时用 JSON 配置坐标取代分布算法

## Scenario

回合制战斗 UI 需要在固定区域内排列数量可变的敌人（1~N 个），每个敌人附带骰子栏、血条等 UI 元素。开发者通常先用算法自动计算位置（等间距分布、多列分列、蜂窝式偏移等），但反复遇到遮挡、溢出、参数难调等问题。经过多轮算法迭代（调 separation → 水平排列 → 多列 → 蜂窝分布）仍无法稳定适配所有敌人数量后，需要决定：继续调算法参数，还是改为数据坐标驱动（每场战斗的敌人位置由 JSON 配置显式指定）？

## Key Signals

出现以下信号说明算法排列应被数据坐标驱动替代：

1. **同一算法在不同敌人数量下表现不一致**：2 个敌人正常，3 个开始遮挡，4 个溢出区域。
2. **反复调整算法参数仍无法覆盖所有数量**：调 separation、调 offset、调列数，每次修好一个数量破坏另一个。
3. **算法参数与 UI 元素尺寸强耦合**：骰子栏高度、血条宽度、槽位间距互相影响，改一个尺寸就要重调算法。
4. **布局调试依赖截图反复试错**：每改一次参数都要运行截图肉眼检查，无法从代码直接推断结果。
5. **精英战/特殊战需要非均匀排列**：Boss 居中、小怪两侧等不对称布局，算法难以表达。

## Essence

核心张力是**"算法的通用性 vs 布局的确定性"**。算法排列试图用一个公式覆盖所有情况，但战斗 UI 的排列需求本质上是**设计决策**（哪个敌人在哪、间距多少），而非数学问题。当敌人数量可变且排列有设计意图时，算法的通用性反而成为负担——每加一种特殊情况就要加一个分支，最终算法比配置表更复杂且更难维护。

数据坐标驱动的核心：**把位置从"算出来的"变为"读出来的"**。每场战斗的敌人位置由 JSON 配置显式指定（`position_x`/`position_y`），运行时直接读取坐标设置 `Control.position`，不再依赖容器自动布局或分布算法。这牺牲了"自动适配任意数量"的通用性，换来的是**每个位置的确定性、可读性、可调试性**。

被否决的替代方案：
- **继续调蜂窝分布算法**：参数空间大（列数、行偏移、间距、缩放），每调一组参数只对特定数量有效，否决。
- **多列分列 + 动态列数**：列数随敌人数量变化，但列内 separation 仍需调，且跨列对齐困难，否决。
- **VBoxContainer 自动布局**：`alignment=CENTER` 在追加子节点时会重新居中导致已有子节点位移（见相关经验），否决。

## Approach

### 1. 定义数据配置格式

为每场战斗创建 JSON 配置，显式指定每个敌人的坐标：

```json
// data/battles/elite_01.json
{
  "enemies": [
    {"id": "goblin", "position_x": 180, "position_y": 40},
    {"id": "orc",    "position_x": 320, "position_y": 80},
    {"id": "goblin", "position_x": 460, "position_y": 40}
  ]
}
```

### 2. 创建配置加载类

```gdscript
class_name BattleConfig
static func load_battle(battle_id: String) -> Dictionary:
    var path := "res://data/battles/%s.json" % battle_id
    return JSON.parse_string(FileAccess.get_file_as_string(path))
```

### 3. 在数据模型中携带坐标

```gdscript
# EnemyUnit 新增坐标属性
var position_x: float = 0.0
var position_y: float = 0.0
# 从配置填充
enemy.position_x = enemy_data.get("position_x", 0.0)
enemy.position_y = enemy_data.get("position_y", 0.0)
```

### 4. 用 Control + 手动 position 替代容器布局

```gdscript
# update_enemy_display: 不再依赖 VBoxContainer 自动排列
for enemy in enemies:
    var node := _create_enemy_node(enemy)
    enemy_container.add_child(node)         # 容器仅作挂载点
    node.position = Vector2(enemy.position_x, enemy.position_y)  # 坐标由数据决定
```

容器从 `VBoxContainer(alignment=CENTER)` 改为普通 `Control`，不参与自动布局。

### 5. 删除算法代码

删除 `_distribute_to_columns`、`_calc_col_y_positions`、蜂窝分布等算法函数，消除参数调优负担。

### 6. 精英战/特殊战复用整体配置

精英战直接引用普通战的 JSON 配置结构，仅替换敌人 ID 和坐标，无需特殊布局逻辑。

## Faster Next Time

- **布局问题反复调参超过 2 轮仍无法稳定时，立即切换到数据坐标驱动**：不要在算法参数空间里无限搜索，设计意图用配置表达比用算法拟合更直接。
- **敌人数量可变 + 排列有设计意图 → 直接用 JSON 配置坐标**：不需要先试算法再放弃，识别到这两个条件即可决策。
- **用 Control + 手动 position 替代 VBoxContainer(CENTER)**：容器自动布局在动态增删子节点时会产生副作用（重新居中），手动 position 无此问题。
- **配置文件按战斗 ID 组织**：`data/battles/<battle_id>.json`，每场战斗一个文件，精英战/特殊战各自独立配置。
- **坐标从设计稿/截图直接量取**：在目标布局截图上量取每个敌人的像素坐标写入 JSON，所见即所得，无需推导。

## Applicability Boundaries

**适用**：
- 敌人/角色数量可变（1~N），且排列有设计意图（非纯均匀分布）。
- 精英战/Boss 战需要特殊非对称布局。
- 布局区域固定，坐标可预先设计。
- 战斗配置已数据化（JSON/CSV），坐标只是新增字段。

**不适用**：
- 角色数量极大且排列无设计意图（如百人战场），此时算法排列更高效。
- 角色位置需动态变化（如位移技能、击退），应用物理引擎而非静态坐标。
- 布局区域尺寸可变（如响应式/多分辨率），纯像素坐标无法自适应，需结合锚点/缩放。
- 单角色战斗（无需排列，直接定位即可）。

**重新评估条件**：
- 若敌人数量增长到配置表难以维护（>20 个/场）→ 重新引入算法排列，但保留配置覆盖机制。
- 若需要支持多分辨率 → 坐标改为相对比例（0.0~1.0）或结合锚点系统。

## Evidence or Examples

- 项目 `card`（Godot 4 卡牌战斗游戏）战斗 UI 重构，commit `30c91401`：
  - 新增 `scripts/battle_config.gd`（`class_name BattleConfig`，静态加载 JSON）。
  - 新增 `data/battles/*.json` 配置文件，每个敌人带 `position_x`/`position_y`。
  - `scripts/systems/enemy_unit.gd` 新增 `position_x`/`position_y` 属性。
  - `scripts/battle/ui_controller.gd` 的 `update_enemy_display` 改为 Control + 手动 position，删除 `_distribute_to_columns`、`_calc_col_y_positions` 等算法函数。
  - `scenes/BattleScene.tscn` 中 `EnemyArea` 从 `VBoxContainer` 改为 `Control`（仅作挂载点）。
- 迭代历程：separation 调整 → 水平排列（被否决）→ 多列布局 → 蜂窝分布 → 数据坐标驱动（最终方案）。前 4 轮均在算法参数空间内搜索，第 5 轮切换范式后一次稳定。
- 验证：Godot CLI 截图验证 + 编译通过，多敌人数量下布局稳定无遮挡。