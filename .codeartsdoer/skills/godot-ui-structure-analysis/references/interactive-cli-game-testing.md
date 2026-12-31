# 交互式 CLI 游戏测试（逐步操作 + 实时决策）

## 核心模式

用户要求"由你实时进行需要决策的操作而非完全脚本运行"——即 AI 逐步发送单个命令到持续运行的游戏进程，每步看结果做判断，而非用脚本一次跑完。

## game_cli.py 工具结构

```python
# 启动游戏（保持运行，PID 写文件）
python game_cli.py start
# 逐步操作（每步返回 JSON 结果供 AI 决策）
python game_cli.py click "开始游戏"
python game_cli.py buttons          # 列出按钮
python game_cli.py state            # 获取状态
python game_cli.py dice 0           # 选骰子
python game_cli.py play "斩击"       # 出牌
python game_cli.py shot name        # 截图
python game_cli.py stop             # 停止游戏
```

### PID 文件管理（不误杀编辑器）

- `start`：`subprocess.Popen` 启动游戏，PID 写入 `user_dir/game_pid.txt`
- `stop`：读 PID 文件，`os.kill(pid, 15)` 只杀游戏进程，不杀编辑器
- 启动前检查 PID 文件，若进程仍在运行则复用

### 命令执行时机

TestDriver 的 `_process` 流程：执行命令 → `_write_result(result)` 写结果 → `await timer(delay)` 等待 delay。
**delay 是命令执行后等待**，不是执行前。这意味着命令执行时场景状态与 `list_buttons` 时一致。

## TestDriver click 从 root 后备搜索

### 问题

`GameManager.current_scene` 返回的节点可能不是按钮的祖先节点。例如：
- `state` 返回 `scene: "Control"`（`GameManager.current_scene.name == "Control"`）
- 但按钮路径是 `/root/MapScreen/MainVBox/...`
- `_find_button_by_text` 从 `current_scene`（"Control" 节点）开始递归搜索，找不到 MapScreen 下的按钮
- `_collect_buttons`（list_buttons）同样从 `current_scene` 搜索，却能找到——说明 "Control" 节点包含 MapScreen 作为子节点

### 修复

`_cmd_click` 在 `current_scene` 找不到按钮时，从 `get_tree().root` 后备搜索：

```gdscript
var btn := _find_button_by_text(s, target)
if btn == null:
    btn = _find_button_by_text(get_tree().root, target)
```

同样对 ConfirmationDialog 也做 root 后备。

## ConfirmationDialog 时机问题

点击"开始游戏"后 ConfirmationDialog 弹窗出现需要时间。若立即 click "确认" 可能找不到。
解决：`click "开始游戏"` → `wait 1.0` → `click "确认"`。TestDriver 的 `_find_dialog_by_ok_text` 匹配 `ok_button_text`。

## 连续截图辅助脚本（capture_resolve.py）

点击"回合开始"后需要立即连续截图捕捉动画帧。由于 game_cli.py 每次调用有进程开销，用独立 Python 脚本在同一进程内连续截图：

```python
r = send('click', {'target': '回合开始'}, 0.01)  # delay 最小
for i in range(15):
    time.sleep(0.1)
    send('screenshot', ..., 0.01)
    shutil.copy2(src, dst)
```

关键：click 的 delay 设 0.01（几乎不等），截图间隔 0.1s，覆盖 1.5s 动画。

## 与脚本一次跑完的区别

| 方面 | 脚本一次跑完 | game_cli.py 逐步操作 |
|:---|:---|:---|
| 决策位置 | 脚本内硬编码 | AI 实时判断每步结果 |
| 灵活性 | 低（需改脚本适应变化） | 高（根据 buttons/state 动态调整） |
| 调试 | 难（出错需重跑全脚本） | 易（出错只重做当前步） |
| 适用场景 | 回归测试、已知流程 | 探索性测试、新功能验证 |

用户偏好：探索性测试和验证修改时用逐步操作；已知流程的回归测试可用脚本。
