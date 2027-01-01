shader_type spatial;
// v28 海草：顶点随水流摇摆（越往上幅度越大，每株相位不同），双面，底部深绿顶部黄绿。
render_mode cull_disabled, diffuse_burley;

uniform float sway = 0.4;
uniform vec4 base_col : source_color = vec4(0.1, 0.35, 0.18, 1.0);
uniform vec4 tip_col : source_color = vec4(0.5, 0.75, 0.3, 1.0);

void vertex() {
	vec3 o = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float k = clamp(VERTEX.y / 2.2, 0.0, 1.0);
	float ph = o.x * 0.7 + o.z * 0.9;
	VERTEX.x += sin(TIME * 1.3 + ph) * sway * k * k;
	VERTEX.z += cos(TIME * 1.1 + ph * 1.3) * sway * 0.6 * k * k;
}

void fragment() {
	ALBEDO = mix(base_col.rgb, tip_col.rgb, 1.0 - UV.y);
	ROUGHNESS = 0.7;
	BACKLIGHT = vec3(0.2, 0.4, 0.15);
}
