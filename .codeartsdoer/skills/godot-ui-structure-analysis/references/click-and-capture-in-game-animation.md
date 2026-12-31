# click_and_capture：游戏内部连续截图捕捉动画

## 问题

外部截图方案（Python 发 screenshot 命令 → 游戏处理 → 写结果 → Python 读取）每次截图有 ~0.3s 通信开销。对于 1-2s 的短动画，15 帧 × 0.4s = 6s 才捕捉完，但动画可能在前几帧就结束了，导致完全错过动画。

## 方案：click_and_capture 命令

在 TestDriver 中添加 `click_and_capture` 命令，**从游戏内部**点击按钮并立即连续截图：

```gdscript
func _cmd_click_and_capture(args: Dictionary) -> Dictionary:
    var text: String = args.get("text", "")
    var count: int = int(args.get("count", 30))
   3: int = int(args.get("frame_interval", 2))
    var dir_path: String = args.get("dir", "user://capture_seq/")
    DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_path))
    var btn := _find_button_by_text(get_tree().root, text)
    if btn == null:
        return {"success": false, "error": "button not found: %s" % text}
    btn.emit_signal("pressed")
    await get_tree().process_frame  # 等一帧让按钮处理开始
    var saved: Array = []
    for i in range(count):
        var img := get_viewport().get_texture().get_image()
        var fname := dir_path + "frame_%04d.png" % i
        img.save_png(fname)
        saved.append(fname)
        for j in range(frame_interval):
            await get_tree().process_frame
    return {"success": true, "data": {"count": count, "dir": dir_path, "files": saved}}
```

## 关键参数

- `count`：截图帧数（60-120 常用）
- `frame_interval`：帧间隔（1=每帧 ~0.017s 最高时间分辨率，2=隔帧 ~0.033s）
- 120 帧 ×) = 2s 覆盖，足以捕捉 1.25s 的单卡动画

## Python 端调用

```python
# game_cli.py capture 命令
r = send("click_and_capture", {"text": "回合开始", "count": 120, "frame_interval": 1}, 0.2)
# 截图自动复制到 screenshots_capture/ 目录
```

## 与外部截图方案对比

| 方案 | 每帧开销 | 15帧总耗时 | 能否捕捉1s动画 |
|------|---------|-----------|--------------|
| 外部screenshot命令 | ~0.3s 通信 | ~4.5s | ❌ 动画已结束 |
| click_and_capture(间隔2) | ~0.033s | ~0.5s | ✅ |
| click_and_capture(间隔1) | ~0.017s | ~0.25s | ✅ 高清 |

## 注意事项

- `btn.emit_signal("pressed")` 触发按钮处理，但按钮的 `_pressed()` 虚方法不会被调用，只有连接到 "pressed" 信号的处理函数会执行
- 截图保存到 `user://capture_seq/`，Python 端需复制到项目目录
- 动画期间游戏逻辑（含 await）与截图循环并发运行，两者都通过 process_frame 让出控制权
- 截图可能存在与渲染帧的时序偏差（viewport texture 可能在渲染前捕获），如截图与预期不符，结合日志时间戳交叉验证
