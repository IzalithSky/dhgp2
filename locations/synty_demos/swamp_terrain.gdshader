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
uniform sampler2D paint_0 : filter_linear_mipmap, repeat_disable;
uniform sampler2D paint_1 : filter_linear_mipmap, repeat_disable;
uniform vec4 paint_uv;
uniform bool use_ground_paint = false;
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
	if (use_ground_paint || painted_detail) {
		vec4 layers;
		vec3 details;
		float grass_weight;
		if (use_ground_paint) {
			// The masks cover the whole landscape, including its shared tile edges.
			vec2 mask_uv = UV * paint_uv.xy + paint_uv.zw;
			layers = texture(paint_0, mask_uv);
			details = texture(paint_1, mask_uv).rgb;
			float weight = dot(layers, vec4(1.0)) + dot(details, vec3(1.0));
			layers /= max(1.0, weight);
			details /= max(1.0, weight);
			grass_weight = max(0.0, 1.0 - weight);
		} else {
			// Previously generated scenes stored the paint at mesh vertices.
			layers = vec4(COLOR.gba, extra_paint.r);
			details = vec3(extra_paint.gb, max(0.0, 1.0 - dot(COLOR, vec4(1.0)) - dot(extra_paint, vec3(1.0))));
			grass_weight = COLOR.r;
		}
		vec2 debris_uv = UV * 0.67;
		ALBEDO = soil * details.b + turf * grass_weight + moss_color * layers.r + rock_color * layers.g
			+ texture(mud_debris, debris_uv).rgb * layers.b
			+ texture(mud_rocks, debris_uv).rgb * layers.a
			+ texture(bones, debris_uv).rgb * details.r
			+ texture(dense_bones, debris_uv).rgb * details.g;
		vec3 neutral_normal = vec3(0.5, 0.5, 1.0);
		NORMAL_MAP = neutral_normal
			+ (texture(mud_normal, base_uv).rgb - neutral_normal) * (details.b + layers.a)
			+ (texture(grass_normal, base_uv).rgb - neutral_normal) * grass_weight
			+ (texture(debris_normal, debris_uv).rgb - neutral_normal) * layers.b;
		NORMAL_MAP_DEPTH = 0.35;
	} else {
		vec3 ground = mix(soil, turf, COLOR.r);
		ground = mix(ground, moss_color, COLOR.g);
		ALBEDO = mix(ground, rock_color, COLOR.b);
	}
	ROUGHNESS = 0.94;
}
