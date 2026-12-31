shader_type spatial;
render_mode unshaded, depth_draw_never;

void fragment() {
	vec2 point = UV * 2.0 - 1.0;
	float angle = atan(point.y, point.x + 0.00001);
	float radius = length(point);
	float edge = radius + 0.07 * sin(angle * 5.0) + 0.05 * sin(angle * 9.0 + 1.0);
	float core = 1.0 - smoothstep(0.24, 0.36, edge);
	float chipped = 1.0 - smoothstep(0.42, 0.78, edge);
	ALBEDO = mix(vec3(0.19, 0.16, 0.13), vec3(0.024, 0.019, 0.016), core);
	ALPHA = max(core * 0.91, chipped * 0.59);
}
