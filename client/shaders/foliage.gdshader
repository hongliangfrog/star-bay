shader_type spatial;
// 树冠：顶点随风摆动（按高度加权），季节色（MultiMesh 实例色）。
render_mode diffuse_lambert;

uniform float wind = 0.3;
uniform vec4 season_tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float snow = 0.0;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float sway = sin(TIME * (1.2 + wind) + wp.x * 0.15 + wp.z * 0.11) * (0.08 + wind * 0.25);
	float k = clamp(VERTEX.y, 0.0, 2.0) * 0.5;
	VERTEX.x += sway * k;
	VERTEX.z += sway * 0.6 * k;
}

void fragment() {
	vec3 c = COLOR.rgb * season_tint.rgb;
	float top = clamp(NORMAL.y, 0.0, 1.0);
	c = mix(c, vec3(0.95, 0.97, 1.0), snow * top);
	ALBEDO = c;
	ROUGHNESS = 0.85;
	BACKLIGHT = vec3(0.25, 0.3, 0.1);
}
