shader_type spatial;
// v36 彩虹：大半径圆环（TorusMesh 的一半露在地平线上），按环的径向位置取七色；加法混合、无光照、边缘柔化。
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

uniform float alpha = 0.0;
varying float radial;

void vertex() {
	// TorusMesh：环截面在 XY 平面内绕环心；用顶点到环中心线的距离近似径向位置
	float r = length(VERTEX.xz);
	radial = r;
}

vec3 spectrum(float t) {
	// t: 0 内侧（紫）→ 1 外侧（红）
	vec3 c = vec3(0.0);
	c += vec3(0.55, 0.2, 0.85) * smoothstep(0.0, 0.14, t) * (1.0 - smoothstep(0.14, 0.28, t));
	c += vec3(0.2, 0.35, 1.0) * smoothstep(0.14, 0.28, t) * (1.0 - smoothstep(0.28, 0.42, t));
	c += vec3(0.2, 0.85, 0.95) * smoothstep(0.28, 0.42, t) * (1.0 - smoothstep(0.42, 0.56, t));
	c += vec3(0.3, 0.95, 0.3) * smoothstep(0.42, 0.56, t) * (1.0 - smoothstep(0.56, 0.7, t));
	c += vec3(1.0, 0.95, 0.25) * smoothstep(0.56, 0.7, t) * (1.0 - smoothstep(0.7, 0.84, t));
	c += vec3(1.0, 0.55, 0.15) * smoothstep(0.7, 0.84, t) * (1.0 - smoothstep(0.84, 0.95, t));
	c += vec3(1.0, 0.2, 0.15) * smoothstep(0.84, 0.95, t) * (1.0 - smoothstep(0.95, 1.0, t));
	return c;
}

uniform float inner = 180.0;
uniform float outer = 200.0;

void fragment() {
	float t = clamp((radial - inner) / (outer - inner), 0.0, 1.0);
	float edge = smoothstep(0.0, 0.08, t) * (1.0 - smoothstep(0.92, 1.0, t));
	ALBEDO = spectrum(t) * alpha * edge * 0.55;
}
