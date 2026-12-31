# 从主菜单到战斗的完整导航流程

测试战斗机制时须从主菜单开始（会遗漏运行时报错），完整导航序列如下。

## 导航步骤

```
主菜单
  → click "开始游戏"
  → click "确认"          # ConfirmationDialog（有存档时弹出）
  → MapScreen
  → click "第N层"         # 选择地图层
  → click "敌人名"        # 如"哥布林"/"守卫"/"暗影刺客"（每层随机）
  → click "战斗"          # 确认进入战斗
  → PreBattleCardSelect
  → click "出战"          # 确认卡组
  → BattleScene (TURN_PREPARE)
```

## 注意事项

- **"开始游戏"后弹 ConfirmationDialog**：有存档时弹出确认对话框，须额外 click "确认"
- **"第N层"后按钮异步出现**：点击层按钮后敌人选择按钮不是立即可用，须 sleep 2-3s 后再 `buttons` 确认
- **每层敌人随机**：不同 run 可能出现不同敌人（"哥布林"/"守卫"/"空楼层"等），须 `buttons` 列出后动态选择
- **"空楼层"非战斗**：有"观察"按钮不是"战斗"按钮，须换层或重开
- **快速串行导航**：可在一行 bash 中用 `&&` 串联多个 click+sleep，但敌人按钮出现时机不确定时须分步执行
- **战斗内阶段**：进入 BattleScene 后还需 `click "回合准备"` → PLAYER_SELECT → 选骰子 → 出牌 → (选目标) → `click "回合开始"` → 结算

## 快速导航脚本示例

```bash
python game_cli.py click "开始游戏" && sleep 1 && \
python game_cli.py click "确认" && sleep 2 && \
python game_cli.py click "第1层" && sleep 3 && \
python game_cli.py buttons  # 动态确认敌人按钮文字
```
