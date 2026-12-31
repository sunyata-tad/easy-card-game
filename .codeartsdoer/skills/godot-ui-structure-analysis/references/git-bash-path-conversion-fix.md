# Git-bash 路径转换问题与修复

## 问题

在 Windows 上用 git-bash 调用 Python 脚本时，以 `/` 开头的命令行参数会被 git-bash 自动转换为 Windows 路径。例如：

```bash
python game_cli.py dump_tree "/root" 2
# Python 实际收到: dump_tree "C:/Program Files/Git/root" 2
```

这导致 Godot test_driver 收到错误路径，`_resolve_path` 从 current_scene 查找名为 `C:` 的子节点失败。

## 根因

git-bash 的 MSYS 路径转换（MSYS_NO_PATHCONV）会自动将以 `/` 开头的参数视为 Unix 路径并转换为 Windows 等价路径。这在 Python 脚本内部设置环境变量已经太晚，因为参数在传递给 Python 之前就已经被转换了。

## 修复方案

在 Python CLI 脚本中添加 `unmangle_arg` 函数，检测并还原 git-bash 路径转换：

```python
GIT_INSTALL_DIRS = [
    'C:/Program Files/Git',
    'C:/Program Files (x86)/Git',
    'C:/Git',
]

def unmangle_arg(arg):
    """还原git-bash路径转换：/root → C:/Program Files/Git/root"""
    for git_dir in GIT_INSTALL_DIRS:
        prefix = git_dir + '/'
        if arg.startswith(prefix):
            return '/' + arg[len(prefix):]
    return arg
```

在 `main()` 开头对所有参数应用：

```python
if len(sys.argv) > 2:
    sys.argv[2:] = [unmangle_arg(a) for a in sys.argv[2:]]
```

## 替代方案

也可以在调用时手动加前缀 `MSYS_NO_PATHCONV=1`：

```bash
MSYS_NO_PATHCONV=1 python game_cli.py dump_tree "/root" 2
```

但这需要每次调用都记得加前缀，不如在脚本内自动处理可靠。

## 另一种规避方式

在 test_driver.gd 的 `dump_tree`/`inspect` 命令中支持 `root/...` 路径格式（不以 `/` 开头），从 `get_tree().root` 开始解析，避免触发 git-bash 路径转换：

```gdscript
if node_path.begins_with("root"):
    s = get_tree().root
    node_path = node_path.substr(4)
```
