shader_type spatial;
render_mode cull_disabled;

uniform sampler2D leaves : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D bark : source_color, filter_linear_mipmap_anisotropic, repeat_enable;

void fragment() {
	vec4 trunk = texture(bark, UV);
	vec4 canopy = texture(leaves, UV);
	float leaf_coverage = step(0.5, COLOR.b);
	ALBEDO = mix(trunk.rgb, canopy.rgb, leaf_coverage);
	ALPHA = mix(1.0, canopy.a, leaf_coverage);
	ALPHA_SCISSOR_THRESHOLD = 0.45;
	ROUGHNESS = 0.85;
}
