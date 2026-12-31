# Editor-Subscene 通信冲突

## 问题

当 Godot 编辑器与测试进程（game_cli.py 启动的）同时运行时，编辑器的子场景（如按 F6 运行的场景）也加载了 TestDriver autoload。两个 Godot 实例共享同一个 `user://` 目录，导致：

- 两者都轮询读取 `user://test_cmd.json`
- 两者都写入 `user://test_result.json`
- 后写入的实例覆盖先写入的结果

## 症状

- `state` 命令返回一个实例的数据（如主菜单 `scene: "Control"`，无 hand/enemies 等战斗数据）
- `buttons` 命令返回另一个实例的数据（如 `/root/BattleScene/EndTurnButton`）
- `ping` 成功但后续命令结果不可靠、时好时坏
- 测试结果无法复现，行为看似随机

## 根因

TestDriver 是 autoload，在**所有** Godot 实例中都存在——包括编辑器主窗口和编辑器内按 F6 运行的子场景。文件通信基于 `user://` 目录，所有实例共享同一目录。当发送命令时，编辑器实例和测试实例都会收到并响应，后写入的 result 文件覆盖先写入的。

## 解决方案

1. **关闭编辑器后再运行测试**（最可靠）
2. 如果不能关闭编辑器，确保编辑器中没有按 F6 运行子场景（子场景是主要冲突源，编辑器主窗口通常 current_scene 为 null）
3. 识别 editor-subscene PID 并杀掉它（通过 `--editor-pid` 参数或进程树分析），但注意规则：绝不杀编辑器主进程

## 检测方法

启动测试进程后，先运行 `state` 和 `buttons`：
- 如果 `state.scene` 与 `buttons` 中的路径所属场景不一致（如 state 返回 "Control" 但 buttons 路径含 "BattleScene"），说明存在多实例冲突
- 检查 `tasklist | grep -i godot`，如果除了 game_cli.py 启动的 PID 外还有其他 Godot 进程，可能存在冲突
