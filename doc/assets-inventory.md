# assets/ 素材包清单（阶段 3，只列不删）

> 生成：2026-11-29
> 方法：扫 `assets/` 下每个子目录 → 统计体积/文件数 → 在 `scripts/ scenes/ ui/ data/ assets/ art_assets/ doc/`
> 的 174 个文本文件里按「目录名 + 目录内文件名样本」grep `res://` 与裸文件名。
> **本轮不删任何东西。**

## 0. 结论

| 指标 | 数值 |
|---|---|
| `assets/` 子目录 | 9 个 |
| 总占用 | **≈ 43.5 MB** |
| 0 引用（可考虑删/归档） | **2 个，≈ 13.2 MB**（`Free - Raven Fantasy Icons`、`IconGodotNode`） |
| 仍被代码引用 | 3 个（`Large 1024x1024` 星云 24.8 MB、`fonts` 4.5 MB、`bg`） |
| 不在 git | `assets/bg`、`assets/ui`、`assets/ai_generate` |

## 1. 总表（按体积降序）

| # | 路径 | 文件数 | 体积 | git | 引用文件数 | 建议 |
|---|---|---|---|---|---|---|
| 1 | `assets/Large 1024x1024/` | 64 | **24.8 MB** | ✅ | 2 | **留**（`ui_style.gd:97-137` 硬编码 32 张星云/星空路径，是旧背景系统里在用的） |
| 2 | `assets/Free - Raven Fantasy Icons/` | **13161** | **12.4 MB** | ✅ | **0** | **归档**（图标集，代码里一处都没用；13161 个文件会让 Godot 导入很慢） |
| 3 | `assets/fonts/` | 2 | 4.5 MB | ✅ | 1 | **留**（`ui/theme.tres` 用） |
| 4 | `assets/IconGodotNode/` | 1306 | 728 KB | ✅ | **0** | **可删**（Godot 编辑器图标集，游戏运行用不到） |
| 5 | `assets/bg/` | 6 | 31 KB | ❌ | 35 | **留**（`art_assets/bg/README.md`、卡框 preset 引用；**不在 git**） |
| 6 | `assets/ui/` | 30 | 17 KB | ❌ | 54 | **留**（像素 UI 素材 + `palette.json`；**不在 git**） |
| 7 | `assets/ai_generate/` | 0 | 0 | ❌ | 0 | 空目录，可删 |
| 8 | `assets/audio/` | 0 | 0 | ✅ | 1（只剩文档提） | 空目录（wav 上轮已删，presets 在 `art_assets/sfx/presets`） |
| 9 | `assets/fx/` | 0 | 0 | ✅ | 9（只剩 presets 文档提） | 空目录（帧图上轮已删） |

## 2. 重点两项的引用证据

### `assets/Large 1024x1024/`（24.8 MB，**在用**）
```
scripts/ui_style.gd:97-137   32 条硬编码路径：
  Blue Nebula/Blue_Nebula_01..08-1024x1024.png
  Green Nebula/..., Purple Nebula/...,
  Starfields/Starfield_01..08-1024x1024.png
doc/map-ui-spec.md           提到这套图作历史背景
```
- 现在的界面已经改用**像素背景**（`art_assets/backgrounds/*` + `art_assets/draft/*_bg_px.png`）
- 但这 32 条路径还在 `ui_style.gd` 的 `NEBULA_* / STARFIELDS` 常量里，`UIStyle` 的随机背景接口还指着
- **建议**：先把 `ui_style.gd` 的星云常量删掉/改成像素背景，再删这套图。**本轮不动**。

### `assets/Free - Raven Fantasy Icons/`（12.4 MB，**0 引用**）
- 13161 个文件（大量 png + 同尺寸变体），代码里 `grep res://` **0 命中**
- 唯一影响：拖慢 `--import`（每次导入要扫 1.3 万个文件）
- **建议**：整体移到项目外归档（`%TEMP%` 或 `_archive/`），需要图标时再取

### `assets/IconGodotNode/`（728 KB，**0 引用**）
- Godot 编辑器节点图标集，运行时不加载
- **建议**：可删（或归档）

## 3. 建议动作（**等批准**）

1. **零风险**：删空目录 `assets/ai_generate`、`assets/audio`、`assets/fx`
2. **归档**（移到项目外）：`Free - Raven Fantasy Icons`（12.4 MB / 13161 文件）——对导入速度影响最大
3. **可删**：`IconGodotNode`（728 KB）
4. **要先改代码**：`Large 1024x1024` —— 先清 `scripts/ui_style.gd:97-137` 的 32 条星云路径，再删 24.8 MB
