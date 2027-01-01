shader_type canvas_item;
// v14 水墨转场：墨迹从中心（或 origin）晕开覆盖全屏，progress 0→1 覆盖，1→0 散开。
// 边缘用多层噪声做"洇墨"效果；墨色带一点暖灰，纸张底色透出微弱纹理。
render_mode unshaded;

uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform vec2 origin = vec2(0.5, 0.5);
uniform vec4 ink : source_color = vec4(0.06, 0.06, 0.07, 1.0);
uniform vec4 paper : source_color = vec4(0.92, 0.89, 0.82, 1.0);
uniform float paper_mix = 0.0;     // 0 = 纯墨；1 = 纸色（章节卡的底）

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	float a = hash(i), b = hash(i + vec2(1, 0)), c = hash(i + vec2(0, 1)), d = hash(i + vec2(1, 1));
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}
float fbm(vec2 p) {
	float v = 0.0; float a = 0.5;
	for (int i = 0; i < 5; i++) { v += a * noise(p); p *= 2.03; a *= 0.5; }
	return v;
}

void fragment() {
	vec2 uv = UV;
	vec2 d = (uv - origin) * vec2(1.7, 1.0);
	float r = length(d);
	float n = fbm(uv * 6.0 + vec2(0.0, TIME * 0.05)) * 0.35 + fbm(uv * 22.0) * 0.08;
	float edge = progress * 1.45 - (r + n * 0.6);
	float a = smoothstep(0.0, 0.06, edge);
	// 洇墨的深浅层次
	float layers = smoothstep(0.0, 0.25, edge) * 0.35 + 0.65;
	vec3 col = mix(ink.rgb * (1.2 - layers * 0.2), paper.rgb * (0.95 + noise(uv * 400.0) * 0.05), paper_mix);
	COLOR = vec4(col, a);
}
