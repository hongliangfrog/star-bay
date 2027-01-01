shader_type spatial;
// 地面（v26）：ambientCG 草地 / 泥土 PBR 贴图（按世界坐标平铺 + 两个尺度混合消除重复感）
// + 风格化色调（贴图只提供明暗细节与法线，颜色仍由色板控制）+ 季节色调 + 雨天湿润 + 雪覆盖。
// 贴图缺失时（use_tex = 0）退回 v10 的程序化噪声草地。
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec4 grass_a : source_color = vec4(0.53, 0.72, 0.42, 1.0);
uniform vec4 grass_b : source_color = vec4(0.42, 0.62, 0.35, 1.0);
uniform vec4 dirt_tint : source_color = vec4(0.62, 0.52, 0.38, 1.0);
uniform vec4 season_tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float wet = 0.0;
uniform float snow = 0.0;
uniform float use_tex = 0.0;
uniform float tile = 0.22;             // 每米重复次数（1K 贴图约 4.5 米一块）
uniform float detail_k = 0.55;         // 贴图明暗细节强度（0 = 纯色板，1 = 原贴图对比度）
uniform float normal_k = 0.8;
uniform sampler2D grass_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_rough : hint_roughness_gray, filter_linear_mipmap, repeat_enable;
uniform sampler2D dirt_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
// v30：云影（与天空云层同方向漂移的大尺度暗斑）
uniform float cloud_shadow = 0.0;    // 0 = 关闭（阴天整体暗、晴天无云时也关）
uniform vec2 wind_dir = vec2(1.0, 0.3);
uniform float cloud_speed = 0.004;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(a, b, u.x) + (c - a) * u.y * (1.0 - u.x) + (d - b) * u.x * u.y;
}

varying vec3 wpos;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float luma(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }

void fragment() {
	vec2 p = wpos.xz;
	float n = noise(p * 0.05) * 0.6 + noise(p * 0.2) * 0.3 + noise(p * 1.1) * 0.1;
	vec3 c = mix(grass_b.rgb, grass_a.rgb, n) * season_tint.rgb;
	float rough = 0.95;
	if (use_tex > 0.5) {
		// 两个尺度 + 旋转采样，打散平铺痕迹
		vec2 uv1 = p * tile;
		vec2 uv2 = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * p * tile * 0.37 + 0.5;
		vec3 g1 = texture(grass_albedo, uv1).rgb;
		vec3 g2 = texture(grass_albedo, uv2).rgb;
		vec3 g = mix(g1, g2, 0.45);
		// 大块泥土斑（小径、树下）
		float dm = smoothstep(0.62, 0.8, noise(p * 0.035 + 7.0) * 0.8 + noise(p * 0.2) * 0.2);
		vec3 d = texture(dirt_albedo, uv1 * 0.8).rgb;
		// 贴图亮度 → 细节系数，乘到色板颜色上（保持风格统一）
		float gl = luma(g) / 0.36;
		float dl = luma(d) / 0.42;
		vec3 grass = c * mix(1.0, gl, detail_k);
		vec3 dirt = dirt_tint.rgb * season_tint.rgb * mix(1.0, dl, detail_k);
		c = mix(grass, dirt, dm * 0.85);
		vec3 nm = mix(texture(grass_normal, uv1).rgb, texture(dirt_normal, uv1 * 0.8).rgb, dm);
		NORMAL_MAP = nm;
		NORMAL_MAP_DEPTH = normal_k;
		rough = mix(texture(grass_rough, uv1).r, 0.9, dm);
	}
	c = mix(c, vec3(0.95, 0.97, 1.0), snow * smoothstep(0.2, 0.6, n + 0.3));
	if (cloud_shadow > 0.001) {
		vec2 cp = p * 0.006 + wind_dir * TIME * cloud_speed * 3.0;
		float cs = noise(cp) * 0.65 + noise(cp * 2.3 + 5.0) * 0.35;
		c *= 1.0 - smoothstep(0.55, 0.75, cs) * 0.28 * cloud_shadow;
	}
	ALBEDO = c * mix(1.0, 0.78, wet);
	ROUGHNESS = mix(rough, 0.35, wet);
	SPECULAR = mix(0.3, 0.7, wet);
}
