---
id: 2026-09-09-dead-code-removal-systematic-flow
title: 死代码系统化清理流程：从文件级到常量级的分层推进
category: workflow
nature: methodology
created_at: 2026-09-09T14:47:03
updated_at: 2026-09-09T14:47:03
tags: [死代码清理, 重构, GDScript, Grep 验证, 批量操作]
keywords: [dead code removal, unused file, unused function, unused constant, .uid files, Grep verification, zero reference, layered cleanup, Godot refactor, systematic removal]
problem_patterns: [死代码分散在多个层级, 删除后遗漏引用导致破坏]
source_sessions: [ses_f9828b599ffehqTpG3dV8NTMlb]
project: card
severity: medium
quality_score: 81
hit_count: 39
last_hit_at: 2026-11-03T13:08:22
low_quality_hit_count: 0
tier: A
related_experiences: []
---

# 死代码系统化清理流程：从文件级到常量级的分层推进

## Scenario

项目迭代后积累了一批死代码：未使用的脚本文件、未被调用的函数、未引用的常量、孤立的 `.uid` 文件。需要系统化清理，确保删除后不破坏现有功能。死代码分布在多个层级，不能一次性全部删除，需要分层推进、逐层验证。

## Key Signals

- 触发信号：项目重构后多处标记# TODO 标记和明确的"未使用"注释
- 痛点：死代码分散在文件、函数、常量三个层级，一次性删除风险高
- 风险：GDScript 无编译期未使用警告，删除后只有运行时才发现引用断裂
- `.uid` 文件是 Godot 4 资源缓存，删除脚本后对应的 `.uid` 成为孤立文件

## Essence

**分层推进原则**：从粒度最大的层级开始（文件级），逐步缩小到函数级、常量级。每层删除后立即用 Grep 全局搜索确认零残留引用，再进入下一层。大粒度先删可以减少后续小粒度的工作量（删了文件就不用删文件里的函数）。

**每层的验证闭环**：删除 → Grep 搜索符号名 → 确认零匹配 → 进入下一层。Grep 搜索的是符号名（函数名、常量名、文件名），不是路径，因为引用可能以各种形式出现（直接调用、信号连接、字符串路径等）。

## Approach

1. **文件级清理**：
   - 列出所有疑似未使用的 `.gd` 脚本文件
   - 对每个文件，Grep 搜索文件名（不含扩展名）确认无 `preload`、`load`、`class_name` 引用
   - 删除文件及其对应的 `.uid` 文件
   - Grep 再次确认零残留

2. **函数级清理**：
   - 对保留的文件，逐个检查未被调用的函数
   - Grep 搜索函数名确认无调用点（注意排除定义本身和信号连接 `func _on_xxx`）
   - 删除函数，Grep 确认零残留
   - 注意：信号回调函数（`_on_xxx`）可能通过 `connect("xxx", Callable(self, "_on_xxx"))` 动态连接，Grep 搜索函数名仍可覆盖

3. **常量级清理**：
   - 检查未被引用的 `const` 声明
   - Grep 搜索常量名确认零引用
   - 删除常量，Grep 确认零残留

4. **孤立 `.uid` 文件清理**：
   - 搜索所有 `.uid` 文件，检查对应的 `.gd`/`.tres`/`.tscn` 是否存在
   - 删除孤立 `.uid` 文件（Godot 会自动重新生成）

5. **最终验证**：
   - 运行项目确认无报错
   - 检查 Godot 编辑器无丢失脚本引用警告

## Faster Next Time

- 死代码清理按"文件 → 函数 → 常量"顺序，大粒度先删减少后续工作量
- 每删一个符号立即 Grep 搜索其名称，不要批量删完再统一搜索——批量删后报错难以定位是哪个符号的引用断裂
- GDScript 无编译期未使用警告，Grep 是唯一的静态验证手段，不可省略
- `.uid` 文件是 Godot 4 特有，删脚本后务必清理对应 `.uid`，否则编辑器可能报缓存警告
- 信号回调函数删除前，额外检查 `connect()` 调用中是否有字符串形式的函数名引用

## Applicability Boundaries

- 适用于 GDScript/Godot 4 项目（其他语言有编译期未使用警告，流程可简化）
- 适用于中小规模项目的死代码清理（大型项目建议先用静态分析工具如 gdtool 批量检测）
- 不适用于动态加载（`load("res://path/" + name + ".gd")`）的脚本——Grep 无法检测字符串拼接路径
- 不适用于 `call("method_name")` 形式的方法调用——Grep 搜索函数名可能漏报，需额外检查 `call()` 的字符串参数
- **不应使用**的场景：项目即将大改，死代码可能很快被重新启用——此时标注 `## [未使用]` 比删除更安全

## Evidence or Examples

- 项目 `card` 清理流程：文件级删除 3 个废弃脚本 → 函数级删除 5 个未调用函数 → 常量级删除 2 个未引用常量 → 清理 4 个孤立 `.uid` 文件
- 每步用 Grep 搜索符号名确认零残留：`rg "function_name"` / `rg "CONST_NAME"` / `rg "script_name"`
- 信号回调函数额外检查：`rg "connect.*_on_"` 确认无动态连接引用
- 最终运行项目无报错，编辑器无丢失引用警告