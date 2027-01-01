shader_type spatial;
// v27 沙滩：风吹沙纹（斜向正弦 + 噪声扰动）+ 细颗粒 + 干湿过渡（靠海 12 米内变暗反光）+ 周期性浪线冲刷（湿痕随浪进退）。
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec4 dry : source_color = vec4(0.93, 0.84, 0.66, 1.0);
uniform vec4 wet_sand : source_color = vec4(0.62, 0.52, 0.38, 1.0);
uniform float shore_x = 272.0;
uniform float rain = 0.0;
uniform float night = 0.0;

varying vec3 wpos;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = wpos.xz;
	float ripple = sin(p.x * 2.2 + p.y * 0.9 + noise(p * 0.3) * 4.0) * 0.5 + 0.5;
	float grain = hash(floor(p * 40.0)) * 0.06;
	vec3 c = dry.rgb * (0.94 + ripple * 0.06 + grain);
	float dist = shore_x - wpos.x;                         // 离水线距离（米）
	// 浪线：以 7 秒周期推上来 0~6 米再退回
	float surge = (sin(TIME * 0.9) * 0.5 + 0.5) * 6.0 + noise(vec2(p.y * 0.15, TIME * 0.2)) * 2.0;
	float wetk = max(smoothstep(12.0, 2.0, dist) * 0.7, smoothstep(surge + 1.0, surge - 0.5, dist));
	wetk = max(wetk, rain * 0.8);
	c = mix(c, wet_sand.rgb, wetk);
	// 浪线白沫
	float line = smoothstep(0.6, 0.0, abs(dist - surge)) * (0.6 + noise(p * 2.0) * 0.4);
	c = mix(c, vec3(0.97), line * 0.8);
	ALBEDO = c * mix(1.0, 0.35, night);
	ROUGHNESS = mix(0.95, 0.2, wetk);
	SPECULAR = mix(0.25, 0.7, wetk);
	NORMAL_MAP = normalize(vec3(0.5 + (ripple - 0.5) * 0.25, 0.5, 1.0));
}
