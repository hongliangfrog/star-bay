shader_type spatial;
// v74/v75 写实 / 风格化写实角色材质。
// v75 修复发黑：
//   - 不再写 NORMAL_MAP（glb 无切线 → 切线空间法线错乱 → 大面积变黑）；细节只调颜色 / 粗糙度
//   - SSS 默认 0（Mobile 渲染器 / 低画质下会压暗皮肤），由脚本在 Forward+ 时打开
// stylized = 1：柔和两段明暗（半兰伯特 + 平滑明暗带）+ 边缘光 → 与低多边形卡通场景统一
// part: 0 皮肤 / 1 上衣 / 2 下装 / 3 外套 / 4 鞋 / 5 头发 / 6 眼睛
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform int part = 0;
uniform vec4 base_color : source_color = vec4(0.8, 0.6, 0.5, 1.0);
uniform float roughness_base = 0.6;
uniform float sss_strength = 0.0;
uniform float rim_strength = 0.25;
uniform float detail_scale = 120.0;
uniform float wet = 0.0;
uniform int stylized = 1;
uniform float band_soft = 0.35;      // 明暗带过渡宽度（风格化）
uniform float shadow_lift = 0.38;    // 暗部抬亮（风格化：暗部不死黑）

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float vnoise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

varying vec3 obj_pos;

void vertex() {
	obj_pos = VERTEX;
}

void fragment() {
	vec3 p = obj_pos * detail_scale;
	float n1 = vnoise(p);
	float n2 = vnoise(p * 2.7 + 13.1);
	vec3 col = base_color.rgb;
	float rough = roughness_base;
	if (part == 0) {
		col *= mix(0.97, 1.03, n1);
		col = mix(col, col * vec3(1.05, 0.95, 0.93), smoothstep(0.6, 0.9, n2) * 0.25);
	} else if (part == 5) {
		float strand = vnoise(vec3(obj_pos.x * 600.0, obj_pos.y * 30.0, obj_pos.z * 600.0));
		col *= mix(0.85, 1.12, strand);
		rough = 0.45 + strand * 0.15;
	} else if (part == 6) {
		rough = 0.08;
	} else {
		float weave = abs(sin(obj_pos.x * detail_scale * 6.0)) * abs(sin(obj_pos.y * detail_scale * 6.0));
		col *= mix(0.93, 1.03, n1 * 0.6 + weave * 0.4);
		rough = roughness_base + (n2 - 0.5) * 0.06;
	}
	if (part != 0 && part != 6) {
		col *= mix(1.0, 0.7, wet);
		rough = mix(rough, rough * 0.6, wet);
	}
	ALBEDO = col;
	ROUGHNESS = clamp(rough, 0.05, 1.0);
	SPECULAR = part == 0 ? 0.4 : 0.3;
	if (part == 0 && sss_strength > 0.0) {
		SSS_STRENGTH = sss_strength;
	}
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	RIM = rim_strength * fres;
	RIM_TINT = 0.5;
}

void light() {
	if (stylized == 1) {
		// 半兰伯特 + 平滑两段明暗带：暗部抬亮、过渡柔和（与卡通场景同调）
		float ndl = dot(NORMAL, LIGHT) * 0.5 + 0.5;
		float band = smoothstep(0.5 - band_soft * 0.5, 0.5 + band_soft * 0.5, ndl);
		float lit = mix(shadow_lift, 1.0, band) * ATTENUATION;
		DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * lit / PI;
		// 柔和高光（粗糙度越低越亮）
		vec3 h = normalize(LIGHT + VIEW);
		float spec = pow(max(dot(NORMAL, h), 0.0), mix(8.0, 64.0, 1.0 - ROUGHNESS)) * (1.0 - ROUGHNESS) * 0.35;
		SPECULAR_LIGHT += LIGHT_COLOR * spec * ATTENUATION;
	} else {
		// 写实：标准 Lambert（与 Godot 默认近似）
		float ndl = max(dot(NORMAL, LIGHT), 0.0);
		DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * ndl * ATTENUATION / PI;
		vec3 h = normalize(LIGHT + VIEW);
		float spec = pow(max(dot(NORMAL, h), 0.0), mix(4.0, 128.0, 1.0 - ROUGHNESS)) * (1.0 - ROUGHNESS) * 0.5;
		SPECULAR_LIGHT += LIGHT_COLOR * spec * ATTENUATION;
	}
}
