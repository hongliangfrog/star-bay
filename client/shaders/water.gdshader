shader_type spatial;
// 湖面：法线波纹 + 菲涅尔。
render_mode diffuse_lambert, specular_schlick_ggx;

uniform vec4 deep : source_color = vec4(0.16, 0.42, 0.58, 1.0);
uniform vec4 shallow : source_color = vec4(0.40, 0.72, 0.80, 1.0);

void fragment() {
	vec2 uv = UV * 18.0;
	float t = TIME * 0.6;
	float w1 = sin(uv.x * 1.3 + t) * cos(uv.y * 1.1 - t * 0.8);
	float w2 = sin(uv.x * 2.7 - t * 1.3 + uv.y * 1.9);
	NORMAL_MAP = normalize(vec3(w1 * 0.25 + 0.5, w2 * 0.25 + 0.5, 1.0));
	NORMAL_MAP_DEPTH = 0.6;
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	ALBEDO = mix(deep.rgb, shallow.rgb, 0.4 + 0.3 * w1) + fres * 0.25;
	ROUGHNESS = 0.05;
	METALLIC = 0.1;
	SPECULAR = 0.9;
}
