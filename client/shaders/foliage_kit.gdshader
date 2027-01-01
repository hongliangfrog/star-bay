shader_type spatial;
// v26 套件植被：Kenney Nature 纯色材质 → 风动（按顶点高度加权，树干几乎不动）+ 季节色调 + 积雪 + 背光透射 + 顶部高光渐变。
render_mode diffuse_burley, cull_disabled;

uniform vec4 base_color : source_color = vec4(0.3, 0.7, 0.4, 1.0);
uniform vec4 season_tint : source_color = vec4(1.0);
uniform float wind = 0.3;
uniform float sway_k = 1.0;
uniform float leaf = 1.0;
uniform float snow = 0.0;

varying float vh;
varying vec3 wn;

void vertex() {
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float h = max(0.0, wp.y - origin.y);
	vh = h;
	float k = clamp(h * 0.12, 0.0, 1.0) * sway_k;
	float t = TIME * (1.1 + wind * 1.2);
	float s = sin(t + origin.x * 0.21 + origin.z * 0.17) * (0.1 + wind * 0.35);
	float flutter = sin(t * 3.7 + wp.x * 1.3 + wp.y * 2.1) * 0.03 * leaf * (0.4 + wind);
	// 在世界空间偏移，再换回模型空间（MultiMesh 实例有缩放与旋转）
	vec3 off = vec3(s + flutter, 0.0, s * 0.6 + flutter * 0.7) * k;
	VERTEX += (inverse(MODEL_MATRIX) * vec4(off, 0.0)).xyz;
}

void fragment() {
	vec3 c = base_color.rgb;
	// 风格化：Kenney 原色偏青，往小镇色板的暖绿靠拢
	if (leaf > 0.5) {
		c = mix(c, c * vec3(1.15, 1.0, 0.7), 0.45);
		c *= season_tint.rgb;
		// 自上而下的明暗渐变（树冠顶部更亮）
		c *= mix(0.78, 1.12, clamp(vh * 0.09, 0.0, 1.0));
	}
	float up = clamp(normalize(wn).y, 0.0, 1.0);
	c = mix(c, vec3(0.94, 0.96, 1.0), snow * smoothstep(0.4, 0.8, up) * leaf);
	ALBEDO = c;
	ROUGHNESS = 0.85;
	BACKLIGHT = leaf > 0.5 ? c * 0.35 : vec3(0.0);
}
