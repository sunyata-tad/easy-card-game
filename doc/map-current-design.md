# 现有地图界面逆向说明（只读，2026-11-28）

> 对象：`scripts/map_screen.gd`（1271 行）+ `scripts/map_controller.gd`（796 行）+ `scenes/MapScreen.tscn`（195 行）。
> 行数以读文件工具为准（`Get-Content` 数行会少，任务卡里写的 1243 是 PowerShel 口径）。
> 本轮**只读**，没有改任何文件。所有结论都带 `file:line`；实机证据见文末截图清单。
> 实机截图：`art_assets/draft/map_before.png`（有存档继续）、`art_assets/draft/map_fresh_nosave.png`（无存档新开局）。

---

## 1. 界面结构（从顶到底）

`MapScreen.tscn` 根是 `Control`，下面一条 `MainVBox`（`VBoxContainer`，铺满全屏），五块：

| # | 块 | 节点路径 | 尺寸/行为 | 依据 |
|---|---|---|---|---|
| 1 | 顶栏 | `MainVBox/TopSection` | 最小高 **130**，`size_flags_vertical=4`（= `SHRINK_CENTER`，**不吸收剩余空间**） | `MapScreen.tscn:28-32` |
| 1a | 顶栏第一行 | `TopSection/Header`（HBox） | 高 32：`状态`(88×34) `遗物`(88×34) 弹簧 `LocationLabel`(200×34，居中) 弹簧 `设置`(88×34) `地图`(88×34) | `tscn:34-73` |
| 1b | 顶栏第二行 | `TopSection/InfoContainer` | `LocationInfoPanel`（描述）与 `InteractionPanel`（交互物详情）互斥显示 | `tscn:76-98`；`map_screen.gd:236-237`、`291-292` |
| 2 | 地图区 | `MainVBox/MapSection` | 最小高 **280**，同样 `size_flags_vertical=4`（SHRINK_CENTER）→ **实际就是固定 280**；内含 `MapBg`(暗色 ColorRect 0.04,0.05,0.1,0.72) + `NodeContainer`(Control，`clip_contents=true`) | `tscn:100-122` |
| 3 | 交互物区 | `MainVBox/InteractablesSection` | 最小高 **70**：标题"这里有："(20) + `HBoxContainer`(40)，也是 SHRINK_CENTER | `tscn:124-141` |
| 4 | 探索日志区 | `MainVBox/LogSection` | 最小高 **120**：`LogBg` + 标题"探索日志"(22) + `LogScroll`(90，可滚)，也是 SHRINK_CENTER | `tscn:143-175` |
| 5 | 状态面板（覆盖层） | `StatusPanel` | 全宽、`anchor_top=1`，初始 `offset_top=0`、`offset_bottom=0` → **初始高度 0，不可见**；打开时设 420 再 tween 上滑 | `tscn:177-195`；`map_screen.gd:36`、`619-625` |

**实机实测**（`map_before.png`，在 x=1100 的空白列上按背景色分段）：

```
y   35.. 134  (100 px)  顶栏信息区（含 0..34 的按钮行，合计约 135）
y  135.. 414  (280 px)  地图区  ← 正好等于 MapSection 的最小高 280
y  415.. 647  (233 px)  交互物区(70) + 日志区(120) + 底部约 43 px 空背景
```
即：四块加起来 600 px，屏幕 648 → **底部留了 43 px 没用**（因为四块都是 SHRINK_CENTER，不会拉伸）。
节点按钮实测行段：`第2层 y≈195..223`、`第1层 y≈269..280`（金色字）、`营地 y≈323..351`，中心间距 **64** ✓ 与 `BTN_H+GAP_Y` 一致；列中心 x≈576 ✓。

---

## 2. 节点按钮怎么排

- **节点尺寸**：`BTN_W = 100`、`BTN_H = 34`，按钮是纯文字按钮（字号 14）——`map_screen.gd:40-41`、`98-101`
- **间距常量**：`GAP_X = 40`、`GAP_Y = 30`——`map_screen.gd:42-43`
- **步进**：x 步 **140**（=100+40）、y 步 **64**（=34+30）——`_get_direction_offset()` `map_screen.gd:86-96`
- **3×3 窗口**：`get_location_grid()` 返回**固定 9 格**的数组，索引 0..8 排成九宫格；索引 4 = 当前点——`map_controller.gd:462-500`、`map_screen.gd:153-168`
- **谁在摆**：`_refresh_nodes()`（`map_screen.gd:170-194`）遍历 9 格 → `_get_grid_position(i, center)` 算出坐标 → `_create_node()` 建 Button
- **中心公式**：`center = node_container.size / 2 - (BTN_W, BTN_H)/2`；容器还没布局时退回 `(viewport.x, 280)`——`map_screen.gd:147-151`
- **索引↔方位映射**（两处，必须一致）：
  - UI 侧：0=NW 1=N 2=NE 3=W 5=E 6=SW 7=S 8=SE——`map_screen.gd:157-165`、`132-141`
  - 控制器侧：`{"north":1,"north_east":2,"east":5,"south_east":8,"south":7,"south_west":6,"west":3,"north_west":0}`——`map_controller.gd:493`
- **当前点的标识**：`disabled = true` + 字体色 `Color(1,0.8,0.2)`（金）——`map_screen.gd:108-111`。其余为白字可点。

> 也就是说：**"当前节点"是有标识的（金色 + 不可点）**，只是没有形状/尺寸差别。

---

## 3. 点击流程

```
点按钮
 → _on_node_pressed(location_id)              map_screen.gd:121
 → request_select_node(location_id)           map_screen.gd:125
     ├ is_animating → 返回 {ok:false, code:"disabled"}   :126-127
     ├ 在 get_location_grid() 里按 id 找到索引 i          :129-131
     ├ i → Direction（8 项字典）                          :132-141
     └ _do_move_animation(direction)                     :143
 → _do_move_animation(direction)              map_screen.gd:388
     ├ is_animating → return                             :389-390
     ├ can_move_to(direction) 为假 → 只在无尽+北向时写日志 "敌人阻拦了你，无法前进！"，return   :391-394
     ├ move_to_direction(direction) → 数据层真的移动       :408
     └ 对比新旧 grid：保留的节点 tween 位移、消失的 fade+飞出、新增的 fade+飞入  :421-522
```

数据层的移动：

- **无尽模式**：`_endless_move()`——只有 NORTH 加层、SOUTH 减层，**其它方向直接 `return false`**（`map_controller.gd:398-407`）；向北时若目标层不存在就 `_generate_layer_node()` 现生成（`:409-419`）
- **普通模式**：`_normal_move()`——按 `connections[dir_name]` 找目标地点（`map_controller.gd:380-396`）

触点/渲染之外的三条分支：战斗交互物 → `_start_group_battle()`（`map_screen.gd:345-357`）；宝箱 → `_open_chest_reward()`（`:358-359`、`813-820`）；休息 → `GameData.heal()`（`:360-363`）。

---

## 4. 数据从哪来 / connections 用在哪

- **两种模式，二选一**：`load_map(text)`——`map_id=="test"` → `_init_test_map()`；`endless_mode` → `_init_endless()`；否则读 JSON 数据库 `map_database.get_map(map_id)`（`map_controller.gd:55-72`）
- **无尽模式**：**没有 json**。起点 `layer_0` 硬编码为"营地"（`map_controller.gd:201-207`），往北每层由 `_generate_layer_node()` 现生成（`:279-373`），层类型由 `_determine_layer_type()` 决定：**每 10 层 Boss，否则 50% 普通 / 20% 宝箱 / 10% 精英 / 20% 事件**（`:223-234`），随机数是"种子+层数"的确定性伪随机（`:237-240`）
- **JSON 模式**：`data/maps/test_map.json`——`locations[].connections = {"north": "...", "east": "..."}`，只有 4 个地点、单区域
- **`connections` 的三处用途**：
  1. 普通模式的 3×3 格子填充——`_normal_get_grid()` `map_controller.gd:492-499`
  2. 普通模式的移动合法性——`can_move_to()` `:450-453`
  3. **总览弹窗的 BFS 布局 + 画线**——`_compute_overview_layout()` `map_screen.gd:1211-1271`（方位→网格偏移 `:1231-1240`；线是 `Line2D` `:1128-1132`）
- **方向有没有被用到**：**主视图没用到方向**——它只是把控制器给的 9 格数组按索引摆位置；真正读"方位名"的只有 `_normal_get_grid`（d2g 字典）和总览 BFS。

---

## 5. 顶部信息区

| 元素 | 内容/行为 | 依据 |
|---|---|---|
| `LocationLabel` | 显示当前地点名（无尽模式即"营地"/"第N层"） | `map_screen.gd:233`、`:219` |
| `DescriptionLabel` | 当前地点 `description`（生成时写好，如"无尽的试炼之塔，第 1 层。哥布林挡在了前方！"） | `:234`；文案在 `map_controller.gd:319` |
| `状态` | 打开/关闭 `StatusPanel`（420 高，上滑） | `:555-559`、`612-635` |
| `遗物` | 弹 `RelicListPanel` 的 `PopupPanel` | `:565-575` |
| `设置` | `SettingsPanel` 对话框 | `:561-562`、`825-837` |
| `地图` | 打开"世界地图"弹窗：先在**区域列表**（每个区域一个"进入"按钮），点进去看该区域的**俯视图**（可滚轮缩放 + 拖拽平移），未访问地点显示 `???` | `:891-1063`、`:1134-1178`、`:1169` |
| "这里有："区 | 当前地点的交互物按钮；为空时显示"这里没有可交互的东西" | `:245-273` |
| `InteractionPanel` | 点交互物后替换描述面板：交互物名（18px）+ 描述 + 动作按钮 | `:290-321` |

---

## 6. 左下探索日志

- **数据源**：`MapState.log_history`，`add_log(type, text, speaker)` 追加（`map_state.gd:72`）
- **谁在写**（14 处）：
  - `map_controller.gd:394` 进入地点、`:413` 顶到最上层、`:427` 回营地、`:429` 进入第N层
  - `:667` "你与第%d层的敌人展开战斗！"、`:673` 经验、`:683` 营地回血
  - `:713` 普通模式战斗、`:717` 回血、`:722` 开箱、`:725`/`:728` 交互
  - `map_screen.gd:393` "敌人阻拦了你，无法前进！"、`:819` 开宝箱得金币
- **怎么显示**：`log_added` → `log_message` 信号 → `_on_log_message()` 追加一条 `Label`（12px）（`map_controller.gd:51-53`、`map_screen.gd:524-535`）
- **上限**：显示最多 **50** 条，超出从最旧删（`map_screen.gd:530-533`）；重建时也取 `get_log_history(50)`（`:543`）
- **滚动**：`_scroll_pending = true`，下一帧 `_process` 强制滚到底（`:60-65`、`:535`）——玩家往上翻历史，只要有新日志就会被拽回底部

---

## 7. 已知 bug / 坏味道（重点）

> **遗留场景（2026-11-28 记录，暂不处理）**
> **结算 / 奖励界面在流程里不可达**：`scenes/GameOverScreen.tscn` / `scenes/RewardScreen.tscn`
> 及其脚本是没删干净的遗留场景，正常流程走不到（用户确认）。**场景文件保留**（以后可能要做），
> 但不要给它们加样式（本轮曾套过 `pixel_screen_kit`，已回滚）。以后真要做这两个界面时，
> 再按 `pixel_screen_kit` 模板（`apply_pixel_bg` + `skin_tree`）重新做。

> **2026-11-28 修复记录（只修了 2 条"看得见的"，其余一律只记录不修）**
> - **7.3 已修**：被敌人挡住的方向，网格里 `reachable=false`，按钮变灰且不可点（不再"亮着能点、点了才骂人"）。
>   改在 `map_controller._endless_get_grid()`（`can_move_to()` 决定 reachable）+ `map_screen._create_node()`（reachable=false → `disabled` + 暗色字/边）。
> - **7.5 已修**：节点名带上类型，形如 `第3层·战斗` / `第4层·宝箱`，并在按钮右侧配 16×16 类型图标。
>   改在 `map_controller._endless_get_grid()`（名字拼 `·类型`、新增 `type` 键）+ 新增 `layer_type_label()` / `layer_type_key()`。
> - 其余 12 条**未动**，仍按下文原样记录。

> 每条都给证据和影响。标 **[实跑]** 的是我真跑看到了，标 **[读码]** 的是代码层面确定、没单独跑复现。

### 7.1 方位：8 方位里实际只有南北两个方向活着 **[实跑+读码]**
- 无尽模式（= 实际游戏用的模式）移动只认 North/South，其它 `return false`：`map_controller.gd:402-407`
- 网格只填 3 格：`grid[1]`（北）、`grid[4]`（当前）、`grid[7]`（南）：`map_controller.gd:476-481`
- 证据：`map_fresh_nosave.png` 只有 **营地 + 第1层**（2 个按钮）；`map_before.png` 只有 **第2层 / 第1层 / 营地**（3 个按钮）。9 格里 6 格永远是空的。
- **影响**：所谓"8 方位地图"在实机里是一条竖线；东/西/东北… 的按钮、代码、图标全是死路。

### 7.2 主视图完全不画连线 **[实跑+读码]**
- `_refresh_nodes()`（`map_screen.gd:170-194`）和 `_do_move_animation()`（`:388-522`）里没有任何 `Line2D`/绘制；`connections` 只在总览弹窗用（`:1128`）
- 证据：两张截图里节点之间是纯空白。
- **影响**：玩家看不出"哪条路通哪"，也看不出"前面还有没有路"。

### 7.3 被敌人挡住时，北向按钮照样亮着能点 **[实跑+读码]**
- `_endless_get_grid()` 给北格无条件 `"reachable": true`（`map_controller.gd:476`），不看 `can_move_to`
- 拦截发生在点击之后：`can_move_to()` 检查本层是否有存活 `battle_trigger`（`:435-446`），失败只写一条日志（`map_screen.gd:391-394`）
- 证据：`map_before.png` 里日志已写"你与第1层的敌人展开战斗！"，而"第2层"按钮外观与平时完全一样（白字可点）。
- **影响**：玩家会反复点一个点不动的按钮，唯一的反馈是左下角落里多一行字。

### 7.4 `request_select_node()` 会"假成功" **[读码]**
- `map_screen.gd:144`：只要 id 在网格里就 `return {"ok": true}`，**不管 `_do_move_animation` 是因为被挡、还是因为 `is_animating` 而什么都没做**（`:391-394`）
- **影响**：harness/自动化点击拿到 `ok` 会以为移动成功；UI 也没法据此给反馈。

### 7.5 节点名永远不体现"层类型" **[读码+实跑]**
- 生成时名字恒为 `"第%d层"`（`map_controller.gd:290`），类型只写在 `description` 和交互物里（`:297-371`）
- 证据：`map_before.png` 的"第2层"按钮，看不出那是普通战斗/精英/宝箱。
- **影响**：地图本身不提供"选路"信息——玩家看到的是三个一模一样的"第N层"。

### 7.6 "3×3 窗口"与"层"是两套东西，混在一起 **[读码]**
- 3×3 是**普通模式**（json 地图）的通用窗口：`_normal_get_grid` 会填满 8 个方向（`map_controller.gd:484-500`）
- 而实际游戏跑的是**无尽模式**（线性层数）：`current_layer` 单调整数，3×3 只用到 3 格（`:467-482`）
- `_init_test_map()` **也把 `endless_mode = true`**（`:77`），所以连"测试地图"走的都是无尽路径；`data/maps/test_map.json`（4 地点、8 方位）在当前入口下**不会被加载**（新开局/继续都进无尽，见 §8）
- **影响**：代码里 40% 的地图逻辑（8 方位、json 加载、普通移动）是活不到实机的；改一处方位相关逻辑时很容易改错那一半。

### 7.7 总览弹窗：未访问地点被扔到 (999,999)，把画布撑爆 **[读码]**
- `_compute_overview_layout()` 把没走到的地点塞 `Vector2i(999,999)`（`map_screen.gd:1269`）
- `_build_overview_map()` 用 min/max 算画布（`:1085-1089`）→ 会把 999 算进去，`canvas_w/h` 变成天文数字
- 于是 `_compute_fit_zoom()` 只好打补丁 `if grid_pos.x < 900`（`:1197`）来跳过这些点
- **影响**：弹窗里滚动/缩放手感异常（超大画布 + 缩放按"真实范围"算，两者口径不一致）；`???` 节点被画在视口外。

### 7.8 总览 BFS 不检查格子占用 **[读码]**
- `_compute_overview_layout()` 里 `positions[lid] = gpos`（`map_screen.gd:1249`），gpos 直接由"父格 + 方位偏移"算出，**没有任何"这格被占了"的检查**（`:1259-1264`）
- **影响**：两个不同地点会被摆到同一格上重叠（尤其 8 方位交叉时），总览图会糊成一团、连线也乱。

### 7.9 节点按钮固定 100 宽 + 父容器裁剪 **[读码，未复现]**
- 宽度写死 100（`map_screen.gd:40`、`:100`），`NodeContainer` 是 `clip_contents = true`（`MapScreen.tscn:122`）
- 现状**还没炸**：`data/maps/test_map.json` 里 4 个地点名是 3~5 个字（实测 `入口大厅`=4、`战斗训练室`=5、`储藏室`=3、`奖励房`=4），14px 下约 70px < 100px，装得下
- **影响（潜在）**：地点名一旦超过 ~6 个汉字就会被截断；靠西/东两侧的节点还有一半在容器边缘外。属于"以后加地点名就会踩"的坑。

### 7.10 无尽模式的 8 方向映射是死代码 **[读码]**
- `request_select_node()` 的 `direction_map` 仍映射全部 8 个索引（`map_screen.gd:132-141`），但无尽模式永远不会生成 0/2/3/5/6/8 格的按钮
- **影响**：读代码的人会以为"点西边的按钮会往西走"，实际那条路不存在。

### 7.11 当前节点标识只有"金色字 + 不可点" **[实跑]**
- `map_screen.gd:108-111`；没有边框/底纹/尺寸差别
- **影响**：在只有 3 个按钮的竖列里够用；一旦节点多（真正的 8 方位），这个标识会很弱。

### 7.12 日志区的几个小毛病 **[读码]**
- 逐条 `Label`，无时间戳、无类型颜色（`map_screen.gd:524-527` 只设了字号 12）
- 每次新日志强制滚到底（`:60-65`），正在翻历史的人会被拽走
- 上限 50 条只按"子节点数"删（`:530-533`），与 `log_history` 的持久化上限不是同一回事

### 7.13 状态面板初始高度为 0 **[读码]**
- `MapScreen.tscn:182-183` 两个 offset 都是 0；靠 `_open_status_panel()` 先设 420 再 tween（`map_screen.gd:619-625`）。关闭时只把 `offset_top` 变回 0（`:634`），`offset_bottom` 仍是 420——逻辑上能收敛，但两个 offset 的语义已经不对等，改动容易踩。

### 7.14 `_update_node_appearance()` 边遍历边断连 **[读码]**
- `for conn in btn.pressed.get_connections(): btn.pressed.disconnect(conn.callable)`（`map_screen.gd:380-381`）——在遍历中修改被遍历的数组，可能漏断一个连接
- **影响**：如果漏断，已变成"当前"的节点仍可点，点它会再触发一次移动。

---

## 8. 一句话：这个界面原本想做成什么

**它原本想做成"以当前地点为中心、8 个方向都能走、能连线的地牢地图"**——证据：9 格网格 + 8 方位常量（`map_screen.gd:86-96`、`153-168`）、控制器里完整的 8 方位映射（`map_controller.gd:493`）、json 里的 `connections{north/east/…}`、以及总览弹窗里真画出来的 `Line2D` 连线（`map_screen.gd:1128`）。

**实际落地的是**：一套通用 3×3 地图骨架（json 模式能用全 8 方位）**+** 后来叠上去的无尽模式（线性层数、只留南北、北向被战斗锁住）。实机入口（新开局与继续）**都进无尽模式**，所以玩家看到的永远是"一列按钮 + 上下箭头"，与骨架的设计意图已经脱节——这就是"形式上接近、但藏了 bug"的根源。

---

## 附：证据清单

| 截图 | 怎么来的 | 说明 |
|---|---|---|
| `art_assets/draft/map_before.png` | harness 真跑，菜单"继续" → 地图 | 有存档：3 个按钮（第2层/第1层/营地），日志 2 条，无连线 |
| `art_assets/draft/map_fresh_nosave.png` | 移除存档后 harness 真跑，"开始游戏" → 地图 | 无存档：2 个按钮（第1层/营地），日志空，无连线 |

两次跑完存档均已还原（`savegame.json` sha `C11CAE9F…` 一致）。
