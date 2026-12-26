extends RefCounted

const PATH := "user://view.cfg"
const DEFAULT_FOV := 90.0
const DEFAULT_ZOOM_FOV := 22.5
const MIN_FOV := 5.0
const MAX_FOV := 160.0
const ZOOM_SECONDS := 0.15

var normal_fov := DEFAULT_FOV
var zoom_fov := DEFAULT_ZOOM_FOV


func load_saved() -> void:
	var config := ConfigFile.new()
	if config.load(PATH) == OK:
		normal_fov = _angle(config.get_value("view", "normal_fov", DEFAULT_FOV), DEFAULT_FOV)
		zoom_fov = minf(_angle(config.get_value("view", "zoom_fov", DEFAULT_ZOOM_FOV), DEFAULT_ZOOM_FOV), normal_fov)


func save(normal: float, held: float) -> Error:
	var config := ConfigFile.new()
	config.set_value("view", "normal_fov", normal)
	config.set_value("view", "zoom_fov", minf(normal, held))
	var result := config.save(PATH)
	if result == OK:
		load_saved()
	return result


static func _angle(value: Variant, fallback: float) -> float:
	if (value is float or value is int) and is_finite(float(value)):
		return clampf(float(value), MIN_FOV, MAX_FOV)
	return fallback
