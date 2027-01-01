shader_type canvas_item;
// v30 神光（屏幕空间径向模糊）：从太阳屏幕位置向外采样亮部，叠加暖色光柱。
// 太阳不在屏幕内 / 太阳高度太高 / 阴天时 strength 由脚本压到 0（不采样，零开销分支）。
render_mode unshaded, blend_add;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform vec2 sun_uv = vec2(0.5, 0.3);
uniform float strength = 0.0;
uniform vec4 tint : source_color = vec4(1.0, 0.8, 0.55, 1.0);
const int SAMPLES = 24;

void fragment() {
	if (strength <= 0.001) {
		COLOR = vec4(0.0);
	} else {
		vec2 uv = SCREEN_UV;
		vec2 delta = (uv - sun_uv) / float(SAMPLES) * 0.85;
		vec3 acc = vec3(0.0);
		float w = 1.0;
		vec2 p = uv;
		for (int i = 0; i < SAMPLES; i++) {
			p -= delta;
			vec3 s = textureLod(screen_tex, p, 2.0).rgb;
			float l = max(dot(s, vec3(0.3, 0.59, 0.11)) - 0.72, 0.0);
			acc += s * l * w;
			w *= 0.94;
		}
		acc /= float(SAMPLES);
		float fall = 1.0 - smoothstep(0.0, 0.9, distance(uv, sun_uv));
		COLOR = vec4(acc * tint.rgb * strength * fall * 3.0, 1.0);
	}
}
