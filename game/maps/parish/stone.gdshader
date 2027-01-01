shader_type spatial;
render_mode cull_disabled, specular_disabled;

uniform sampler2D diffuse : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D lighting : hint_default_white, filter_linear_mipmap, repeat_disable;
uniform bool cutout;
uniform bool decal;

void fragment() {
	vec4 texel = texture(diffuse, UV);
	if ((cutout && texel.a < 0.42) || (decal && texel.a * COLOR.a < 0.28)) {
		discard;
	}
	vec3 bounce = texture(lighting, UV2).rgb;
	vec3 stone = texel.rgb * mix(vec3(1.0), COLOR.rgb, 0.6);
	ALBEDO = stone * (0.58 + 0.84 * bounce);
	EMISSION = stone * bounce * 0.42;
	ROUGHNESS = 1.0;
}
