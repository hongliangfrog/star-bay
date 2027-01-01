shader_type sky;
// v26 天空：Poly Haven HDRI（CC0）按时段 / 天气在 4 张全景之间交叉淡化，再与风格化渐变天空混合。
//  - 直视天空（背景）：风格化渐变占主导（stylize），保留 HDRI 的云层细节
//  - 环境光 / 反射（AT_CUBEMAP_PASS）：HDRI 占主导 → 真实的天光方向性与色彩
//  - 太阳圆盘 + 光晕、夜晚星空闪烁
render_mode use_half_res_pass;

uniform sampler2D hdri_a : source_color, filter_linear;
uniform sampler2D hdri_b : source_color, filter_linear;
uniform float mix_ab = 0.0;          // a → b 的混合（按时段）
uniform float norm_a = 1.0;          // 每张 HDRI 的亮度归一化系数（实测：day 天空均值≈4.0，night≈0.16）
uniform float norm_b = 1.0;
uniform float norm_over = 1.0;
uniform sampler2D hdri_over : source_color, filter_linear;
uniform float overcast = 0.0;        // 阴雨天混入阴天 HDRI
uniform float hdri_energy = 1.0;
uniform float hdri_rot = 0.0;        // 全景水平旋转（弧度）
uniform vec4 top_color : source_color = vec4(0.35, 0.55, 0.85, 1.0);
uniform vec4 horizon_color : source_color = vec4(0.75, 0.85, 0.95, 1.0);
uniform vec4 ground_color : source_color = vec4(0.3, 0.32, 0.35, 1.0);
uniform float stylize = 0.6;         // 背景：0 = 纯 HDRI，1 = 纯渐变
uniform float stylize_light = 0.2;   // 光照：渐变的比例
uniform vec4 sun_color : source_color = vec4(1.0, 0.95, 0.85, 1.0);
uniform float sun_size = 0.035;
uniform float night = 0.0;
uniform float star_k = 1.0;

vec2 equirect(vec3 d) {
	float u = atan(d.x, -d.z) / (2.0 * PI) + 0.5 + hdri_rot / (2.0 * PI);
	float v = acos(clamp(d.y, -1.0, 1.0)) / PI;
	return vec2(fract(u), v);
}

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

// v30：云 / 银河 / 月面用的 2D 值噪声 + 分形
uniform float cloud_cover = 0.3;     // 0 晴 ~ 1 阴
uniform float cloud_speed = 0.004;
uniform vec2 wind_dir = vec2(1.0, 0.3);
uniform float moon_phase = 0.5;      // 0 新月 ~ 0.5 满月 ~ 1 新月

float h2(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(h2(i), h2(i + vec2(1, 0)), u.x), mix(h2(i + vec2(0, 1)), h2(i + vec2(1, 1)), u.x), u.y);
}
float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) {
		v += a * vnoise(p);
		p = p * 2.03 + vec2(1.7, 9.2);
		a *= 0.5;
	}
	return v;
}

void sky() {
	vec3 d = normalize(EYEDIR);
	vec2 uv = equirect(d);
	vec3 h = mix(texture(hdri_a, uv).rgb * norm_a, texture(hdri_b, uv).rgb * norm_b, mix_ab);
	h = mix(h, texture(hdri_over, uv).rgb * norm_over, overcast);
	h *= hdri_energy;
	// 软压高光：太阳所在的像素在 HDRI 里可达数百，直视时会炸白（太阳圆盘由下面单独画）
	h = h / (1.0 + max(vec3(0.0), h - 1.5) * 0.6);
	// 渐变天空
	float up = d.y;
	vec3 g = up > 0.0 ? mix(horizon_color.rgb, top_color.rgb, pow(clamp(up, 0.0, 1.0), 0.55)) : mix(horizon_color.rgb, ground_color.rgb, clamp(-up * 4.0, 0.0, 1.0));
	// 云：取 HDRI 亮度相对于渐变的"额外亮度"当作云层（保留云的形状，颜色跟随风格化时段色）
	float hl = dot(h, vec3(0.3, 0.59, 0.11));
	float gl = dot(g, vec3(0.3, 0.59, 0.11));
	float cloud = clamp((hl - gl * 0.9) * 1.6, 0.0, 1.0) * smoothstep(-0.02, 0.15, up);
	vec3 styl = mix(g, mix(g, vec3(1.0), 0.65) * (1.0 - night * 0.8), cloud * (1.0 - night * 0.6));
	float s = AT_CUBEMAP_PASS ? stylize_light : stylize;
	vec3 c = mix(h, styl, s);
	// 太阳
	if (LIGHT0_ENABLED && !AT_CUBEMAP_PASS) {
		float sd = distance(d, LIGHT0_DIRECTION);
		float disk = 1.0 - smoothstep(sun_size * 0.8, sun_size, sd);
		float halo = exp(-sd * 9.0) * 0.35 + exp(-sd * 2.5) * 0.12;
		c += sun_color.rgb * LIGHT0_ENERGY * (disk * 6.0 + halo) * (1.0 - overcast * 0.8);
	}
	// 星空（夜晚、晴天）
	if (night > 0.01 && up > 0.0 && !AT_CUBEMAP_PASS) {
		vec3 q = floor(d * 380.0);
		float st = hash(q);
		float tw = 0.6 + 0.4 * sin(TIME * (1.0 + st * 3.0) + st * 40.0);
		c += vec3(step(0.9975, st) * tw * night * star_k * (1.0 - overcast) * smoothstep(0.0, 0.3, up)) * 2.0;
		// v30：银河——一条倾斜的淡淡光带（两层噪声调制）
		vec3 gal_n = normalize(vec3(0.35, 0.25, 0.9));
		float band = exp(-pow(dot(d, gal_n) * 5.0, 2.0));
		float gn = fbm(d.xz / max(0.15, d.y) * 1.6) * 0.6 + fbm(d.xz * 8.0) * 0.4;
		c += vec3(0.55, 0.6, 0.85) * band * gn * 0.22 * night * (1.0 - overcast) * smoothstep(0.05, 0.4, up);
	}
	// v30：月亮（固定在太阳对面方位偏上，按月相画明暗界）
	if (night > 0.05 && !AT_CUBEMAP_PASS) {
		vec3 mdir = normalize(vec3(-0.45, 0.55, 0.7));
		float md = distance(d, mdir);
		float disk = 1.0 - smoothstep(0.028, 0.032, md);
		vec3 side = normalize(cross(mdir, vec3(0.0, 1.0, 0.0)));
		float lit = smoothstep(-0.2, 0.2, dot(d - mdir, side) / 0.03 * cos(moon_phase * TAU) + sin(moon_phase * TAU) * 0.8);
		float crater = fbm((d - mdir).xy * 180.0) * 0.25;
		c = mix(c, vec3(0.95, 0.93, 0.85) * (0.75 + crater) * mix(0.08, 1.0, lit), disk * night * (1.0 - overcast * 0.9));
		c += vec3(0.6, 0.65, 0.8) * exp(-md * 14.0) * 0.25 * night * (1.0 - overcast);
	}
	// v30：流星（每 ~9 秒一颗，随机方向，短拖尾）
	if (night > 0.3 && up > 0.15 && !AT_CUBEMAP_PASS) {
		float slot = floor(TIME / 9.0);
		float ph = fract(TIME / 9.0);
		if (ph < 0.12) {
			vec3 a0 = normalize(vec3(hash(vec3(slot, 1.0, 3.0)) * 2.0 - 1.0, 0.5 + hash(vec3(slot, 2.0, 5.0)) * 0.4, hash(vec3(slot, 7.0, 1.0)) * 2.0 - 1.0));
			vec3 dir = normalize(cross(a0, vec3(0.2, 1.0, 0.1)));
			float k = ph / 0.12;
			vec3 head = normalize(a0 + dir * k * 0.35);
			vec3 tail = normalize(a0 + dir * max(0.0, k - 0.18) * 0.35);
			vec3 seg = head - tail;
			float tt = clamp(dot(d - tail, seg) / max(dot(seg, seg), 1e-5), 0.0, 1.0);
			float dl = distance(d, tail + seg * tt);
			c += vec3(1.0, 0.95, 0.85) * (1.0 - smoothstep(0.0, 0.0025, dl)) * tt * (1.0 - k) * 3.0 * night * (1.0 - overcast);
		}
	}
	// v30：程序化云层（两层 FBM，随风向滚动；日落被太阳色染暖，夜里暗、被月光勾边）
	if (up > -0.02) {
		vec2 cp = d.xz / max(0.08, d.y + 0.05) * 0.35 + wind_dir * TIME * cloud_speed;
		float n1 = fbm(cp);
		float n2 = fbm(cp * 2.7 + vec2(3.1, 7.7) + wind_dir * TIME * cloud_speed * 1.6);
		float cov = mix(0.62, 0.3, cloud_cover);            // 覆盖越大阈值越低
		float dens = smoothstep(cov, cov + 0.25, n1 * 0.7 + n2 * 0.3) * smoothstep(-0.02, 0.18, up);
		// 光照：朝太阳一侧亮，底部暗
		float sun_side = LIGHT0_ENABLED ? clamp(dot(d, LIGHT0_DIRECTION) * 0.5 + 0.5, 0.0, 1.0) : 0.4;
		vec3 lit_col = mix(vec3(1.0), sun_color.rgb * 1.2, 0.35 + (1.0 - clamp(LIGHT0_DIRECTION.y * 3.0, 0.0, 1.0)) * 0.5);
		vec3 shade = mix(horizon_color.rgb * 0.55, vec3(0.62, 0.66, 0.74), 0.5);
		vec3 cc = mix(shade, lit_col, 0.35 + sun_side * 0.5 - n2 * 0.2);
		cc = mix(cc, vec3(0.1, 0.12, 0.18) + vec3(0.25, 0.28, 0.35) * smoothstep(0.5, 0.9, n2), night * 0.9);
		cc = mix(cc, vec3(0.55, 0.57, 0.6), overcast * 0.6);
		c = mix(c, cc, dens * (AT_CUBEMAP_PASS ? 0.5 : 0.9));
	}
	COLOR = c;
}
