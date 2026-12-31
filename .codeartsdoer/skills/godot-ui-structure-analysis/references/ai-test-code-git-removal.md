# AI 测试代码从 Git 完全移除

## 背景

用户明确要求：git 不应包括用于 AI 测试流程的任何东西，只保留游戏本身的接口。test_driver.gd 虽然是游戏侧 socket 接口，但它是 AI 测试专用代码，不属于游戏本身。

## 完整移除流程

1. **从 git 移除 test_driver.gd**（保留本地文件）：
   ```
   git rm --cached scripts/test/test_driver.gd
   ```

2. **从 project.godot 移除 TestDriver autoload 配置行**：
   ```
   # 删除这行：
   TestDriver="*res://scripts/test/test_driver.gd"
   ```

3. **.gitignore 添加全局忽略规则**：
   ```
   # AI 测试流程专用代码（不进项目 git 树）
   scripts/test/
   ```

## 影响

- 游戏启动时不再自动加载 TestDriver（正常游戏不需要）
- AI 测试时需临时在 project.godot 加回 autoload 配置：
  ```
  TestDriver="*res://scripts/test/test_driver.gd"
  ```
- 测试结束后移除该行

## 验证

```bash
git ls-files | grep -iE "test_driver|test_scene|game_test|game_cli"
# 应无输出（exit code 1）
```

---

# 孤立 .import 文件清理

## 问题

删除图片文件后，对应的 `.png.import` / `.jpg.import` 文件成为孤立文件（指向不存在的资源），Godot 会报 warning。

## 检查方法

**不要用 `glob *.import`**——递归搜索整个项目时结果会被 `assets/` 下大量正常资源 import 文件截断，根目录的孤立文件被截断掉。

**正确方法**：用 `ls *.import` 只列根目录：
```bash
ls *.import
```

然后逐一检查对应源文件是否存在：
```bash
ls <source_file.png>
# "No such file or directory" = 孤立 import，删除
```

## 教训

glob/grep 结果截断时，不能据截断结果下"不存在"结论，必须换限定范围更精确的搜索（如 `ls` 只查目标目录）交叉验证。
