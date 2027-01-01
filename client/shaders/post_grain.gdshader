shader_type canvas_item;
// v11 后期：轻微暗角 + 胶片颗粒（以叠加方式，不读取屏幕纹理，开销极低）
render_mode unshaded, blend_mix;

uniform float vignette = 0.22;
uniform float grain = 0.04;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 uv = UV;
	float d = length((uv - 0.5) * vec2(1.1, 1.0));
	float v = smoothstep(0.45, 0.95, d) * vignette;
	// 颗粒：每 1/24 秒换一次（胶片帧率感），中性灰叠加
	float t = floor(TIME * 24.0);
	float n = hash(floor(FRAGCOORD.xy / 1.5) + t * 17.0) - 0.5;
	vec3 col = vec3(0.5 + n);
	float a = abs(n) * grain * 2.0;
	// 合成：暗角压黑 + 颗粒
	COLOR = vec4(mix(col, vec3(0.02, 0.025, 0.04), v / max(v + a, 1e-4)), clamp(v + a, 0.0, 0.6));
}
