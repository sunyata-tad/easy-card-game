---
id: 2026-10-22-card-frame-rarity-pil-composition
title: "卡牌框架按稀有度线性递增装饰部件的 PIL 合成生成模式"
category: coding-pattern
nature: technique
created_at: 2026-10-22T20:23:48
updated_at: 2026-10-22T20:23:48
tags: [卡牌框架, PIL, 稀有度, 素材生成, Python]
keywords: [card frame, rarity tier, PIL composite, alpha composite, decorative parts, hollow cutout, gem drawing, LANCZOS edge, alpha bleed, 线性递增, 装饰部件]
problem_patterns: [按稀有度生成不同复杂度的卡框, AI生底框+PIL合成装饰, 镂空区域对齐问题, LANCZOS缩放边缘半透明]
source_sessions: [ses_f3d554e82ffeeYrSTF0axxkSN8]
project: card
severity: medium
quality_score: 73
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-07-free-ai-image-pixel-art-pipeline]
---

# 卡牌框架按稀有度线性递增装饰部件的 PIL 合成生成模式

## Scenario

卡牌游戏需要为不同稀有度（common → rare → epic → legendary → mythic）生成视觉上递进复杂的卡牌框架。5 个稀有度的卡框需要：底框一致、装饰部件数量随稀有度线性递增、中央镂空区域用于渲染卡牌内容、右下角宝石指示稀有度。

约束：不能为每个稀有度单独 AI 生成完整卡框（成本高、风格不一致），需要一条可复用的合成管线。

## Key Signals

1. **AI 单独生成 5 个卡框风格不统一**：不同 prompt 产出的卡框边角、色调、风格差异大。
2. **装饰部件需要按稀有度递增**：common 只有底框，mythic 有底框+角饰+边纹+中心徽章+宝石。
3. **镂空区域必须精确对齐**：卡框 PNG 的透明区域必须与 Godot 代码中渲染卡牌内容的区域完全重合。
4. **LANCZOS 缩放后镂空边缘出现半透明像素**：缩放卡框 PNG 时，透明/不透明边界处产生半透明像素，导致游戏中卡牌内容边缘有杂色。

## Essence

**可复用的卡框合成管线 = AI 生成统一底框 + PIL 按稀有度叠加装饰部件 + alpha 通道镂空 + 绘制稀有度宝石**。

关键设计：
1. **AI 只生成底框**：所有稀有度共享同一底框，保证风格统一。
2. **装饰部件线性递增**：定义装饰部件清单 `[角饰, 边纹, 中心徽章, ...]`，稀有度 N 叠加前 N 个部件。
3. **alpha 合成**：用 `Image.alpha_composite()` 将装饰部件叠加到底框上。
4. **镂空处理**：在卡框中心区域设 alpha=0，Godot 代码中对应区域渲染卡牌内容。
5. **宝石绘制**：用 PIL ImageDraw 在右下角绘制稀有度对应颜色的宝石图形。

## Approach

### 1. AI 生成统一底框

```python
# 所有稀有度共享同一底框，一次生成
prompt = "card frame border, ornate, game UI, transparent center, PNG with alpha"
# 用 Pollinations.ai 生成 512x512 底框
```

### 2. 装饰部件按稀有度线性叠加

```python
from PIL import Image

# 装饰部件清单（按叠加顺序）
DECORATIONS = {
    "rare": ["corner_ornament.png"],
    "epic": ["corner_ornament.png", "edge_pattern.png"],
    "legendary": ["corner_ornament.png", "edge_pattern.png", "center_emblem.png"],
    "mythic": ["corner_ornament.png", "edge_pattern.png", "center_emblem.png", "full_aura.png"],
}

def compose_frame(base_path: str, rarity: str) -> Image.Image:
    base = Image.open(base_path).convert("RGBA")
    for part in DECORATIONS.get(rarity, []):
        layer = Image.open(f"art_assets/parts/{part}").convert("RGBA")
        base = Image.alpha_composite(base, layer)
    return base
```

### 3. 镂空处理

```python
def hollow_center(img: Image.Image, rect: tuple) -> Image.Image:
    """在卡框中心区域设 alpha=0，用于渲染卡牌内容"""
    alpha = img.split()[3]  # alpha channel
    from PIL import ImageDraw
    draw = ImageDraw.Draw(alpha)
    draw.rectangle(rect, fill=0)  # 设为完全透明
    img.putalpha(alpha)
    return img
```

### 4. 宝石绘制

```python
from PIL import ImageDraw

GEM_COLORS = {
    "common": (150, 150, 150),
    "rare": (50, 100, 255),
    "epic": (150, 50, 255),
    "legendary": (255, 180, 0),
    "mythic": (255, 50, 50),
}

def draw_gem(img: Image.Image, rarity: str, pos: tuple):
    draw = ImageDraw.Draw(img)
    color = GEM_COLORS[rarity]
    # 绘制菱形宝石
    cx, cy = pos
    size = 12
    draw.polygon([(cx, cy-size), (cx+size, cy), (cx, cy+size), (cx-size, cy)], fill=color)
```

### 5. LANCZOS 缩放边缘处理

```python
# ❌ 问题：LANCZOS 缩放在透明边界产生半透明像素
frame = frame.resize((256, 256), Image.LANCZOS)

# ✅ 正确：缩放后清理边缘半透明像素
frame = frame.resize((256, 256), Image.LANCZOS)
# 对 alpha < 阈值的像素设为完全透明
alpha = frame.split()[3]
alpha = alpha.point(lambda a: 0 if a < 128 else 255)
frame.putalpha(alpha)
```

### 6. 镂空区域与代码渲染对齐

```gdscript
# Godot 代码中渲染卡牌内容的区域必须与 PNG 镂空区域一致
# tscn 中卡牌内容 Container 的 margins/offsets 对应 PNG 镂空 rect
# 例：PNG 镂空 rect = (60, 80, 452, 432) on 512x512
# Godot 中内容容器：
#   offset_left = 60, offset_top = 80
#   offset_right = -60, offset_bottom = -80  (从右边/底边算)
```

## Faster Next Time

- **先定义镂空 rect 再生成装饰**：确定卡牌内容渲染区域后，装饰部件只在该区域外绘制，避免遮挡。
- **装饰部件用 RGBA PNG with 透明背景**：不要用纯色背景，否则 alpha_composite 会覆盖底框。
- **缩放后必做 alpha 清理**：任何缩放操作后都检查透明边界，用 `point()` 二值化 alpha 通道。
- **生成后用 Godot 实际渲染验证对齐**：将卡框 PNG 加载到 Godot 中，放入卡牌内容，截图检查是否完美对齐。

## Applicability Boundaries

- **适用**：卡牌游戏需要按稀有度生成递进复杂卡框的场景；有 Python + PIL 环境；底框风格统一、装饰可叠加。
- **不适用**：每个稀有度需要完全不同设计风格的卡框（应用 AI 单独生成）；无 Python 环境的项目。
- **前置条件**：AI 生图能力（Pollinations.ai 或其他）；PIL/Pillow；装饰部件素材（可 AI 生成或手绘）。

## Evidence or Examples

- 项目 `card` 中 5 个稀有度（common/mythic）卡框由 `art_assets/generate_frames.py` + `art_assets/compose_frames.py` + `art_assets/process_frames.py` 三步生成。
- common 只有底框，rare 加角饰，epic 加边纹，legendary 加中心徽章，mythic 加全光环+红色宝石。
- LANCZOS 缩放 512→256 后，镂空边缘出现约 2px 半透明像素，用 `alpha.point(lambda a: 0 if a < 128 else 255)` 清理后正常。
- 卡框 PNG 镂空 rect (60, 80, 452, 432) 对应 Godot 中内容容器 offset_left=60, offset_top=80, offset_right=-60, offset_bottom=-80。