# UI 主题（`ui/theme.tres`）—— 像素风统一样式

> 更新：2026-11-29（重写：全 `StyleBoxFlat`，不再引用任何旧 9-patch 贴图）
> 配套：`scripts/ui/pixel_style.gd`（常量源）、`scripts/ui/pixel_screen_kit.gd`（运行时工厂）

## 0. 一句话

主题里**只有颜色/线宽/字号/字体**，全部是**字面值**（Godot 的 `.tres` 不能引用 GDScript 常量），
值必须和 `PixelStyle` **逐个对齐**——本文件就是那张对齐表。

## 1. 坑：theme 不能引用 GDScript 常量（必读）

`ui/theme.tres` 是资源文件，Godot 解析它时**没有 GDScript 上下文**，所以：
```gdscript
# ❌ 不行（theme 里写不了这个）
bg_color = PixelStyle.PANEL
```
只能写数值，例如 `Color(0.078431, 0.070588, 0.101961, 1.0)`。
**改 `PixelStyle` 里颜色时，必须手动同步 `theme.tres`**，否则会出现"代码里的按钮是新色、未手搓的控件是旧色"。

> 反过来说：**能在代码里设的样式优先走 `PixelScreenKit`**（它读 `PixelStyle`，永远同步）；
> theme 只负责"我们没手搓的那些控件"（下拉、滚动条、滑条、复选框…）的兜底。

## 2. 颜色对应表（theme 字面值 ←→ PixelStyle 常量）

| 常量 | HEX | theme 里的字面值 |
|---|---|---|
| `PixelStyle.INK` | `#0C0B10` | `Color(0.047059, 0.043137, 0.062745, 1.0)` |
| `PixelStyle.PANEL` | `#14121A` | `Color(0.078431, 0.070588, 0.101961, 1.0)` |
| `PixelStyle.FACE` | `#2C263A` | `Color(0.172549, 0.149020, 0.227451, 1.0)` |
| `PixelStyle.FACE_L` | `#403650` | `Color(0.250980, 0.211765, 0.313725, 1.0)` |
| `PixelStyle.GOLD_D` | `#6E5C36` | `Color(0.431373, 0.360784, 0.211765, 1.0)` |
| `PixelStyle.GOLD` | `#C8A55A` | `Color(0.784314, 0.647059, 0.352941, 1.0)` |
| `PixelStyle.GOLD_L` | `#FFE18C` | `Color(1.0, 0.882353, 0.549020, 1.0)` |
| `PixelStyle.BLOOD` | `#D23C40` | `Color(0.823529, 0.235294, 0.250980, 1.0)` |

线宽 `PixelStyle.BORDER = 2`；圆角 `CORNER = 0`；字号只有 **12 / 24**（`FONT_BODY` / `FONT_TITLE`）。
字体 `res://assets/fonts/zpix.ttf`，`default_font_size = 12`。

## 3. 主题里定义了哪些类型

| 类型 | 用的什么 |
|---|---|
| `Button` | normal `PANEL`底+`GOLD_D`边 / hover 边→`GOLD` / pressed 底→`INK`+边`GOLD_L`+内容下移 1px / disabled 边`GOLD_D`+字`GOLD_D` / focus 边`GOLD_L`；12 号 |
| `Panel` / `PanelContainer` / `PopupPanel` / `AcceptDialog` / `ConfirmationDialog` | `PANEL` 底 + `GOLD_D` 2dw 边，`content_margin 12`（弹窗 4） |
| `LineEdit` | normal `INK`底+`GOLD_D`边 / focus 边`GOLD_L` / readonly `PANEL`底+`FACE`边；字 `GOLD_L`，占位字 `GOLD_D`，光标/选区 `GOLD` |
| `OptionButton` | 同 Button 的四态 + `styles/disabled`；这是之前"最显眼旧样子"的控件，现已像素化 |
| `PopupMenu` | `PANEL` 底 + `GOLD_D` 边，hover 行 `FACE`底+`GOLD`边，`v_separation=0`，12 号 |
| `HScrollBar` / `VScrollBar` | `scroll` 槽 `INK`底+`PANEL`边 / `grabber` `GOLD_D` / highlight `GOLD` / pressed `GOLD_L`；宽 2dw |
| `CheckBox` / `CheckButton` | 复用按钮四态 + 字色 `GOLD`/hover `GOLD_L`/disabled `GOLD_D` |
| `HSlider` | `slider` 槽 `INK`底+`FACE`边 / `grabber_area` 填充 `GOLD_D` |
| `ProgressBar` | 底 `INK`+`GOLD_D` 边 / 填充 `BLOOD` / 字 `GOLD_L` 12 号 |
| `TooltipPanel` / `TooltipLabel` | 提示框 `INK` 底 + `GOLD` 边；字 `GOLD_L` 12 号 |
| `Label` | 字 `GOLD`，12 号（标题自己用 24 号，见下） |

**标题（24 号）**：theme 的 `Label` 默认 12；标题由各屏显式 `add_theme_font_size_override("font_size", PixelStyle.FONT_TITLE)` 或 `PixelScreenKit.make_topbar()` 设置。

## 4. 以后新增控件：先加 theme，再手搓

优先级：
1. **能用 theme 解决的就别手搓** —— 在 `ui/theme.tres` 加该类型的 `styles/*` + `colors/*`，全项目立刻统一。
2. 需要动态参数（如按稀有度换边色）→ 用 `PixelScreenKit.frame(border, fill)`（读 `PixelStyle`，自动同步）。
3. 只有"一屏一例"的特殊外观才手搓，且必须在 `doc/` 留一行说明。

## 5. 旧贴图已移除

`ui/theme.tres` 原先引用 `art_assets/pixel/ui_concepts/` 的 **13 张 9-patch 贴图**（按钮/输入框/面板/进度/滚动条）。
2026-11-29 全部改成 `StyleBoxFlat` 后：
- `grep ui_concepts ui/theme.tres` → **0**
- `art_assets/pixel/ui_concepts/`（55 文件）**已归档删除**，归档在 `%TEMP%\card-assets-archive-20261129\ui_concepts\`
- 记录已并入 `doc/cleanup-list.md` 与 `doc/assets-layout.md`

## 6. 验证基线

改了 theme 必须跑：
1. `scripts/test/run_gate.ps1`（21 条断言）
2. 三张实机图：牌组配置（看三个下拉）、设置（看复选框/滑条）、地图（看顶栏与节点按钮）
3. 检查：**没有控件变透明 / 丢边框 / 字变小**
