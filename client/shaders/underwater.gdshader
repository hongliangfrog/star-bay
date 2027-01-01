shader_type spatial;
// v28 水下后期（挂在浮潜相机前的全屏四边形）：按深度的蓝绿雾（读深度缓冲）+ 焦散光斑 + 画面轻微波动 + 深度压暗 + 暗角。
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, blend_mix;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear;
uniform vec4 water_col : source_color = vec4(0.05, 0.38, 0.45, 1.0);
uniform float depth = 0.5;           // 0 水面 ~ 1 海底（压暗）
uniform float night = 0.0;
uniform float fog_dist = 28.0;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

float caustic(vec2 p, float t) {
	vec2 q = p;
	float c = 0.0;
	for (int i = 0; i < 3; i++) {
		q += vec2(sin(q.y * 1.7 + t), cos(q.x * 1.3 - t * 0.8));
		c += 1.0 / (1.0 + abs(sin(q.x + q.y)) * 6.0);
	}
	return c / 3.0;
}

void fragment() {
	vec2 uv = SCREEN_UV;
	// 画面轻微波动（折射）
	uv += vec2(sin(uv.y * 30.0 + TIME * 2.0), cos(uv.x * 25.0 + TIME * 1.7)) * 0.0025;
	vec3 scene = texture(screen_tex, uv).rgb;
	float d = texture(depth_tex, uv).r;
	vec4 ndc = vec4(uv * 2.0 - 1.0, d, 1.0);
	vec4 view = INV_PROJECTION_MATRIX * ndc;
	float dist = -view.z / view.w;
	float fog = clamp(dist / fog_dist, 0.0, 1.0);
	fog = 1.0 - exp(-fog * 2.6);
	vec3 wc = water_col.rgb * mix(1.0, 0.45, depth) * mix(1.0, 0.15, night);
	// 水吸收红光：先去红再混雾
	vec3 absorbed = scene * vec3(0.55, 0.9, 1.0);
	vec3 c = mix(absorbed, wc, fog);
	// 焦散（近处更强、越深越弱）
	float ca = caustic(uv * 9.0 + vec2(TIME * 0.1), TIME * 0.8);
	c += vec3(0.5, 0.9, 1.0) * pow(ca, 3.0) * 0.35 * (1.0 - fog) * (1.0 - depth * 0.6) * (1.0 - night);
	// 暗角
	float v = length(SCREEN_UV - 0.5);
	c *= 1.0 - smoothstep(0.35, 0.85, v) * 0.55;
	ALBEDO = c;
}
