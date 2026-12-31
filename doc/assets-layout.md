# 素材布局总览（我们在用什么、放在哪、谁在用）

> 更新：2026-12-06（按现状重写：`assets/` 是唯一素材目录；原 `art_assets/` 只剩 AI 生成脚本与缓存）
> 原则：**本地程序生成的素材必须有生成脚本**；**AI 生成的图单独标注**（脚本在，但要联网、结果不可稳定复现）；外部素材只有"仍在用"才留。

## 0. 现状一句话

`assets/` 是唯一素材目录：**530 文件 / ≈27.31 MB**（含 `.import` 与 `presets` / `ui_kit` 参数 json）。
原 `art_assets/` 现在只是一个**脚本目录**：12 个 `.py` + `.gitignore` + `.cache/` + `__pycache__/`（21 文件 / ≈68 KB），**不放任何图片**；其中 `.cache/` 是构建缓存，保留原路径不挪。

| 位置 | 体积 | 内容 |
|---|---|---|
| `assets/` | ≈ 27.31 MB / 530 文件 | 全部图片素材（背景/卡图/UI/地图/动效参数/音效/字体） |
| 原 `art_assets/`（脚本目录） | ≈ 68 KB / 21 文件 | AI 生成 / 帧处理脚本 + 构建缓存，无图片 |
| `tools/art/`、`tools/fx/`、`tools/sfx/` | 源码 | 本地程序化素材生成器（PIL / numpy / Godot SVG，离线可重跑） |
| `doc/` | — | 规格与清单（含本文件） |

## 1. 目录结构（14 个子目录的实际状态）

| 目录 | 文件 / png | 内容与现状 | 来源 |
|---|---|---|---|
| `assets/backgrounds/` | 2 / 1 | 只剩 `map_bg_v3.png`（地图屏背景，`scripts/ui_style.gd:102` 在用） | 本地生成（`tools/art/gen_map_bg_v3.py`，先出到 `assets/draft/` 再拷入） |
| `assets/bg/` | 10 / 3 | `battle_{forest,frost,stone}_px.png` + `presets/*.json` + `README.md` | 本地生成（`tools/art/gen_bg.py`）+ preset 源码 |
| `assets/cards/` | 49 / 23 | 五档卡框 `frame_{basic,common,rare,epic,unique}.png` + `card_back.png` + 17 张 `card_*_art.png` + `presets/{layout,frames,card_art}.json` | 本地生成（`tools/art/gen_card_placeholder.py`，PIL 离线） |
| `assets/draft/` | 381 / 187 | 设计过程截图 / mockup（含 7 个 gif）；其中 5 张 `*_bg_px.png` 是各屏背景，**菜单/结局/奖励等屏现在用这里的图** | 5 张背景本地生成（`tools/art/gen_bg_batch1.py`）；其余为工具截图（不可稳定重生成） |
| `assets/fonts/` | 2 / 0 | `zpix.ttf`（+ `.import`） | 外部字体，`ui/theme.tres` 默认字体（**绝不能删**） |
| `assets/frames/` | 0 / 0 | **空**（原 AI 卡框图已删；卡框现在在 `assets/cards/`） | 原 AI 生成（脚本保留在脚本目录，见 §0） |
| `assets/fx/` | 3 / 0 | 只剩 `presets/*.json` 动效参数（3 个） | 源素材（帧产物已删，可用 `tools/fx/gen_fx.py` 重跑） |
| `assets/map/` | 12 / 6 | `icon_{battle,elite,boss,chest,camp,event}.png` | 本地生成（`tools/art/gen_map_icons.py`） |
| `assets/parts/` | 0 / 0 | **空**（原 AI 装饰拆件已删） | 原 AI 生成（脚本保留在脚本目录，见 §0） |
| `assets/pixel/` | 12 / 0 | 只剩 `ui_kit/*.json` 参数（11 个部件 + `palette.json`）；**立绘已删**，代码用纯色占位 | 参数为本地生成的源；立绘原为 AI 生成（脚本保留在脚本目录，见 §0） |
| `assets/raw/` | 0 / 0 | **空**（原 AI 原图已删） | 原 AI 生成（脚本保留在脚本目录，见 §0） |
| `assets/sfx/` | 7 / 0 | `reel.wav` + `presets/*.json`（5 个音效参数） | `reel.wav` 本地合成（`tools/sfx/gen_sfx.py --reel`）；presets 是源 |
| `assets/svg/` | 20 / 0 | `example/` 3 个 + `ui_kit/` 7 个 SVG（含 `.import`） | 源素材（`tools/art/svg2png.py` 转 png 到 `assets/ui/`） |
| `assets/ui/` | 30 / 15 | `pixel_kit/*.png`（按钮底板/箭头/符文/血条/面板） | 本地生成（`tools/art/pixel_ui.py`；`*_w.png` 由 `tools/art/gen_arrow_tiles.py` 提亮） |

根目录 `assets/License.txt`、`assets/Special Note to the Dev.txt`：原素材包许可 / 说明，保留。

## 2. 来源分类（决定"能不能重生成 / 能不能删"）

### 2.1 生成流程产出（有 `tools/` 脚本，离线可重跑）

| 成品 | 生成脚本 |
|---|---|
| `assets/bg/battle_*_px.png` | `tools/art/gen_bg.py` |
| `assets/cards/*`（5 卡框 + 卡背 + 17 张卡图） | `tools/art/gen_card_placeholder.py` |
| `assets/map/icon_*.png` | `tools/art/gen_map_icons.py` |
| `assets/ui/pixel_kit/*.png`（`*_w.png` 提亮版） | `tools/art/pixel_ui.py` + `tools/art/gen_arrow_tiles.py` |
| `assets/backgrounds/map_bg_v3.png` | `tools/art/gen_map_bg_v3.py` |
| `assets/draft/*_bg_px.png`（5 张屏背景） | `tools/art/gen_bg_batch1.py` |
| `assets/sfx/reel.wav`、`presets` 对应音效 | `tools/sfx/gen_sfx.py` |
| `assets/fx/<name>/frame_NN.png`、`*_sheet.png` | `tools/fx/gen_fx.py`（**产物目前已删，只留 preset**） |
| `assets/ui/` 下的 SVG 栅格化 png | `tools/art/svg2png.py`（走 Godot `Image.load_svg_from_string()`，无第三方依赖） |

### 2.2 已被清空（目录还在，但一张图都没有）

`assets/frames/`、`assets/parts/`、`assets/raw/`、`assets/pixel/`（只剩 `ui_kit/*.json`）。

这四个目录的共同点：原来装的是**原 AI 生成流程**（`generate_art.py` / `generate_frames*.py` / `generate_decorations.py`，脚本仍留在原 `art_assets/` 目录下）和**外部素材包**的图，2026-12-04 前后已清理。它们**不属于"本地生成流程产出"**，不要再当可重生成素材，也不要指望在这些目录里找到卡框或立绘。

### 2.3 外部占位 / 不可重生成

- `assets/fonts/zpix.ttf`：外部字体，`ui/theme.tres` 的默认字体，**删了整个 UI 会掉字**。
- `assets/License.txt`、`assets/Special Note to the Dev.txt`：外部素材包许可 / 说明，保留。
- `assets/draft/` 里除 5 张背景外的 182 张 png / 7 个 gif：设计过程截图，重跑工具也不保证同一张。
- `assets/svg/example/`、`assets/svg/ui_kit/` 里的 SVG、`assets/*/presets/*.json`、`assets/pixel/ui_kit/*.json`：**素材的源码**，不是成品；改参数重跑脚本即可出新图。

### 2.4 2026-12-04 修复记录（图片清理之后的历史动作）

**被清掉的**：`assets/backgrounds/` 4 张背景、`assets/pixel/` 4 张立绘、`assets/frames/` 5 张、`assets/parts/` 5 张、`assets/raw/` 18 张；另有 4 个孤儿 `.import`（源 png 已删）。

**重新生成（本地流程）**

- `assets/cards/`：23 个文件 —— 新五档 `frame_{basic,common,rare,epic,unique}.png`、`card_back.png`、17 张 `card_*_art.png`；旧 `frame_uncommon.png` 已删。
- `assets/backgrounds/map_bg_v3.png`：`tools/art/gen_map_bg_v3.py` 生成到 `assets/draft/map_bg_v3.png` 后拷入。

**引用改到还在的自产像素背景**（`scripts/ui_style.gd` 的 `SCREEN_BG`）

- `menu` / `character_select` / `character_creation` → `assets/draft/menu_bg_px.png`
- `reward` → `assets/draft/reward_bg_px.png`；`game_over` → `assets/draft/gameover_bg_px.png`
- `battle` → `assets/bg/battle_stone_px.png`（该 key 只是兜底，战斗屏走 `scripts/ui/battle_bg.gd`）
- `map` → `assets/backgrounds/map_bg_v3.png`
- 另有 `settings` / `deck` 屏用 `assets/draft/settings_bg_px.png`、`assets/draft/deck_bg_px.png`

**立绘缺失的兜底（不是新美术）**

- `scripts/ui/actor_slot.gd`：玩家/敌人贴图不存在时现场生成纯色块（玩家蓝灰、敌人紫灰）当占位；不报错、不崩。
- `data/enemies/{腐化法师,暗影刺客,石甲卫兵}.json` 的 `art` 字段清空 → 走上面的占位。
- `scripts/ui/card_ui.gd` 本来就有 `if tex` 判空，缺卡图只会隐藏立绘。
- **允许的静态缺失**：`scripts/ui/actor_slot.gd` 里仍出现 `res://assets/pixel/player_fighter.png`，但它只在 `ResourceLoader.exists()` 判断里（缺图是预期，不报错）。

## 3. 运行时纯代码绘制（不需要贴图）

| 东西 | 在哪 |
|---|---|
| 地图像素连线 | `map_screen.gd` `_rebuild_roads()`（4px ColorRect） |
| 手牌扇形/悬停 2.0 跳变 | `scripts/ui/hand_layout_presets.gd` + `card_ui.gd` |
| 面板/按钮/牌匾/日志框 | `scripts/ui/pixel_screen_kit.gd`（StyleBoxFlat） |
| 血条/骰子/数值 | `pixel_bar.gd`、`dice_hex.gd` |
| 角色/敌人立绘缺失占位 | `actor_slot.gd::_use_placeholder()`（纯色 ImageTexture，不落盘） |
| 结算钩子面板（左右两块、图标占位） | `scripts/ui/hook_log_panel.gd`（图标是代码画的像素块，等美术素材） |
| 星云/星空随机背景 | **已删**（原 `ui_style.gd` 的 `NEBULA_* / STARFIELDS / _paths_for_kind`，2026-11-29 移除） |

## 4. 已删除 / 已变更（留记录，别再找回来）

| 日期 | 东西 | 体积 | 原因 | 归档位置 |
|---|---|---|---|---|
| 2026-11-28 | `assets/pixel/card_*.png`（14 张旧卡图） | 212 KB | 数据已指向 `assets/cards/` | — |
| 2026-11-28 | `assets/audio/sfx/*.wav`（15 个） | 437 KB | 0 引用，可由 preset 重生成 | `%TEMP%\card-cleanup-20261128\` |
| 2026-11-28 | `assets/fx/**/*.png`（38 张） | 398 KB | 0 引用，可由 preset 重生成 | 同上 |
| 2026-11-28 | `assets/backgrounds/map_bg_v1.png` | 14 KB | 已被 `map_bg_v3.png` 取代（数据/代码都改指 v3） | — |
| 2026-11-28 | `scenes/{GameOver,Reward}Screen.tscn` | 8 KB | 死场景（GameOver 后已恢复，Reward 仍删） | git |
| 2026-11-29 | `assets/Free - Raven Fantasy Icons/` | 12.4 MB / 13161 文件 | 0 引用，拖慢 import | `%TEMP%\card-assets-archive-20261129\` |
| 2026-11-29 | `assets/IconGodotNode/` | 728 KB / 1306 文件 | 编辑器图标，运行时不用 | 同上 |
| 2026-11-29 | `assets/Large 1024x1024/` | 24.8 MB / 64 文件 | 清掉 `ui_style.gd` 星云常量后 0 引用 | 同上 |
| 2026-11-29 | 空目录 `assets/{ai_generate,audio,fx}` | 0 | 空 | — |
| 2026-12-04 | 原 `art_assets/` 内容并入 `assets/`（561 文件） | — | 素材统一到 `assets/`；**目录本身留着装脚本与缓存** | 原路径 `art_assets/<子目录>/`；本文件 git 历史 |
| 2026-12-04 | AI 占位背景 3 张：`assets/backgrounds/battle_bg.png`、`menu_bg.png`、`gameover_bg.png` | ≈ 722 KB（254.6 + 237.0 + 230.4） | AI 生成（pollinations.ai），不可离线复现；各屏改用自产像素背景 | — |
| 2026-12-04 | 散来源的旧卡框图：`assets/frames/` 5 张（`frame_{basic,epic,rare,uncommon,unique}.png`，512×672 必糊，含旧档 `frame_uncommon`）+ `assets/parts/` 5 张装饰拆件 | ≈ 556 KB（335.6 + 219.8） | 卡框统一到 `assets/cards/` 的新五档（`tools/art/gen_card_placeholder.py`）；这些旧框散装、来源不一，留着只会被误用 | — |
| 2026-12-04 | 用户清理图片：`assets/backgrounds/` 3 张 AI 背景、`assets/pixel/` 4 张立绘、`assets/frames/` 5 张、`assets/parts/` 5 张、`assets/raw/` 18 张 + 4 个孤儿 `.import` | — | 外部/AI 素材清理；能重生成的已重生成 | — |

## 5. 规则（以后新增素材照这个来）

1. **能本地程序生成的就别存二进制**：写 `tools/art/gen_*.py` / `tools/fx/gen_*.py` / `tools/sfx/gen_*.py`，只留脚本 + preset；生成产物放 `assets/`。
2. **AI 生成的图必须显式标注**（本文件 §2），不要混进"本地生成"——它们不能离线复现。
3. **外部素材必须当轮记录用途**：体积/文件数/谁在用，写进本文件。
4. **代码对缺图要容错**：`ResourceLoader.exists()` / 判空后再 `load()`，缺图走占位而不是报错（参考 `actor_slot.gd`）。
5. **调色板唯一**：颜色只从 `assets/pixel/ui_kit/palette.json` 取，代码里只经 `PixelStyle`。
6. **卡尺寸唯一**：`130×170`（`card_ui.gd` / `hand_layout_presets.gd` 同源）。
