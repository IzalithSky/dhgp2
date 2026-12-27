shader_type spatial;

uniform sampler2D atlas : source_color, filter_linear_mipmap;
uniform sampler2D soil : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D turf : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D soil_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D turf_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float turf_coverage = 0.0;

varying vec2 world_xz;

float cell_value(vec2 cell) {
	return fract(sin(dot(cell, vec2(127.1, 311.7))) * 43758.5453);
}

float noise_at(vec2 coordinate) {
	vec2 cell = floor(coordinate);
	vec2 weight = smoothstep(vec2(0.0), vec2(1.0), fract(coordinate));
	return mix(
		mix(cell_value(cell), cell_value(cell + vec2(1.0, 0.0)), weight.x),
		mix(cell_value(cell + vec2(0.0, 1.0)), cell_value(cell + vec2(1.0)), weight.x),
		weight.y
	);
}

void vertex() {
	world_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	float patches = noise_at(world_xz * 0.36);
	float grass = smoothstep(0.25, 0.7, patches) * turf_coverage;
	vec2 ground_uv = world_xz * 0.33;
	vec3 earth = texture(soil, ground_uv).rgb;
	vec3 grass_color = texture(turf, ground_uv).rgb;
	vec3 base = mix(earth, grass_color, grass);
	float grain = noise_at(world_xz * 13.0);
	float close_detail = 1.0 - smoothstep(0.015, 0.15, length(fwidth(world_xz)));
	float damp = smoothstep(0.15, 0.6, noise_at(world_xz * 0.7 + vec2(14.0))) * (1.0 - grass);
	base *= mix(0.67, 1.18, patches) * mix(0.80, 1.17, mix(0.5, grain, close_detail));
	ALBEDO = mix(base, texture(atlas, UV).rgb, 0.18) * mix(1.0, 0.78, damp);
	NORMAL_MAP = mix(texture(soil_normal, ground_uv).rgb, texture(turf_normal, ground_uv).rgb, grass);
	NORMAL_MAP_DEPTH = 0.35;
	ROUGHNESS = mix(0.96, 0.68, damp);
}
