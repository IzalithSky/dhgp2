extends RefCounted

const PATH := "user://view.cfg"
const DEFAULT_FOV := 90.0
const DEFAULT_ZOOM_FOV := 22.5
const MIN_FOV := 5.0
const MAX_FOV := 160.0
const ZOOM_SECONDS := 0.15
const DEFAULT_JUMP_EFFECT := 40.0
const DEFAULT_LAND_EFFECT := 40.0

var normal_fov := DEFAULT_FOV
var zoom_fov := DEFAULT_ZOOM_FOV
var jump_effect := DEFAULT_JUMP_EFFECT
var land_effect := DEFAULT_LAND_EFFECT
var use_half_life := true


func load_saved() -> void:
	var config := ConfigFile.new()
	if config.load(PATH) == OK:
		normal_fov = _read_number(config, "normal_fov", DEFAULT_FOV, MIN_FOV, MAX_FOV)
		zoom_fov = minf(_read_number(config, "zoom_fov", DEFAULT_ZOOM_FOV, MIN_FOV, MAX_FOV), normal_fov)
		jump_effect = _read_number(config, "jump_effect", DEFAULT_JUMP_EFFECT, 0.0, 100.0)
		land_effect = _read_number(config, "land_effect", DEFAULT_LAND_EFFECT, 0.0, 100.0)
		var enabled: Variant = config.get_value("view", "use_half_life", true)
		use_half_life = enabled if enabled is bool else true


func save(normal: float, held: float, jump: float, land: float, half_life := true) -> Error:
	var config := ConfigFile.new()
	config.set_value("view", "normal_fov", normal)
	config.set_value("view", "zoom_fov", minf(normal, held))
	config.set_value("view", "jump_effect", jump)
	config.set_value("view", "land_effect", land)
	config.set_value("view", "use_half_life", half_life)
	var result := config.save(PATH)
	if result == OK:
		load_saved()
	return result


static func _read_number(config: ConfigFile, key: String, fallback: float, minimum: float, maximum: float) -> float:
	var value: Variant = config.get_value("view", key, fallback)
	if (value is float or value is int) and is_finite(float(value)):
		return clampf(float(value), minimum, maximum)
	return fallback
