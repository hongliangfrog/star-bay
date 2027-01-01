shader_type canvas_item;
// v13 速度线：从屏幕中心向外放射的细线，只出现在边缘；amount 0~1 由速度驱动（冲刺 / 滑翔 / 飞车氮气）
render_mode unshaded, blend_add;

uniform float amount = 0.0;
uniform vec4 tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);

float hash(float n) { return fract(sin(n) * 43758.5453); }

void fragment() {
	vec2 p = (UV - 0.5) * vec2(1.6, 1.0);
	float r = length(p);
	float a = atan(p.y, p.x);
	float lines = 90.0;
	float id = floor((a + 3.14159) / 6.28318 * lines);
	float t = floor(TIME * 18.0);
	float on = step(0.55, hash(id * 13.1 + t * 7.7));
	float thin = 1.0 - smoothstep(0.0, 0.35, abs(fract((a + 3.14159) / 6.28318 * lines) - 0.5) * 2.0);
	float edge = smoothstep(0.35, 0.85, r);
	float v = on * thin * edge * amount;
	COLOR = vec4(tint.rgb, v * 0.35);
}
