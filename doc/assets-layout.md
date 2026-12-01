# 素材布局总览（我们在用什么、放在哪、谁在用）

> 更新：2026-11-29（清理 `assets/` 三大素材包之后）
> 原则：**程序生成的素材必须有生成脚本**；外部素材只有"仍在用"才留。

## 0. 现状一句话

`assets/` 从 **42.5 MB / 14571 文件** 降到 **4.5 MB / 40 文件**（释放 37.96 MB），
`art_assets/` 是主力素材库（全部有生成脚本或明确用途）。

| 位置 | 体积 | 内容 |
|---|---|---|
| `assets/` | ≈ 4.5 MB | 字体 + 像素 UI 素材 + 背景小图（外部但仍在用） |
| `art_assets/` | 主力库 | 像素 UI kit、卡图、背景、生成产物 |
| `tools/art/`、`tools/audio/` | 源码 | 所有程序化素材的生成脚本 |
| `doc/` | — | 规格与清单（含本文件） |

## 1. 程序生成（有生成脚本 + preset，可随时重跑）

| 素材 | 位置 | 生成脚本 | 说明 |
|---|---|---|---|
| 像素 UI kit（调色板 + 9-patch + 图标） | `art_assets/pixel/ui_kit/` | `tools/art/gen_ui_kit*.py` | 8 色 `palette.json` 是全局配色源 |
| 卡牌帧/卡背/稀有度框 | `art_assets/cards/`、`art_assets/pixel/ui_concepts/` | `tools/art/gen_card_*.py` | 卡框 preset 在 `art_assets/cards/presets/frames.json` |
| 地图背景（写实→像素） | `art_assets/backgrounds/` | `tools/art/gen_map_bg_v1.py`、`gen_map_bg_v3.py` | `battle_bg/menu_bg/gameover_bg/map_bg_v3` 在用 |
| 各屏像素背景（5 张） | `art_assets/draft/*_bg_px.png` | `tools/art/gen_bg_batch1.py` | menu / deck / reward / gameover / settings |
| 类型图标（战斗/精英/Boss/宝箱/营地/事件） | `art_assets/map/icon_*.png` | `tools/art/gen_map_icons.py` | 地图节点右侧 16×16 |
| 动效帧序列 | `art_assets/fx/presets/*.json`（**源码**） | `tools/art/gen_fx*.py` | 产物 `assets/fx/**` 已删，需要时重跑 |
| 音效 | `art_assets/sfx/presets/*.json`（**源码**） | `tools/audio/gen_sfx*.py` | 产物 `assets/audio/sfx/*.wav` 已删，需要时重跑 |

## 2. 手工 / 外部素材，但**仍在用**

| 素材 | 位置 | 谁在用 |
|---|---|---|
| 字体（zpix 等 2 个） | `assets/fonts/` | `ui/theme.tres` 全局默认字体 |
| 像素 UI 散件 / 调色板 | `assets/ui/` | `art_assets/pixel/ui_kit/palette.json`、`tools/art/*` 引用（**不在 git**） |
| 背景小图 | `assets/bg/` | `art_assets/bg/README.md`、卡框 preset（**不在 git**） |
| 卡面美术 | `art_assets/cards/card_*_art.png` | `data/cards/*.json` 的 `art` 字段 → `card_ui.gd:120` |
| 写实占位背景 | `art_assets/backgrounds/{menu,battle,gameover}_bg.png` | `scripts/ui_style.gd` 的 `SCREEN_BG` |

## 3. 运行时纯代码绘制（不需要贴图）

| 东西 | 在哪 |
|---|---|
| 地图像素连线 | `map_screen.gd` `_rebuild_roads()`（4px ColorRect） |
| 手牌扇形/悬停 2.0 跳变 | `scripts/ui/hand_layout_presets.gd` + `card_ui.gd` |
| 面板/按钮/牌匾/日志框 | `scripts/ui/pixel_screen_kit.gd`（StyleBoxFlat） |
| 血条/骰子/数值 | `pixel_bar.gd`、`dice_hex.gd` |
| 星云/星空随机背景 | **已删**（原 `ui_style.gd` 的 `NEBULA_* / STARFIELDS / _paths_for_kind`，2026-11-29 移除） |

## 4. 已删除（留记录，别再找回来）

| 删除日期 | 东西 | 体积 | 原因 | 归档位置 |
|---|---|---|---|---|
| 2026-11-28 | `art_assets/pixel/card_*.png`（14 张旧卡图） | 212 KB | 数据已指向 `art_assets/cards/` | — |
| 2026-11-28 | `assets/audio/sfx/*.wav`（15 个） | 437 KB | 0 引用，可由 preset 重生成 | `%TEMP%\card-cleanup-20261128\` |
| 2026-11-28 | `assets/fx/**/*.png`（38 张） | 398 KB | 0 引用，可由 preset 重生成 | 同上 |
| 2026-11-28 | `scenes/{GameOver,Reward}Screen.tscn` | 8 KB | 死场景（GameOver 后已恢复，Reward 仍删） | git |
| 2026-11-29 | `assets/Free - Raven Fantasy Icons/` | 12.4 MB / 13161 文件 | 0 引用，拖慢 import | `%TEMP%\card-assets-archive-20261129\` |
| 2026-11-29 | `assets/IconGodotNode/` | 728 KB / 1306 文件 | 编辑器图标，运行时不用 | 同上 |
| 2026-11-29 | `assets/Large 1024x1024/` | 24.8 MB / 64 文件 | 清掉 `ui_style.gd` 星云常量后 0 引用 | 同上 |
| 2026-11-29 | 空目录 `assets/{ai_generate,audio,fx}` | 0 | 空 | — |

## 5. 规则（以后新增素材照这个来）

1. **能程序生成的就别存二进制**：写 `tools/art/gen_*.py` 或 `tools/audio/gen_*.py`，只留脚本 + preset。
2. **外部素材必须当轮记录用途**：在 `doc/assets-inventory.md` 加一行（体积/文件数/谁在用）。
3. **调色板唯一**：颜色只从 `art_assets/pixel/ui_kit/palette.json` 取，代码里只经 `PixelStyle`。
4. **卡尺寸唯一**：`130×170`（`card_ui.gd` / `hand_layout_presets.gd` 同源）。
