---
id: 2026-10-30-annotation-marker-distinguish-reserved-api-from-dead-code
title: 注释标记区分预留API与死代码——避免误删公开接口破坏扩展性
category: coding-pattern
nature: methodology
created_at: 2026-10-30T14:27:25
updated_at: 2026-10-30T14:46:41
tags: [死代码识别, 预留API, 注释标记, 公开接口, 扩展性]
keywords: [dead code identification, reserved API, annotation marker, unused annotation, public interface, extensibility, grep no caller, keep vs delete, _未调用_ marker, 预留API, 注释标记, 公开接口, 误删, 扩展性]
problem_patterns: [清理死代码时误删标注为预留API的公开方法导致扩展性破坏, 仅凭grep无调用方判断为死代码而忽略注释标记]
source_sessions: [ses_e74891871ffe396zCjPRb1GWgy]
project: card
severity: medium
quality_score: 80
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-26-gdscript-dead-code-three-patterns
  - 2026-10-30-dead-code-removal-hidden-side-effects
  - 2026-09-09-dead-code-removal-systematic-flow
---

# 注释标记区分预留API与死代码——避免误删公开接口破坏扩展性

## Scenario

在清理死代码时，"grep 无调用方"的方法可能误删**预留API接口**——这些方法当前无调用方，但作为公开接口保留供未来扩展使用。动态语言（GDScript/Python/JS）无编译期未使用检测，"未调用"与"预留"在静态分析层面无法区分，需依赖代码中的**注释标记约定**来判断。

典型触发条件：
- 项目使用注释标记（如 `## [未调用]`、`// @unused`、`# TODO: will be used`）显式标注预留API。
- 批量清理死代码时遇到大量"grep 无调用方"的方法，需逐一判断是死代码还是预留API。
- 预留API方法常聚集在数据模型类（如 `CardSystem`、`PlayerManager`）中，作为公开接口供外部扩展。

## Key Signals

1. **注释标记 `## [未调用]`**：方法文档注释中包含 `[未调用]` 标记，说明开发者已知其当前无调用方但有意保留。
2. **标记附带说明**：如 `## [未调用] 添加单张卡到池。若已实现调用方，请删除此标记注释。`——说明这是预留API，待调用方实现后移除标记。
3. **方法聚集在数据模型类**：`CardSystem`、`PlayerManager` 等核心数据类的公开方法，设计上就是供外部调用的接口。
4. **方法名符合公开API命名**：`add_to_discard`、`exhaust_card`、`search_draw_pile` 等名称是典型的公开操作接口，非内部辅助方法。

## Essence

"grep 无调用方"是判断死代码的**必要条件**而非**充分条件**——预留API也无当前调用方，但应保留。区分两者的关键在于**注释标记**：

```
死代码:     grep 无调用方 + 无注释标记 + 非公开接口命名 → 可删
预留API:    grep 无调用方 + 有 [未调用] 标记 + 公开接口命名 → 保留
```

**注释标记的作用**是显式声明"开发者已知未调用但有意保留"，将"未调用"从"可能遗漏"变为"确认预留"。无标记的未调用方法才是死代码候选。

## Approach

1. **grep 无调用方**：`grep -rn "<method_name>(" --include="*.gd"` 确认无当前调用点。
2. **检查注释标记**：读取方法定义处的文档注释，查找 `[未调用]`、`@unused`、`TODO: will be used` 等预留标记。
3. **判断方法性质**：
   - 有预留标记 → 预留API，**保留不删**。
   - 无预留标记 + 公开接口命名 + 核心数据类方法 → 谨慎判断，可能是有意保留但未标注（询问用户或保留）。
   - 无预留标记 + 内部辅助方法 + 非核心类 → 死代码，可删。
4. **批量清理时分类处理**：将"grep 无调用方"的方法分为"有标记（保留）"和"无标记（可删）"两组，只删无标记组。
5. **删除预留API需确认**：若确需删除预留API（如确认永不会使用），先移除标记注释再删方法，并在提交消息中说明删除原因。

## Faster Next Time

- **先 grep 标记再 grep 调用方**：`grep "\[未调用\]" --include="*.gd"` 一次性列出所有预留API，清理时跳过这些方法。
- **标记约定应在项目规范中声明**：在项目 README 或编码规范中声明 `[未调用]` 标记的语义，确保团队成员一致理解。
- **预留API聚集在数据模型类**：优先在核心数据类（`CardSystem`、`PlayerManager`）中检查标记，这些类的公开方法最可能是预留API。
- **无标记但疑似预留时保留优于删除**：删除预留API破坏扩展性（未来需重新实现），保留死代码仅增加少量冗余——不确定时保留风险更低。

## Applicability Boundaries

- **适用**：使用注释标记约定区分预留API的项目；动态语言（GDScript/Python/JS）无编译期未使用检测的环境；批量死代码清理需区分预留API。
- **不适用**：静态语言（C#/Java/Rust）有 `public`/`pub` 等可见性修饰符显式声明公开接口，无需注释标记；无标记约定的项目（无法区分，需逐一询问）。
- **关键边界**：`[未调用]` 标记是**项目特定约定**，不同项目可能用不同标记（`@unused`、`// reserved`、`# TODO`）。使用前需确认项目的标记约定，不可假设所有项目都用 `[未调用]`。
- **标记过时风险**：若调用方已实现但标记未移除，预留API实际已是死代码——标记是"当前未调用"的声明，需在调用方实现时同步移除。

## Evidence or Examples

本项目（Godot 4.7.1 卡牌游戏 `card`）使用 `## [未调用]` 标记约定：

**预留API实例**（`card_system.gd`，保留不删）：
- `## [未调用] 消耗卡牌。若已实现调用方，请删除此标记注释。` → `exhaust_card()`
- `## [未调用] 加入抽牌堆。若已实现调用方，请删除此标记注释。` → `add_to_draw_pile()`
- `## [未调用] 消耗手牌中的卡。若已实现调用方，请删除此标记注释。` → `exhaust_hand_card()`
- `## [未调用] 按标签筛选手牌。若已实现调用方，请删除此标记注释。` → `get_cards_in_hand_by_tag()`

**死代码实例**（无标记，已删）：
- `card_ui.gd` 的 `set_queued()`、`start_target_mode()` — 无 `[未调用]` 标记，grep 确认无外部调用，判断为死代码并删除。
- `player_manager.gd` 的 `get_total_damage()`、`set_max_hp()`、`get_hp_percent()` — 无标记，无调用方，删除。

**批量清理分类**：清理 `card_system.gd` 时，grep 出 8 个"无调用方"方法，其中 5 个有 `[未调用]` 标记（保留），3 个无标记（删除）——分类处理避免误删预留API。