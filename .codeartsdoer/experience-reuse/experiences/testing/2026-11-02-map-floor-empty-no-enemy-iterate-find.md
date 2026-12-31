---
id: 2026-11-02-map-floor-empty-no-enemy-iterate-find
title: 地图层可能为"空楼层"无敌人，进入战斗导航需逐层点击 list_buttons 查找敌人，不能假设第1层有敌人
category: testing
nature: pitfall
created_at: 2026-11-02T17:04:56
updated_at: 2026-11-02T17:58:23
tags: [map, floor, empty, enemy, navigation, battle, list_buttons, game-test]
keywords: [空楼层, 地图层, 找敌人, 进入战斗, 导航, list_buttons, 第N层, 腐化法师, 营地, 逐层查找, MapScreen]
problem_patterns: [assume-first-floor-has-enemy, empty-floor-blocks-navigation, click-enemy-before-checking-list-buttons]
source_sessions: [ses_e64b444caffe3yW3uG3i4Pou08]
project: card
severity: medium
quality_score: 76
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-11-02-testdriver-confirmation-dialog-operation
  - 2026-10-31-file-communication-test-driver
---

# 地图层可能为"空楼层"无敌人，进入战斗导航需逐层点击 list_buttons 查找敌人，不能假设第1层有敌人

## Scenario

用 TestDriver 自动化测试卡牌游戏战斗流程时，从主菜单导航到 BattleScene 的路径是：开始游戏 → 确认对话框 → MapScreen → 点击某层 → 看到该层的可交互对象 → 点击敌人 → 战斗 → 出战 → BattleScene。地图的每一层是随机生成的，**某些层没有敌人，只有一个"空楼层"可交互对象**（也可能是"营地"等非战斗交互）。测试脚本若假设"第1层一定有敌人"直接点击第1层再点敌人，会因找不到敌人按钮而卡住或报错。

典型触发条件：
- 地图层级按程序随机生成，每层的可交互对象类型（敌人/空楼层/营地/宝箱等）不固定。
- 测试需要进入任意一场战斗，但不限定具体哪一层。
- 测试脚本硬编码"点第1层→点敌人"的导航序列。

## Key Signals

1. **点击"第N层"后 `list_buttons` 输出含 `"text": "空楼层"`**：该层的可交互对象是"空楼层"而非敌人名（如"腐化法师"），决定性信号——此层无敌人，需换下一层。
2. **`list_buttons` 输出的可交互对象在 `InteractablesSection/InteractablesContainer/...` 路径下**：敌人/空楼层/营地等可交互对象都出现在 `MapScreen/MainVBox/InteractablesSection/InteractablesContainer/@HBoxContainer@N/@Button@N` 路径下，通过 `text` 字段区分类型。
3. **点击敌人后出现"战斗"按钮**：`InfoContainer/InteractionPanel/.../Button` 的 text 为"战斗"，确认该交互对象是敌人；若点的是"空楼层"不会出现"战斗"按钮。

误导线索：点击"第N层"后 `list_buttons` 仍显示多个"第M层"按钮（地图节点）和"空楼层"，容易以为"空楼层"是敌人名或可点击进入战斗的对象，反复点击"空楼层"无效。

## Essence

地图（MapScreen）的层级是随机生成的，每层的可交互对象类型不固定。进入战斗的正确导航是**逐层探测**而非硬编码第一层：

1. 点击"第N层"（从第1层开始）。
2. `list_buttons` 检查 `InteractablesSection` 下的可交互对象 `text`：
   - 若是敌人名（如"腐化法师"、"哥布林"等，**非**"空楼层"/"营地"/"宝箱"）→ 点击该敌人 → 出现"战斗"按钮 → 点击"战斗" → 点击"出战" → 进入 BattleScene。
   - 若是"空楼层"或非战斗交互 → 回退，点击"第(N+1)层"继续探测。
3. 敌人交互对象与"战斗"按钮是**两步操作**：先点敌人（在 `InteractablesContainer` 内）弹出"战斗"按钮（在 `InfoContainer/InteractionPanel` 内），再点"战斗"进入出战界面，再点"出战"才进 BattleScene。

判断"是否敌人"的可靠方法：点击该可交互对象后 `list_buttons` 出现 `text: "战斗"` 按钮 → 是敌人；不出现 → 不是敌人（是空楼层/营地等）。

## Approach

1. **进入 MapScreen 后，从"第1层"开始逐层探测**：
   ```json
   {"cmd":"click","args":{"target":"第1层"},"delay":1.5}
   ```
2. **`list_buttons` 检查可交互对象**：在返回的按钮列表中找路径含 `InteractablesSection` 的项，读取其 `text`。
3. **判断是否敌人**：
   - `text` 为"空楼层"/"营地"/"宝箱"等已知非战斗类型 → 非敌人，点下一层。
   - `text` 为未知名（可能是敌人名）→ 点击它，再 `list_buttons` 看是否出现"战斗"按钮确认。
4. **找到敌人后三步进入战斗**：
   ```json
   {"cmd":"click","args":{"target":"<敌人名>"},"delay":1.0}
   {"cmd":"click","args":{"target":"战斗"},"delay":1.0}
   {"cmd":"click","args":{"target":"出战"},"delay":3.0}
   ```
5. **`get_state` 确认进入 BattleScene**：`battle_state` 字段存在（如 `TURN_PREPARE`）即确认进入战斗。
6. **遍历完所有层仍无敌人**：地图可能全部随机为非战斗层，需重新开始游戏生成新地图，或接受本次无法进入战斗。

## Faster Next Time

- **不要硬编码"点第1层→点敌人"**：用逐层探测循环，遇到"空楼层"自动跳到下一层。
- **判断敌人的可靠方法**：点击可交互对象后 `list_buttons` 出现"战斗"按钮 = 敌人；不出现 = 非敌人。不要靠名字猜（敌人名不固定）。
- **可交互对象路径特征**：`InteractablesSection/InteractablesContainer/@HBoxContainer@N/@Button@N`，`@N` 实例编号每次不同，不要硬编码路径，用 `text` 匹配。
- **"敌人→战斗→出战"是三步**：不是点敌人直接进战斗，中间有"战斗"按钮（弹出出战界面）和"出战"按钮（确认进入）两步。
- **遇到连续多层空楼层不要卡住**：本次实测第1、2层均为空楼层，第3层才有"腐化法师"，至少探测到第3层。

## Applicability Boundaries

- **适用**：本项目（card）地图随机生成、每层可交互对象类型不固定的战斗导航测试。
- **适用**：任何"地图层级随机、需找到特定类型交互对象"的测试导航（不限于敌人，找营地/宝箱同理）。
- **不适用**：地图固定布局的游戏（每层内容确定），可直接硬编码导航路径。
- **不适用**：测试目标就是特定某一层（如"测试第5层 Boss"），此时需确保该层有目标，否则是测试数据问题而非导航问题。
- **边界**：依赖本项目 MapScreen 的 UI 结构（`InteractablesSection`/`InfoContainer/InteractionPanel` 路径约定）和可交互对象命名（"空楼层"/"营地"/"战斗"/"出战" 等中文 text）。若 UI 重构改名或改路径，判断逻辑需同步更新。

## Evidence or Examples

本项目（card，Godot 4.7.1）本次实测导航序列：

**第1层——空楼层**：
```
click "第1层" → list_buttons 含 {"text":"空楼层","path":".../InteractablesContainer/@HBoxContainer@33/@Button@32"}
```
无可战斗敌人，换层。

**第2层——空楼层**：
```
click "第2层" → list_buttons 含 {"text":"空楼层","path":".../@HBoxContainer@37/@Button@36"}
```
仍无敌人，换层。

**第3层——有敌人**：
```
click "第3层" → list_buttons 含 {"text":"腐化法师","path":".../@HBoxContainer@41/@Button@40"}
click "腐化法师" → list_buttons 新增 {"text":"战斗","path":".../InfoContainer/InteractionPanel/@HBoxContainer@46/@Button@45"}
click "战斗" → list_buttons 含 {"text":"出战","path":"/root/PreBattleCardSelect/@Button@63"}
click "出战" → get_state.battle_state = "TURN_PREPARE"（确认进入 BattleScene）
```

**地图节点路径特征**：层级按钮在 `MapSection/NodeContainer/@Button@N`，可交互对象在 `InteractablesSection/InteractablesContainer/@HBoxContainer@N/@Button@N`，两者路径不同，`list_buttons` 混合返回时按路径前缀区分。