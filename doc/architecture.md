# 引擎运行规范

> 来源：2026-12-31，按 `9e0261bf` 与本轮改动逐入口核对，非实机报告。玩法以 [战斗规则](battle-rules.md)、[组牌规则](deck-config-spec.md) 和 [方向台账](direction.md) 为准。这里说明谁写状态、何时可观察、失败后停在哪。标为「现状」的限制不是新玩法。

## 1. 先找写入者

| 数据 | 谁写 | 谁读，不能做什么 |
|---|---|---|
| 卡牌定义、组牌文件、当前局卡组 | `CardDatabase` 读定义；`deck_manager.gd` 校验与存取；`GameData.player_deck` 保存当前局实例 | 配置界面只编辑候选；战斗用副本，不把战内牌堆写回组牌文件 |
| 相位、双方意图、出牌 | `BattleController` 按 `StateMachine` 的合法边转换；战斗层收集本回合规划 | 玩家、模拟走同一 `request_*`，不能由节点可见性或按钮颜色推导合法性 |
| 手牌、抽牌堆、待回收实例、消耗堆 | 每方自己的 `CardSystem` | 界面持有的是实例到节点的映射，不是另一手牌。动画完成不代表扣费、移动或回收 |
| 能量、血量、护甲、状态 | `PlayerManager` / `EnemyUnit` 与各自的 `BuffManager`、`HookChain` | `EffectResolver` 分派效果；预演、控件、测试不能用直写结果代替钩子 |
| 局内进度和磁盘 | `GameData` 记录局内状态，场景组织流程，`SaveManager` 读写快照 | `battle_ended` 不是存档成功回执；奖励展示不负责再次发放 |

## 2. 从编辑到真正出战

`deck_config_scene.gd` 的 `_cards` 是编辑草稿。加卡检查「原有条目 + 本次一张」，成功才写回。`deck_manager.gd` 的 `validate_deck` 逐行按定义 ID 累计，编辑可缺张，落盘、出战不可缺张。保存前的提示不替代 `save_deck` 打开文件前的校验。组牌文件是 `{name, cards: [{card_id, count}]}`，不是进度存档的逐张实例格式。

战前编辑返回仍可带回未完成的草稿。`pre_battle_card_select.gd` 用当前局卡组生成提示；`request_battle_deploy` 重新检查，拒绝时留在战前。过场结束由 `GameManager.start_battle` 进入 `BattleScene`，`battle.gd.receive_data` 取 `GameData.get_deck()`，`CardSystem.initialize_deck` 逐张复制再洗牌。战内的身份是 **CardData 对象**，不是名字、数组下标或场景节点；同名的两张不互换。敌人卡组、合成测试夹具与战内生成不走玩家出战校验。

## 3. 装牌 → 撤销 → 再装 → 确认

`setup_battle(root, deck, enemies)` 把玩家牌堆、战斗引用和同一份 `pending_plays` 接到 `EffectResolver`，注入 `GameData` 属性、旧遗物和常驻被动，创建敌人。`root` 为 `null` 时不建 UI；仍需项目自动加载数据，不是独立于 Godot 的引擎。`start_battle` 初始化各敌人牌堆，发 `battle.start.main`、流程 `battle_start`，固有牌先入手，再抽起手，发 `battle.start.post`。

1. `DRAW_PHASE` 重置护甲 → `round.start.pre` → 非首回合回能 → `round.start.main` → 取出并清空上一轮延迟队列、逐条施加 → 回合开始 buff → 玩家抽牌 → `round.start.post`。结算中新增的队列项留到下轮。`turn_changed(true)` 在这里发，**不是**准许出牌的信号。
2. `TURN_PREPARE` 骰面是问号。`request_end_turn()` 第一次推进：`TurnPlan.roll_speeds()` 取值并应用迅捷，玩家沿用降序槽号，敌人保留 AI 实际槽号，UI 不再另排。`ENEMY_SELECT` 各敌人抽牌、`EnemyAI.decide_plays` 先过 AI 钩子，强制候选也须在有效手牌里；`add_enemy_play` 再守自定义 AI 边界。意图先入 `pending_plays`，还没扣费或回收。带界面时等骰栏布好再亮意图。
3. `PLAYER_SELECT`：`request_select_dice(i)` 切换激活槽，`request_play_card(card)` 检查手中该实例、`can_play`、可用能量和空槽。`TurnPlan` 记槽，`CardSystem.take_for_play` 从手牌移到待回收集合，`hand_changed` 同步通知。UI 先从手牌映射摘节点，再飞入骰子；飞完只改外观。槽中费用按实例实时求和，无第二本余额账。
4. 单体牌 `request_select_target(enemy_index, slot_index)` 按完整敌人数组查活着的对象与槽，不按存活列表或节点顺序；拖放可随装载传目标，落点不合法就不离手。`request_unload_dice(i)` 清该槽和指向，`return_to_hand` 送回**原实例**，不发抽到、打出或回收事件。节点复用前停旧动画。可用同一实例再装，必须重新指向。
5. 再次 `request_end_turn()`：`TurnPlan.commit` 初检 → 防重入 → 流程链 `act.start.pre`（真实装牌数）→ 复核持牌、条件、目标和每个行动者总费用 → 各自 `spend_energy`。此段不等待，扣款失败恢复本批已扣金额；未成功不发能量变化、不加入任何玩家牌。成功才按槽序追加玩家牌、清规划、通知能量变化。随后 `act.start.main` → `RESOLVING` → `act.start.post` → 结算。空规划也可确认。

`request_*` 同步返回 `{ok, code}`，可附 `error` 供 UI 显示。`wrong_state` 是相位或效果等待不允许，`not_found` 是实例/槽不存在，`needs_dice`、`needs_target` 提示补输入，`disabled` 表示费用、条件或占槽不符。失败不替玩家挑其他卡或目标；预检通过后若 `pre` 自身改变状态，保留其效果、只拒绝本次提交。**受理成功不等于动画或结算结束**。

## 4. 结算与回收，含异步选牌

- 免骰牌走同一 `play_status`；不需要激活槽。`_play_free` 立即付费并离手，`_resolve_free` 对自己走 `play.pre/main` → 顺序解析 → `play.post` → 回收。直到回收结束才释放输入锁；不进速度队列，不再交给确认扣费。
- `PlayOrder.build` 在副本上按 [§5.1–5.3](battle-rules.md) 配对、排序。`preview_clash_targets` 用敌人意图与已完成指向的规划预览；不发钩子、不耗随机、不改原目标。[箭头](arrow-subsystem.md) 不参与裁决。`_resolve_all_plays` 只对已提交批次执行一次：单张走 `play.*`；防御对是两次单张；真正拼点走 `clash.*`，先护甲、再各算伤害、只落差值，`clash.post` 后处理其余效果。
- `EffectResolver.resolve_effects` 按顺序调用 `resolve_effect`，遇到 `pending` 等 `pending_effect_completed`，不能先跑下一效果或回收。例：「逆流」手牌不足 5 不开启等待；否则 `CardSelection.open` 先提供手牌，选 5 张逐张移到堆顶，再提供**抽牌堆**选至多 3 张回手。`submit` 校验张数、来源和重复实例，失败保持等待；空数组代表显式跳过，第一步跳过不移牌，第二步跳过不倒放第一步。先关闭本次选择再调用续步，最后一步只恢复一次。UI 只切换候选节点和输入，结束时重投影真实手牌；没有 UI 时由模拟提供选择。
- 结算前已死亡或战斗已结束的组跳过效果，存活玩家已付的费用走 `_refund_skipped_play` 进入下回合队列，敌人不退。执行或跳过都在组后回收。玩家 `recycle_played_card` 先消费待回收记录再发 `recycle.pre`，普通牌入堆底（不洗牌），`Exhaust` 入消耗堆；`card_played` → 牌堆计数 → `recycle.post`。敌方 `play_card` 在这里才离手。每组后检查终局；未结束才进 `TURN_END` 做 buff、到期和临时钩子清理。

## 5. 伤害 → 被动反应 → 击杀

从 [EffectResolver](../scripts/battle/effect_resolver.gd) 的 `_register_default_handlers` 开始读。`effect_type` 只有一份注册表：普通效果给执行器，攻击给**只读描述器**。单张、拼点与面板都问这一份定义，不根据卡名、卡面数字或另一份「伤害类型列表」猜。

| 步骤 | 入口与顺序 | 允许发生什么 |
|---|---|---|
| 分派 | `resolve_effect` → `_execute_effect` → `_execute_effect_body` | 非当前的合法 `timing` 交 `TimingBus` 一次性调度，否则 `effect.pre` → 执行 → `effect.main` → `effect_resolved(String, Dictionary)` → `effect.post`。`base_stat` 修正写临时副本，不写回卡牌。返回 `pending` 时上述通知表示本次分派，恢复仍等 §4 的完成信号 |
| 拆攻击 | `_describe` 读本次出牌者、目标、意图与分支。预演、拼点用 `describe_attack`，拼点由 [AttackEffects.split_clash](../scripts/battle/attack_effects.gd) 分开即时攻击、延迟声明与其余效果 | 空描述是非攻击；`deferred` 不占本次攻击位；`base = -1` 是条件未满足，不能让加成把它变成伤害。`hit` 是本次命中上下文；`after` 是独立效果。拼点只取首个即时攻击相减，不能把原攻击再放进 `after` |
| 攻击侧 | `compute_attack_damage`：`damage.pre` → `on_attack_start` → `calc_attack_base` → `calc_attack_mult` → `calc_attack_damage`（加算从 0 起）→ `calc_attack_final` → `damage.main` | 只得到数值和本次 `ctx`，没有扣血。普通攻击用全值，拼点只把正差值和赢家的 `ctx` 交给下一步，平局不命中 |
| 受击侧 | `apply_attack_damage`：来源链 `on_attack_hit` → 目标 `take_damage`。敌人先 `on_damage_received`（如残像），双方经 `DamageIntake` 走 `on_damage_taken`、拆护甲 | 抵消部分发格挡信号和 `on_blocked`。有余量才扣血并发受伤信号，生命归零先过 `before_death`。`death.pre` 只有声明；实际死亡发单位信号，控制器触发 `death.main/post` |
| 真实命中后 | `take_damage` 返回正值 → 来源链 `on_damage_dealt`；仅本次死亡回执为真 → `on_kill_enemy`；再 `on_attack_end` → `damage_dealt` 信号 → `damage.post` | `on_damage_dealt` 看的是受击函数返回值（护甲后，非截到 0/保命后的血条差），而 `damage_dealt` 信号第二参是入射值，不可用它判击杀。别在反应执行完后查 `target.is_dead` 补发，嵌套攻击可能才是致死者 |

**两个容易接错的组合：**

- 「杀意」与参数不同的卡都能用 `intent_damage`。`by_intent` 以目标本回合已排的 `type == "attack"` 意图判断；有攻击时描述包含独立的 `self_damage`，无攻击时用已损生命比例修正基值。单张在对敌攻击后执行后续；拼点在 `clash.post` 后、双方仍活时执行。自伤走 `source.take_damage(amount, source)`，可被护甲和转移影响，既不触发第二次对敌命中，也不等于 `pay_life`。旧存档中无参数的效果按原值兼容。
- 「贪食」「契约」共用 `damage_if_kill_max_hp`，差别是有符号的 `max_hp_gain`；旧效果名 `contract` 仍注册到同一个描述器。`EnemyUnit` 只在这次命中真的使其死亡时写回执。`PlayerManager` 在击杀钩子上调用 `increase_max_hp`，经 `max_hp_changed`、`hp_changed` 通知，控制器同步局内生命与上限。全挡、薄葬保命、已死目标和被其他反应补刀都不能冒领。

**被动的实际路径**：`PassiveDatabase` 把数据构造成常驻 `BuffData` → `_load_player_passives` 给玩家 `BuffManager` 注入战斗引用与流程链 → `apply_buff` 复制实例 → `_register_declared_hooks` 用 `BuffEffects.build` 构造回调，按 `HookRegistry.is_flow_hook` 挂到流程链或单位链。例如终末轮回在 `before_death` 改死亡条件，觉醒后在 `on_damage_taken` 把原来源伤害转交给活敌人；这是新的受击，不是重新发起攻击。中毒等无单位来源传 `null`，阵营判定用 `DamageSource.damage_is_from`。

## 6. 胜负 → 奖励 → 存档

1. **终局有两条入口，不能假定都经过同一钩子。** `EnemySystem` 的 `all_enemies_defeated` 和 `player_died` 可直接请求终态。死亡信号早于 `take_damage` 返回；命中中先记首个终态请求，最外层命中反应结束，`_on_hit_completed` 才让状态机发布，最后一敌的上限变化因此早于胜利观察者。另一路 `_check_battle_end_state` 在各检查点走玩家链 `check_battle_end` 和 `battle.victory.pre` / `battle.defeat.pre`。终态不重复进入；现有信号先后不是同归于尽的策划规则。
2. **胜利**：`_on_victory` → `battle.victory.main` → 流程 `on_battle_victory`（可修正回血比例）→ 同步 `GameData` → `_grant_shell_victory_rewards` → `battle.victory.post` → `battle_ended(true)`。命中内可以同步走到这里；不能把这条信号当作整轮回收、动画或存盘已完成。
3. **两处奖励，均为现状**：`GameData.grant_victory_rewards` 遍历 `drops.json`、尝试 `add_item`（满格等失败记日志、该项不发），再发占位经验和金币，写 `last_victory_rewards`。`battle.gd._on_battle_ended` 转发全局信号、等待后记胜场；战前存档提供无尽层号时还会另给层数经验，标记地图缓存，按现有测试模式判断是否保存，再返图。`MapScreen._maybe_show_victory_rewards` 调 `take_victory_rewards` 读一次即清空，不是第二次发放，也不代表层数经验已计入弹窗。升级有属性点逻辑，`apply_level_rewards` 表没有接入；数值与成长节奏见 [暂定边界](items-and-progression.md)，不据此定平衡。
4. **战败**：`_on_defeat` 走 `battle.defeat.main/post`、同步生命、发 `battle_ended(false)`；通常由 `battle.gd` 转到 `GameOverScreen`。重新开始按钮重置内存局并回主菜单；这不等于已实现无代价重试、删档或自动回滚。失败代价待定。
5. **快照而非战斗重放**：地图 `_on_battle_request_internal` / `_start_group_battle` 在进战前界面**之前**调 `save_before_battle`；战前改牌不回写那份已有快照。`SaveManager.save_game` 写版本 2 的局内数据、地图状态及附加信息。战斗中退出和胜利返图各有 `save_map_state` 路径，非地图场景用缓存。`start.gd` 继续游戏时 `load_game` → `apply_game_data` → `_continue_to_scene`，`IN_BATTLE` 也回地图，不恢复骰子、已装牌、选牌窗口、队列或随机流位置。

**失败边界**：组牌文件与进度存档不是同一文件。`SaveManager` 打开写文件失败报错并返回 `false`；无档、读取或解析失败返回空字典，继续游戏会拒绝空结果。现有部分场景不检查保存返回值，写入也不是事务；不能因切场景成功就声称存盘成功。未增加迁移、回滚或隔离存档；测试模式也有调用战前存档的入口，不应拿真实存档试验。

## 7. 新内容怎样沿用这条路

- 从 [卡牌模板](../data/cards/_模板_卡牌名.json) 复制示例，不要按旧文档里的效果清单选型。`register_effect_handler` 接收执行器 `(effect, source, target) → Dictionary`，如 `block`；`register_attack_handler` 接收纯描述器 `(effect, ctx) → {base, hit?, after?}`，由 §5 的公共攻击链落地。
- 只换参数先写数据。例如 `{"effect_type":"intent_damage","value":8,"lost_hp_ratio":0.25,"self_damage":3}` 就能让另一张玩家单敌牌复用上述两条意图分支。负向击杀代价和正向收益也只换参数，不写卡名分支。`DataValidator` 从同一注册表取合法键。禁止在界面、预演或拼点另抄公式、直接减血或手工拼最终结果。
- **即时攻击的 `after`**：放普通效果，不直接弹窗。出牌入口必须 `await resolve_effects(...)`。单张遇到 `pending` 会把尚未分派的后续交回序列，拼点则把 `after` 放在原位置进入剩余序列。两者都等选择完成或显式跳过，依次继续后续、下一效果和回收；不能把同步的 `resolve_effect()` 返回当作交互完成。
- **另一个合法 `timing`**：预演按将要进入的 `play.main` 或 `clash.main` 判断，不按预演当下的旧时点，也不注册监听。实际分派才通过 `resolve_effect` 挂到 `TimingBus`；拼点在算差值前挂，不能等 `clash.post` 过了再挂。例如声明 `clash.post` 的攻击不参加当前相减，在该广播到达时独立执行一次；已过去的时点不补发，来源或目标已死则跳过。
- **组合边界**：一次性广播是同步的，不能承载需要等待选择的效果或交互式 `after`，也不保证某个分支时点一定出现。旧的 `on_single` 是同步回调，不与交互式 `after` 混用；本例不约定多段攻击如何参与拼点。
- 新被动先找现有 builder，例如 [护甲 +1](../data/passives/guard_plus.json) 的 `calc_attack_block` + `add_value`。没有才在 `BuffEffects` 注册；新钩子先查 [HookRegistry](../scripts/effects/hook_registry.gd)，不能只加常量不加触发点。`HookChain` 按较小优先级先执行，回调返回下一步的值；`TimingBus` 是另一路一次性广播，先摘再调用，抑制同键重入。牌堆直接发广播；同步效果嵌套的 99 层保护不覆盖任意信号递归或异步等待。
- **预演严格只读**：`SettlePreview.preview_single/preview_clash/preview_landing` 借用真实描述器、数值链和受击拆分。`HookChain` 只让显式 `preview_safe` 的回调参与预演；只能改返回值或临时 `ctx`。`HookRegistry` 不向 `TimingBus` 广播，面板不得扣血、发奖、推进 RNG 或消费一次性效果。`HookCallLog` 是调试快照，不是事件源。预演不模拟尚未生效的前置 buff、抽牌或转移，不能反过来驱动真实结算。
- **未统一的部分**：仍是首个攻击参与拼点，不定义多段；`damage_if_debuff` 未满足时单张保留基础值、拼点不发起攻击；`damage_and_stun_intent` 的附加处理仍限单张。寒芒检索仍按直接 `damage` 效果筛选，不据注册表扩大可检索卡池。旧 buff 和遗物仍有专门处理，部分效果还用玩家牌堆；场景、过场、结算动画和全局 `TimingBus` 并未变成可并行的独立模拟器。交互式效果须走可等待的出牌链，不假定一次性广播能挂起整个战斗。

## 8. 如何核对

- `player_actions.gd` 按手中实例给出 `play:<instance_id>`；`dice:<i>`、`target:<敌人>:<槽>`、`unload:<i>`、`battle:end_turn` 都转给控制器。`choosing=true` 时重取动作，用 `choice:confirm` 的 `instance_ids` 或 `choice:skip` 回应当前选牌。旧驱动按名选第一张只用于兼容，无法区分同名实例。`act` 等的是操作稳定点，不是逐帧动画结束；调试提速、秒杀不算自然流程证据。
- 复现须固定数据版本、引擎、种子、初态和输入顺序。洗牌、速度、AI、随机牌操作和掉落共用 `BattleRules.rng`；精英/宝箱仍用全局随机，无尽地图恢复有额外取数。见 [seed-mechanics.md](seed-mechanics.md)，命名子流仍是方案。
- [门禁](../scripts/test/run_gate.ps1) 的 `battle_requests` 是内存用例，`battle_baseline` 走真实装牌与选目标，`all` 覆盖二者。旧驱动未移出手牌、缺目标骰，无法证明真实对拼下的回合数；黄金基线已于 2026-12-31 按新版规则更新为 5 回合（旧 2 回合记录作废）。`action_consistency.tscn` 比 UI handler 和语义动作，包括动画中撤销。2026-12-31 晚本机 Godot 4.7.1 实跑：门禁 `pass=238 fail=0`、`error_probe` 4/4、`action_consistency` steps=8 PASS；窗口交互与动画仍未实拍。结果和覆盖范围查 [状态记录](../.dsh/shared/current-state.md)，门禁口径见 [verification.md](../.dsh/shared/verification.md)。
