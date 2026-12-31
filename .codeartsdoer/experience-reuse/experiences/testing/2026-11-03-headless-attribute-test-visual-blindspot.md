---
id: 2026-11-03-headless-attribute-test-visual-blindspot
title: Headless 属性测试的视觉盲区——属性断言 PASS ≠ 用户可见，5px 元素变色逻辑对但视觉不明显
category: testing
nature: pitfall
created_at: 2026-11-03T16:15:12
updated_at: 2026-11-03T16:59:53
tags: [godot, headless-test, attribute-assertion, visual-blindspot, ui-verification, perception-strength]
keywords: [godot, headless, attribute-test, property-assertion, visual-blindspot, ui-verification, perception, 5px-bar, color-change-not-visible, block-bar, stylebox-override, 属性PASS视觉不可见, 整条变色不明显, 独立盾条, 视觉冲击, 物理尺寸, headless盲区]
problem_patterns: [headless-attribute-pass-but-user-cannot-see, color-override-correct-but-5px-too-small-to-notice, test-verifies-logic-not-perception]
source_sessions: [ses_e602ca596ffe2yZTyVLSBNrlEg]
project: card
severity: medium
quality_score: 86
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences:
  - 2026-10-29-analyze-image-misses-small-ui-pixel-verify
  - 2026-11-03-godot-stylebox-shared-resource-per-instance-duplicate
  - 2026-10-30-pixel-art-ui-element-iterative-shrink-verify
  - 2026-10-06-godot-floating-damage-number-tween-pattern
  - 2026-11-03-visual-feedback-not-visible-do-not-upgrade-representation-dimension
---

# Headless 属性测试的视觉盲区——属性断言 PASS ≠ 用户可见，5px 元素变色逻辑对但视觉不明显

## Scenario

用 headless 运行时属性测试验证 UI 视觉效果时，常见模式是：实例化 UI 节点，读取其样式属性（如 StyleBox 的 `bg_color`、`modulate`、`visible`），断言属性值符合预期（如"有盾时血条 fill 色为蓝"）。测试全 PASS，宣布"验证通过"。但用户实际跑游戏后反馈"没生效/看不到/效果不明显"——**属性逻辑正确但视觉效果不明显**。

典型触发条件：UI 元素物理尺寸很小（如 5px 高的血条），通过颜色变化（整条变色）表示状态，headless 测试验证颜色属性正确，但小尺寸上的颜色变化视觉感知极弱，用户注意不到。

## Key Signals

1. **headless 属性测试全 PASS，用户反馈"没生效"**：测试读 `_style.bg_color` 确认有盾蓝、无盾红，断言通过；用户跑游戏说"血条变色没生效，UI效果不明显"。
2. **UI 元素物理尺寸小**：如血条 56×5px、能量点 3×3px、buff 图标 8×8px——小尺寸上的颜色/状态变化感知弱。
3. **验证的是"颜色值对不对"而非"用户看不看得见"**：断言 `assert(style.bg_color == expected_color)` 只验证逻辑，不验证视觉冲击。
4. **用整条变色/小区域变色表示状态**：如 5px 血条整条红→蓝，而非独立元素显隐/长度变化。
5. **测试读的是"存的引用"而非"实际渲染取到的"**：测试读 `_hp_fill_style.bg_color`（脚本缓存的引用），而非 `hp_bar.get_theme_stylebox("fill").bg_color`（引擎实际渲染时取到的）——前者 PASS 不保证 override 真生效。

**误导线索**：会怀疑"override 没生效""stylebox 共享串色""信号没连"——深入检查发现代码逻辑全对，属性值全对，就是"视觉不明显"。根因是验证方法论的盲区，不是代码 bug。

## Essence

**属性测试验证的是逻辑正确性（值对不对），不是视觉效果（用户看不看得见）**。两者之间有盲区：

| 验证维度 | 属性测试能覆盖 | 属性测试不能覆盖 |
|----------|---------------|-----------------|
| 逻辑正确性 | 颜色值对不对、override 是否生效、visible 是否正确 | — |
| 视觉效果 | — | 用户是否能注意到、视觉冲击是否足够、对比度是否明显 |
| 物理尺寸影响 | — | 5px 上的变色 vs 20px 上的变色，感知差异巨大 |

**视觉感知强度取决于物理尺寸和变化方式**：

| 方案 | 尺寸 | 变化方式 | 感知强度 |
|------|------|----------|----------|
| 5px 血条整条变色（红→蓝） | 56×5px | 颜色变化 | 弱（小面积颜色变化） |
| 独立盾条显隐 + 长度变化 | 56×3px | 元素出现/消失 + 长度 | 强（新元素出现 + 长度变化） |
| 独立盾条 + 数字 | 56×3px + 文本 | 元素 + 数字 | 最强（多通道反馈） |

**核心结论**：属性 PASS 只证明"代码做了对的事"，不证明"用户能看到这件事发生"。验证 UI 视觉效果必须考虑：① 元素物理尺寸 ② 变化方式的感知强度 ③ 对比度。小尺寸元素上的颜色变化需改用独立元素显隐/长度变化/数字等感知更强的方案。

**第二层盲区：测试读"存的引用" vs "实际渲染取到的"**：测试读脚本缓存的 `_hp_fill_style.bg_color`，而非引擎渲染时 `hp_bar.get_theme_stylebox("fill")` 实际返回的值。前者 PASS 不保证 override 真生效到引擎渲染层。更彻底的验证应读 `get_theme_stylebox` 实际返回值。

## Approach

### 1. 诊断（"属性 PASS 但用户看不到"）

```
1. 确认 UI 元素物理尺寸 → print(hp_bar.size) 或读 .tscn 的 offset
   → 若 5px 高/3px 宽等小尺寸 → 视觉感知弱是根因
2. 确认变化方式 → 整条变色？显隐？长度变化？数字？
   → 若整条变色/小区域变色 → 感知强度弱
3. 确认测试读的是"存的引用"还是"实际渲染取到的"
   → 读 _style.bg_color（缓存引用）vs hp_bar.get_theme_stylebox("fill").bg_color（实际渲染）
   → 前者 PASS 不保证 override 生效
4. 确认 override 是否真生效 → 读 get_theme_stylebox 实际返回值对比
```

### 2. 更彻底的属性验证：读实际渲染值

```gdscript
# ❌ 只读存的引用，不验证 override 真生效
var style = _hp_fill_style  # 脚本缓存的引用
assert(style.bg_color == expected)  # PASS 但可能 override 没生效

# ✅ 读引擎实际渲染时取到的 stylebox
var actual_style = hp_bar.get_theme_stylebox("fill")
print("实际fill bg_color: ", actual_style.bg_color)
print("我存的 bg_color: ", _hp_fill_style.bg_color)
print("同一引用: ", actual_style == _hp_fill_style)
assert(actual_style.bg_color == expected)  # 验证 override 真生效到渲染层
```

### 3. 视觉方案选择：按感知强度排序

```
感知强度（弱→强）：
1. 小尺寸元素颜色变化（5px 血条变色）        ← 弱，用户注意不到
2. 大尺寸元素颜色变化（全屏闪红）            ← 中
3. 独立元素显隐（盾条出现/消失）             ← 强
4. 独立元素长度变化（盾条随盾量伸缩）         ← 强
5. 独立元素 + 数字文本（盾条 + "盾10"）      ← 最强
6. 多通道组合（盾条 + 数字 + 飘字 + 震屏）   ← 最强
```

小尺寸状态表示优先选 3-6，避免 1。

### 4. 验证清单：属性 PASS 后还需确认

```
□ 元素物理尺寸是否足够大让用户注意到变化？
□ 变化方式的感知强度是否足够（颜色变化 vs 显隐 vs 长度）？
□ 对比度是否明显（红→蓝 vs 红→微红）？
□ 是否有多个视觉通道同时反馈（颜色 + 形状 + 数字）？
□ 实际跑游戏肉眼确认（属性测试无法替代视觉确认）
```

## Faster Next Time

- **属性 PASS 后问"用户看得见吗"**：不要因属性断言 PASS 就宣布"视觉效果验证通过"——属性只证逻辑，不证感知。
- **小尺寸元素避免用颜色变化表示状态**：5px/3px 上的变色感知弱，改用独立元素显隐/长度变化/数字。
- **读 `get_theme_stylebox` 实际返回值而非缓存引用**：验证 override 真生效到渲染层，而非只验证脚本内的值。
- **视觉方案按感知强度选**：独立元素显隐 + 长度变化 + 数字 > 整条变色。Slay the Spire 式独立盾条优于血条整条变色。
- **headless 属性测试 + 实际肉眼确认互补**：属性测试验证逻辑正确性，肉眼确认验证视觉感知——两者不可互相替代。
- **用户反馈"没生效"先查视觉盲区再查代码 bug**：若属性测试 PASS 且 override 真生效，用户仍看不到 → 是视觉方案问题（尺寸/感知强度），不是代码 bug → 换视觉方案而非查代码。
- **与 `2026-10-29-analyze-image-misses-small-ui-pixel-verify` 的区别**：那条讲 analyzeImage 工具漏识别小 UI 像素，本条讲 headless 属性测试验证了正确属性但视觉不明显——两者都是"工具/方法验证了但用户看不到"，但盲区来源不同。

## Applicability Boundaries

**适用**：
- 用 headless 属性测试验证 UI 视觉效果（颜色/显隐/样式），属性 PASS 但用户反馈看不到。
- UI 元素物理尺寸小，通过颜色/小区域变化表示状态。
- 需要判断"属性测试通过"是否等于"视觉效果达成"。

**不适用**：
- 属性测试 FAIL → 是代码 bug，不是视觉盲区。
- UI 元素尺寸大、变化明显（如全屏闪红、大横幅）→ 属性 PASS 基本等于视觉达成。
- 验证非视觉属性（如数据值、信号触发、状态机转换）→ 属性测试充分。

**边界**：
- "视觉不明显"是主观判断，依赖元素尺寸/对比度/变化方式/用户注意力——没有精确阈值。5px 整条变色是经验上的"弱感知"边界，但具体取决于颜色对比度（红→蓝对比强于红→微红）。
- 独立元素显隐/长度变化也有尺寸要求——1px 的盾条显隐同样不明显。独立元素也需足够尺寸（如 3px 高 × 满宽）。
- 多通道反馈（颜色 + 形状 + 数字 + 震屏）感知最强，但过度反馈会造成视觉噪音——需平衡。
- headless 测试无法验证"用户注意到"——这是根本限制，只能靠肉眼确认或用户反馈闭环。

## Evidence or Examples

项目 `card`（Godot 4 卡牌战斗游戏）血条变色视觉盲区（2026-11-03）：

- **需求**：有盾时血条改色表示护盾状态（用户要求"有盾时血条改个颜色"）。
- **初版方案**：血条整条变色——有盾时 fill 色染蓝 `Color(0.45,0.75,1.0)`，盾归零恢复红 `Color(0.85,0.25,0.25)`。per-instance `duplicate()` StyleBox 避免共享串色（见 `2026-11-03-godot-stylebox-shared-resource-per-instance-duplicate`）。
- **headless 属性测试**：实例化 ActorSlot + mock actor，读 `_hp_fill_style.bg_color` 断言有盾蓝、无盾红 → 全 PASS。宣布"验证通过"。
- **用户反馈**：跑游戏后"血条变色没生效，UI效果不明显，游戏时没有感觉到"。
- **调查**：写更彻底的测试读 `hp_bar.get_theme_stylebox("fill").bg_color`（实际渲染值）→ 确认 override 真生效，有盾蓝 `(0.45,0.75,1.0,1.0)`、无盾红 `(0.85,0.25,0.25,1.0)`。打印 `HPBar size: (56.0, 5.0)` → **血条只有 56×5px**。
- **根因**：代码逻辑正确（override 生效、颜色值对），但 **5px 高的血条上整条变色（红→蓝）视觉极不明显**——5px 条上颜色变化感知弱，用户注意不到。这是视觉方案问题，不是代码 bug。
- **修复**：放弃"整条变色"，改用 **血条上方独立蓝色盾条**（Slay the Spire 式）——`ActorSlot.tscn` 加 `BlockBar`（ColorRect，3px 高，蓝色），`_update_hp_display` 按 `盾/血上限` 比例设盾条宽度，有盾显示、无盾隐藏。独立元素的显隐 + 长度变化感知强于 5px 条变色。
- **验证**：headless 测试盾条宽度/可见性全 PASS（盾 10/50 → 11.2px、盾 25/50 → 28.0px、盾归零 → 不可见、盾 80/血 50 → 56px 钳制）。视觉感知由用户肉眼确认。
- **教训**：初版 headless 属性测试 PASS 让我误以为"视觉效果达成"，实际只验证了"颜色值对不对"，没验证"5px 上变色用户看不看得见"。属性 PASS ≠ 用户可见。