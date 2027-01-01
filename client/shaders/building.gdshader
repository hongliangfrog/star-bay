shader_type spatial;
// 程序化建筑外墙：按世界坐标生成窗格，夜间窗户随机点亮发光。
render_mode diffuse_lambert, specular_schlick_ggx;

uniform vec4 wall_color : source_color = vec4(0.9, 0.86, 0.8, 1.0);
uniform vec4 trim_color : source_color = vec4(0.75, 0.72, 0.68, 1.0);
uniform vec4 window_day : source_color = vec4(0.55, 0.70, 0.82, 1.0);
uniform vec4 window_night : source_color = vec4(1.0, 0.82, 0.52, 1.0);
uniform float night = 0.0;           // 0 白天 ~ 1 深夜
uniform float floor_h = 3.2;         // 层高
uniform float win_w = 2.2;           // 窗间距
uniform float glass = 0.0;           // 1 = 玻璃幕墙
uniform float seed = 0.0;
uniform float ground_floor_shop = 0.0; // 1 = 一层是大面积橱窗
uniform float building_height = 10.0;
uniform float base_y = 0.0;
uniform float lit_ratio = 0.55;
// v11：作息亮灯 / 倒角假高光 / 顶部 AO
uniform float hour = 20.0;
uniform float use_schedule = 1.0;
uniform float bevel = 1.0;
uniform float half_w = 5.0;          // 建筑半宽 / 半深（对象空间），用于检测转角
uniform float half_d = 5.0;

varying vec3 opos;

varying vec3 wpos;
varying vec3 wnorm;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32 + seed);
	return fract(p.x * p.y);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnorm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	opos = VERTEX;
}

void fragment() {
	vec3 n = normalize(wnorm);
	float y = wpos.y - base_y;
	// 顶面 / 底面：只用墙色
	if (abs(n.y) > 0.5) {
		ALBEDO = trim_color.rgb * 0.95;
		ROUGHNESS = 0.9;
	} else {
		float u = abs(n.x) > 0.5 ? wpos.z : wpos.x;
		float fl = floor(y / floor_h);
		float fy = fract(y / floor_h);
		float col = floor(u / win_w);
		float fx = fract(u / win_w);
		bool top_band = y > building_height - 0.6;
		bool shop = ground_floor_shop > 0.5 && fl < 0.5;
		// 窗户区域
		float wx0 = mix(0.22, 0.08, glass);
		float wy0 = mix(0.28, 0.1, glass);
		bool in_win = fx > wx0 && fx < 1.0 - wx0 && fy > wy0 && fy < 0.86;
		if (shop) {
			in_win = fy > 0.12 && fy < 0.78 && fx > 0.05 && fx < 0.95;
		}
		if (top_band || y < 0.25) {
			in_win = false;
		}
		vec3 base = wall_color.rgb;
		// 层间腰线
		if (fy < 0.06 && fl > 0.5) {
			base = trim_color.rgb;
		}
		if (top_band) {
			base = trim_color.rgb;
		}
		if (in_win) {
			float h = hash(vec2(col, fl) + seed);
			// v11：按作息亮灯——每扇窗有自己的开灯 / 关灯时刻（住宅 17.5~20.5 陆续亮，22~次日 1:30 陆续灭）
			float on_h = 17.5 + h * 3.0;
			float off_h = 22.0 + hash(vec2(fl, col) + seed * 1.7) * 3.5;
			float hr = hour < 6.0 ? hour + 24.0 : hour;
			float sched = (hr >= on_h && hr < off_h) ? 1.0 : 0.0;
			float lit = (use_schedule > 0.5 ? sched * step(0.15, h) : step(1.0 - lit_ratio, h)) * night;
			if (shop) {
				lit = night * 0.9 + 0.1;
			}
			vec3 dayc = window_day.rgb * (0.75 + 0.25 * h);
			// 天空反射的渐变
			dayc = mix(dayc, vec3(0.85, 0.92, 1.0), fy * 0.35);
			ALBEDO = mix(dayc, window_night.rgb * 0.4, night * 0.6);
			ROUGHNESS = 0.12;
			METALLIC = 0.2 + glass * 0.3;
			SPECULAR = 0.8;
			EMISSION = window_night.rgb * lit * (1.4 + h * 0.8);
		} else {
			// 轻微的竖向噪点，避免平涂感
			float g = hash(vec2(floor(u * 3.0), floor(y * 3.0))) * 0.04;
			ALBEDO = base * (0.97 + g) * mix(1.0, 0.9, glass);
			ROUGHNESS = mix(0.85, 0.35, glass);
			METALLIC = glass * 0.15;
		}
		// v11：地面接触 AO（墙根变暗）+ 顶部檐下阴影
		float ao = mix(0.72, 1.0, smoothstep(0.0, 1.4, y));
		ao *= mix(0.86, 1.0, smoothstep(0.0, 0.5, building_height - 0.6 - y));
		ALBEDO *= ao;
	}
	// v11：倒角假高光——转角 / 顶边附近提亮，弥补程序化方块的硬边
	if (bevel > 0.5) {
		float ex = half_w - abs(opos.x);
		float ez = half_d - abs(opos.z);
		float corner = 1.0 - smoothstep(0.0, 0.12, min(ex, ez));
		float top_edge = 1.0 - smoothstep(0.0, 0.1, abs(y - building_height) );
		float e = max(corner, top_edge * step(abs(n.y), 0.5));
		ALBEDO = mix(ALBEDO, ALBEDO * 1.18 + vec3(0.03), e * 0.6);
		ROUGHNESS = mix(ROUGHNESS, 0.55, e * 0.5);
	}
}
