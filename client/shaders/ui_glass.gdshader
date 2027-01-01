shader_type canvas_item;
// 磨砂玻璃面板：实时模糊背后的 3D 场景 + 着色 + 顶部高光 + 细颗粒。
// 用法：面板的 StyleBoxFlat 背景 alpha = body_alpha（作为"面板主体"的遮罩），边框 alpha = 1（作为"描边"的遮罩），不要阴影。
render_mode unshaded;

uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform vec4 tint_color : source_color = vec4(0.055, 0.07, 0.105, 1.0);
uniform float tint = 0.66;
uniform float blur_lod = 3.2;
uniform float body_alpha = 0.62;
uniform vec4 border_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float border_mix = 0.16;
uniform float saturation = 1.18;
uniform float grain = 0.016;
uniform float highlight = 0.07;
uniform vec2 panel_size = vec2(400.0, 300.0);

varying vec2 local_pos;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	vec4 c = COLOR;
	vec2 px = SCREEN_PIXEL_SIZE * exp2(blur_lod) * 0.8;
	vec3 b = textureLod(screen_tex, SCREEN_UV, blur_lod).rgb * 2.0;
	b += textureLod(screen_tex, SCREEN_UV + vec2(px.x, px.y), blur_lod).rgb;
	b += textureLod(screen_tex, SCREEN_UV + vec2(-px.x, px.y), blur_lod).rgb;
	b += textureLod(screen_tex, SCREEN_UV + vec2(px.x, -px.y), blur_lod).rgb;
	b += textureLod(screen_tex, SCREEN_UV + vec2(-px.x, -px.y), blur_lod).rgb;
	b /= 6.0;
	float l = dot(b, vec3(0.299, 0.587, 0.114));
	b = mix(vec3(l), b, saturation);
	vec3 glass = mix(b, tint_color.rgb, tint);
	// 顶部柔光 + 斜向光泽
	float yn = clamp(local_pos.y / max(1.0, panel_size.y), 0.0, 1.0);
	float xn = clamp(local_pos.x / max(1.0, panel_size.x), 0.0, 1.0);
	glass += vec3(highlight) * (1.0 - smoothstep(0.0, 0.42, yn));
	glass += vec3(highlight * 0.35) * smoothstep(0.35, 0.0, abs((xn - yn * 0.6) - 0.15));
	glass += (hash(FRAGCOORD.xy) - 0.5) * grain;
	if (c.a > body_alpha + 0.03) {
		float k = clamp((c.a - body_alpha) / max(0.001, 1.0 - body_alpha), 0.0, 1.0);
		// 描边：上亮下暗，模拟玻璃边缘的折射
		float edge = mix(1.25, 0.55, yn);
		COLOR = vec4(mix(glass, border_color.rgb, border_mix * k * edge), 1.0);
	} else {
		COLOR = vec4(glass, clamp(c.a / body_alpha, 0.0, 1.0));
	}
}
