shader_type canvas_item;

// 战斗背景闪烁（程序动效）：让一部分金色星点在 twinkle_min~1.0 亮度之间脉动。
//
// 「一颗星」= 背景图里一个 2x2 像素格。生成器 tools/art/gen_bg.py 保证：
//   * 同一格里只会有一颗星（不会两颗星共用一个相位）
//   * 2px 亮星对齐偶数坐标，正好占满一格
// 所以这里按格取 hash -> 亮星整颗同步闪，不会出现「半颗星在抖」。
//
// 星点判定用 r-b 差（调色板里只有 GOLD_D / GOLD 满足），不用亮度阈值：
// 这样不管引擎是按 sRGB 还是线性空间采纹理，判定都一样，也不会误伤 FACE_L 星云。
//
// 只改星点像素、不改天空：星点稀疏（约 0.4% 面积），所以不会出现整块闪烁/摩尔纹。

// 参与闪烁的星点比例（0 = 全静止，方便截图）
uniform float twinkle_ratio : hint_range(0.0, 0.5) = 0.09;
// 最低亮度系数（1.0 = 不闪）
uniform float twinkle_min : hint_range(0.0, 1.0) = 0.55;
// 每颗星的周期（秒），在 min~max 之间按格 hash 取，相位也随机
uniform float period_min : hint_range(0.5, 30.0) = 3.0;
uniform float period_max : hint_range(0.5, 30.0) = 6.0;
// r-b 差超过这个值算金色星点（GOLD_D 差 56/255，FACE_L 差 -16/255，分得很开）
uniform float gold_gate : hint_range(0.0, 0.5) = 0.04;

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	vec4 src = texture(TEXTURE, UV);

	// 纹理像素坐标 -> 2x2 像素格（= 一颗星）
	vec2 px = floor(UV / TEXTURE_PIXEL_SIZE);
	vec2 cell = floor(px * 0.5);

	float is_star = step(gold_gate, src.r - src.b);
	float pick = hash21(cell);
	float phase = hash21(cell + vec2(19.0, 57.0)) * 6.28318530718;
	float period = mix(period_min, period_max, hash21(cell + vec2(83.0, 11.0)));
	float wave = 0.5 - 0.5 * cos(TIME * 6.28318530718 / max(period, 0.01) + phase);
	float factor = mix(twinkle_min, 1.0, wave);

	float twinkling = step(pick, twinkle_ratio) * is_star;
	factor = mix(1.0, factor, twinkling);

	// 只乘不除：星点永远只会变暗，背景不会盖过 UI 文字亮度
	COLOR = vec4(src.rgb * factor, 1.0);
}
