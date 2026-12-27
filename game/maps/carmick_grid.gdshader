shader_type spatial;
render_mode world_vertex_coords;

uniform vec4 base_color : source_color = vec4(1.0);
uniform float roughness : hint_range(0.0, 1.0) = 0.9;

varying vec3 world_position;
varying vec3 world_normal;

void vertex() {
	world_position = VERTEX;
	world_normal = NORMAL;
}

float grid(float spacing, float half_width, vec3 footprint, vec3 weights) {
	vec3 distance_to_line = abs(fract(world_position / spacing + 0.5) - 0.5) * spacing;
	vec3 lines = 1.0 - smoothstep(vec3(0.0), footprint, max(distance_to_line - half_width, vec3(0.0)));
	lines *= min(vec3(1.0), (2.0 * half_width) / footprint);
	lines *= 1.0 - smoothstep(vec3(spacing * 0.22), vec3(spacing * 0.48), footprint);
	vec3 projections = max(lines.yzx, lines.zxy);
	return dot(projections, weights);
}

void fragment() {
	vec3 footprint = max(fwidth(world_position), vec3(0.0001));
	vec3 weights = pow(abs(normalize(world_normal)), vec3(8.0));
	weights /= dot(weights, vec3(1.0));
	float minor = grid(1.0, 0.014, footprint, weights);
	float major = grid(5.0, 0.038, footprint, weights);
	float contrast = max(minor * 0.54, major * 0.76);
	ALBEDO = mix(base_color.rgb, base_color.rgb * 0.22, contrast);
	ROUGHNESS = roughness;
}
