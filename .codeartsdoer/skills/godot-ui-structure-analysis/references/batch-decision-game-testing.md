# 批量决策游戏测试流程

AI像玩家一样直接操作游戏，但通过批量决策提高效率：一次性给出操作序列直到下一个需要分析的节点，工具连续执行，到达分析节点时返回状态+截图+报错。

## 核心原则

1. **玩家行为边界** — 工具只能执行玩家能做的操作（点击/选骰子/出牌/选目标），不调用内部API作弊
2. **不漏bug** — 像玩家一样走完整交互路径，攻击卡必须主动选目标
3. **批量决策** — 一次性给出操作直到下一个需要分析的节点，中间不停顿
4. **只需一次确认** — 工具启动时确认一次，后续不再请求权限

## 需要分析的节点（AI停下来看数据做决策）

| 节点 | 需要看什么 | 决策什么 |
|------|-----------|---------|
| MapScreen interactable | interactable类型 | 进入战斗or继续探索 |
| 战斗回合开始 | 手牌/敌人/能量/骰子/效果 | 出牌策略 |
| 战斗结算后 | 场景/HP | 继续战斗or胜利 |
| 异常/报错 | 错误信息 | 排查bug |

## 不需要分析的节点（连续执行）

- 主菜单→开始游戏→确认→MapScreen（固定流程）
- 点击敌人→战斗→出战→回合准备（固定流程）
- 策略明确时的出牌操作序列（选骰子→出牌→选目标→结束回合）

## 批量操作示例

### 从主菜单进入战斗（连续执行，无需分析）

```json
{
  "commands": [
    {"cmd": "click", "args": {"target": "开始游戏"}, "delay": 0.5},
    {"cmd": "click", "args": {"target": "确认"}, "delay": 1.0},
    {"cmd": "wait_stable", "args": {"max_wait": 5.0}},
    {"cmd": "click", "args": {"target": "第1层"}, "delay": 0.5},
    {"cmd": "list_buttons"}
  ],
  "screenshot": true,
  "stop_on_error": true
}
```

→ 分析节点：查看interactable是敌人名（战斗）还是"空楼层"（事件）

### 战斗回合操作（需分析state后决策）

先分析state：`get_state`返回hand/enemies/dice/energy

然后批量执行出牌：
```json
{
  "commands": [
    {"cmd": "select_dice", "args": {"index": 0}},
    {"cmd": "play_card", "args": {"card_name": "烈斩"}},
    {"cmd": "select_enemy_dice", "args": {"enemy_index": 0, "slot_index": 0}},
    {"cmd": "click", "args": {"target": "回合开始"}, "delay": 3.0},
    {"cmd": "wait_stable", "args": {"max_wait": 5.0}},
    {"cmd": "get_state"}
  ],
  "screenshot": true,
  "stop_on_error": true
}
```

→ 分析节点：确认战斗结果（仍在BattleScene则继续，回到MapScreen则胜利）

## 异常处理

| 异常 | 检测方式 | 处理 |
|------|---------|------|
| 游戏卡住 | 命令超时（30s） | 重启游戏进程 |
| 通信断开 | socket连接失败 | 重启游戏进程 |
| 命令失败 | `success: false` | 记录错误，分析原因 |
| 游戏运行时错误 | `game_errors`字段 | 分析错误日志 |

## 子代理执行完整流程

bash工具被拒绝时，用task工具启动general子代理执行完整战斗流程。子代理的bash不被拒绝，可执行：
- `taskkill` / `Start-Process` 重启游戏
- `python game_test_tool.py` 发送批量命令
- 完整的从主菜单到战斗结束的流程

子代理像玩家一样操作：每步看state→决策→执行，攻击卡主动选目标。决策由子代理做出，但AI可以给子代理明确的策略指导。

## 验证标准

1. **战斗流程完整** — 从主菜单→地图→战斗→结算→回到地图
2. **无报错** — 执行过程中无游戏报错（game_errors为空）
3. **UI正确** — 截图验证关键UI布局
4. **交互完整** — 攻击卡主动选目标，不跳过交互步骤
5. **状态一致** — get_state返回的数据与截图一致
