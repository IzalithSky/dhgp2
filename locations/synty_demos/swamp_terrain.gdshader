shader_type spatial;

uniform sampler2D mud : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D moss : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_debris : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_rocks : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D bones : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dense_bones : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D debris_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool painted_detail = false;

varying vec3 extra_paint;

void vertex() {
	extra_paint = CUSTOM0.rgb;
}

void fragment() {
	vec2 base_uv = UV * 0.83;
	vec3 soil = texture(mud, base_uv).rgb;
	vec3 turf = texture(grass, base_uv).rgb;
	vec3 moss_color = texture(moss, UV * 0.55).rgb;
	vec3 rock_color = texture(rock, UV * 0.58).rgb;
	if (painted_detail) {
		// Each vertex carries the dominant layer from the source heightfield.
		// Interpolate the weights so transitions follow the painted shoreline.
		float mud_weight = max(0.0, 1.0 - dot(COLOR, vec4(1.0)) - dot(extra_paint, vec3(1.0)));
		vec2 debris_uv = UV * 0.67;
		ALBEDO = soil * mud_weight
			+ turf * COLOR.r + moss_color * COLOR.g + rock_color * COLOR.b
			+ texture(mud_debris, debris_uv).rgb * COLOR.a
			+ texture(mud_rocks, debris_uv).rgb * extra_paint.r
			+ texture(bones, debris_uv).rgb * extra_paint.g
			+ texture(dense_bones, debris_uv).rgb * extra_paint.b;
		vec3 neutral_normal = vec3(0.5, 0.5, 1.0);
		NORMAL_MAP = neutral_normal
			+ (texture(mud_normal, base_uv).rgb - neutral_normal) * (mud_weight + extra_paint.r)
			+ (texture(grass_normal, base_uv).rgb - neutral_normal) * COLOR.r
			+ (texture(debris_normal, debris_uv).rgb - neutral_normal) * COLOR.a;
		NORMAL_MAP_DEPTH = 0.35;
	} else {
		vec3 ground = mix(soil, turf, COLOR.r);
		ground = mix(ground, moss_color, COLOR.g);
		ALBEDO = mix(ground, rock_color, COLOR.b);
	}
	ROUGHNESS = 0.94;
}
