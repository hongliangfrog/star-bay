shader_type spatial;
// v26 套件模型通用着色器（Kenney / KayKit 的 colormap 图集模型）：
//  - 墙面重着色：贴图里低饱和的浅色（外墙）乘上色板墙色 → 同一模型每栋颜色不同，且与小镇色板统一
//  - 车漆重着色：高饱和的车身色换成指定色相（保留明暗）
//  - 夜间窗户：蓝灰玻璃色按世界坐标分格随机点亮，按作息开关（与 building.gdshader 一致）
//  - 湿润 / 积雪 / 墙根 AO
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 wall_tint : source_color = vec4(1.0);
uniform float wall_k = 0.0;          // 0 = 不重着色，1 = 完全乘墙色
uniform vec4 paint : source_color = vec4(0.85, 0.3, 0.3, 1.0);
uniform float paint_k = 0.0;         // 车漆重着色
uniform float night = 0.0;
uniform float hour = 12.0;
uniform float windows = 0.0;         // 1 = 启用夜间窗户
uniform float seed = 0.0;
uniform float win_cell = 1.6;        // 窗格尺寸（米，世界坐标分格）
uniform vec4 window_night : source_color = vec4(1.0, 0.8, 0.5, 1.0);
uniform float shop_lit = 0.0;        // 商铺：底层整层亮
uniform float wet = 0.0;
uniform float snow = 0.0;
uniform float base_y = 0.0;
uniform float rough = 0.8;

varying vec3 wpos;
varying vec3 wnorm;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32 + seed);
	return fract(p.x * p.y);
}

vec3 rgb2hsv(vec3 c) {
	vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	float e = 1.0e-10;
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + e)), d / (q.x + e), q.x);
}

vec3 hsv2rgb(vec3 c) {
	vec3 p = abs(fract(c.xxx + vec3(0.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0);
	return c.z * clamp(p - 1.0, 0.0, 1.0);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnorm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 t = texture(albedo_tex, UV).rgb;
	vec3 hsv = rgb2hsv(t);
	vec3 c = t;
	float r = rough;
	vec3 n = normalize(wnorm);
	// 玻璃：偏蓝（b 明显高于 r）且偏暗，或高饱和的天蓝
	float blue = t.b - t.r;
	bool glass = (blue > 0.035 && hsv.z < 0.42 && hsv.y > 0.08) || (blue > 0.2 && hsv.y > 0.3);
	if (wall_k > 0.0 && !glass && hsv.y < 0.16 && hsv.z > 0.55) {
		c = mix(t, t * wall_tint.rgb * 1.08, wall_k);
	}
	if (paint_k > 0.0 && hsv.y > 0.35 && hsv.z > 0.3 && !glass) {
		vec3 ph = rgb2hsv(paint.rgb);
		c = mix(c, hsv2rgb(vec3(ph.x, ph.y, clamp(hsv.z * ph.z / 0.8, 0.0, 1.0))), paint_k);
		r = 0.35;
	}
	vec3 emit = vec3(0.0);
	if (glass) {
		r = 0.12;
		METALLIC = 0.25;
		SPECULAR = 0.8;
		if (windows > 0.5 && abs(n.y) < 0.4) {
			float u = abs(n.x) > 0.5 ? wpos.z : wpos.x;
			vec2 cell = vec2(floor(u / win_cell), floor((wpos.y - base_y) / (win_cell * 1.9)));
			float h = hash(cell + seed);
			float on_h = 17.5 + h * 3.0;
			float off_h = 22.0 + hash(cell.yx + seed * 1.7) * 3.5;
			float hr = hour < 6.0 ? hour + 24.0 : hour;
			float lit = ((hr >= on_h && hr < off_h) ? 1.0 : 0.0) * step(0.2, h) * night;
			if (shop_lit > 0.5 && wpos.y - base_y < 3.6) {
				lit = night * 0.9 + 0.1 * night;
			}
			c = mix(c, c * 0.6, night * 0.5);
			emit = window_night.rgb * lit * (1.3 + h * 0.9);
		}
	}
	// 墙根 AO
	float y = wpos.y - base_y;
	c *= mix(0.8, 1.0, smoothstep(0.0, 1.2, y));
	// 积雪（朝上的面）/ 湿润
	c = mix(c, vec3(0.93, 0.95, 1.0), snow * smoothstep(0.6, 0.9, n.y));
	ALBEDO = c * mix(1.0, 0.8, wet);
	ROUGHNESS = mix(r, 0.2, wet * 0.8);
	EMISSION = emit;
}
