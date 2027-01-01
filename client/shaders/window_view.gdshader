shader_type spatial;
// v26 室内窗景：用 HDRI 全景做"窗外"（按视线方向采样 → 有视差，走动时景色跟着变），
// 叠加窗框阴影和玻璃反光；白天发天光、夜晚只剩一点城市灯光。不需要真实的室外几何。
render_mode unshaded, cull_back;

uniform sampler2D view_tex : source_color, filter_linear;
uniform float energy = 1.0;          // 按时段（白天 1，夜 0.15）
uniform float norm = 0.26;           // HDRI 亮度归一化（同 environment_ctl.HDRI_NORM）
uniform vec4 night_tint : source_color = vec4(0.25, 0.3, 0.5, 1.0);
uniform float night = 0.0;
uniform float yaw = 0.0;             // 窗朝向（弧度），让不同墙上的窗看到不同方向

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 d = normalize(wpos - CAMERA_POSITION_WORLD);
	// 往上抬一点，让窗外多看到天空和远处的楼
	d.y = d.y * 0.6 + 0.08;
	d = normalize(d);
	float u = atan(d.x, -d.z) / (2.0 * PI) + 0.5 + yaw / (2.0 * PI);
	float v = acos(clamp(d.y, -1.0, 1.0)) / PI;
	vec3 c = texture(view_tex, vec2(fract(u), v)).rgb * norm;
	c = c / (1.0 + c * 0.35);
	// 夜晚：暗蓝 + 随机窗灯点点
	vec2 cell = floor(vec2(u * 180.0, v * 90.0));
	float lit = step(0.93, fract(sin(dot(cell, vec2(12.9898, 78.233))) * 43758.5453)) * step(0.5, v);
	c = mix(c, night_tint.rgb * 0.25 + vec3(1.0, 0.8, 0.5) * lit * 0.9, night);
	// 玻璃边缘反光
	float edge = pow(1.0 - abs(UV.y - 0.5) * 2.0, 0.3);
	ALBEDO = c * energy * mix(0.85, 1.0, edge) + vec3(0.04) * (1.0 - edge);
}
