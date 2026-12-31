---
id: 2026-10-28-pixel-art-ui-asset-putpixel-generation-pipeline
title: 纯 putpixel 描点生成像素美术 UI 资产管线（无 AI 依赖，9-slice + 按钮三态 + 面板边框 + 血条）
category: workflow
nature: methodology
created_at: 2026-10-28T19:06:38
updated_at: 2026-10-28T19:06:38
tags: [pixel-art, ui-assets, pil, putpixel, 9-slice]
keywords: PIL, putpixel, pixel art, UI asset, 9-slice, button states, panel border, health bar, energy bar, card frame, 像素美术, UI资产生成, 描点
problem_patterns: 需要像素风UI资产但无AI生图可用, 需要纯代码生成9-slice像素边框/按钮三态/面板/血条
source_sessions: ses_e7dd8b4d0ffetvlcmF2i0tPtQ0
project: card
severity: low
quality_score: 82
hit_count: 1
last_hit_at: 2026-11-03T13:13:12
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-07-free-ai-image-pixel-art-pipeline, 2026-10-22-card-frame-rarity-pil-composition]
---

# 纯 putpixel 描点生成像素美术 UI 资产管线（无 AI 依赖，9-slice + 按钮三态 + 面板边框 + 血条）

## Scenario
独立游戏/卡牌游戏需要像素风 UI 资产（卡框、按钮、面板边框、血条/能量条），但 AI 图像生成 API 不可用、速率受限或返回格式不稳定时，需要一种不依赖外部服务、可重复执行的资产生成方法。

## Key Signals
- AI 生图 API 401/402 失败或返回格式与扩展名不匹配（见相关经验 2026-10-07-free-ai-image-pixel-art-pipeline）。
- 需要的 UI 资产是几何结构化的（边框、按钮、条状），适合用坐标 + 调色板程序化描点，而非写实插画。
- 资产需要带 9-slice 元数据，以便在引擎中自适应拉伸而不破坏像素边缘。

## Essence
对于几何结构化的像素 UI 组件，`PIL.Image.new` + 逐像素 `putpixel((x,y), color)` 描点比 AI 生图更可控、可复现、零外部依赖。核心是用调色板字典 + 描点函数把"金边/暗铁底/角宝石/高光/阴影"等像素层分层绘制，并按 9-slice 切边导出 PNG。按钮三态只需切换调色板变体重绘同一几何，无需三张独立设计。

## Approach
1. 定义调色板字典：`{border_gold, iron_dark, gem_red, gem_blue, highlight, shadow, bg}`，每态一份变体（normal/hover/pressed）。
2. 用 `Image.new("RGBA", (W,H), (0,0,0,0))` 建透明底。
3. 分层描点：先底色矩形 → 边框（顶/底/左/右各 1-3px）→ 四角宝石 → 顶部 1px 高光 → 底部阴影。
4. 按钮三态：normal(暗底+金边)、hover(亮金边+白箭头光标像素)、pressed(深底+暗金边)，共用同一描点函数，仅传入不同调色板。
5. 血条/能量条：渐变填充（按 x 线性插值主色）+ 顶 1px 高光 + 每 N px 一道分段刻度暗线。
6. 9-slice 标注：卡框 80×112 切 5/9/5/9，面板 96×64 切 4/4/4/4；在文件名或伴随 JSON 记录切片值，引擎侧用 `NinePatchRect` 或 `StyleBoxTexture` 的 patch_margin 对应。
7. 验证：`python -c "from PIL import Image; Image.open(path).verify()"` + 打印尺寸确认。

## Faster Next Time
- 把调色板和几何参数抽成配置，一次批量出全稀有度/全态变体，避免逐张手改。
- 描点函数对边框/按钮/面板/条状四类组件做成统一 helper（`draw_rect_border`、`draw_corners`、`draw_gradient_bar`），新组件复用。
- 9-slice 切片值随图一起存成 `.9.png` 命名或 sidecar JSON，省去引擎侧手填 patch_margin。
- 若需更复杂纹理（符文、铆钉），先描点出最小重复单元再平铺，不要逐个手描。

## Applicability Boundaries
- 适用：几何结构化 UI 组件（边框、按钮、面板、进度条）、像素风、需要 9-slice 自适应、无 AI/无联网环境。
- 不适用：写实/有机插画、角色立绘、复杂背景（这些仍需 AI 生图或手绘）；高分辨率非像素 UI（描点成本过高）。
- 像素纯度要求高时优先此法；若可接受圆角 + 贴花混合质感，可改用 StyleBox 堆叠方案（见相关经验 2026-10-28-godot-pixel-ui-style-migration-three-options-tradeoff）。

## Evidence or Examples
- 实际生成 7 张示例图到 `art_assets/pixel/ui_concepts/`：
  - `sample_card_frame.png`（80×112，金边+暗铁+红/蓝角宝石，9-slice 5/9/5/9）
  - `sample_button_normal/hover/pressed.png`（64×24 三态）
  - `sample_panel_border.png`（96×64，石质双层边+四角符文点，9-slice 4/4/4/4）
  - `sample_bar_hp.png` / `sample_bar_energy.png`（120×14，渐变+高光+分段刻度）
- 生成脚本：`art_assets/pixel/ui_concepts/gen_pixel_ui_samples.py`，纯 `putpixel`，PIL 12.3.0 + Python 3.12 验证通过。
- 对照：同项目另有 `generate_frames.py` 走 AI 提示词生框 + PIL 合成装饰（见 2026-10-22-card-frame-rarity-pil-composition），本管线是其"无 AI"补充路径。