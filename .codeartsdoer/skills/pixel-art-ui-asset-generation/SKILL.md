---
name: pixel-art-ui-asset-generation
description: 用 Python+PIL putpixel 描点生成像素美术 UI 资产（卡框、按钮三态、面板边框、血条/能量条），配 9-slice 元数据输出到 art_assets/pixel/。含联网检索降级链（ZhipuWebSearch 401 → bilibili + webfetch）找教程与免费 CC0 资源。
---

# 像素美术 UI 资产生成

用于"生成像素风 UI 元素 / 画像素示例图 / 优化卡框或交互 UI 外观"这类任务。项目是 Godot 卡牌游戏，已有 AI 生图（`art_assets/generate_frames.py`）+ PIL 后处理（`art_assets/process_frames.py`）流程，但 AI 对小尺寸 UI 元素（按钮、边框、图标）生成质量差且不稳定，纯代码描点可精确控制每个像素。

## 何时用 PIL 描点而非 AI 生图

- **UI 元素尺寸小**（< 128px）：AI 生成内容占比极低、质量差 → PIL 描点。
- **需要多状态变体**（normal/hover/pressed）：AI 每次生成风格不一致 → PIL 同一调色板派生。
- **需要像素级精确**（9-slice 边框、角宝石、1px 高光）：AI 无法保证 → PIL `putpixel`。
- **需要可复跑、可调参**：PIL 脚本改调色板即批量重出，AI 生图不可复现。

AI 仍适合大尺寸卡面插画（`art_assets/pixel/card_*.png`），UI 框架/控件用 PIL。

## 核心技巧：putpixel + ImageDraw 分层

```python
from PIL import Image, ImageDraw

def new(w, h, bg=(0,0,0,0)): return Image.new("RGBA", (w, h), bg)
def px(img, x, y, c):
    if 0 <= x < img.width and 0 <= y < img.height:
        img.putpixel((x, y), c)
def rect_fill(img, x0, y0, x1, y1, c):
    ImageDraw.Draw(img).rectangle([x0,y0,x1,y1], fill=c)
def rect_outline(img, x0, y0, x1, y1, c):
    ImageDraw.Draw(img).rectangle([x0,y0,x1,y1], outline=c)
```

- 大面积用 `ImageDraw.rectangle`，单像素高光/宝石/符文用 `putpixel`。
- 调色板定义为字典/具名常量，方便按稀有度派生变体。
- 顶部 1px 高光 + 底部 1px 阴影 = 像素按钮立体感的关键，不要省。

## 9-slice 元数据

每个可缩放 UI 元素（卡框、面板、按钮）导出 PNG 时同时写 `<name>.9.txt`：
```
9-slice: left=L, top=T, right=R, bottom=B
```
L/T/R/B 是边框不可拉伸的像素宽度。Godot 中用 `NinePatchRect` 或 `StyleBoxTexture`（设 `texture_margin_*`）消费。

## 典型元素清单

| 元素 | 尺寸参考 | 9-slice | 要点 |
|---|---|---|---|
| 卡框 | 80×112 | 5/9/5/9 | 外金边1px + 内暗铁 + 上下标题/稀有度金条 + 角宝石(菱形描点) + 艺术区/文本区分层背景 |
| 按钮三态 | 64×24 | 各边2 | normal/hover/pressed 同调色板不同明度；顶高光1px + 底阴影1px；hover 可加白像素箭头光标 |
| 面板边框 | 96×64 | 4/4/4/4 | 双层石边(外暗内亮) + 四角加粗角块 + 角符文点 + 标题凹陷条 |
| 血条/能量条 | 120×14 | — | 渐变填充(上下半不同明度) + 顶高光 + 每6px分段刻度 |

## 输出位置

- 脚本和产物放 `art_assets/pixel/<子目录>/`（如 `ui_concepts/`）。
- 生成脚本命名 `gen_pixel_*.py`，可独立 `python gen_pixel_*.py` 运行。
- 与现有 `art_assets/pixel/card_*.png`（AI 生成卡面）共存，不冲突。

## 联网检索教程与免费资源（降级链）

当需要找像素美术教程或免费 CC0 资源参考时：

1. **首选** `ZhipuWebSearch_web-search`（智谱搜索）。
2. **若返回 401（令牌过期）** → 降级：
   - `bilibili-mcp-js_bilibili-search-summary`（keyword 搜中文视频教程，如"Godot 像素 UI"、"像素美术 UI 设计"）。
   - `webfetch` 直接抓已知资源站：
     - `opengameart.org/art-search-advanced?keys=card+frame&field_art_type_tid%5B%5D=9` — CC0/CC-BY 卡框、TCG 模板。
     - `kenney.nl/assets?q=ui` 和 `kenney.nl/assets/tag:pixel` — CC0 像素 UI 包（边框/按钮/面板 9-slice）。
3. bilibili 返回结构含 `bvid`/`url`/`description`，可直接引用给用户。

**已验证有用的 B 站教程关键词**："Godot 像素 UI 卡牌"、"像素美术 UI 设计 卡框"、"Aseprite UI"。

## 接入 Godot 的方式

生成像素图后，在 Godot 中消费：
- **卡框**：`Card.tscn` 的 Frame Panel → 换 `NinePatchRect` 或 Panel 用 `StyleBoxTexture`（`texture_margin` = 9-slice 值）。
- **按钮**：`theme.tres` 的 `Button/styles/normal|hover|pressed` → `StyleBoxTexture` 指向三张 PNG。
- **面板**：`Panel/PanelContainer/styles/panel` → `StyleBoxTexture`。
- **血条**：`ProgressBar` 用 `StyleBoxTexture` 的 background + fill。

导入后若纹理 `valid=false`，删 `.import` 缓存让 Godot 重新导入（项目已知坑）。

## 接入坑（实测 2026-10-28）

1. **新 PNG 必须先 headless 导入才能获取 UID**：写 tscn/tres 的 `ext_resource` 需要 `uid="uid://..."`。新生成 PNG 后跑 `godot --headless --import`，它会为所有新 PNG 生成 `.import` 文件含 UID，再从 `.import` 读 UID 写进 tscn。不先导入直接引用 path 会导致运行时纹理加载失败。

2. **像素纹理必须设 nearest filter 避免拉伸模糊**：默认 linear filter 把 1-3px 像素高光平滑成糊。在消费纹理的 CanvasItem（Panel/Control）上设 `texture_filter = 1`（TEXTURE_FILTER_NEAREST）。`theme.tres` 无法设 per-widget texture_filter，按钮用 theme 时需在场景根 CanvasItem 设，或让按钮图尺寸匹配显示尺寸减少拉伸。

3. **可拉伸元素图尺寸应匹配显示尺寸**：纹理被放大显示时 linear filter 模糊高光。生成时按实际显示尺寸出图（如按钮显示 260×54 → 生成 256×56），减少拉伸。或接受 nearest filter 锯齿（像素风特征，可接受）。

4. **面板/可拉伸元素中间区域必须单色**：9-slice 中间区域会被拉伸，若中间有装饰图案（如标题凹陷条）拉伸后变形。中间填单色背景，装饰只放在不拉伸的边角/边缘条。

5. **StyleBoxTexture 需设 expand_margin=1.0**：默认 expand_margin=0 时 stylebox 只占纹理原始尺寸，不填满控件。设 `expand_margin_left/top/right/bottom = 1.0` 让它扩展到全区域。同时 `content_margin_*` 控制内容（文本）到边距，`texture_margin_*` = 9-slice 边框值。

## 验证渲染（实测 2026-10-28）

接入后必须截图验证像素纹理渲染正确（无白块/拉伸变形/报错）。两种模式：

### 单控件验证：SceneTree 脚本 + `-s`

写 `extends SceneTree` 脚本，`_init` 里建 Control 根 + 实例化待验控件，用 `process_frame.connect(_on_frame)` 信号 + 帧计数延迟截图（**不要用 `create_timer`——实测在 SceneTree `_init` 中不触发**）。`_shot` 用 `get_root().get_texture().get_image().save_png(绝对路径)` 后 `quit()`。

```gdscript
extends SceneTree
var _frame_count = 0
func _init():
    get_root().size = Vector2i(1152, 648)  # 必须显式设，默认 100x100
    var root = Control.new()
    root.set_anchors_preset(15)
    root.size = Vector2(1152, 648)
    root.theme = load("res://ui/theme.tres")
    get_root().add_child(root)
    # ... 添加待验控件 ...
    process_frame.connect(_on_frame)
func _on_frame():
    _frame_count += 1
    if _frame_count == 30:  # 等30帧让布局/渲染完成
        _shot()
func _shot():
    var img = get_root().get_texture().get_image()  # get_root() 本身就是 viewport
    img.save_png("绝对路径")
    quit()
```

运行命令：`godot -s script.gd --quit-after 200`（**非 headless**，需真实渲染）。

- **`--headless` 模式截图不工作**：headless 用 dummy 渲染驱动，`get_texture().get_image()` 返回空或卡住超时。必须用非 headless + `--quit-after`。
- **`get_root().get_viewport()` 返回 null**：`get_root()` 本身就是 Window（继承 Viewport），直接用 `get_root().get_texture()`。
- **适用**：Card.tscn、Button、ProgressBar 等不依赖 autoload 全局类的控件。
- **坑**：`-s` 模式**不加载 project autoload**，依赖 autoload 全局类（TransitionManager/GameData 等）的脚本会编译失败（"Identifier not found"）。此类场景改用下面的临时 autoload 方式。
- 截图后用 `analyzeImage` 工具验证（见下）。

### 完整流程验证：临时 autoload 注入

走主菜单→地图→战斗真实流程（发现运行时报错）必须用 autoload：

1. 写 `extends Node` 脚本，`_ready` 起 `get_tree().create_timer` 链逐步导航：找按钮 `pressed.emit()`、处理 `ConfirmationDialog`（`c.confirmed.emit()`）、调 `GameManager.start_battle([], true)` 等。
2. 临时加到 `project.godot` 的 `[autoload]` 段（如 `NavCheck="*res://test_scene/nav.gd"`）。
3. 有头运行项目，脚本自动导航→截图→`get_tree().quit()`。
4. **回退**：删 autoload 行 + 删临时脚本/截图，保持 project.godot 清洁。
- 比坐标点击（auto_test.ps1 的 SetCursorPos）可靠：按钮坐标随窗口/布局变化易失效，`pressed.emit()` 直接触发信号。
- **转场中 `get_tree().current_scene` 为 null**：TransitionManager 转场期间 current_scene 被释放，找节点要递归 `get_tree().root` 而非用 current_scene。

### 直接场景测试 + 数据注入（实测 2026-10-28）

某些场景（如 BattleScene）既依赖 autoload 全局类又需要外部数据注入（`receive_data()`），无法用 SceneTree 脚本独立运行，也无需走完整导航流程。此时：

1. **临时改 project.godot 主场景**为目标场景（如 `main_scene = "res://scenes/BattleScene.tscn"`）。
2. **加临时 autoload** 调用目标场景的数据入口（如 `receive_data({"test_mode": true})`），在 `_ready` 中用 `create_timer` 延迟几帧后截图 + `quit()`。
3. 有头运行项目（非 headless），截图后验证。
4. **回退**：恢复 project.godot 原主场景 + 删临时 autoload 行 + 删临时脚本。

适用条件：场景依赖 autoload 且有明确的数据注入入口方法，不需要走导航流程即可直接初始化。

### analyzeImage 工具调用

`analyzeImage` 是**延迟内置工具**：必须先 `tool_describe(id="analyzeImage")` 加载 schema，再 `tool_call(id="analyzeImage", args)`。**不能直接 `analyzeImage(...)` 调用**——会返回 `invalid` 错误，重复误调会触发 doom loop。每次调用前确认已 tool_describe 过（同会话内一次即可）。

## 与现有流程的关系

- `generate_frames.py`：AI 生成大卡框（512×672），提示词三段式（规范+风格+稀有度细节）。
- `process_frames.py`：PIL 后处理镂空卡图区/描述区 + 统一绘制宝石。
- **本技能**：补充小尺寸 UI 控件（按钮/面板/条/小卡框）的纯 PIL 描点生成，不走 AI。
- 三者互补：大插画 AI，大卡框 AI+PIL后处理，小 UI 控件 PIL 描点。
