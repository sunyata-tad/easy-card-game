# Headless 属性测试的视觉盲区

## 陷阱一：属性 PASS ≠ 视觉效果明显

Headless 运行时属性测试（实例化 UI 组件 + mock，断言属性值）能验证**逻辑正确性**，但无法暴露**视觉显著性**问题。像素尺寸约束下的视觉方案可能逻辑对但效果不明显。

### 实例：血条整条变色

5px 高的 ProgressBar 上做"有盾时整条变色（红→蓝）"。Headless 测试断言 `fill_style.bg_color == 蓝色` 全 PASS。但用户实际游戏看不到变化——5px 高的条上颜色变化肉眼极不明显。

### 修复方向

视觉方案选择须考虑实际像素尺寸：
- 5px 高的条上整条变色 → 改用**独立叠加条**（血条上方加一个 3px 高蓝色盾条，宽度按盾量比例），视觉冲击远大于整条变色
- 小尺寸 UI 元素的颜色/透明度变化天然不明显，优先用**尺寸变化**（宽度/高度/显隐）或**独立叠加元素**而非同元素变色

### 验证建议

Headless 属性测试验证逻辑后，视觉效果须用**截图分析**（cli-screenshot-verification）或**实际运行游戏**确认。不要因属性全 PASS 就宣布"效果已实现"。

## 陷阱二：验证 override 读实际渲染资源而非自己存的引用

修改 UI override（如 `add_theme_stylebox_override`）后，验证时须读**控件实际渲染时取用的资源**，而非自己存的引用变量。

### 实例

```gdscript
# setup 里 duplicate 并 override
_hp_fill_style = base_style.duplicate()
hp_bar.add_theme_stylebox_override("fill", _hp_fill_style)
# _update_hp_display 里改 _hp_fill_style.bg_color
```

第一次测试断言 `slot._hp_fill_style.bg_color == 蓝色` → PASS。但这只验证了**我存的引用**变了，没验证 **hp_bar 实际渲染时取到的 stylebox** 变了。用户反馈"无变化"。

第二次测试改读实际渲染资源：
```gdscript
var actual = slot.hp_bar.get_theme_stylebox("fill")
print(actual.bg_color)  # 读控件实际取用的，而非 slot._hp_fill_style
```
确认 override 生效（actual.bg_color == 蓝色），排除"override 没生效"假设，定位真因为陷阱一的视觉不明显。

### 规则

验证 UI override / theme 修改时：
- 读 `control.get_theme_stylebox("fill").bg_color`（控件实际取用的），**不读**自己存的 `_my_style.bg_color`
- 读 `control.modulate` / `control.visible` 等控件实际属性，**不读**自己缓存的副本
- 自己存的引用可能与控件实际取用的不一致（override 失效、引用被替换、缓存过期），只有读控件实际取用的才能确认用户会看到什么

## 相关

- `headless-runtime-layout-verification.md` — headless 运行时布局验证（检查节点属性而非截图）
- `cli-screenshot-verification.md` — 截图验证 UI 布局（补充 headless 属性测试的视觉盲区）
