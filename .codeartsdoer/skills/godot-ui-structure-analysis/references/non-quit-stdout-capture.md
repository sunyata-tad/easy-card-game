# 不quit测试脚本的stdout捕获

## 问题
用户要求测试后保留窗口供人工查看效果（不自动quit）。但AI需要验证print输出确认数据正确传入。
直接运行会阻塞（窗口不关闭），无法获取输出。

## 解决方案：双轨方式
1. **后台启动非console版**给用户看效果：
   ```powershell
   Start-Process -FilePath 'Godot.exe' -ArgumentList '--path', '<project>', '<scene.tscn>'
   ```
2. **前台运行console版+timeout+重定向**捕获输出：
   ```bash
   timeout 8 /path/Godot_console.exe --path . test_scene.tscn > stdout.txt 2> stderr.txt
   ```
   - exit code 124 = timeout触发，是预期行为（脚本不quit）
   - 读取stdout.txt验证print输出（如坐标数据）
   - stderr.txt含Godot引擎退出时的清理警告，通常可忽略

## 关键点
- console版Godot可重定向stdout/stderr，非console版不行
- `timeout`命令确保不quit脚本不会无限阻塞
- 截图在脚本内部固定帧数生成（如_frame_count==90时save_png），timeout只需大于该帧数对应时间
- PowerShell变量在bash内联中会被bash层解释（如$p被吃掉），需用.ps1脚本文件或cmd /c方式绕过

## 适用场景
- 测试脚本保留窗口不quit，同时需要验证print输出
- 验证数据坐标、配置加载等非视觉逻辑正确性
