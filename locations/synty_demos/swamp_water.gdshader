shader_type spatial;
render_mode cull_disabled;

uniform sampler2D ripples : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec2 world_uv;

void vertex() {
	world_uv = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	vec2 surface_uv = world_uv * 0.32;
	vec3 normal_a = texture(ripples, surface_uv + TIME * vec2(0.023, 0.011)).rgb;
	vec3 normal_b = texture(ripples, surface_uv * 0.58 - TIME * vec2(0.009, 0.017)).rgb;
	float fresnel = pow(1.0 - abs(dot(NORMAL, VIEW)), 3.0);
	ALBEDO = mix(vec3(0.08, 0.12, 0.09), vec3(0.32, 0.34, 0.24), fresnel);
	NORMAL_MAP = mix(normal_a, normal_b, 0.5);
	NORMAL_MAP_DEPTH = 0.45;
	ROUGHNESS = 0.28;
	SPECULAR = 0.55;
	ALPHA = mix(0.59, 0.92, fresnel);
}
