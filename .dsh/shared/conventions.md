# 文件与格式规范（conventions）

> 目的：把"引擎会自己改写的东西"和"人可以定的东西"分开，避免在无意义的 diff 上浪费时间。
> 来历：2026-11-24 一次验收因为 `project.godot` 的一个空行判了 FAIL，随后确认是引擎自身会重排格式。

## 1. `project.godot` 归引擎管，人只加键

**它是引擎的产物，不是手写配置。** 编辑器里动过任何项目设置后，Godot 会整篇重写它。

### 1.1 引擎的规范形（Godot 4.7.1，用 `ProjectSettings.save()` 实测得出）

| 规则 | 实测结果 |
|---|---|
| 文件头 | 6 行注释 + `config_version=5` |
| 段落顺序 | 按字母：`application` → `autoload` → `debug` → `display` → `dotnet` → `editor_plugins` → `gui` → `physics` → `rendering` |
| 段落之间 | **恰好 1 个空行** |
| 段落内部 | 标题后 1 个空行，然后 key 连续排列，**不插空行** |
| 文件末尾 | **无空行**（最后一个 key 后直接换行结束） |
| 等于默认值的键 | **会被丢弃**（例：`[debug] file_logging/log_path` 默认就是 `user://logs/godot.log`，显式写也会被删） |

### 1.2 手工编辑规则

1. **只加/改需要的 key**，不要整理空行、不要调段落顺序、不要加分隔注释。
2. **不要写等于默认值的键**——写了也会被引擎删掉，只产生假 diff。
3. 编辑器里改过设置之后，出现"段落搬家 / 空行增删 / 默认值行消失"**都属正常**，不要当 bug 修。
4. 想确认某个键是不是默认值：删掉它跑一次，看引擎是否自己写回来。

### 1.3 审查规则（重要）

**`project.godot` 的 diff 一律按「键值语义」判定，不比字节、不比空行、不比段落位置。**

```powershell
# 键集合差异：空输出 = 键集合一致
$hk = (git show HEAD:project.godot) -split "`n" | Where-Object { $_ -match '^[a-zA-Z_].*=' } | ForEach-Object { ($_ -split '=')[0] }
$nk = [IO.File]::ReadAllLines('project.godot') | Where-Object { $_ -match '^[a-zA-Z_].*=' } | ForEach-Object { ($_ -split '=')[0] }
Compare-Object $hk $nk
```

因此"不碰用户 WIP"这类判定的口径是：

| 文件类型 | 判定方式 |
|---|---|
| `.gd` / `.tscn` / `.json` | `git diff --numstat` 逐文件比对（行数增减） |
| `project.godot` | **键集合**（上面的脚本），忽略格式 |
| `.md` / 其它文本 | diff 文本逐行 |

### 1.4 现状

2026-11-24 已把 `project.godot` 落成引擎规范形：`git diff` = **4 增 0 删**，新增键只有 `TestDriver` 与 `debug/file_logging/enable_file_logging`，HEAD 的 20 个键一个不少。此后编辑器再保存应产生 **0 diff**。

## 2. 其它生成物（同类处理）

| 文件/目录 | 归属 | 规则 |
|---|---|---|
| `.godot/` | 引擎缓存 | 不入 git；不手工编辑 |
| `*.import` | 导入器生成 | 不手工编辑；只随资源一起提交 |
| `*.uid` | Godot 4.4+ 生成 | 随脚本提交，不手工改 |
| `user://`（`%APPDATA%\Godot\app_userdata\card\`） | 运行时数据 | 不手工编辑；测试前后不比对它 |

## 3. 一条通用原则

> **能被工具重写的东西，就交给工具；人只负责语义。**
> 遇到"格式反复变化"的文件，先问"这是谁写的"，再决定要不要在 diff 里认真看它。
