shader_type canvas_item;
// 全屏氛围背景：深色渐变 + 缓慢漂移的光斑 + 暗角 + 颗粒；可与模糊后的场景混合（blur_bg）。
render_mode unshaded;

uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform vec4 c_top : source_color = vec4(0.030, 0.045, 0.085, 1.0);
uniform vec4 c_bottom : source_color = vec4(0.055, 0.110, 0.170, 1.0);
uniform vec4 glow_a : source_color = vec4(0.30, 0.78, 0.90, 1.0);
uniform vec4 glow_b : source_color = vec4(1.00, 0.70, 0.40, 1.0);
uniform float glow_strength = 0.26;
uniform float blur_bg = 0.0;
uniform float alpha = 1.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 uv = UV;
	float aspect = SCREEN_PIXEL_SIZE.y / max(0.00001, SCREEN_PIXEL_SIZE.x);
	float t = TIME * 0.05;
	vec3 col = mix(c_top.rgb, c_bottom.rgb, smoothstep(0.0, 1.0, uv.y));
	vec2 p1 = vec2(0.22 + 0.10 * sin(t * 3.1), 0.30 + 0.08 * cos(t * 2.3));
	vec2 p2 = vec2(0.80 + 0.07 * cos(t * 2.7), 0.72 + 0.09 * sin(t * 3.4));
	vec2 p3 = vec2(0.55 + 0.12 * sin(t * 1.7 + 2.0), 0.12 + 0.05 * cos(t * 2.1));
	vec2 a = vec2(aspect, 1.0);
	col += glow_a.rgb * glow_strength * exp(-7.0 * dot((uv - p1) * a, (uv - p1) * a));
	col += glow_b.rgb * glow_strength * 0.8 * exp(-8.0 * dot((uv - p2) * a, (uv - p2) * a));
	col += mix(glow_a.rgb, glow_b.rgb, 0.5) * glow_strength * 0.5 * exp(-14.0 * dot((uv - p3) * a, (uv - p3) * a));
	if (blur_bg > 0.0) {
		vec3 s = textureLod(screen_tex, SCREEN_UV, 4.5).rgb;
		col = mix(col, s * 0.55 + col * 0.25, blur_bg);
	}
	float v = length((uv - 0.5) * vec2(1.15, 1.0));
	col *= 1.0 - 0.55 * pow(clamp(v, 0.0, 1.0), 2.4);
	col += (hash(FRAGCOORD.xy + fract(TIME)) - 0.5) * 0.02;
	COLOR = vec4(col, alpha);
}
