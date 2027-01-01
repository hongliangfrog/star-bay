shader_type spatial;
// v27 海面：4 组 Gerstner 波（顶点位移）+ 深浅海色（按离岸距离）+ 菲涅尔 + 波峰泡沫 + 岸边泡沫 + 次表面散射 + 夜晚 / 雨天。
// 波函数与 beach.gd 的 wave_height() 保持一致（游艇 / 生物浮力采样用）。
render_mode diffuse_burley, specular_schlick_ggx, cull_back;

uniform vec4 deep : source_color = vec4(0.03, 0.2, 0.36, 1.0);
uniform vec4 shallow : source_color = vec4(0.16, 0.62, 0.66, 1.0);
uniform vec4 sss_color : source_color = vec4(0.2, 0.85, 0.7, 1.0);
uniform vec4 foam_color : source_color = vec4(0.95, 0.97, 1.0, 1.0);
uniform float shore_x = 272.0;       // 海岸线（世界 x）
uniform float amp = 1.0;             // 浪高倍率（风 / 天气）
uniform float night = 0.0;
uniform float wet = 0.0;             // 雨天：海面更暗、更粗糙
uniform float time_scale = 1.0;
uniform float glow = 0.0;            // v28 夜光海：浪花 / 岸边泡沫变成蓝色荧光（夜里）

// 波：方向(x,z)、波长、陡度
const vec4 W1 = vec4(0.9, 0.3, 38.0, 0.22);
const vec4 W2 = vec4(0.6, -0.7, 21.0, 0.18);
const vec4 W3 = vec4(1.0, 0.1, 11.0, 0.14);
const vec4 W4 = vec4(0.3, 0.95, 6.5, 0.10);

varying vec3 wpos;
varying float crest;

vec3 gerstner(vec4 w, vec2 p, float t, inout vec3 tangent, inout vec3 binormal) {
	vec2 d = normalize(w.xy);
	float k = 2.0 * PI / w.z;
	float c = sqrt(9.8 / k);
	float a = w.w / k * amp;
	float f = k * (dot(d, p) - c * t);
	tangent += vec3(-d.x * d.x * w.w * amp * sin(f), d.x * w.w * amp * cos(f), -d.x * d.y * w.w * amp * sin(f));
	binormal += vec3(-d.x * d.y * w.w * amp * sin(f), d.y * w.w * amp * cos(f), -d.y * d.y * w.w * amp * sin(f));
	return vec3(d.x * a * cos(f), a * sin(f), d.y * a * cos(f));
}

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float t = TIME * time_scale;
	// 近岸浪变小（浅水）：离岸 0~40 米从 0.25 过渡到 1
	float shore_k = mix(0.25, 1.0, smoothstep(0.0, 40.0, wp.x - shore_x));
	vec3 tg = vec3(1.0, 0.0, 0.0);
	vec3 bn = vec3(0.0, 0.0, 1.0);
	vec3 off = vec3(0.0);
	off += gerstner(W1, wp.xz, t, tg, bn);
	off += gerstner(W2, wp.xz, t, tg, bn);
	off += gerstner(W3, wp.xz, t, tg, bn);
	off += gerstner(W4, wp.xz, t, tg, bn);
	off *= shore_k;
	VERTEX += (inverse(MODEL_MATRIX) * vec4(off, 0.0)).xyz;
	vec3 n = normalize(cross(bn, tg));
	NORMAL = normalize((inverse(MODEL_MATRIX) * vec4(n, 0.0)).xyz);
	crest = clamp(off.y / (0.9 * amp + 0.001), 0.0, 1.0);
	wpos = wp + off;
}

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}

void fragment() {
	float dist = wpos.x - shore_x;
	float depth_k = smoothstep(0.0, 70.0, dist);
	vec3 base = mix(shallow.rgb, deep.rgb, depth_k);
	// 细碎波纹法线（两层滚动噪声）
	float t = TIME * time_scale;
	vec2 p = wpos.xz;
	float n1 = noise(p * 0.35 + vec2(t * 0.6, t * 0.2));
	float n2 = noise(p * 0.9 - vec2(t * 0.3, t * 0.7));
	NORMAL_MAP = normalize(vec3(0.5 + (n1 - 0.5) * 0.5, 0.5 + (n2 - 0.5) * 0.5, 1.0));
	NORMAL_MAP_DEPTH = 0.5;
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	// 次表面散射：波峰透亮的青绿
	vec3 c = base + sss_color.rgb * crest * 0.25 * (1.0 - night * 0.8);
	// 泡沫：波峰 + 岸边 8 米内
	float fn = noise(p * 1.6 + t * 0.4);
	float foam = smoothstep(0.72, 0.95, crest + fn * 0.25);
	foam = max(foam, smoothstep(8.0, 0.0, dist) * smoothstep(0.35, 0.7, fn + 0.25 * sin(t * 1.3 - dist * 0.8)));
	c = mix(c, foam_color.rgb, foam * 0.85 * (1.0 - glow * night * 0.8));
	c *= mix(1.0, 0.25, night);
	c *= mix(1.0, 0.75, wet);
	ALBEDO = c;
	// 夜光海：泡沫处发出青蓝色荧光，带闪烁
	EMISSION = vec3(0.1, 0.65, 1.0) * foam * glow * night * (1.2 + 0.8 * noise(p * 3.0 + t * 2.0));
	ROUGHNESS = mix(0.04, 0.35, max(foam, wet * 0.6));
	METALLIC = 0.05;
	SPECULAR = mix(0.7, 0.3, foam);
	RIM = fres * 0.4;
	RIM_TINT = 0.8;
}
