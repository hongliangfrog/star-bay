shader_type canvas_item;
// v16 战斗后期（对标《黑神话》的镜头语言，屏幕空间一次完成）：
//   radial    命中瞬间的径向模糊（以 center 为中心向外拉伸）
//   desat     低血量去饱和（0~1）+ 心跳暗角脉动 pulse
//   ripple    完美闪身的"时间波纹"（从中心扩散的环形折射）ripple_t 0→1
//   crack     Boss 转阶段屏幕碎裂（0~1，程序化裂纹 + 错位）
//   grade     东方写意调色：暗部压向墨色、高光偏暖、整体降饱和 tint_dark / tint_light / grade_amt
render_mode unshaded;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform vec2 center = vec2(0.5, 0.5);
uniform float radial = 0.0;
uniform float desat = 0.0;
uniform float pulse = 0.0;
uniform float ripple_t = -1.0;
uniform float crack = 0.0;
uniform float crack_seed = 0.0;
uniform float grade_amt = 0.0;
uniform vec4 tint_dark : source_color = vec4(0.08, 0.1, 0.12, 1.0);
uniform vec4 tint_light : source_color = vec4(1.0, 0.95, 0.86, 1.0);
uniform float sat = 1.0;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

// Voronoi 边缘：程序化裂纹
float cracks(vec2 uv) {
	vec2 g = floor(uv * 5.0);
	vec2 f = fract(uv * 5.0);
	float d1 = 8.0;
	float d2 = 8.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 o = vec2(float(x), float(y));
			vec2 r = o + vec2(hash(g + o + crack_seed), hash(g + o + 17.0 + crack_seed)) - f;
			float d = dot(r, r);
			if (d < d1) { d2 = d1; d1 = d; } else if (d < d2) { d2 = d; }
		}
	}
	return 1.0 - smoothstep(0.0, 0.035, sqrt(d2) - sqrt(d1));
}

void fragment() {
	vec2 uv = SCREEN_UV;
	// 碎裂：每个碎片轻微错位
	if (crack > 0.001) {
		vec2 cell = floor(uv * 5.0);
		vec2 off = (vec2(hash(cell + crack_seed), hash(cell + 3.1 + crack_seed)) - 0.5) * 0.012 * crack;
		uv += off;
	}
	// 时间波纹
	if (ripple_t >= 0.0) {
		vec2 d = uv - center;
		float r = length(d * vec2(1.6, 1.0));
		float ring = smoothstep(0.06, 0.0, abs(r - ripple_t * 0.9));
		uv += normalize(d + 1e-5) * ring * 0.018 * (1.0 - ripple_t);
	}
	vec3 col;
	if (radial > 0.001) {
		vec3 acc = vec3(0.0);
		vec2 dir = uv - center;
		for (int i = 0; i < 8; i++) {
			float k = 1.0 - radial * 0.06 * float(i);
			acc += textureLod(screen_tex, center + dir * k, 0.0).rgb;
		}
		col = acc / 8.0;
	} else {
		col = textureLod(screen_tex, uv, 0.0).rgb;
	}
	// 调色：去饱和 + 墨色暗部 / 暖色高光
	float l = dot(col, vec3(0.299, 0.587, 0.114));
	float s = clamp(sat * (1.0 - desat * 0.85), 0.0, 2.0);
	col = mix(vec3(l), col, s);
	vec3 graded = mix(tint_dark.rgb, tint_light.rgb, smoothstep(0.02, 0.95, l)) * (0.35 + l * 0.9);
	col = mix(col, mix(col, graded, 0.5), grade_amt);
	// 心跳暗角（低血）
	float v = smoothstep(0.35, 0.95, length((SCREEN_UV - 0.5) * vec2(1.2, 1.0)));
	col *= 1.0 - v * (desat * 0.55 + pulse * 0.35);
	col = mix(col, col * vec3(1.15, 0.55, 0.5), v * pulse * 0.5);
	// 裂纹亮线
	if (crack > 0.001) {
		float c = cracks(SCREEN_UV + crack_seed);
		col = mix(col, vec3(1.0, 0.95, 0.85), c * crack * 0.85);
	}
	COLOR = vec4(col, 1.0);
}
