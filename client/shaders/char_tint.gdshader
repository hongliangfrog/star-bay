shader_type spatial;
// v26 角色着色：KayKit 图集贴图 + 按人设换色（保留明暗）+ 风格化光照（柔和明暗带 + 边缘光）。
//  - 饱和的非肤色 → 上衣色（衣服主色）
//  - 深棕 / 黑的低亮度区域 → 发色
//  - 肤色（橙色相、中等饱和、较亮）保持原样
render_mode diffuse_toon, specular_toon;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform vec4 top_color : source_color = vec4(0.4, 0.55, 0.8, 1.0);
uniform vec4 hair_color : source_color = vec4(0.3, 0.2, 0.12, 1.0);
uniform float tint_k = 0.85;
uniform float rim = 0.22;   // v76：0.35 → 0.22，减少"发光塑料感"

vec3 rgb2hsv(vec3 c) {
	vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + 1e-10)), d / (q.x + 1e-10), q.x);
}

vec3 hsv2rgb(vec3 c) {
	vec3 p = abs(fract(c.xxx + vec3(0.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0);
	return c.z * clamp(p - 1.0, 0.0, 1.0);
}

void fragment() {
	vec3 t = texture(albedo_tex, UV).rgb;
	vec3 h = rgb2hsv(t);
	bool skin = h.x > 0.02 && h.x < 0.11 && h.y > 0.2 && h.y < 0.62 && h.z > 0.55;
	vec3 c = t;
	if (!skin) {
		if (h.y > 0.3 && h.z > 0.25) {
			vec3 th = rgb2hsv(top_color.rgb);
			c = mix(t, hsv2rgb(vec3(th.x, th.y, clamp(h.z * th.z / 0.75, 0.0, 1.0))), tint_k);
		} else if (h.z < 0.3 && h.x > 0.0 && h.x < 0.15) {
			vec3 hh = rgb2hsv(hair_color.rgb);
			c = mix(t, hsv2rgb(vec3(hh.x, hh.y, clamp(h.z * hh.z / 0.22, 0.0, 1.0))), tint_k * 0.9);
		}
	}
	ALBEDO = c;
	ROUGHNESS = skin ? 0.6 : 0.8;
	// 边缘光：让角色从背景里"跳"出来
	float fr = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	EMISSION = c * fr * rim;
}
