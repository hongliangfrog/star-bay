shader_type spatial;
// v30 蝴蝶：一张四边形 = 两片翅膀；顶点按 |x| 做"拍翅"（绕中轴上下折），每只相位不同（INSTANCE_ID）。
render_mode cull_disabled, unshaded;

varying vec4 col;

void vertex() {
	float ph = float(INSTANCE_ID) * 1.7;
	float flap = sin(TIME * 14.0 + ph) * 0.9;
	// QuadMesh 在 XY 平面：先放平到 XZ（身体沿 Z），再让两侧翅膀绕 Z 轴上下折
	vec3 v = vec3(VERTEX.x, 0.0, VERTEX.y);
	float side = sign(v.x);
	float ax = abs(v.x);
	v.x = side * ax * cos(flap);
	v.y = ax * sin(flap);
	VERTEX = v;
	col = COLOR;
}

void fragment() {
	// 翅膀形状：两片圆翅（UV 以中心为原点），中间留细身体
	vec2 uv = UV * 2.0 - 1.0;
	float wing = step(length(vec2(abs(uv.x) - 0.5, uv.y * 1.2)), 0.55);
	float body = step(abs(uv.x), 0.06) * step(abs(uv.y), 0.7);
	if (wing + body < 0.5) {
		discard;
	}
	vec3 c = mix(col.rgb, vec3(0.08), body);
	// 翅膀边缘深色描边 + 圆点花纹
	float edge = smoothstep(0.42, 0.55, length(vec2(abs(uv.x) - 0.5, uv.y * 1.2)));
	c = mix(c, c * 0.35, edge * (1.0 - body));
	float dotp = step(length(vec2(abs(uv.x) - 0.62, uv.y * 1.2 - 0.15)), 0.1);
	c = mix(c, vec3(1.0), dotp * (1.0 - body) * 0.8);
	ALBEDO = c;
}
