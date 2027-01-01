shader_type canvas_item;
// HUD 可读性遮罩：画面四周柔和压暗（上下更明显）；pulse > 0 时边缘发出呼吸光（快进 / 重要提示）。
render_mode unshaded;

uniform vec4 tint : source_color = vec4(0.015, 0.025, 0.05, 1.0);
uniform float strength = 0.34;
uniform float top = 0.15;
uniform float bottom = 0.24;
uniform float pulse = 0.0;
uniform vec4 pulse_color : source_color = vec4(0.40, 0.82, 0.92, 1.0);

void fragment() {
	vec2 uv = UV;
	float v = smoothstep(0.42, 0.98, length((uv - 0.5) * vec2(1.05, 1.0))) * strength;
	v += (1.0 - smoothstep(0.0, top, uv.y)) * strength * 0.9;
	v += smoothstep(1.0 - bottom, 1.0, uv.y) * strength * 1.1;
	float a = clamp(v, 0.0, 0.8);
	vec3 col = tint.rgb;
	float e = smoothstep(0.62, 1.05, length((uv - 0.5) * 2.0 * vec2(0.92, 1.0)));
	float p = pulse * e * (0.7 + 0.3 * sin(TIME * 3.5));
	col = mix(col, pulse_color.rgb, clamp(p * 1.4, 0.0, 1.0));
	a = max(a, p * 0.45);
	COLOR = vec4(col, a);
}
