---
id: 2026-11-02-test-light-subclass-bypass-forced-init-args
title: 测试强制参数 _init 且 setup 查找 UI 节点的类时，用轻量子类绕过 _init 直接调方法
category: testing
nature: technique
created_at: 2026-11-02T22:15:18
updated_at: 2026-11-02T22:22:02
tags: [godot, gdscript, testing, subclass, init, dependency-injection, ui-controller]
keywords: [forced _init argument, _init required param, setup finds ui nodes, light subclass, override _init, test actual method, UIController, RefCounted, minimal test fixture]
problem_patterns: [init-required-arg-blocks-instantiation, setup-fails-without-ui-nodes]
source_sessions: [ses_e63d9057cffefeVlw7B3mi3s5Y]
project: card-godot
severity: medium
quality_score: 85
utility_score: 85
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences: [2026-10-06-godot-battle-script-init-and-play-card-flow, 2026-10-30-godot-onready-before-ready-pitfall, 2026-11-02-godot-scenetree-script-await-process-frame-not-trigger]
---

# 测试强制参数 _init 且 setup 查找 UI 节点的类时，用轻量子类绕过 _init

## Scenario

要单元测试/几何验证一个类的**个别方法**（如 `UIController._create_source_panels` / `_layout_source_panels_vertical`），但该类：
1. `_init(root: Control)` 带强制参数（无默认值），`UIController.new()` 直接报 `Expected 1 argument(s), but called with 0`。
2. `_init` 内部还调用一连串 setup 函数（`_find_ui_nodes` / `_setup_signals` / `_load_card_scene` ...）查找场景树里的 UI 节点，测试场景里没有这些节点会连锁失败。

测试只需要那两个不依赖 UI 节点的纯计算/纯造节点方法，不想为它们构造整个战斗场景。

## Key Signals

- `Error constructing a GDScriptInstance: '_init': Method expected 1 argument(s), but called with 0`。
- 传了 root 后又在 `_find_ui_nodes` / `get_node_or_null(...)` 里拿不到节点，后续 `_setup_signals` 报空引用。
- 想测的方法本身只依赖 `root_node` 一个字段，不碰其他 UI 节点。

## Essence

GDScript 的 `_init` 不能被普通方式"跳过"，但可以**定义一个继承目标类的轻量子类，override `_init` 只赋值需要的字段（如 `root_node`），不调用原 `_init` 的 setup 链**。子类实例化时走自己的 `_init`，目标方法（非 private 且不依赖被跳过的 setup）照常可用。

关键点：
- 子类 `_init` 签名自由，可无参或只收测试需要的参数。
- 子类 `_init` 里**不要调 `super._init(...)`**，否则又触发原 setup。
- 只赋值目标方法真正读的字段（通过读方法体确认依赖面）。
- 目标方法若访问 `root_node.get_viewport_rect()` 等，`root_node` 必须是已在场景树上的真实 Control（测试场景根节点即可）。

## Approach

1. 读目标方法体，列出它实际访问的成员字段（如 `_create_source_panels` 只用局部变量，`_layout_source_panels_vertical` 只读参数——都不读实例字段；但若调 `root_node.get_viewport_rect()` 则需 `root_node`）。
2. 在测试脚本里定义轻量子类：
   ```gdscript
   class _LightUIController extends UIController:
       func _init(root: Control):
           root_node = root  # 只赋值，不调 super._init，跳过 _find_ui_nodes 等
   ```
3. 实例化：`var uc = _LightUIController.new(self)`（`self` 是测试场景根 Control）。
4. 直接调目标方法：`var panels = uc._create_source_panels(src_texts)`。
5. 把返回的节点 `add_child` 到测试场景根，等帧让布局生效，截图。

## Faster Next Time

- 看到 `_init` 带强制参数 + setup 查 UI 节点 + 只想测某方法 → 直接走轻量子类路线，不要尝试构造完整场景喂饱 setup（工作量大且易错）。
- 先读目标方法体确认依赖面，只赋值它真正读的字段，避免给子类塞多余状态。
- 若目标方法是 private（`_` 前缀）但同脚本内，GDScript 仍可调；跨脚本则需把测试子类放同脚本或改方法可见性。

## Applicability Boundaries

- 适用于：目标方法依赖面窄（只读少数字段/只造局部节点），且这些依赖能在测试场景里廉价满足。
- 不适用于：目标方法深度依赖 setup 建立的内部状态（如 `_onready` 引用、信号连接、缓存数组），此时轻量子类会因字段为 null 链式报错——应改为构造真实场景或写集成测试。
- 不适用于：目标类是 `class_name` + `extends RefCounted` 且方法用了 `get_tree()`（RefCounted 无 get_tree，需 `root_node.get_tree()` 间接拿）。

## Evidence or Examples

- 报错：`Error constructing a GDScriptInstance: 'RefCounted(ui_controller.gd)::_init': Method expected 1 argument(s), but called with 0` + `SCRIPT ERROR: Invalid call to function 'new' in base 'GDScript'. Expected 1 argument(s).`
- 目标类：`UIController._init(root: Control)` → `root_node = root; _find_ui_nodes(); _setup_signals(); ...`。
- 轻量子类：`class _LightUIController extends UIController: func _init(root: Control): root_node = root`。
- 改写后成功调用 `_create_source_panels` / `_layout_source_panels_vertical`，几何检查输出"间距 265.6 px (不重叠✓)"并截图。
- 项目本地：`test_scene/test_clash_real.gd` 内的 `_LightUIController`。