# 卡面规范（v1）

> **一句话**：所有卡面素材存**设计像素（dw）**尺寸，游戏里 2 倍最近邻放大。和 `assets/bg/*_px.png`（576×324 → 2x）是同一套。
> **唯一口径**：尺寸在 `assets/cards/presets/layout.json`，稀有度色在 `scripts/ui_style.gd:15-21`，画法参数在 `assets/cards/presets/*.json`。本文只是说明；数字冲突时以 preset 为准。

## 1. 尺寸表（照现状，不重排版）

**1 dw = 2 屏幕 px。素材按左列存，游戏里放大到右列。**

| 件 | dw 尺寸 | 屏幕尺寸 | 文件 |
|---|---|---|---|
| 卡面整框 | 80×105 | 160×210 | `frame_<rarity>.png` |
| 立绘区 | 78×35 | 156×70 | `card_<id>_art.png` |
| 文字区 | 78×62 | 156×124 | （无图，`TextBg` 面板） |
| 稀有度宝石 | 7×7 | 14×14 | （无图，`StyleBoxFlat`） |
| 卡背 | 80×105 | 160×210 | `card_back.png` |

**9-patch 边距**：屏幕 10/18/10/18 → **dw 5/9/5/9**。

> ⚠ **实测结论（2026-11-28）：这个 9-patch 方案在 2 倍显示下用不了，已放弃。**
> `StyleBoxTexture` 的边框区是按**贴图像素 1:1** 画的，不跟着 2 倍放大：80×105 的框塞进 160×210 时，
> 外描边只有 2 屏幕 px（应为 4）、角饰退化成 1×1 而不是 2×2 方块 —— 直接违反本文第 3 节铁律 1。
> 所以 `Frame` 不再用 StyleBoxTexture 画框，改成 **StyleBoxFlat 卡身**（深底 + 稀有度描边），
> 卡框图形一律由 `FrameArt`（整图 TextureRect，80×105 → 160×210，2 倍最近邻）绘制。
> `5/9/5/9` 这组数字仍然有意义：它规定了**角饰必须落在的边距内**（左/右 ≤5 dw、上/下 ≤9 dw），
> 这样将来任何 9-patch 实现（或换成 2x 贴图做 9-patch）都不会把角饰拉变形。

## 2. 格式

- PNG，**≤32 色**（索引色预算；实际生成器每张 3~5 色），带 alpha。
- 导入：过滤 = **nearest**、关 mipmap、关压缩。
  - 运行时靠在节点上设 `texture_filter = 1`（nearest）：`Card.tscn` 的 `Frame` / `FrameArt` / `ArtRect` 都设了。
  - 导入器保持默认（无损、无 mipmap）即可；项目没有全局 `default_texture_filter`，所以不靠全局设置。
- 存储实际用 RGBA 而非索引色 PNG：色数仍受 ≤32 约束，Godot 侧少一步解包，收益为零。

## 3. 铁律

1. **像素块严格 2×2 屏幕 px**：素材按 dw 存，任意整数 dw 坐标放大后都落在偶数屏幕像素上。
2. **禁止抗锯齿**：每张出完自检 `alpha ∈ {0,255}`，出现半透明即判失败（生成器只画整数矩形，不画斜线/椭圆）。
3. **缩放只能是 0.5 的倍数**（0.5 / 1.0 / 1.5 / 2.0）。出现 0.72 / 1.3 / 1.35 这类**一律算错**：
   每像素本来是 2 屏幕 px，非整数倍会把它变成 2.6px / 1.44px 这种半像素，必糊。手牌缩放口径在
   `HandLayoutPresets.CARD_SCALE`（`card_ui.gd` 与 `ui_controller.gd` 都读它，不再各写一份）。
4. **立绘必须按 78×35 裁切**，不许整张方图硬塞。`512×512` 塞进 `156×70` 就是被压扁/缩成小方块，这类图一律算不合规。
5. **导出一律脚本生成**，禁止手改 PNG：手改过的产物没法重建。改参数 → 重跑 `python tools/art/gen_card_placeholder.py`。

> **已知冲突（2026-11-28 已定案）：旋转保留，缩放必须整数倍。**
> - **发软的根因不是旋转，是「线性过滤 + 非整数倍缩放」**。手牌原来 `scale = 0.72`（`card_ui.gd`、`ui_controller.gd` 各写一次）
>   会把 2 倍像素重采样成糊边；已改成 **1.0**，10 张以内靠**扇形重叠**放下（后面的卡被前面的遮住一部分）。
> - **整卡过滤改最近邻**：`Card.tscn` 根节点 `texture_filter = 1`，子节点保持默认（`TEXTURE_FILTER_PARENT_NODE`）即继承最近邻。
>   实测生效（`assets/draft/cards_v3_hand.png` 边缘是硬边阶梯）。
> - **旋转保留**（`HandLayoutPresets.MAX_ROTATION = 9°`）。旋转后像素块不再对齐屏幕网格，边缘变成**阶梯锯齿**——
>   这是像素风该有的样子，不是 bug。静止角度下锯齿是稳定的（不闪），只在进出场/悬停动效时轻微跳动，可接受。
> - **以后要更小只能 0.5（或 1.0）**，禁止 0.7 / 0.75 这种。`HandLayoutPresets.CARD_WIDTH/CARD_HEIGHT` = **130/170 × 缩放**（`scenes/Card.tscn` 的 `custom_minimum_size`），改缩放必须同步改它。
> - 手牌扇形下沉量按 1.0 算：卡高 **170**、手牌区高 **200**（2026-12-07 从 240 收小，给战场留高度；手牌卡屏幕位置不变）、`ARC_DROP 26`、`BOTTOM_MARGIN 8`；再算上绕底边中心旋转造成的约 12.5px 下探，否则最外侧卡的下沿（稀有度色带）会被屏幕裁掉。
>   （旧文写的"卡高 210 / BASE_Y 2 / ARC_DROP 14"是 160×210 卡面时代的数字，2026-12-06 按实际 130×170 更正。）
> - **手牌扇形横向中心（2026-12-06 最终口径：视觉居中）**：这是**视觉问题**，不按"可用位置"算中点——
>   扇形中心 = **屏幕中线（x=576）**。调用方把屏幕中线换算成容器本地坐标传进 `HandLayoutPresets.get_card_position(..., center_local_x)`，
>   容器宽度只用来算间距（step），不再决定中心。9 张时最右卡右缘约 1005、与「结束回合」按钮左缘 1002 只擦到 3px；
>   证据 `.dsh/work/T-20261206-defclash/shots/48_hand_center.png`（4 张卡扇形中心 ≈570，视觉居中）。
>   （旧口径"可用区 [20,1002] 中点 501 / +25px"已作废。）

## 4. 命名

```
assets/cards/card_<id>_art.png     立绘（<id> = data/cards/*.json 的 id 字段）
assets/cards/frame_<rarity>.png    卡框（rarity: basic/common/rare/epic/unique）
assets/cards/card_back.png         卡背
assets/cards/presets/*.json        参数（素材的源码，必须入库）
```

生成器：`python tools/art/gen_card_placeholder.py [--preview] [--list]`
- 无参数 = 重出全部 + 逐张自检（尺寸 / alpha 二值 / ≤32 色），有失败则 exit 1。
- `--preview` 额外出 `assets/draft/cards_v1_sheet.png`（上排 5 个卡框 mock，下排 17 张立绘 2 倍）。

## 5. 现状问题（本轮之前）

- `assets/frames/frame_*.png` 是 **512×672**，显示 160×210 = **3.2 倍非整数** → 必糊（C-10 的同类问题）。
- 卡面立绘是 512×512 整图，塞进 156×70 的框里：既不是 78×35 的裁切，也不是整数倍。
- 稀有度名有 5 档（`basic/common/rare/epic/unique`，`scripts/card_data.gd:11`），旧 `_set_frame_art()` 只匹配 4 档——`common` 落回 `basic` 的框，所以 `common` 卡与 `basic` 卡长得一样。
- 稀有度 → 卡框的映射原本有**两份**实现：`scripts/ui/card_ui.gd`（`_set_frame_art()`）和 `scripts/deck_config_scene.gd`（自己拼 `frame_path`）。
  **2026-11-28 已统一**到 `UIStyle.rarity_frame_path()`（`scripts/ui_style.gd`），两处都只调它，不再各写 match。新增卡框稀有度时只改这一个函数 + `RARITY_COLORS`。
- `deck_config_scene.gd` 的卡预览控件是 108×140 / 70×92，把 80×105 的框按 `STRETCH_SCALE` 拉伸约 1.35×（非整数倍）→ 边框像素粗细不均。只设了 `texture_filter = NEAREST` 止损，要真正锐利得把这些控件的尺寸改成 160×210 或 80×105 的整数倍，属卡片预览重排，**未做**。

## 6. 本轮落到的位置

| 项 | 值 |
|---|---|
| 卡框 | `assets/cards/frame_{basic,common,rare,epic,unique}.png`（80×105，外 2dw 描边 + 内 1dw 亮边 + 四角 3×3 角饰） |
| 立绘占位 | `assets/cards/card_<id>_art.png` × 17（稀有度暗底 + 2~3 块抽象图形 + 右下角卡序数字） |
| 卡背 | `assets/cards/card_back.png` |
| 场景 | `scenes/Card.tscn`：`Frame` 改成 StyleBoxFlat 卡身（9-patch 在 2x 下不可用，见 §1 实测）；`FrameArt` / `ArtRect` 设 `texture_filter = 1`；**根节点 `texture_filter = 1`** 让所有子节点继承最近邻 |
| 代码 | `_set_frame_art()` 只调 `UIStyle.rarity_frame_path()`；手牌缩放 `0.72 → 1.0`（`card_ui.gd` + `ui_controller.gd` 两处）；`HandLayoutPresets.CARD_WIDTH 115 → 160`、`BASE_Y 6→2`、`ARC_DROP 30→14`；`deck_config_scene.gd` 的卡框映射改调 `UIStyle.rarity_frame_path()` |
| 数据 | 17 张卡的 `art` 全部指向 `card_<id>_art.png`（旧的 7 张 512×512 美术不再被引用，文件保留在 `assets/pixel/`，要回退就把 `art` 改回去） |

> **跑之前必须导入**：新生成的 PNG 在**运行游戏时不会自动导入**（只有编辑器 / `--headless --import` 才会）。
> 不导入会报 `No loader found for resource: ... (expected type: Texture2D)` 并让 `Card.tscn` 整个加载失败。
> 出图后固定跑一次：`Godot_v4.7.1-..._console.exe --headless --path . --import`

## 缩放档位（2026-11-29 定稿）

| 方向 | 档位 | 结论 |
|---|---|---|
| 缩小 | 0.5（卡 80×105） | **不行**：12px 字 → 6px，zpix 没有 6px 档，必糊 |
| 原尺寸 | **1.0（卡 140×184）** | 唯一基准尺寸，所有界面统一用它 |
| 放大 | **2.0（卡 280×368）** | 12px × 2 = **24px**，正好是 zpix 清晰档 → 干净 |
| 放大 | 1.5 / 1.25 / 1.75 | **不许用**：12×1.5=18px 没这个档，且每设计像素 1.5 屏幕像素，大小不均、字会花 |

**规则：卡只有 1.0 与 2.0 两个显示尺寸，中间倍率一律禁止。**

### 放大动画只能是"跳变"
连续 `scale` 补间必然经过 1.1/1.3/1.5… 全程都糊，只在终点清晰。所以：
- **悬停放大**：`scale` **同一帧直接 1.0 → 2.0**，只有位置/旋转/明度做 **80ms** 补间（连续量，平滑不出灰边）
- **选中放大**：直接换档，**不做动画**
- 备选方案 B（若嫌突兀）：原卡淡出 + 2.0 卡淡入，80ms，全程只有两个清晰状态
