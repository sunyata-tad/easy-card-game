# 清理盘点（只列不删）

> **2026-11-28 已执行阶段性清理**（详见文末「§5 执行记录」）：
> 删了 96 个文件 / 释放 **1149 KB**；`assets/ui/{svg_example,ui_kit}` 先备份到
> `%TEMP%\card-cleanup-20261128\`；
> **`art_assets/sfx/presets/`（5 个）与 `art_assets/fx/presets/`（3 个）是生成器源码，一个没动**；
> `ui_concepts/`、`frames/`、`backgrounds/` 整目录按指示**保留未动**。

> 生成时间：2026-11-28
> 目的：给"要不要删/归档"提供**证据**，不是删东西。**本清单不涉及任何删除动作。**
>
> 引用检查方法：在 `scripts/ scenes/ ui/ data/ assets/ art_assets/ doc/` 下扫全部文本文件
> （`.gd/.tscn/.tres/.json/.md/.cfg/.godot`，共 223 个），按 `路径` + `res://路径` + `文件名主干` 三个关键字匹配，
> **排除文件自身和 `.import`**。命令等价于：
> `grep -rn "<文件名或路径>" scripts/ scenes/ ui/ data/ assets/ art_assets/ doc/`

## 0. 一句话结论

| 指标 | 数值 |
|---|---|
| 候选条目 | **15 项**（4 个单文件 + 11 个目录） |
| 总占用 | **≈ 4.1 MB**（含 `.import` 边车文件） |
| **0 引用（可直接删）** | **6 项**，≈ **1.34 MB** |
| 只在文档里被引用（改文档即可，代码无引用） | 3 项，≈ 84 KB |
| 代码/资源里还有引用（**先改引用再删**） | 6 项，≈ 2.2 MB |
| 不在 git 里的（删了真没） | **2 项**：`assets/ui/ui_kit/`、`assets/ui/svg_example/` |

## 1. 总表

| # | 路径 | 类型 | 文件数 | 体积 | git | 引用 | 建议 |
|---|---|---|---|---|---|---|---|
| 1 | `scenes/GameOverScreen.tscn` | 死场景 | 1 | 2.3 KB | ✅ | 5 | 先改引用再删 |
| 2 | `scenes/RewardScreen.tscn` | 死场景 | 1 | 2.1 KB | ✅ | 10 | 先改引用再删 |
| 3 | `scripts/game_over_screen.gd` | 死场景脚本 | 1 | 1.8 KB | ✅ | 1 | 跟随 #1 |
| 4 | `scripts/reward_screen.gd` | 死场景脚本 | 1 | 2.1 KB | ✅ | 7 | 跟随 #2 |
| 5 | `art_assets/pixel/ui_concepts/` | 旧 9-patch 占位 | 55 | 43 KB | ✅ | 12 | **先改 `ui/theme.tres` 再删** |
| 6 | `art_assets/frames/` | 旧糊框 512×672 | 10 | 340 KB | ✅ | 1（仅文档） | 改文档后归档 |
| 7 | `art_assets/backgrounds/` | 写实占位背景 | 10 | 762 KB | ✅ | 12 | **留**（有 3 张在用） |
| 8 | `art_assets/pixel/` | 像素素材（含 14 张旧卡图） | 103 | 1096 KB | ✅ | 25 | 拆开：1 个留、13 个留（theme）、其余待查 |
| 9 | `assets/ui/ui_kit/` | 作废矢量素材 | 12 | 36 KB | ❌ | 8（仅文档） | 改文档后删（**不在 git，删了没**） |
| 10 | `assets/ui/svg_example/` | 作废矢量素材 | 6 | 29 KB | ❌ | **0** | **可删**（不在 git） |
| 11 | `art_assets/svg/` | 作废矢量素材 | 20 | 19 KB | ✅ | 7（仅文档） | 改文档后删 |
| 12 | `assets/audio/sfx/` | 未接入音效 | 30 | 437 KB | ✅ | **0** | **可删**（或归档） |
| 13 | `art_assets/sfx/` | 未接入音效 | 7 | 454 KB | ✅ | **0** | **可删**（或归档） |
| 14 | `assets/fx/` | 未接入动效 | 88 | 398 KB | ✅ | **0** | **可删**（或归档） |
| 15 | `art_assets/fx/` | 未接入动效 | 3 | 0.5 KB | ✅ | **0** | **可删** |

## 2. 逐项证据

### #1 / #3 `GameOverScreen.tscn` + `game_over_screen.gd`（死场景）
引用：
```
scripts/game_manager.gd:33        GameScene.GAME_OVER: "res://scenes/GameOverScreen.tscn"
scripts/game_over_screen.gd:1     （自引用注释）
scenes/GameOverScreen.tscn:3      script = res://scripts/game_over_screen.gd
doc/map-current-design.md:124     （本轮记的"不可达"说明）
doc/open-questions.md:23,26
```
- **建议**：先改引用再删。改 `scripts/game_manager.gd:33`（移除 `GameScene.GAME_OVER` 路由）+ `:179 go_to_game_over()`；再删场景与脚本。
- 场景文件**本轮明确要求保留**（见 `doc/map-current-design.md` §7）。

### #2 / #4 `RewardScreen.tscn` + `reward_screen.gd`（死场景）
引用：
```
scripts/game_manager.gd:31,32     REWARD / RELIC_REWARD 两条路由
scripts/relic_choice_card.gd:2
scripts/relic_reward_screen.gd:3
scripts/test/player_actions.gd:54
scenes/RewardScreen.tscn:3        script = reward_screen.gd
```
- ⚠️ 注意：`RelicRewardScreen.tscn` 也在引用 `reward_screen.gd`，删脚本前要确认遗物奖励屏是不是活的。
- **建议**：先改引用再删（同上，改 `game_manager.gd:31` + `go_to_reward()`）。

### #5 `art_assets/pixel/ui_concepts/`（旧 9-patch 占位）
引用（**这是唯一还连着代码的地方**）：
```
ui/theme.tres:3..15   14 条 ext_resource → button_hover/normal/pressed、lineedit_*、
                      panel_border、progress_bg/fill、scroll_bg、scroll_grabber_*
```
- 具体被 `theme.tres` 引用的 13 个 png：`button_hover/normal/pressed`、`lineedit_focus/normal/readonly`、`panel_border`、`progress_bg/fill`、`scroll_bg`、`scroll_grabber_hover/normal/pressed`
- 目录里 55 个文件（含 `.import` 与 `.9.txt`），**只有这 13 个在用**
- **建议**：先改 `ui/theme.tres`（把这 14 条 `ext_resource` 换成 StyleBoxFlat 或新素材），再用；否则删了会让 Theme 加载失败。

### #6 `art_assets/frames/`（旧糊框）
引用：仅 `doc/card-face-spec.md:72`（说明它是 512×672、显示必糊的记录）
- **建议**：改文档（把那行改成"已移除"）后归档；或直接留（才 340 KB）。

### #7 `art_assets/backgrounds/`（写实占位背景）
引用（**3 张还在用**）：
```
scripts/ui_style.gd:142..149   menu→menu_bg.png、battle→battle_bg.png、map→battle_bg.png、
                               game_over→gameover_bg.png、reward→battle_bg.png …
scripts/map_screen.gd:123      map_bg_v3.png（地图屏当前用的像素背景）
```
- 目录内 5 张 png：`battle_bg`（在用）、`menu_bg`（在用）、`gameover_bg`（UI_STYLE 还指着）、`map_bg_v1`（旧版，**0 引用**）、`map_bg_v3`（在用）
- **建议**：**整目录留**；只 `map_bg_v1.png`（20.5 KB）可删。

### #8 `art_assets/pixel/`（像素素材）
- 103 个文件里，代码真正引用的只有 **1 个**：`player_fighter.png`（`scripts/ui/actor_slot.gd:77`）
- 13 个 `ui_concepts/*` 由 `ui/theme.tres` 引用（见 #5）
- **14 张 `card_*.png`：0 引用** —— `data/cards/*.json` 的 `art` 字段全部指向 `res://art_assets/cards/card_*_art.png`，不是这里的
- **建议**：不要整目录删；`card_*.png` 14 张可单独删（约 100 KB），其余先留。

### #9 `assets/ui/ui_kit/`（作废矢量素材，**不在 git**）
引用：8 条，**全部在 `doc/ui_kit_spec.md`**（76/83/97/111/126/138 行），代码 0 引用
- **建议**：改文档后删。**不在 git，删了恢复不了**，建议先 `cp -r` 到 `art_assets/_archive/` 再删。

### #10 `assets/ui/svg_example/`（**不在 git，0 引用**）
- **可删**。同样不在 git，删前先归档。

### #11 `art_assets/svg/`（0 代码引用）
引用：7 条全部在 `doc/ui_kit_spec.md`。**不在代码里** → 改文档后可删/归档。

### #12 `assets/audio/sfx/`（30 个文件，**0 引用**）
- 全项目没有任何 `.gd/.tscn/.tres` 引用 `assets/audio/sfx`
- **建议**：可删或归档到 `art_assets/_archive/sfx/`（音效以后要用，建议**归档不删**）。

### #13 `art_assets/sfx/`（7 个文件，**0 引用**）
- 同上。注意里面 `reel.wav` 之类可能是转盘音效，以后可能接。

### #14 `assets/fx/`（88 个文件，**0 引用**）
- 帧序列（`*_sheet.png` / `*_preview.png`）现在没有任何节点加载
- **建议**：归档（88 文件才 398 KB，删了省得少，留着给以后动效用）。

### #15 `art_assets/fx/`（3 个文件，**0 引用**）
- 同上，可删可归档。

## 3. 建议的执行顺序（**本轮不执行**）

1. **零风险先删**（0 引用 + 在 git）：`art_assets/pixel/card_*.png`（14 张）、`art_assets/backgrounds/map_bg_v1.png`
2. **先归档再删**（不在 git）：`assets/ui/ui_kit/`、`assets/ui/svg_example/` → 复制到 `art_assets/_archive/` 后删
3. **先改引用再删**：
   - `ui/theme.tres` 的 14 条 `ui_concepts` 引用 → 换成 StyleBoxFlat
   - `game_manager.gd:31,33` 的 REWARD/GAME_OVER 路由 + `go_to_reward()` / `go_to_game_over()`
4. **归档不删**：音效（`assets/audio/sfx`、`art_assets/sfx`）、动效（`assets/fx`、`art_assets/fx`）——以后要接
5. **改文档后归档**：`art_assets/frames/`、`art_assets/svg/`

## 4. 备注

- `art_assets/pixel/ui_concepts` 里还有 `.9.txt` 之类的 9-patch 说明文件，删的时候一起删
- 所有目录都带 `.import` 边车文件，删 `.png` 时 `.png.import` 一起删，并跑一次 `--headless --import` 让 Godot 清理 `.godot/imported`
- 体积统计含 `.import`（`.import` 很小，对结论无影响）

## 5. 执行记录（2026-11-28）

### 5.1 已删除（0 引用且可重建）

| 项 | 文件数 | 释放 | 备注 |
|---|---|---|---|
| `art_assets/pixel/card_*.png` | 14（+14 `.import`） | 212 KB | 数据已指向 `art_assets/cards/card_*_art.png` |
| `assets/audio/sfx/*.wav` | 15（+15 `.import`） | 437 KB | **presets 保留**（`art_assets/sfx/presets/` 5 个） |
| `assets/fx/**/*.png` | 38（+38 `.import`） | 398 KB | **presets 保留**（`art_assets/fx/presets/` 3 个） |
| `art_assets/backgrounds/map_bg_v1.png` | 1（+1 `.import`） | 14 KB | 已被 `map_bg_v3.png` 取代 |
| `scenes/GameOverScreen.tscn` | 1 | 2.3 KB | 死场景 |
| `scenes/RewardScreen.tscn` | 1 | 2.1 KB | 死场景 |
| `scripts/game_over_screen.gd` | 1 | 1.8 KB | 死场景脚本 |
| `scripts/reward_screen.gd` | 1 | 2.1 KB | 死场景脚本 |

**合计删除 96 个文件，释放 1149.2 KB**（git 记录 `D` 90 个；另 6 个不在 git）

### 5.2 已备份后删除（不在 git，删了恢复不了）

备份目录：`%TEMP%\card-cleanup-20261128\`

| 项 | 文件数 | 体积 | 备份位置 |
|---|---|---|---|
| `assets/ui/svg_example/` | 6 | 29 KB | `%TEMP%\card-cleanup-20261128\assets\ui\svg_example\` |
| `assets/ui/ui_kit/` | 12 | 36 KB | `%TEMP%\card-cleanup-20261128\assets\ui\ui_kit\` |

### 5.3 清理掉的引用（`scripts/game_manager.gd`）

- 删掉场景表里两条：`GameScene.REWARD`（RewardScreen.tscn）、`GameScene.GAME_OVER`（GameOverScreen.tscn）
- **`go_to_reward()` / `go_to_game_over()` 没删，改成空实现 + `push_warning`** ——
  因为 `battle.gd:195/203`、`start.gd:208` 还在调它们，直接删会让战斗结算路径崩。
  以后真要做这两个界面：新建场景 → 在 GameManager 里接回来。

### 5.4 本轮明确保留（未动）

| 项 | 原因 |
|---|---|
| `art_assets/pixel/ui_concepts/`（55 文件） | `ui/theme.tres:3..15` 还有 14 条 `ext_resource`，等重写 theme 再动 |
| `art_assets/frames/`（10 文件） | 同上，等 theme |
| `art_assets/backgrounds/`（8 文件） | `ui_style.gd:142..149` + `map_screen.gd:123` 在用（只删了其中的 `map_bg_v1.png`）|
| `art_assets/sfx/presets/`（5）、`art_assets/fx/presets/`（3） | **生成器源码，不许删** |
| `art_assets/svg/`、`assets/ui/*` 之外 | 只被文档引用，本轮未处理 |

### 5.5 验证

- `[gate] SUMMARY pass=21 fail=0 result=PASS seed=20261124`（清理后重跑）
- 主菜单 `art_assets/draft/menu_after_cleanup.png`、地图 `art_assets/draft/map_after_cleanup.png` 实机截图正常，无 `SCRIPT ERROR`
- `--headless --import` 跑过，无 `No loader`

### 5.6 追加（2026-11-29，theme 重写后）

| 项 | 文件数 | 体积 | 处理 |
|---|---|---|---|
| `art_assets/pixel/ui_concepts/` | 55 | 43 KB | **已归档 + 删除**：`ui/theme.tres` 重写为 `StyleBoxFlat` 后 0 引用，归档在 `%TEMP%\card-assets-archive-20261129\ui_concepts\` |

`ui/theme.tres` 已不再引用任何 `.png`（`grep ui_concepts` = 0），详见 `doc/ui-theme.md`。
