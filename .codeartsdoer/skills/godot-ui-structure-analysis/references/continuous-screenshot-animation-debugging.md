# 连续截图捕捉动画帧用于动画调试

## 适用场景

当需要调试一个动画（如结算动画、飞入动画、过渡动画）的中间帧视觉效果时，单张截图无法捕捉动画过程中的位置/旋转/缩放变化。需要在动画播放期间以固定间隔连续截图，然后用 analyzeImage 逐帧分析。

## 方法

### Python 端：触发动作后立即连续截图

```python
# 发送触发命令（如点击"回合开始"），delay 设小
client.click("回合开始", delay=0.1)

# 连续截图捕捉动画（每0.15秒一张，共10张覆盖1.5秒）
for i in range(10):
    time.sleep(0.15)
    take_screenshot(client, f"resolve_frame_{i:02d}")
```

关键点：
- 触发命令的 `delay` 参数设小（如 0.1），让命令尽快执行
- 截图间隔根据动画时长选择（0.15s 适合 1-2s 的动画）
- 截图数量覆盖整个动画时长 + 余量
- 截图通过 TestDriver 的 screenshot 命令保存到 `user://` 目录，Python 端从 user_dir 复制到本地

### 分析端：用 analyzeImage 逐帧分析

```python
# 分析关键帧（如飞入中、飞入完成、显示中）
analyzeImage(
    imagePath=["frame_00.png", "frame_01.png", "frame_03.png"],
    task="描述每帧中卡牌的位置、旋转角度、缩放大小，判断动画是否流畅"
)
```

### analyzeImage 可靠性注意事项

- analyzeImage 批量调用可能返回 `EMPTY_OUTPUT_FALLBACK:Qwen3-VL-235B`，需分拆单张重试
- 模型 `read` 工具无法读取图片（不支持 image input），必须用 `analyzeImage` 工具
- analyzeImage 对位置/旋转的估计是近似值（如 ±15° 可能实际是 9°），需结合代码逻辑交叉验证

## 与静态截图的区别

| 方式 | 用途 | 截图时机 |
|:---|:---|:---|
| 静态截图（关键节点） | 验证 UI 布局、按钮位置、整体画面 | 用户操作后等待稳定状态 |
| 连续截图（动画帧） | 调试动画中间帧的位置/旋转/缩放变化 | 触发动作后立即以固定间隔截图 |

## 实际案例

调试结算动画卡牌位置：
1. 装载卡牌到骰子后截图（动画前状态）
2. 点击"回合开始"后每0.15s截图一张共10张
3. 用 analyzeImage 分析 frame_00（飞入中）、frame_01（飞入完成）、frame_03（显示中）
4. 确认卡牌从骰子位置飞入屏幕中央、最终水平显示、无残留旋转

## 配合 inspect 的局限

TestDriver 的 inspect 命令无法访问私有变量（如 `_dice_card_nodes`），因此无法直接读取卡牌节点的 position/rotation 属性。连续截图 + analyzeImage 是调试动画的主要手段。
