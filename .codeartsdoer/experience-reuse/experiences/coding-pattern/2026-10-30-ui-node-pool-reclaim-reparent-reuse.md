---
id: 2026-10-30-ui-node-pool-reclaim-reparent-reuse
title: UI 节点池回收复用模式——reparent 跨容器回收 + 拆分清理为隐藏/释放两阶段
category: coding-pattern
nature: technique
created_at: 2026-10-30T00:23:45
updated_at: 2026-10-30T00:23:45
tags: [Godot, node-reuse, reparent, object-pool, lifecycle]
keywords: [UI node reuse, reparent, object pool, reclaim, queue_free, visible false, hide vs free, clear split, hand to dice, dice to hand, 节点复用, reparent 回收, 拆分清理, 隐藏不释放, 全程复用, 卡牌生命周期]
problem_patterns: [UI 节点在容器间转移时被释放重建而非复用, 清理函数一次性释放所有节点导致后续动画拿不到节点]
source_sessions: [ses_e77b42147ffef6DCw11pbdkrpr]
project: card
severity: medium
quality_score: 80
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-23-godot-container-rebuild-free-vs-queue-free
  - 2026-10-29-godot-layout-size-zero-call-deferred-read
  - 2026-10-30-godot-onready-before-ready-pitfall
---

# UI 节点池回收复用模式——reparent 跨容器回收 + 拆分清理为隐藏/释放两阶段

## Scenario

UI 中同一对象（如卡牌）需在多个容器间转移（手牌→骰子→结算中央→牌库→抽回手牌），设计意图是"同一 UI 节点全程复用，不额外实例化"。常见实现缺陷：

1. **转移时释放+重建**：从容器 A 移除时 `queue_free` 节点，到容器 B 时重新 `instantiate`——违反复用意图，且有实例化开销。
2. **清理函数一次性释放所有**：`clear()` 同时释放容器和其中所有节点，但后续动画（如结算显示）需要复用这些节点——清理过早导致动画只能创建临时节点。

典型触发条件：
- 对象有"转移"语义（从一个 UI 区域移到另一个），而非单纯"创建/销毁"。
- 有结算/展示动画需要在清理后仍访问节点。
- 设计文档明确写"同一对象应全程复用"。

## Key Signals

1. **同一 CardData 出现两个 UI 节点**：转移后旧节点残留 + 新节点创建，内存泄漏或视觉重复。
2. **结算动画总走"兜底创建临时节点"分支**：`show_animation` 中 `if card_node == null: card_node = create_temp()` 总是命中——因为清理函数已释放真实节点。
3. **`clear()` 后数组/字典仍持有已释放节点引用**：`is_instance_valid(node)` 为 false，遍历时跳过但节点已不可用。
4. **git 历史中同一区域被反复修复**：泄漏→释放→双节点→回收，多次来回说明节点生命周期管理未形成统一模式。

## Essence

节点全程复用需要两个配套模式：

### 模式一：reparent 回收（跨容器转移）

转移节点到新容器时，**不释放**，而是 `reparent` 到目标容器。当对象回到原容器时，从"节点池"中按数据匹配回收：

```gdscript
# 转移到骰子：reparent 到 root_node（避免原容器布局干扰）
func transfer_to_dice(card_node, dice_node):
    var gp = card_node.global_position
    card_node.get_parent().remove_child(card_node)
    root_node.add_child(card_node)
    card_node.global_position = gp  # 保持视觉位置不变
    _dice_card_nodes[index] = card_node  # 存入节点池

# 回收到手牌：从节点池按 card_data 匹配回收
func reclaim_from_dice(card) -> Control:
    for i in _dice_card_nodes.size():
        var node = _dice_card_nodes[i]
        if node and is_instance_valid(node) and node.get("card_data") == card:
            _dice_card_nodes[i] = null
            node.reparent(hand_container, false)
            node.visible = true
            node.mouse_filter = Control.MOUSE_FILTER_STOP  # 恢复交互
            return node
    return null  # 池中无匹配，需新建
```

**关键**：转移时**不 queue_free**，回收时按 `card_data` 匹配（数据层对象全程同一引用）。

### 模式二：拆分清理为隐藏/释放两阶段

当清理后仍有动画需要复用节点时，拆分为两步：

```gdscript
# 阶段一：隐藏 UI 容器，保留节点（结算前调用）
func hide_bar_ui():
    if _bar and is_instance_valid(_bar):
        _bar.queue_free()  # 只释放骰子栏容器
    _bar = null
    # 不释放 _card_nodes 中的节点！保留供结算动画复用

# 阶段二：释放节点（结算后调用）
func clear_card_nodes():
    for node in _card_nodes:
        if node and is_instance_valid(node):
            node.queue_free()
    _card_nodes.clear()
    _cards.clear()
```

**时序**：`hide_bar_ui()` → 结算动画（复用 `_card_nodes` 中的节点）→ `clear_card_nodes()`。

## Approach

1. **识别转移语义**：grep `queue_free` 出现在"转移/卸载"逻辑中（而非真正销毁场景）——这些是复用违规点。
2. **实现 reparent 转移**：转移时 `remove_child` + `add_child` 到目标父节点，保持 `global_position` 不变，存入节点池。
3. **实现 reclaim 回收**：在新容器构建时，先从节点池按数据匹配回收，匹配不到才 `instantiate`。
4. **拆分清理函数**：若清理后仍有动画/展示需要节点，拆为 `hide_*()`（保留节点）+ `clear_*_nodes()`（释放节点），在动画前后分别调用。
5. **恢复节点交互状态**：reparent 回原容器后，恢复 `visible = true`、`mouse_filter = STOP`、`z_index` 等（转移时可能改为 IGNORE/隐藏）。
6. **验证节点同一性**：在转移/回收前后 `print(node.get_instance_id())` 确认是同一对象，非新建。

## Faster Next Time

- **grep `queue_free` 在转移逻辑中**：任何"卸载/移除/转出"语义函数中的 `queue_free` 都是复用嫌疑点——转移应 reparent 而非释放。
- **回收方法以数据匹配为键**：`node.get("card_data") == card` 用数据层对象身份匹配（数据全程同一引用），比按 index/name 匹配更可靠。
- **拆分清理的判断标准**：问"清理后是否还有代码需要访问这些节点？"——若是，必须拆分为隐藏+释放。
- **git 历史来回修复是信号**：同一区域出现"泄漏→释放→双节点→回收"的反复修复，说明缺少统一的节点池模式，应一次性建立 reclaim 机制。

## Applicability Boundaries

- **适用**：UI 对象在多容器间转移且需全程复用；清理后仍有动画/展示需访问节点；设计明确要求"不额外实例化"。
- **不适用**：对象真正销毁（如敌人死亡、卡牌永久移除）——此时 `queue_free` 正确；对象无转移语义（只在单一容器内增删）；节点创建成本可忽略且复用增加复杂度不划算。
- **reparent 注意**：`reparent` 后需重设 `global_position`（若需保持视觉位置）；`reparent(node, false)` 第二参数 `false` 表示不保持 global position（手动控制时用）。

## Evidence or Examples

本项目（Godot 4.7.1 卡牌游戏 `card`）的卡牌节点生命周期复用：

**模式一实例**（`scripts/battle/ui_controller.gd`）：
- `_reclaim_card_node_from_dice(card)`：从 `_dice_card_nodes` 池中按 `node.get("card_data") == card` 匹配，`reparent(hand_container, false)` 回手牌区，恢复 `visible`/`mouse_filter`/`reset_position()`。
- `update_hand_display` 中先调用 `_reclaim_card_node_from_dice`，返回 null 才 `_create_card_node`。
- `_fly_card_to_dice`：reparent 到 `root_node` 保持 `global_position`，存入 `_dice_card_nodes`。

**模式二实例**：
- 原 `clear_dice_ui()` 一次性释放骰子栏 + 卡牌节点，导致 `show_resolve_animation` 总走兜底创建临时节点。
- 拆分为 `hide_dice_bar_ui()`（释放骰子栏，保留 `_dice_card_nodes`）+ `clear_dice_card_nodes()`（释放节点）。
- `confirm_player_plays`：`hide_dice_bar_ui()` → `_resolve_all_plays()`（结算动画复用节点）→ `clear_dice_card_nodes()`。

**git 提交链**：`dc19b6f7`(释放泄漏) → `4ea926c2`(回收机制) → `ef8e8413`(拆分清理) → `1f47a994`(卸载不释放让回收生效)——四步才形成完整复用模式。