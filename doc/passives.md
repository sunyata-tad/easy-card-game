# 角色被动（Passives）

> **状态：设计；第 1 步 + 样板 P-1 已实现（2026-12-04）**（2026-12-04 定：遗物系统改造成"角色被动"）。
> 来源：主人口述 + 对现有遗物实现的调研（§6）。
> 相关：`attributes.md`（被动是角色属性的一部分）、`progression.md`（怎么获得）、`battle-rules.md`（生效走钩子）。

---

## 0. 一句话

遗物退场，"被动"上位：它不占卡组、不占背包，是**挂在角色身上、全局生效的规则修改器**。玩家有，**敌人也有**。

---

## 1. 它是什么

- 一种**角色属性**，和生命、能量上限、速度区间、槽位并列——不是道具、不是装备
- **全局生效**：带在身上就影响整场战斗 / 整局
- 生效方式**复用现有钩子系统**：一个被动 = 往钩子链上注册若干回调，和现在的 buff、遗物是同一个机制，不另开一条路

---

## 2. 和旧"遗物"的关系

- 旧遗物（`data/relics.json`）**改造成被动**：数据格式、钩子接入方式基本沿用，不推倒
- 「终末轮回」直接改写成一条被动，**效果不变**（现在它能跑，改造后还得能跑）
- "遗物"这个叫法在文档里标废弃，见 `direction.md` §2 台账

---

## 3. 数据形状（已落地，见 §8.6）

```json
{
  "id": "guard_plus",
  "name": "护甲 +1",
  "description": "每次获得护甲时，额外 +1。",
  "rarity": "common",
  "hooks": [
    {"hook": "calc_attack_block", "effect": "add_value", "priority": 10, "params": {"n": 1}}
  ]
}
```

> 一个被动 = 名字 + 描述 + 若干「钩子 → 效果」。`effect` 是效果注册表里的名字（见 §6.4 / `buff_effects.gd`）。
> 常驻标记不写在 JSON 里：`PassiveDatabase` 构造 `BuffData` 时强制 `permanent: true` / `duration: -1` / `stacks: 1`（§8.1）。
> `rarity` 只给以后的被动池用，不参与生效。

---

## 4. 谁有、怎么拿

| 谁 | 现在 | 以后 |
|---|---|---|
| 玩家 | **初始无被动**（先不发） | 升级给、探索给、剧情给——途径预留，见 `progression.md` |
| 敌人 | 先给几个"随便设计"的用来验证 | 设计敌人时，**被动是必填三件套之一**（被动 / 卡组 / 属性） |

**显示在哪（2026-12-04 已实现）**：角色悬浮窗（`scripts/ui/inventory_overlay.gd`）的**属性页**——属性列表下面空一行，小标题「被动」，每条被动一行「名字 + 描述」（纯文本、不放图标），没有被动时显示「无」。数据取自 `GameData.player_passives` → `PassiveDatabase.get_passive(id)`。**不进战斗内的 buff 栏**（边界见 §9）。

---

## 5. 明确不做

- 不实现获取流程（现在只是留口子）
- 不做被动升级、合成、洗练
- 不做"被动槽位上限"（以后可能要，先不设）
- 不定义被动稀有度怎么影响强度

---

## 6. 实现设计（2026-12-04 调研后）——（§6 的"独立 PassiveManager"路线已被 §8 取代，保留作调研记录）

### 6.1 现状：遗物是怎么生效的

调研结论——**现在没有"效果声明"，只有"给每个遗物写一段代码"**：

| 层 | 现状 |
|---|---|
| 数据 `RelicData` | 只有 id / name / description / flavor / repeatable / rarity，**不含任何效果** |
| 管理 `RelicManager` | 按 id 硬编码：`if has_relic("immortal_cycle")` 分支 + 5 个钩子回调函数 |
| 钩子 | 两条链：玩家 `HookChain`（`before_death` / `damage_taken`）+ 战斗流程钩子（`draw_count` / `deck_exhausted` / `victory`） |
| 觉醒态 | `_awakened: Array`，遗物私有的状态 |

`HookChain.register(hook_name, callback, priority, id)` 是现成的挂载点，`trigger(hook, value, ctx)` 触发——**这是可以复用的全部机制**。

### 6.2 关键决定：不能继续按 id 写 if

如果新被动也这么写，加一条被动 = 加一段 `if has_passive("xxx")`，很快就回到老路，而且敌人被动会再复制一遍。

所以被动必须有**效果注册表**——和 `effect_resolver.register_effect_handler()` 同一种模式：数据只写"用哪个效果 + 参数"，代码只写"效果怎么实现"。

### 6.3 数据形状

```json
{
  "id": "terminal_cycle",
  "name": "终末轮回",
  "description": "……",
  "rarity": "epic",
  "stackable": false,
  "hooks": [
    {"hook": "before_death",   "effect": "immortal_awaken",        "priority": 10,  "params": {}},
    {"hook": "damage_taken",   "effect": "redirect_damage_to_all", "priority": 30,  "params": {}},
    {"hook": "draw_count",     "effect": "fill_hand_when_awakened","priority": 50,  "params": {}},
    {"hook": "deck_exhausted", "effect": "die_when_awakened",      "priority": 50,  "params": {}},
    {"hook": "battle_victory", "effect": "hp_ratio_when_awakened", "priority": 50,  "params": {"ratio": 0.5}}
  ]
}
```

- 每条 hook 可以带一个可选的 `label`（显示名）：同一个被动挂多个钩子时，"本次结算的钩子调用"面板用它区分（例：`终末轮回：伤害转移` / `终末轮回：死亡前拦截`）。没有 `label` 时用被动 `description` 的第一句；见 `doc/ui-design-concerns.md` C-24。

### 6.4 注册表

新建 `scripts/effects/passive_effects.gd`（class_name `PassiveEffects`）：

```
PassiveEffects.register("immortal_awaken", func(params: Dictionary, ctx: Dictionary) -> Callable)
```

- 注册时把 `params` bind 进 Callable，钩子触发时只传 `(value, ctx)`
- 未注册的 `effect` 名 → 载入时 `push_error`（由 `DataValidator` 兜住）
- 同一被动可以有多个钩子条目，靠 `priority` 决定顺序

### 6.5 宿主与注入

| 位置 | 加什么 |
|---|---|
| `PlayerManager` | `passives: Array[PassiveData]`（替代 `relic_manager` 的持有职责） |
| `EnemyUnit` | 同上，数据来自 `EnemyData.passives` |
| `battle_controller._on_battle_start()` | 统一遍历双方被动 → 注册钩子 |
| 战斗结束 | **注销**本场注册的钩子（现在遗物是永久注册，跨战斗会残留） |

### 6.6 觉醒态改成通用字段

现在 `_awakened` 是遗物私有。改成每个被动实例自带 `state: Dictionary`，handler 通过 `ctx["passive_state"]` 读写。

这样任何被动都能有"触发一次后转变"的状态，不用为每个被动再造一个 `_xxx_awakened`。

### 6.7 迁移终末轮回（验收标准）

1. 新建 `data/passives/terminal_cycle.json`，把 §6.3 那 5 条钩子写进去
2. 把 `RelicManager` 里的 5 个函数搬成 `PassiveEffects` 的 handler，逻辑一字不改
3. `_load_player_relics()` 改成 `_load_player_passives()`
4. **验收**：改造前后跑同一场带终末轮回的战斗，逐回合结果一致（可以用门禁的黄金基线思路比）
5. 旧 `data/relics.json` 与遗物 UI 暂时保留，标"改造中"，不删

### 6.8 本批先不做

- 敌人被动的具体数据（通道留好，内容阶段填）
- 被动获取流程（升级/探索/剧情）
- 遗物 UI 改名（`relic_choice_card` / `relic_reward_screen` 先不动）
- 被动叠加、互斥、上限规则

---

## 7. 样板被动（用来检验设计，2026-12-04）

拿两条最普通的被动走一遍，看数据结构够不够用。

### 7.1 P-1「每次获得的护甲 +1」

```json
{
  "id": "guard_plus",
  "name": "护甲 +1",
  "description": "每次获得护甲时，额外 +1。",
  "hooks": [
    {"hook": "calc_attack_block", "effect": "add_value", "params": {"n": 1}}
  ]
}
```

- 一个**通用 handler** `add_value(n)`，以后「伤害 +1 / 抽牌 +1 / 治疗 +1 / 速度 +1」全部复用，换参数而已
- 不需要觉醒态，不需要特殊注销
- 结论：最简单的一类被动，走注册表是零成本的
- **2026-12-04 已按此形状落地为 `data/passives/guard_plus.json`（样板 P-1），管线见 §8.6**

### 7.2 P-2「造成伤害时，对目标施加一层 xx buff」

> **版本说明（2026-12-31 对账）**：以下样例不是已注册内容。§7.2–7.3 的「缺钩子 / 缺 target」是 12 月初调研记录，实际已补，见 [framework-gaps.md](framework-gaps.md) 与 [战斗规则 §6.1](battle-rules.md)。

```json
{
  "id": "burn_on_hit",
  "name": "灼痕",
  "description": "造成伤害时，对目标施加 1 层灼烧。",
  "hooks": [
    {"hook": "on_damage_dealt", "effect": "apply_buff_to_target", "params": {"buff": "burn", "stacks": 1}}
  ]
}
```

**语义（2026-12-04 主人定，四条）**：

1. 时点**与卡牌无关**——一次真实的伤害就是一次触发；一张牌打两段伤害就触发两次
2. 被护甲**全部挡住** → 不算造成伤害，不触发
3. 被对拼**抵消** → 不算造成伤害，不触发
4. 对拼里只有**差值那一次伤害**，只触发一次

**判定方式**：拿 `take_damage()` 的返回值，`> 0` 才算。它返回的已经是「扣完护甲后实际掉的血」，正好满足第 2 条。

**但要一个新钩子。** 现在没有"造成伤害之后"这个点：

- `on_attack_hit` 在**扣血之前**触发，适合"命中时改数值"，不适合"实际造成了伤害"
- 而且它的 ctx 里**没有 target**（见 §7.3），拿不到"对谁施加"

所以建议新增 `on_damage_dealt`：参数 `target` / `source` / `source_kind` / `amount`（实际扣血量），只在 `amount > 0` 时触发。

### 7.3 调研补记：钩子链缺 target

`hook_registry.gd` 里这几处的 ctx 声明是 `-`：

- `calc_attack_base` / `calc_attack_mult` / `calc_attack_damage` / `calc_attack_final` / `on_attack_hit`

但好几类想要的效果都需要知道"打的是谁"：

- P-2「造成伤害时对目标施加」
- 「击杀时取卡」（`on_kill_enemy` 也需要 target）
- 背刺 / 弱点类（依赖目标状态）

**结论**：这次要把 `target` / `source` 补进攻击链的 ctx。不补的话，被动只能在"纯数值加减"里打转，做不出任何"对目标做事"的被动——而后者才是被动好玩的地方。

---

## 8. 实现路线修订（2026-12-04 主人定：**被动 = 常驻 buff**）

> 2026-12-31：`BuffEffects.register` 的 `preview_safe` 默认关闭，仅允许纯修正开启。`BuffManager` 把许可交给 `HookChain`；预演不靠每个副作用自己记得提前返回。见 [引擎运行规范 §5、§7](architecture.md)。

原来的 §6 把它当成一个新物种（PassiveData / PassiveManager），方向错了。按主人的定义：

> 被动可以视作一个**常驻的 buff**，只是没有层数之类的属性。

### 8.1 这意味着什么

- **不新造管理器**：被动挂在现有 `BuffManager` 上，用它的生命周期（注册钩子 / 撤销 / UI 显示）
- **数据形状就是 buff 的形状**：`id / name / description / hooks`，额外标一个"常驻、无层数"
- 敌人和玩家各有一个 `BuffManager`，所以"敌人也有被动"天然成立

### 8.2 但 buff 现在也是按 id 硬编码的

调研 `buff_manager.gd` 发现，`_register_buff_hook()` 里是一条 if 链：

```
strength  → calc_attack_damage  +stacks
weak      → calc_attack_final   ×0.75
vulnerable→ on_damage_taken     ×1.5
ignore_block / no_discard / after_image / thin_burial ...
```

**和遗物是同一个毛病**：效果写在代码里，数据只管名字和描述。

所以"被动 = 常驻 buff"不自动等于"数据驱动"，要补的还是同一件事：**buff 的效果也改成「数据声明 + 注册表」**。

### 8.3 分两步走

**第 1 步（本次）**
- `BuffData` 加 `hooks` 数组（形状同 §6.3）
- 加效果注册表 `passive_effects.gd`（或叫 `buff_effects.gd`，名字实现时定）
- **新被动全部走 hooks 声明**；现有 6 个 buff 暂不动，继续走 if 链
- 加"常驻 / 无层数"标记：不显示层数、回合结束不衰减、不参与层数类效果

> **第 1 步已完成（2026-12-04）**：`BuffData.hooks` + `BuffEffects` 注册表（`scripts/effects/buff_effects.gd`，内置 `add_value`）+ `permanent` 标记已落地；`BuffManager._register_buff_hook()` 先注册数据声明的 hooks、再走原 if 链；现有 6 个 buff 一行没改。

**第 2 步（以后）**
- 把现有 6 个 buff 的硬编码迁到 hooks 声明
- `_register_buff_hook()` 退化成"读表 → 查注册表 → 注册"
- 那时 buff 和被动就是同一条路，只有"常驻/层数"的区别

### 8.4 遗物怎么改

「终末轮回」不再需要 `RelicManager` 那套专属逻辑，改写成：

1. 一条常驻 buff 数据，`hooks` 里写 5 条（before_death / damage_taken / draw_count / deck_exhausted / battle_victory）
2. 对应的 5 个 handler 放进注册表
3. `RelicManager` 保留到 UI 改造完再退役

### 8.5 为什么先不动现有 buff

现有 6 个 buff 是战斗能跑的基础，一起改风险高、收益低。先让**新东西**走新路，等新路被验证过（至少一条被动真的跑起来），再回头迁旧的——这就是文档化之后"逐步统一"的节奏。

---

### 8.6 样板 P-1 的数据管线（2026-12-04 已跑通）

| 层 | 落地 |
|---|---|
| 数据 | `data/passives/guard_plus.json`（P-1「护甲 +1」，一条 `calc_attack_block` + `add_value{n:1}`） |
| 库 | `scripts/systems/passive_database.gd`（`PassiveDatabase`）：扫 `data/passives/*.json` → 构造 `BuffData`，`permanent: true` / `duration: -1` / `stacks: 1` 由库强制；提供 `get_passive(id)` / `get_all()` |
| 拥有 | `GameData.player_passives: Array[String]`（**默认空**）+ `add_passive` / `has_passive` / `get_passive_ids`；存档读写 `player_passives`（旧档无该键 = 空数组，不报错） |
| 生效 | `BattleController._load_player_passives()`（`setup_battle()` 里紧跟 `_load_player_relics()`）：遍历 id → 查库 → `player_manager.buff_manager.apply_buff()`；**没有被动时什么都不做** |
| 校验 | `DataValidator`：`data/passives/` 的 `hooks[].effect` 必须在 `BuffEffects.get_effect_names()` 里，`hook` 必须是已知钩子/时点 |
| 描述 | `BuffData` 新增 `description` 字段（被动数据不再丢描述；供以后属性界面显示，见 §9） |

**验证（2026-12-04）**：门禁 `pass=21 fail=0 result=PASS`（玩家默认无被动，逐回合黄金基线零变化）；`check_data.ps1` `errors=0`；临时探针 18 条断言全 PASS —— 默认无被动、无被动时 `gain_block(3)=3`、`add_passive("guard_plus")` 后开战 `gain_block(3)=4`、连续 3 个回合结束被动仍在且加成仍生效、存档写入含 `player_passives`、旧档缺键读档为空且不报错。探针文件用完已删。

> 下一步（内容阶段）：被动池 / 获取流程 / 敌人被动数据；现有 6 个 buff 迁到 hooks 声明（§8.3 第 2 步）仍未做。

### 8.7 终末轮回迁移（2026-12-04 完成：6 项行为对比一致）

> **2026-12-05 备注**：终末轮回是旧模式遗留（一人一轮时代），伤害转移不区分来源；不在本次修正范围，待重做。

- **数据**：`data/passives/terminal_cycle.json`，5 条 hooks —— `before_death` / `on_damage_taken` / `on_draw_count` / `on_deck_exhausted` / `on_battle_victory`
- **handler**：`BuffEffects` 新增 `immortal_awaken` / `redirect_damage_to_all` / `fill_hand_when_awakened` / `die_when_awakened` / `hp_ratio_when_awakened` —— 从 `RelicManager` 的 5 个回调原样搬来，逻辑未改（含"第一次归零才觉醒"与"觉醒后允许负数"）
- **觉醒态**：`BuffData.state["awakened"]`（替代 `RelicManager._awakened`，即 §6.6 说的通用实例状态）
- **流程钩子**：`BuffManager` 新增 `flow_hook_chain`（= `BattleController.hook_chain`）；数据声明的 hooks 由 `HookRegistry.is_flow_hook()` 分流到单位链 / 流程链
- **激活**：`GameData.add_passive("terminal_cycle")` → `BattleController._load_player_passives()` 挂成常驻 buff
- **旧路径**：`RelicManager` / `relic_data.gd` / `relic_database.gd` / `data/relics.json` 都标了"已迁移，待删"，这一批不删

**6 项前后对比**（同一个探针、同一 seed；两个 JSON 逐字节一致，SHA256 `9F0ED61D…E26`）：

| # | 快照项 | 迁移前（relic） | 迁移后（passive） |
|---|---|---|---|
| 1 | 首次致死是否触发觉醒 | true | true |
| 2 | 觉醒后 当前 HP / 上限 | -949 / 50 | -949 / 50 |
| 3 | 觉醒后每回合抽牌数 | 4 | 4 |
| 4 | 牌组耗尽时判死（should_die） | true | true |
| 5 | 胜利后 HP / 比例 | 25 / 0.5 | 25 / 0.5 |
| 6 | 伤害转移（2 敌 HP 12→ / 玩家 HP） | [5, 5] / -949→-949 | [5, 5] / -949→-949 |

快照留在 `.dsh/work/passives/relic_before.json` / `relic_after.json`。

---

## 9. 展示与边界（2026-12-04 定）

- **显示在角色属性界面**（新增一栏），**不进 buff 栏**；buff 栏的位置和内容不变（buff 是战斗内的临时状态，被动是常驻角色属性，两者不从同一个地方展示）。
  - 落在：角色悬浮窗属性页「被动」栏（`scripts/ui/inventory_overlay.gd::refresh_passives()`）；具体位置与样式见 §4 表格下面的「显示在哪」。
  - 布局占位：被动栏在属性列表下方、空一行；靠 `BuffData.description` 显示一句描述（以前 `BuffData` 没有这个字段，§8.6 一并补上）。
- **战斗外的被动**（改背包格数、改奖励之类）**现在不做流程**；真遇到这类需求单独考虑。战斗内的实现直接复用同一套。
- **对拼/单张结算的左右两块钩子面板会列被动**（2026-12-05，见 `doc/ui-design-concerns.md` C-24 / C-25）：`HookChain.trigger()` 真正调用到被动回调时记一条，玩家侧在左、敌方侧在右；每行 `来源名：生效效果`，效果文本优先用 `label` / `source_annotation.text`，否则用 `description` 第一句。单张结算也弹同一套面板（命中前出现、结束消失）。这**不改变**本节"不进 buff 栏"的口径——钩子面板是结算说明，不是 buff 状态栏。
- **敌人也要有被动**：数据入口这次就建（敌人和玩家各有一个 `BuffManager`，"敌人也有被动"天然成立）。
