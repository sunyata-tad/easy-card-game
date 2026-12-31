# 截图游戏全程展示 & analyzeImage 可靠性

## 场景

用户要求"游玩游戏看全程"时，模型无法直接向用户展示图片（`read` 工具对图片返回 "this model does not support image input"）。需要一套工作流：截图 → 文字描述 → 告知文件路径。

## 工作流

1. **创建带截图的测试脚本**：在关键节点（主菜单、地图、战斗开始、结算动画、胜利/失败）调用 `client.screenshot()` 保存 PNG，复制到项目 `test_scene/screenshots/` 目录
2. **运行脚本**：收集游戏日志（HP 变化、手牌、骰子、战斗结果）+ 截图文件
3. **用 analyzeImage 分析截图**：批量调用（4张一组）让视觉模型描述画面内容
4. **汇总展示**：结合 analyzeImage 描述 + 游戏日志，给用户文字版"全程回放"
5. **告知文件路径**：截图保存在 `test_scene/screenshots/`，用户可自行打开查看实际画面

## analyzeImage 可靠性陷阱

- **批量调用可能失败**：`EMPTY_OUTPUT_FALLBACK:Qwen3-VL-235B`。第一批 4 张可能成功，第二批 4 张可能全部失败
- **单张重试也可能失败**：从失败批次中取单张重试仍可能返回空输出
- **应对策略**：analyzeImage 失败时不无限重试，直接用游戏日志 + 截图文件路径兜底。日志中的结构化数据（HP、手牌、敌人、场景名）已足够描述全程
- **不要因 analyzeImage 失败而阻塞**：截图文件已保存，用户可自行打开查看

## 截图命名注意

每张截图文件名应包含唯一标识（如 `battle_{N}_turn_{T}_resolve.png`），否则同名截图会被覆盖。`battle_turn_1_resolve.png` 这种不带战斗编号的命名会导致多场战斗的结算截图互相覆盖。

## 模型限制

- `read` 工具读取 PNG 文件返回 "this model does not support image input"
- 无法在对话中内联展示图片给用户
- 唯一途径：analyzeImage 文字描述 + 告知文件路径
