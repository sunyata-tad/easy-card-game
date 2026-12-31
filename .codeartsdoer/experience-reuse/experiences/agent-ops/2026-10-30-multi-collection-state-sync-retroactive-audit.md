---
id: 2026-10-30-multi-collection-state-sync-retroactive-audit
title: 多并行状态集合同步性回溯审计方法——写入/清除点对表 + deactivate 覆盖核对 + 因果链配对验证
category: agent-ops
nature: methodology
created_at: 2026-10-30T13:37:25
updated_at: 2026-10-30T14:10:29
tags: [state-sync, retroactive-audit, ui-controller, godot, explore-subagent]
keywords: [parallel state collections, sync audit, write clear point table, deactivate coverage, causal chain pairing, set_hand_visible, active index, retroactive check, design intent backtrack, 状态集合同步, 回溯检查, 写入清除点, 因果链, 阶段切换覆盖, 设计意图验证]
problem_patterns: [UI 控制器维护多个并行状态集合但清除/写入不同步导致泄漏或双节点, 设计意图要求对象全程复用但未分层验证数据层与 UI 节点层]
source_sessions: [ses_e77e68cb2ffetcWhZZXe7KP93i]
project: card
severity: high
quality_score: 85
utility_score: 87
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences:
  - 2026-10-06-battle-feedback-completeness-exploration-method
  - 2026-10-30-ui-node-pool-reclaim-reparent-reuse
  - 2026-10-30-old-fix-superseded-by-new-mechanism
  - 2026-10-23-godot-container-rebuild-free-vs-queue-free
---

# 多并行状态集合同步性回溯审计方法——写入/清除点对表 + deactivate 覆盖核对 + 因果链配对验证

## Scenario

回溯检查设计意图时，常遇到 UI 控制器同时维护**多个并行状态集合**（如手牌映射 `current_hand_cards`、骰子数据 `_dice_cards`、骰子节点池 `_dice_card_nodes`、激活索引 `_active_dice_index`）。设计意图要求"同一对象全程复用、不应额外实例化"，但这些集合在不同方法中被独立写入/清除，极易出现：某集合清空了但配套集合没同步、某 deactivate 方法未覆盖所有阶段切换点、某 `set_visible(false)` 未同步重置配套 index——导致节点泄漏、双节点或状态错乱。

此类问题**无法通过通读单一方法发现**，因为同步性是**跨方法、跨集合**的全局性质。需要一套系统化的回溯审计方法，在一次 @explore 探索内给出：每个集合的写入/清除点表、同步缺口、deactivate 覆盖完整性、因果链配对情况、设计意图分层符合性判断。

本场景：Godot 卡牌游戏，回溯检查"卡牌对象生命周期：战斗时创建→打出时进入骰子→结算时显示并进入牌库→抽卡时回到手牌，同一卡牌对象应全程复用"。需审计 `ui_controller.gd` 中 `current_hand_cards` / `_dice_cards` / `_dice_card_nodes` / `_active_dice_index` 四个状态的同步性。

## Key Signals

1. **同一数据对象出现两个 UI 节点**：某集合清空了数据引用但未释放/清理配套节点引用，后续重建创建新节点，旧节点残留 → 双节点 + 泄漏。
2. **某集合 `.clear()` 但不 `queue_free` 节点**：数组/字典清空只断引用，节点仍挂在场景树上（尤其 reparent 到其他父节点后，原父节点 `queue_free` 无法连带释放）。
3. **deactivate/reset 方法只在部分阶段切换点被调用**：grep deactivate 的调用点少于实际阶段切换点数，某些切换路径漏调 → 状态残留到下一阶段。
4. **`set_visible(false)` 与配套 index 未成对重置**：隐藏了 UI 但 `_active_index` 仍指向旧值，下次交互误判"仍有激活"。
5. **旧流程变量仍被填充但新流程消费者不读它**：生产者存活、消费者已切换 → 僵尸队列被填充但永不消费，且可能被误用驱动错误 UI。
6. **设计意图"全程复用"在数据层成立但 UI 节点层断裂**：数据对象（如 CardData）全程同一引用，但 UI 节点（Control）在转移后未被回收，重建时新建。

## Essence

多并行状态集合的同步性是**跨方法全局性质**，必须用"对表法"而非"通读法"审计。核心是三张表 + 两项核对：

### 表一：写入/清除点对表（找同步缺口）

对每个并行集合，grep 出所有**写入点**和**清除点**，制成表格，逐行比对：

| 集合 | 写入点 | 清除点 |
|------|--------|--------|
| 集合 A | 方法X Lxx（创建）、方法Y Lxx（转移入） | 方法Z Lxx（不在列表→释放+erase）、方法W Lxx（clear） |
| 集合 B | ... | ... |

**缺口判定**：若集合 A 在某路径清空了但集合 B 在同路径未同步清空/释放 → 同步缺口。特别关注"erase 数据引用但不释放节点"与"clear 数组但不 queue_free 节点"两种半同步。

### 表二：deactivate/reset 覆盖核对（找阶段切换漏调）

grep 出 deactivate/reset 方法的**所有调用点**，对照实际**所有阶段切换点**（状态机阶段进入、回合切换、点击取消等），确认覆盖完整。同时确认该方法内部**同步重置了所有配套状态**（如 `_active_index = -1` + `set_visible(false)` 成对执行）。

### 表三：因果链配对验证（找 visible/index 不同步）

对每个"显示/隐藏 UI"的调用（如 `set_hand_visible`），列出所有调用点，检查每处是否**同步维护配套 index**。`set_visible(true)` 处 index 应已设为有效值；`set_visible(false)` 处 index 应已重置为 -1。任何单边调用都是嫌疑点。

### 两项核对

1. **旧流程遗留变量核对**：grep 旧流程变量名，确认是否仍被填充；若被填充，追踪其消费者是否仍读取——"被填充但无消费者"是僵尸数据。
2. **设计意图分层验证**：将"全程复用"拆为**数据层**（对象引用是否全程同一）和**UI 节点层**（Control 节点是否回收复用而非新建），分别验证。两层符合性可能不同。

## Approach

1. **枚举并行状态集合**：读 UI 控制器头部 var 声明，识别所有"描述同一对象不同侧面"的并行集合（如数据数组 + 节点数组 + 映射 + 激活索引）。
2. **grep 每个集合的写入/清除点**：对每个集合名 grep 全库，分类为"写入（append/赋值/resize 填充）"和"清除（clear/erase/置 null/queue_free）"，记录 file:line。制成表一。
3. **逐路径比对同步性**：对每个"清除集合 A"的路径，检查同路径是否同步清除/释放集合 B。重点查两类半同步：
   - `erase(key)` 移除引用但未释放节点（转移语义，需确认节点去了哪）。
   - `array.clear()` 清空数组但未 `queue_free` 数组中节点（泄漏语义，需确认节点父节点是否会被连带释放）。
4. **grep deactivate/reset 所有调用点**：对照状态机阶段切换点，确认覆盖完整。读 deactivate 方法体，确认内部成对重置所有配套状态。制成表二。
5. **grep set_visible 类方法所有调用点**：对每处检查配套 index 是否已同步设置/重置。制成表三。
6. **搜索旧流程遗留变量**：grep 旧变量名（如 `pending_card`、`_queued_plays`、旧意图系统名），确认是否仍被填充；若被填充，grep 其消费者确认是否仍读取。标记"被填充但无消费者"为僵尸数据。
7. **分层验证设计意图**：对"全程复用"类意图，分别验证数据层（对象引用全程同一）和 UI 节点层（节点回收复用 vs 新建）。给出每层符合性判断。
8. **结算动画清理核对**：对结算/展示动画，区分"临时实例化节点"（结算后应 queue_free）和"复用节点"（结算后应 visible=false 保留），确认清理逻辑与节点来源匹配。
9. **输出结构化报告**：每个检查项的具体发现（file:line）、按严重程度排序的问题列表、设计意图分层符合性判断表。避免散文式描述。

## Faster Next Time

- **收到"检查状态同步性/生命周期"任务，第一步枚举并行集合**：读 var 声明识别"同一对象多面"的集合组，而非逐方法通读。同步性是跨方法全局性质，通读单一方法无法发现。
- **写入/清除点对表是核心工具**：对每个集合 grep 写入+清除点制表，缺口（A 清了 B 没清）一眼可见——比读代码追踪数据流快得多。
- **重点查两种半同步**：`erase 不释放`（转移语义，确认节点去向）和 `clear 不 queue_free`（泄漏语义，确认父节点是否连带释放）。这两类是同步缺口的高发区。
- **deactivate 覆盖用 grep 计数核对**：grep deactivate 调用点数 vs 实际阶段切换点数，数量不等即有漏调——比逐路径追踪快。
- **因果链配对用调用点表**：`set_visible` 每处调用配对检查配套 index，单边调用即嫌疑——无需追踪完整调用链。
- **设计意图必须分层验证**："全程复用"在数据层和 UI 节点层可能结论不同，只验一层会漏判。数据层验"引用同一"，节点层验"回收复用 vs 新建"。
- **旧流程变量查"生产者+消费者"两端**：grep 变量名只看到被写入不够，必须确认消费者是否仍读取——"被填充但无消费者"是僵尸数据，且可能被误用驱动错误 UI。
- **reparent 后的节点不会被原父节点 queue_free 连带释放**：若节点 reparent 到 root_node，原容器 queue_free 不释放它——clear 数组时必须显式 queue_free 每个节点。

## Applicability Boundaries

- **适用**：UI 控制器/管理器维护多个并行状态集合（数据数组 + 节点数组 + 映射 + 激活索引）且需回溯验证同步性；设计意图含"全程复用/不应额外实例化"；存在阶段切换 deactivate 逻辑；存在旧/新流程交替期。
- **不适用**：单一状态变量的 UI（无并行集合，直接读代码即可）；纯数据层无 UI 节点（不涉及节点释放/复用）；状态集合完全由单一方法独占读写（无跨方法同步问题）。
- **与反馈完整性审计的区分**：`2026-10-06-battle-feedback-completeness-exploration-method` 审计"反馈/信号链是否齐全"（关键词定位+信号链验证+对称对照）；本方法审计"状态集合是否同步"（写入/清除点对表+deactivate 覆盖+因果链配对）。两者目标不同，可互补使用。
- **与节点池回收模式的区分**：`2026-10-30-ui-node-pool-reclaim-reparent-reuse` 给出"复用怎么做"的解决方案；本方法给出"同步性缺口怎么查"的审计方法。先审计定位缺口，再用回收模式修复。
- **reparent 连带释放边界**：本方法假设"reparent 到其他父节点的节点不会被原父节点 queue_free 释放"——这是 Godot 场景树语义（queue_free 只释放节点自身及子节点，不释放已 reparent 走的节点）。其他引擎若语义不同需调整。

## Evidence or Examples

本项目（Godot 4.7.1 卡牌游戏 `card`）的卡牌生命周期同步性审计，`scripts/battle/ui_controller.gd`：

**并行集合组**：`current_hand_cards`（手牌映射 CardData→Control）、`_dice_cards`（骰子数据数组）、`_dice_card_nodes`（骰子节点池数组）、`_active_dice_index`（激活骰子索引）。

**表一（写入/清除点对表）关键缺口**：
- `clear_dice_ui`（L878-890）：`_dice_cards.clear()` + `_dice_card_nodes.clear()` 仅清空数组引用，**不 queue_free 节点**。这些节点在 `_fly_card_to_dice`（L686-688）中 reparent 到 `root_node`，因此 `_dice_bar.queue_free()`（L880）不会连带释放 → 每回合泄漏。
- `_unload_dice_card`（L710-729）：`_dice_cards[index] = null`（L728）清数据引用，但 `_dice_card_nodes[index]` 未清理；`add_to_hand`（L725）触发 `hand_changed` → `update_hand_display` 创建新节点，旧节点残留 → 同一 CardData 双节点。
- `load_card_to_dice`（L649-678）：`current_hand_cards.erase(card)`（L666）+ `_dice_card_nodes[dice_index] = card_node`（L670）——转移语义正确（erase 不释放，节点入池）。

**表二（deactivate 覆盖核对）**：`deactivate_dice_and_hide_hand`（L638-642）调用点：L622（再点同骰子取消）、L1013（点击空白）、`battle_controller.gd` L197/L213/L260（三个阶段切换）。覆盖完整，内部成对重置 `_active_dice_index = -1`（L641）+ `set_hand_visible(false)`（L642）。**此项无缺口。**

**表三（因果链配对）**：`set_hand_visible` 仅两处调用——L631（true，index 已设 L628）、L642（false，index 已重置 L641）。**全部配对，无单边调用。**

**旧流程遗留**：`_player_queued_plays`（`battle_controller.gd:775`）被 `_queue_player_card`（L276-313）填充（L745 调用），但 `confirm_player_plays`（L328-355）使用 `get_loaded_plays()`（L331）不消费它 → 僵尸队列；且 `_update_new_flow_hud`（L317-324）基于它算能量，与基于 `_dice_cards` 的新流程不一致 → 僵尸数据驱动错误 UI。

**设计意图分层验证**：
| 层 | 符合？ | 证据 |
|----|--------|------|
| CardData 数据层 | 符合 | `hand.erase` + `draw_pile.append` + `draw_cards` 全程同一引用 |
| Control UI 节点层 | 不符合 | 转移后 reparent 到 root_node，结算后 visible=false，回手牌时 update_hand_display 新建而非复用 |

**审计效率**：约 8 次工具调用（glob + read ui_controller + read battle_controller + 4 次 grep 集合名/deactivate/set_visible/旧变量 + read card_system）完成五维度审计。

**注**：本审计发现的节点泄漏/双节点/不复用问题，其解决方案（reparent 回收 + 拆分清理两阶段）已由 `2026-10-30-ui-node-pool-reclaim-reparent-reuse` 记录，旧补丁与新机制冲突的陷阱已由 `2026-10-30-old-fix-superseded-by-new-mechanism` 记录。本经验聚焦于**审计方法本身**（如何系统定位这些同步缺口），而非具体修复方案。