shader_type spatial;
// 沥青路面（v26）：ambientCG 沥青 PBR（法线 + 粗糙度）+ 轮胎磨痕带 + 裂缝补丁 + 雨天积水镜面（水洼按噪声分布）。
// 人行道复用本着色器（is_walk = 1，用铺路石贴图）。贴图缺失时退回程序化颗粒。
// （旧注释里的"轮胎磨痕"未实现：道路方向不在着色器里，改为修补块色差）
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec4 color : source_color = vec4(0.23, 0.25, 0.28, 1.0);
uniform float wet = 0.0;
uniform float snow = 0.0;
uniform float use_tex = 0.0;
uniform float is_walk = 0.0;
uniform float tile = 0.3;
uniform float detail_k = 0.7;
uniform float ripple = 0.0;          // v36：雨滴涟漪（weather_fx 驱动）
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rough_tex : hint_roughness_gray, filter_linear_mipmap, repeat_enable;

float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}

varying vec3 wpos;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = wpos.xz;
	float g = hash(floor(p * 6.0)) * 0.05 + hash(floor(p * 0.7)) * 0.03;
	vec3 c = color.rgb * (0.95 + g);
	float rough = 0.9;
	if (use_tex > 0.5) {
		vec2 uv = p * tile;
		vec3 t = texture(albedo_tex, uv).rgb;
		float l = dot(t, vec3(0.299, 0.587, 0.114));
		float ref = is_walk > 0.5 ? 0.55 : 0.27;
		c = color.rgb * mix(1.0, l / ref, detail_k);
		if (is_walk < 0.5) {
			// 大尺度修补块（新旧沥青色差）
			float patch = step(0.78, noise(p * 0.06 + 3.1));
			c *= mix(1.0, 0.82, patch);
		}
		NORMAL_MAP = texture(normal_tex, uv).rgb;
		NORMAL_MAP_DEPTH = 1.0;
		rough = texture(rough_tex, uv).r;
	}
	c = mix(c, vec3(0.86, 0.88, 0.92), snow * 0.55);
	// 雨天：水洼（低洼处先积水）——镜面 + 更暗
	float puddle = smoothstep(0.55, 0.7, noise(p * 0.12) * 0.7 + noise(p * 0.5) * 0.3) * wet;
	float w = max(wet * 0.6, puddle);
	ALBEDO = c * mix(1.0, 0.62, w);
	ROUGHNESS = mix(rough, 0.03, w);
	METALLIC = w * 0.08;
	SPECULAR = mix(0.4, 1.0, w);
	if (puddle > 0.3) {
		NORMAL_MAP = mix(NORMAL_MAP, vec3(0.5, 0.5, 1.0), puddle);
	}
	// v36：雨滴涟漪——0.8 米一格，每格按时间槽随机落一滴，环从中心扩散后消失（只在积水 / 湿润处明显）
	if (ripple > 0.001) {
		vec2 cell = floor(p / 0.8);
		vec2 f = fract(p / 0.8) - 0.5;
		float ph = hash(cell) * 10.0;
		float t = fract(TIME * 0.9 + ph);
		vec2 o = vec2(hash(cell + floor(TIME * 0.9 + ph)), hash(cell.yx + floor(TIME * 0.9 + ph))) - 0.5;
		float d = length(f - o * 0.6);
		float ring = (1.0 - smoothstep(0.0, 0.03, abs(d - t * 0.45))) * (1.0 - t);
		float rk = ring * ripple * max(w, 0.3);
		ALBEDO += vec3(0.06) * rk;
		NORMAL_MAP = mix(NORMAL_MAP, normalize(vec3(0.5 + (f.x - o.x * 0.6) * 1.5, 0.5 + (f.y - o.y * 0.6) * 1.5, 1.0)), rk * 0.8);
	}
}
