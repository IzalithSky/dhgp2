shader_type spatial;

uniform sampler2D chrome_map : source_color, filter_linear_mipmap, repeat_disable;

void fragment() {
	// Studio chrome skins are sphere maps, with no ordinary texture coordinates.
	ALBEDO = texture(chrome_map, vec2(0.5) + NORMAL.xy * vec2(0.495, -0.495)).rgb;
	ROUGHNESS = 0.65;
}
