# 测试引擎 v1 设计（省钱版）

> 2026-11-25。给主人看的一版方案，只写文档，不写代码。
> 一句话：**把"每一步都问模型"改成"脚本先打、模型只在检查点看"；一次 `run_case` 跑完一局，只回一份摘要。**

---

## 0. 先说结论

- 三层：**脚本/宏（0 token）→ 本地启发式循环（0 token）→ 模型（只在每 3 回合检查点、异常、收尾出现）**。
- 模型介入节奏**已拍板**：每 3 回合一次检查点 + 异常立即触发；检查点内容固定紧凑，模型只回"继续 / 改策略 / 停下取证"三选一。
- 最省的一档是 **seed 扫荡**：固定策略跑 N 个 seed + 不变量断言，**0 次模型调用**，失败才叫模型。
- 模型从"驾驶员"降成"领航员"：开局定策略、卡住时判断、结束看摘要写结论。
- 核心资产四件：**确定性底座、protocol v1、Python 引擎、用例/证据格式**。
- **MCP 暂不做**（只留一节说以后怎么加）。近期只做测试底座。
- 待你拍板 2 件事，见 §13。

---

## 1. 目标 / 非目标；和现有东西的关系

### 目标

1. 两个 skill（体验、找 bug）共用一条测试流程：同一套用例、同一个引擎、同一种证据。
2. 省 token：一局模型调用从"几十次"降到"2–5 次"；固定回归 **0 次**（估算见 §7）。
3. 用例可复用：换牌组/换敌人只改用例，不改引擎。
4. 结果可查：每次跑都留证据包，失败能复现；同 seed 能重放。

### 非目标

- 不做"AI 打得比人好"的 bot。
- 不替代门禁（那 21 条快检查）。
- 不自动评价"好不好玩"；只把材料整理好给 skill/人判断。
- 近期不做 MCP，不做 20 个工具。

### 和现有东西的关系

| 现有 | 怎么处理 | 说明 |
|---|---|---|
| TestDriver（socket，9876） | **复用** | 已有 `get_actions` / `act` / `wait_until`，正好当协议底座 |
| `player_actions`（动作层） | **复用，就是"候选"来源** | `get_actions` 的 actions 直接变成 request 里的候选 |
| 门禁 `run_gate.ps1`（21 条） | **保留，包成一种 case** | 引擎只调用它、解析 `[gate] SUMMARY`，不重写 21 条 |
| 一致性测试（UI vs act） | **变成一个 case** | 已经能跑，改成用例格式即可 |
| 旧 23 条命令（click 等） | **保留为 legacy** | 只在查 UI 本身（按钮/弹窗/坐标）时用 |
| 截图/`get_state` | **留作证据** | 只在检查点/失败时取，不再每步取 |

"**harness**"这里指：带 `--harness` 启动的游戏 + 测试驱动。正常玩不带，所以不留后门。

---

## 2. 架构（文字图）与数据流

```
case.yaml ──► engine（Python CLI）
                │
                ├─ 脚本层：固定步骤，0 token
                ├─ 本地循环：按策略选 action_id → act，0 token
                ├─ 检查点：每 N 回合 / 异常 / 结束 → 模型（看摘要，不看全量）
                ├─ 断言：0 token
                └─ 证据包：截图、日志、protocol.jsonl、summary.json
                │
                ▼ socket（protocol v1）
           TestDriver → request_*（和玩家点击同一条校验）
```

数据流（一次 case）：

1. 引擎读 case，检查 seed/牌组/前置条件，派生本局 run seed。
2. 起游戏（或连已有 harness），握手，确认协议版本。
3. 循环：请求"现在能做什么" → 本地策略选一个 → 执行 → 记录（含抽取计数）。
4. 到检查点/异常：把**摘要**（不是全量状态）发给模型。
5. 到达断言点：核对期望；失败就停下取证据。
6. 收尾：写 evidence 包 + 一行摘要返回 CLI。

"**协议**"就是请求/回复的固定格式；"**断言**"就是"这一步应该等于什么"；"**用例**"就是一个可重复的测试脚本。

---

## 3. 确定性底座（省钱和可复现的前提）

> 没有这个，"同 seed 重放""跑一千局""失败复现"都做不到，后面省 token 也是空话。

### 3.1 现状（2026-11-25 已核对）

- `BattleRules.rng` 是 **static 随机流**，启动时 `randomize()`，测试用 `seed_rng(seed)` 固定。
- 洗牌（`card_system`）和敌人 AI 都走这条流，所以**战斗层已经接近确定**。
- `impact_config.gd:21` 用全局 `randf()`，只影响视觉（震屏/特效方向），不参与玩法。
- 缺三样：**run 级 seed**（现在只有战斗 seed）、**抽取计数**（不知道抽了几次）、**headless 快跑入口**（批量跑很多局）。

### 3.2 建议

- **一个 run seed 贯穿整局**：菜单、地图、战斗、奖励都用它派生，不再各管各的。
- **命名子流**：`map` / `reward` / `battle:<n>` / `dice`。每个子流有自己的种子（从 run seed 按名字派生），抽取顺序固定。
- **state 里暴露** `seed` + 每个子流的 `draw_counter`；同 seed + 同动作序列 → 计数器一致 → 结果一致。
- **随机流状态可存可取**：Godot 的 `RandomNumberGenerator` 有 `state`（整数），能把当前序列位置存下来、读档后写回继续；每个命名流都要存 `state` + `draw_counter`，读档不能把随机序列重置。
- **视觉随机单独一条流**，绝不和玩法流混用（否则改个特效就整局漂移）。
- 玩法随机只允许走这些命名流；发现直接 `randf()` 的玩法代码就修。

为什么"命名流"比"一个随机数"重要：所有系统共用一个流时，任何一处多抽一次（哪怕是 UI 改动）都会让整局结果漂移，复现就变成碰运气。命名流把影响关进局部：改地图不改变战斗。

### 3.3 读档不破坏随机序列

- 存档里除进度外，必须存每个命名流的 `state`（外加 `draw_counter` 便于核对）。
- 读档时**恢复 `state`**，不是重新 `seed_rng()`；否则同一个存档读两次、或"存档→继续抽"两次，会走出不同结果。
- 奖励、商店、Boss 这类"读档后还要抽"的地方最容易漏；验收用例要专门覆盖"存档→读档→继续抽，两次结果一致"。
- **待验证**：当前 `SaveManager` 还没存 RNG state，这是要补的代码（不在本方案范围）。

### 3.4 seed 的边界（重要）

**seed 不能"解析式"算出结果**——它只决定随机序列，要得到结果必须把游戏**模拟**一遍。所以现实做法不是"开局算出一个决定"，而是：

- 开局生成一条**带条件的策略**（"能斩杀就斩杀，血少就防"）；
- 每回合做**本地短搜索/贪心**（看当前手牌/骰子/敌方，选一个动作），成本是 CPU，不是 token；
- 只有策略解释不了的局面才叫模型。

### 3.5 换来什么

- 同 seed 必重放；bug 复现不用碰运气。
- headless 下能跑成千上万局（seed 扫荡），用 CPU 换 token。
- 断言可以直接写"同 seed 两次结果一致"。

### 3.6 验收（待做）

- 同 seed 跑两次，summary + draw_counter 完全一致。
- 只改视觉参数（震屏幅度），玩法 seed/结果不变。
- headless 跑 100 局的时间**待测**（先设上限再优化）。

---

## 4. protocol v1 草案

### 4.1 消息

所有消息都是 JSON，`type` 区分；`v` 是主版本，不匹配就拒绝。

**握手（引擎 → 游戏）**

```json
{"v": 1, "type": "hello", "client": "harness-py/0.1", "capabilities": ["actions", "events", "evidence"]}
```

**请求（游戏 → 引擎，或引擎拉取）**

```json
{
  "v": 1,
  "type": "request",
  "id": "r-0042",
  "state": {"scene": "BattleScene", "battle": "PLAYER_SELECT", "turn": 2,
            "seed": 20261124, "draw": {"battle:1": 37, "dice": 12},
            "hp": 41, "energy": 3},
  "actions": [
    {"id": "dice:0", "kind": "dice", "label": "骰子 0 (4)", "enabled": true, "needs": []},
    {"id": "play:9123", "kind": "card", "label": "烈斩", "enabled": true,
     "needs": ["dice"], "params": {"cost": 3, "target": "single_enemy"}}
  ],
  "events": [{"name": "turn_start", "data": {"turn": 2}}],
  "deadline_ms": 5000
}
```

**回复（引擎 → 游戏）**

```json
{"v": 1, "type": "response", "id": "r-0042", "action_id": "dice:0", "params": {}}
```

**事件（游戏 → 引擎，异步）**

```json
{"v": 1, "type": "event", "name": "battle_end", "data": {"victory": true}}
```

**错误（统一形状）**

```json
{"v": 1, "type": "error", "id": "r-0042", "code": "needs_dice",
 "message": "先选一个骰子", "state": {"battle": "PLAYER_SELECT"}}
```

### 4.2 错误码（沿用现有，不另造）

`wrong_state` / `not_found` / `disabled` / `needs_dice` / `needs_target` / `timeout`；协议层加两个：`version_unsupported` / `bad_message`。

### 4.3 版本策略

- `v` 只升主版本；加字段不升版本，旧端忽略不认识的字段。
- 握手时双方报 `v`；游戏支持 `v=1`，引擎支持 `1`。
- 破坏性改动才出 `v=2`；v1 至少保留两个小版本。
- 证据包记录协议版本，方便复现。

### 4.4 和现有命令的映射

| protocol | 现有 |
|---|---|
| `request` | `get_state` + `get_actions`（合成一条） |
| `response` | `act`（单条；批量是引擎侧循环） |
| `event` | 新增；没有也能跑（v1 先轮询，事件可选） |
| 截图/日志 | 引擎通过 `screenshot` / `get_errors` 取，不进协议主循环 |

**待验证**：游戏主动推 request（像 sts2 的 `GET /request`）比引擎轮询更省吗？v1 先轮询，够用；推模式留到 P1 看数据。

---

## 5. 用例格式与"跑完一个 case"的链路

### 5.1 体验型（没有硬断言，看摘要/截图）

```yaml
id: exp-first-battle
kind: experience
seed: 20261124
start: {mode: new_game, deck: starter}
goal: "打过第一层，看看卡不卡"
policy:
  script: battle.basic          # 固定打法：能打就打，没血就防
  checkpoint_every_turns: 3     # 每 3 回合叫一次模型
  explore: true                 # 允许检查点换策略
limits: {max_turns: 12, wall_clock_s: 300}
evidence: {screenshots: checkpoint_and_failure, diary: true}
assertions:
  - no_engine_errors
  - no_stuck_over: 60s
```

### 5.2 断言型（有明确期望）

```yaml
id: battle-baseline-2turns
kind: assertion
seed: 20261124
fixture: {deck: [{card_id: 斩击, count: 6}], enemies: [哥布林]}
steps:
  - act: battle:end_turn
  - act: dice:0
  - act: play:first_damage_card     # 语义选择器，引擎解析成当前 id
  - act: target:0:0
  - act: battle:end_turn
assertions:
  - at: after_turn_1
    expect: {enemy.hp: 2, player.energy: 5}
  - at: end
    expect: {victory: true, player.hp: 36}
evidence: {protocol: true, logs: true}
```

**关键点**：用例里不写死 `play:9123`（每次进战斗会变），写"第一张伤害牌"这类**语义选择器**，引擎当场从 actions 里解析。这样用例不会因为卡 id 变了就腐烂。

### 5.3 一个 case 跑完的完整链路

1. `harness run cases/battle-baseline.yaml`
2. 引擎起游戏（带 `--harness`）或连已有；握手。
3. 进入 fixture（新游戏/指定牌组/敌人），派生 run seed。
4. 循环：request → 策略（脚本或启发式）→ response。
5. 到检查点/异常 → 模型（可选，只有体验型或异常）。
6. 到断言点 → 核对；失败即停，取证据。
7. 收尾：停游戏（只停自己起的），写证据包。
8. 返回一行：`PASS/FAIL case=... turns=2 model_calls=0 tokens≈1.2k evidence=...`

### 5.4 检查点（已拍板：每 3 回合 + 异常）

**触发**：每 3 回合一次；出现异常（报错 / 卡住超时 / 状态不符 / 未知场景）立即触发。

**内容固定、紧凑**（不贴全量状态）：

```json
{
  "turn": 6,
  "hp": {"player": 34, "enemies": [12]},
  "shield": {"player": 5, "enemies": [0]},
  "hand": {"count": 4, "energy": 3, "cards": ["斩击", "格挡"]},
  "enemy_intent": [{"enemy": 0, "dice": [3, 5], "card": "重斩"}],
  "events": ["受击 9", "击杀哥布林"],
  "anomaly": null
}
```

**模型只回三选一**（可带一句理由，≤30 字）：

```json
{"decision": "continue | change_strategy | stop_collect", "reason": "…"}
```

- 不展开分析、不逐步指挥。
- `stop_collect` 时引擎自动取证据包（截图 + 最近 N 条动作 + 报错）。
- 预算：单次检查点输入约 0.8–1.5k token，输出 ≤100 token。

---

## 6. 证据包规范

```
evidence/<case-id>/<run-id>/
  meta.json          # commit、run seed、Godot/协议版本、起止时间、结果
  summary.json       # 回合数、动作序列+code、断言明细、模型调用/token、draw_counter
  protocol.jsonl     # 每次 request/response/event（一行一条）
  assertions.json    # 每条断言：期望/实际/PASS|FAIL
  screenshots/       # 只留检查点 + 失败现场，不逐帧
  logs/              # godot.log、engine.log
  diary.md           # 体验型才有
```

**必须留**：meta、summary、protocol、失败时的截图和错误行、seed + draw_counter。
**可以不进上下文**：protocol 全量只在复现时读；给模型的只有 summary + 失败截图。

---

## 7. Token 账（估算，不假装精确）

### 7.1 现在（以 2026-11-25 的实跑为参照）

| 场景 | 模型调用 | 粗估 token |
|---|---|---|
| 一场 2 回合战斗（菜单已进） | 20–30 次 | 50–100k |
| 完整一局（菜单→3 层→1 战→结算） | 30–60 次 | 80–200k |
| 只跑回归断言 | 10–20 次 | 20–50k |

假设：每次工具返回 1–3KB JSON，按 1 汉字≈1 token 粗估；每张截图 1–2k token；中间还有模型自己的推理。**待验证**：实际值要用引擎计数器测。

### 7.2 改后（按已拍板的"每 3 回合"算）

调用次数 ≈ **`ceil(N/3) + 异常次数`**（N = 一局回合数）。开局策略/收尾结论可合并进第一次/最后一次检查点，不另算；若单独叫模型再 +1～2 次。

| 一局回合数 N | 检查点调用 | 粗估 token |
|---|---|---|
| 3 | 1 | 1–2k |
| 6 | 2 | 2–4k |
| 12 | 4 | 4–8k |
| 30 | 10 | 10–20k |

异常每次再 +1–2k（只给摘要 + 失败截图）。对照三档：

| 档位 | 模型调用 | 粗估 token |
|---|---|---|
| **seed 扫荡（固定策略 × N 个 seed）** | **0**（失败才叫模型） | **0**（失败时 +2–5k） |
| 断言 case（脚本打完） | 0–1 | 0–2k |
| 体验 case（每 3 回合） | ≈ N/3 | 4–20k（N=12～30） |

**结论：** 固定回归和 seed 扫荡几乎不花模型钱；体验 case 按 N/3 增长，比现在一局几十次调用省 10–20 倍。seed 扫荡用 CPU 换 token：跑 100 局可能只要几分钟机器时间，0 token。

### 7.3 哪些操作不再进上下文

- 每次选骰/出牌/选目标/结束回合的 JSON。
- 每回合的 `get_state` 全量。
- 重试、错误码、按钮列表、批次结果。
- 逐帧/逐节点截图（只留检查点和失败）。

### 7.4 怎么验证这个账

引擎在 summary 里记 `model_calls` 和 `prompt_tokens`（用 tokenizer 或字节/4 粗算），跑 10 个 case 对比。**待验证**。

---

## 8. 两个 skill 改造后各管什么

共同点：都不再"点按钮"，而是读引擎给的摘要/证据，做判断。

### 8.1 体验 skill（盲测）

- **管**：定玩家目标、给策略倾向、看检查点摘要和截图、决定继续/换打法/停、写玩家日记。
- **不管**：每一步操作、坐标、按钮文字。
- **频率（已拍板）**：每 3 回合 1 次检查点 + 异常立即触发；开局/收尾可合并进检查点。
- **判断**：只看固定摘要（回合/血量/护盾/手牌能量/敌方意图/关键事件/异常），回"继续 / 改策略 / 停下取证"三选一，不逐步指挥。
- **体验判断**：困惑、意外、难度、想不想继续；不判断代码对错。

### 8.2 找 bug skill（断言测试）

- **管**：写/改用例（期望值、边界）、看失败证据、判定"产品 bug / 环境问题 / 期望写错"、给最小复现。
- **不管**：手动一局一局点；不在会话里跑几十次工具。
- **判断**：断言失败是否可复现、影响面、是否值得修。

---

## 9. 分阶段与验收

### P0 测试底座（近期只做这个）

- Python CLI：`start/stop`、`observe`、`act`、`run_case`。
- protocol v1 over 现有 socket（复用 `get_actions`/`act`）。
- 2 个 case：1 个断言（战斗基线）、1 个体验（第一层）。
- 证据包 + summary + token 计数；同 seed 跑两次结果一致（先用现有战斗 seed）。
- **验收**：一条命令跑完 2 回合战斗；重复 2 次结果一致；summary ≤2k token；失败能定位到动作和断言行。

### P1 确定性 + 本地循环

- run seed + 命名子流（map/reward/battle:N/dice）+ draw_counter；视觉随机分离。
- headless 快跑入口 + seed 扫荡（先 100 局/批）。
- 启发式策略库：选骰、打伤害、没血就防、目标解析、卡住重试。
- 检查点/异常触发模型；模型只回"继续/换策略/停"。
- **验收**：同 seed 两次 summary+计数一致；改视觉不影响结果；100 局扫荡 0 模型调用；一局调用 ≈ `ceil(N/3)+异常`（例：6 回合 ≤2 次，不含异常）。

### P2 跨项目复用

- 引擎和协议不动，只换"游戏适配器"（启动命令、request/respond 映射、选择器）。
- **验收**：另一个 Godot 小项目接一个 case，适配 <1 天；只改用例不改引擎。

---

## 10. MCP：暂不做，以后怎么加

**现在明确不做。** 省钱来自 `run_case` + 本地循环，不来自 MCP；MCP 只是换接口，现在做只会多一层调试成本。

以后要加，只包 5–6 个粗粒度工具：

| 工具 | 干什么 |
|---|---|
| `harness_start` / `harness_stop` | 起/停自己的 harness |
| `harness_observe` | 拿当前 state + actions（不返回全量历史） |
| `harness_act` | 执行一个动作 |
| `harness_run_case` | 一次跑完一个 case，回摘要 |
| `harness_evidence` | 按 case/run 取证据包摘要 |

原则：MCP 只做适配，不理解游戏；CLI 是权威，同一个引擎两个入口；先有第二个调用方再包。

---

## 11. 风险与取舍

| 风险 | 取舍 |
|---|---|
| 单条 RNG 被多系统共享，改一处 UI 就整局漂移 | 命名子流 + draw_counter；视觉随机单独流；这条比"一个随机数"重要 |
| 用例腐烂（界面/卡 id 变） | 用例用语义选择器；每次跑记录 id 映射；加 smoke case |
| 抽象过度、协议越写越大 | v1 只保留 state/actions/id/params/events；加字段不升版本 |
| 固定算法打得差，盲测变成"看 bot 犯蠢" | 检查点允许模型换策略；证据里记当前策略，区分"bot 菜"和"游戏难" |
| 断言从哪来 | 先写不变量（血量算得对、相位顺序、无报错），稳定后再加黄金值 |
| 确定性/动画 | 固定 seed + 按帧等待；动画没跑完就断言会假失败（待验证具体等待策略） |
| 证据/token 反弹 | 截图只留检查点和失败；protocol 不喂模型 |
| MCP 调试成本 | 暂不做；以后只做薄适配，CLI 权威 |

---

## 12. 明确回答

**MCP 现在值不值得做？** 不值得，暂不做。理由是省钱点在 `run_case` 和本地循环；MCP 是接口层，等 CLI 稳定、有第二个调用方再包。

**哪些真能跨项目复用？** 协议形状、用例格式、证据包目录、引擎主循环、启发式库、断言工具、确定性底座的做法。**不能**直接复用的是：动作 id 规则、地图 uid、具体断言、牌组/敌人数据。

**最小可用集是什么？** 一条命令 `harness run_case`，跑通 1 个断言 case + 1 个体验 case，出一份证据包和一行摘要；不做 MCP、不做跨项目、不做 20 个工具。

---

## 13. 拍板记录与剩余问题

**已定（2026-11-25）**：模型介入 = **每 3 回合一次检查点 + 异常触发**（报错 / 卡住 / 状态不符 / 未知场景）；检查点内容固定紧凑，模型只回"继续 / 改策略 / 停下取证"三选一（可带一句理由）。

剩余 2 件：

1. **seed 扫荡跑多少、什么算过**：建议先"每批 100 个 seed、只跑不变量断言（血量/相位/无报错），失败才叫模型"；要不要再加黄金值断言，等你定。
2. **开局策略 / 收尾结论**要不要单独叫模型（+1～2 次），还是合并进第一次/最后一次检查点？

（另外，输入层那个"无尽胜利看不到结算奖励页"的产品问题还没定，和本方案不冲突，可单独拍。）
