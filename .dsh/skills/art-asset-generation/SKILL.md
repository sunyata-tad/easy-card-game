---
name: art-asset-generation
description: 给卡牌项目做程序化素材：SVG 矢量素材（图标/按钮/边框，任意分辨率）和参数化帧序列（光效/冲击波/扫光/动效贴图）。改参数重跑即出图，帧间严格一致。不做插画，不做像素描点。
---

# art-asset-generation — 程序化素材

> 最后核对：2026-12-31（素材已并入 `assets/`，`tools/` 已随 D-014 入 git）

## 一句话

不产出成品图，产出**源码**：SVG 文本，或 fx 的 preset 参数。成品由脚本渲染出来，改一个数字重跑，全程可 diff、可回退、可批量派生。

AI 直出 png 的问题不是画得丑，是**不可控**：多轮修改会丢细节，找回之前那一版几乎不可能。SVG 和参数没有这个问题。

## 两条链路，别用混

| 链路 | 产出 | 适合 | 不适合 |
|---|---|---|---|
| **SVG → PNG** | `assets/svg/*.svg` → png | 图标、按钮、边框、卡框、任意分辨率的高清 UI | 像素风（矢量不落像素网格，缩放必糊/必锯齿）、厚涂、纹理 |
| **fx 帧序列** | `assets/fx/presets/*.json` → 逐帧 PNG + 精灵条 | 光效、冲击波、扫光、粒子贴图、任何要求帧间严格一致的动效 | 需要手绘笔触的动画、角色逐帧动画 |

**不做**：插画（用户自己画）、像素风 UI 描点（已有 `assets/pixel/ui_kit/*.json` → `tools/art/pixel_ui.py` → `assets/ui/pixel_kit/*.png` 那套像素流程，别重复造）。

**先想一下要不要烤帧**：扫光、描边发光、渐变呼吸这类，Godot 里一个 shader + 一张贴图就够，烤成 10 帧序列反而更重、更不灵活。只有在 shader 表达不了（复杂形状变化、逐帧非参数化变化）时才出帧序列。

## 落点

```
assets/svg/                SVG 源文件（可 edit，可 diff）· 进 git
assets/fx/presets/         一个动效一个 json · 进 git（这是帧序列的源码）
assets/.cache/             栅格化用的临时 Godot 工程 + appdata（脚本运行时创建，别提交）
tools/art/svg2png.py       SVG 栅格化（走 Godot，零第三方依赖）· 进 git
tools/fx/gen_fx.py         帧序列生成器（numpy + Pillow）· 进 git
assets/ui/                 SVG 的成品 png
assets/fx/<name>/          帧序列 frame_NN.png
assets/fx/<name>_sheet.png 横排精灵条（Godot SpriteFrames 用）
```

工具已随 D-014（2026-12-31）入 git（早期曾刻意不入库），脚本仍通用、可以整目录拷到别的项目。**SVG 和 preset 是素材的源码，必须入库**——工具丢了能重写，源丢了素材就没了。

脚本按自身位置推算项目根（`tools/<类>/xxx.py` → 上两级），不依赖 cwd；fx 的 preset 默认在 `assets/fx/presets`，用 `--presets` 可指到别处。

## 常用命令

```powershell
# SVG -> PNG，3 倍分辨率
python tools/art/svg2png.py --in assets/svg --out assets/ui --scale 3

# 单个文件、指定倍率
python tools/art/svg2png.py --in assets/svg/example/potion.svg --out assets/ui --scale 2

# 只看看会处理哪些文件
python tools/art/svg2png.py --in assets/svg --out assets/ui --dry-run

# 全部动效
python tools/fx/gen_fx.py

# 单个动效 + 出网格预览图（给人看）
python tools/fx/gen_fx.py --only ring_burst --preview 4

# 看有哪些 preset 和每种 fx 干什么
python tools/fx/gen_fx.py --list
```

## fx preset 格式

```json
{
  "name": "ring_burst",
  "fx": "ring",
  "params": { "frames": 12, "size": 128, "r0": 0.12, "r1": 0.95,
              "width": 0.16, "soft": 0.055, "gain": 1.0 }
}
```

- `name` 必须等于文件名。
- `fx` 选生成器：`ring` 扩散环、`glow` 呼吸光晕、`shine` 斜向扫光。
- `params` 受白名单约束，写错字段会报错并列出可用项。**参数名别凭记忆写**——白名单在 `gen_fx.py` 的 `ALLOWED`，每个生成器函数的 docstring 有算法说明，代码是事实源。
- 新增动效类型 = 加一个 `fx_xxx(i, n, params)` 函数 + `FX` + `ALLOWED` 三处，别改现有的。

## SVG 写法约束

写 SVG 时按这个来，能省掉大部分渲染事故：

- `viewBox` 定死设计尺寸（如 `0 0 128 128`），`width`/`height` 与之一致。
- 描边统一（同图标族用同一个 `stroke-width`），圆角用 `stroke-linejoin="round"`。
- 渐变最多一层；不要叠多层半透明（渲染器差异会放大）。
- **不要用 `filter`（模糊/发光）和 `mask`**：ThorVG 支持不完整，渲染出来可能直接丢效果。要发光就在 Godot 里加 shader 或 `CanvasItemMaterial`。
- 文字要转成路径，不要留 `<text>`（字体依赖会炸）。
- path 数量控制在几十条内；AI 生成的 SVG 常见毛病是几百条重叠路径，文件大、编辑器卡、还看不出区别。合并同色路径。

## 接进 Godot

- **SVG 成品**：png 丢 `assets/ui/`，Godot 自动导入。9-slice 元素用 `NinePatchRect` / `StyleBoxTexture`。
- **fx 帧序列**：`<name>_sheet.png` + `SpriteFrames`（`hframes = 帧数`），挂 `AnimatedSprite2D`；或直接 `AnimatedTexture`。
- 光效类贴图挂到 `Sprite2D` 上用 `modulate` 调色/调透明度，别为每种颜色烤一份。
- 一次性特效（冲击波）：`AnimatedSprite2D` + `one_shot`，播完 `queue_free`。
- 循环特效（光晕呼吸）：最后一帧要和第一帧接得上，`glow` 用正弦呼吸就是为了首尾连续。

## 验证（做完要跑）

1. SVG：`svg2png.py` 全部 `OK`；打开 png 看**有没有丢效果**（渐变、描边、透明度是重灾区）。
2. fx：帧数对、`size` 对、`_sheet.png` 横向拼得上（相邻帧之间不该有缝或错位）。
3. 用 `--preview 4` 出网格图，自己先看一眼整条动效顺不顺，再给人看。
4. 把预览图发给用户确认，不要只报“生成完了”。

**好看不好看是用户的判断。** 你的判断只有：帧数对、尺寸对、透明度范围合理、帧间连续无跳变。

## 实测坑

- **Godot 需要写 `user://`**：受限环境（沙箱/无权限）下直接失败。`svg2png.py` 已把 `APPDATA`/`LOCALAPPDATA` 指到 `assets/.cache/appdata`，别删这段。
- **输出路径必须绝对**：给 Godot 传相对路径，它按 `res://` 解析，结果 `save_png` 失败（`SAVE_FAIL`）。脚本已 `abspath`。
- **`_smoothstep` 这类边沿函数**：反向渐变（edge1 < edge0）时别对分母取 `max(den, 1e-6)`，符号会翻，整张图变全透明。这个坑已经踩过一次。
- **矩形素材别用径向遮罩**：卡面/按钮是方的，径向淡出会把四角啃掉一块，用方形边距淡出。
- **PowerShell 控制台中文乱码**：以生成的文件为准，别从滚动输出里复制路径。
- **preset 带 BOM**：脚本用 `utf-8-sig` 读，别改回去。
- **pip 装不了包**（本机 pypi 不通）：只用 numpy + Pillow + 标准库，不要 `import cairosvg`。
- **`.cache/` 别提交**：里面有 Godot 临时工程和 appdata 日志。

## 硬规则

- 不覆盖用户手画的插画和已有素材；新增就新增。
- 不改 `assets/pixel/ui_kit/` 的 preset 与 `assets/ui/pixel_kit/` 的成品（要改走 `tools/art/pixel_ui.py`）。
- 不 commit / 不 push，除非用户明确说。
- 成品必须能由 SVG 或 preset 重建；手改过的 png 不接受。
- 只做素材，不做动效编排（Tween / AnimationPlayer 写在场景里，不在这里生成）。

## 相关

- `tools/fx/gen_fx.py` —— 事实源：帧生成器 + 参数白名单
- `tools/art/svg2png.py` —— SVG 栅格化（Godot headless 封装）
- `assets/svg/example/` —— 三个示例 SVG（cardback / coin / potion），可直接对着改
- `.dsh/skills/sfx-generation/SKILL.md` —— 音频那条链路，思路同源但工具无关
