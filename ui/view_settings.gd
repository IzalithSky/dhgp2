extends RefCounted

const PATH := "user://view.cfg"
const DEFAULT_FOV := 90.0
const DEFAULT_ZOOM_FOV := 22.5
const MIN_FOV := 5.0
const MAX_FOV := 160.0
const ZOOM_SECONDS := 0.15
const DEFAULT_JUMP_EFFECT := 40.0
const DEFAULT_LAND_EFFECT := 40.0
const BUS_TRIM := {"Master": 0.0, "Effects": 0.0, "Ambience": -13.0}

var normal_fov := DEFAULT_FOV
var zoom_fov := DEFAULT_ZOOM_FOV
var jump_effect := DEFAULT_JUMP_EFFECT
var land_effect := DEFAULT_LAND_EFFECT
var use_half_life := true
var half_life_path := ""
var dark_souls_path := ""
var lineage_path := ""
var volumes := {}


func load_saved() -> void:
	var config := ConfigFile.new()
	var saved := config.load(PATH) == OK
	for bus in BUS_TRIM:
		volumes[bus] = _read_number(config, bus, 100.0, 0.0, 100.0, "audio")
	if saved:
		normal_fov = _read_number(config, "normal_fov", DEFAULT_FOV, MIN_FOV, MAX_FOV)
		zoom_fov = minf(_read_number(config, "zoom_fov", DEFAULT_ZOOM_FOV, MIN_FOV, MAX_FOV), normal_fov)
		jump_effect = _read_number(config, "jump_effect", DEFAULT_JUMP_EFFECT, 0.0, 100.0)
		land_effect = _read_number(config, "land_effect", DEFAULT_LAND_EFFECT, 0.0, 100.0)
		var enabled: Variant = config.get_value("view", "use_half_life", true)
		use_half_life = enabled if enabled is bool else true
		var install: Variant = config.get_value("view", "half_life_path", "")
		half_life_path = install if install is String else ""
		var dark_souls: Variant = config.get_value("view", "dark_souls_path", "")
		dark_souls_path = dark_souls if dark_souls is String else ""
		var lineage: Variant = config.get_value("view", "lineage_path", "")
		lineage_path = lineage if lineage is String else ""


func save(normal: float, held: float, jump: float, land: float, half_life: bool, install: String,
		audio: Dictionary, dark_souls := "", lineage := "") -> Error:
	var config := ConfigFile.new()
	config.set_value("view", "normal_fov", normal)
	config.set_value("view", "zoom_fov", minf(normal, held))
	config.set_value("view", "jump_effect", jump)
	config.set_value("view", "land_effect", land)
	config.set_value("view", "use_half_life", half_life)
	config.set_value("view", "half_life_path", install)
	config.set_value("view", "dark_souls_path", dark_souls)
	config.set_value("view", "lineage_path", lineage)
	for bus in BUS_TRIM:
		config.set_value("audio", bus, audio[bus])
	var result := config.save(PATH)
	if result == OK:
		load_saved()
	return result


func apply_volume() -> void:
	for bus in BUS_TRIM:
		var index := AudioServer.get_bus_index(bus)
		var percent: float = volumes[bus]
		AudioServer.set_bus_mute(index, percent == 0)
		AudioServer.set_bus_volume_db(index, BUS_TRIM[bus] + linear_to_db(maxf(percent / 100.0, 0.0001)))


static func _read_number(config: ConfigFile, key: String, fallback: float, minimum: float, maximum: float,
		section := "view") -> float:
	var value: Variant = config.get_value(section, key, fallback)
	if (value is float or value is int) and is_finite(float(value)):
		return clampf(float(value), minimum, maximum)
	return fallback
