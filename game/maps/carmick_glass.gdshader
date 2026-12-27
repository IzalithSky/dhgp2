shader_type spatial;
render_mode unshaded, depth_draw_never;

uniform vec4 tint : source_color = vec4(0.28, 0.62, 0.75, 1.0);

varying vec2 panel_position;

void vertex() {
	panel_position = VERTEX.xy;
}

void fragment() {
	float seam_distance = abs(fract(panel_position.x / 5.0 + 0.5) - 0.5) * 5.0;
	float edge_distance = min(seam_distance, 13.0 - abs(panel_position.y));
	float antialias = max(fwidth(edge_distance), 0.001);
	float trim = 1.0 - smoothstep(0.022, 0.022 + antialias, edge_distance);
	float grazing = pow(1.0 - abs(dot(NORMAL, VIEW)), 3.0);
	ALBEDO = mix(tint.rgb, vec3(0.64, 0.83, 0.89), trim * 0.65);
	ALPHA = mix(0.065 + 0.14 * grazing, 0.48, trim);
}
