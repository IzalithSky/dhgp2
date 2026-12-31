extends RefCounted
## Optional, read-only client assets. All paths below the install are fixed here.

const Inventory = preload("res://game/inventory.gd")
const Model = preload("res://game/goldsrc_model.gd")
const WEAPONS := ["", "357", "shotgun", "crowbar", "crossbow"]
const PICKUPS := ["", "w_357ammobox", "w_shotbox", "w_crossbow_clip"]
const SEQUENCES := [
	[],
	["idle1", "draw", "fire1", "reload"],
	["sm_idle", "draw", "shoot", "start_reload", "reload", "pump"],
	["idle1", "draw", "attack1miss", "attack2", "attack3", "attack1", "attack2hit", "attack3hit"],
	["idle1", "idle2", "draw1", "draw2", "fire1", "fire3", "reload"],
]

var directory: String
var models: Dictionary[String, Model] = {}
var sounds: Dictionary[String, AudioStreamWAV] = {}


static func find_install() -> String:
	if OS.has_environment("DHGP2_PLACEHOLDERS"):
		return ""
	if OS.has_environment("DHGP2_HALF_LIFE"):
		return _valve_dir(OS.get_environment("DHGP2_HALF_LIFE"))
	var home := OS.get_environment("HOME")
	var roots: Array[String] = []
	if OS.get_name() == "Windows":
		roots.append(OS.get_environment("ProgramFiles(x86)").path_join("Steam"))
	elif not home.is_empty():
		for folder in [".steam/steam", ".local/share/Steam", ".var/app/com.valvesoftware.Steam/data/Steam",
				"Library/Application Support/Steam"]:
			roots.append(home.path_join(folder))
	for root in roots:
		var libraries := [root]
		var file := FileAccess.open(root.path_join("steamapps/libraryfolders.vdf"), FileAccess.READ)
		if file:
			while not file.eof_reached():
				var line := file.get_line().strip_edges()
				if line.begins_with('"path"'):
					var path := line.trim_prefix('"path"').strip_edges().trim_prefix('"').trim_suffix('"')
					libraries.append(path.replace("\\\\", "/"))
		for library: String in libraries:
			var result := _valve_dir(library.path_join("steamapps/common/Half-Life"))
			if not result.is_empty():
				return result
	return ""


static func _valve_dir(install: String) -> String:
	if not install.is_absolute_path():
		return ""
	var root := install.replace("\\", "/").trim_suffix("/")
	var valve := root if root.get_file() == "valve" else root.path_join("valve")
	return valve if DirAccess.dir_exists_absolute(valve.path_join("models")) else ""


func _init(valve: String) -> void:
	directory = valve
	# Decode the animated meshes once, outside combat and weapon switching.
	for slot in range(1, WEAPONS.size()):
		_model("v_" + WEAPONS[slot], SEQUENCES[slot])


func _model(stem: String, sequences := []) -> Model:
	if not models.has(stem):
		var model := Model.new()
		var path := directory.path_join("models/" + stem + ".mdl")
		models[stem] = model if model.parse(path, sequences) else null
	return models[stem]


func view_model(slot: int) -> Model:
	return models["v_" + WEAPONS[slot]]


func held_model(slot: int, muzzle: Vector3) -> MeshInstance3D:
	var model := _model("p_" + WEAPONS[slot])
	if not model:
		return null
	# The player models are posed against the original player's arm skeleton.
	# Rotate the lowered barrel forward and place its tip on our own muzzle.
	var held := MeshInstance3D.new()
	held.mesh = model.mesh
	held.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	held.basis = (Model.AXES * Basis(Vector3.UP, -1.22)).scaled(Vector3.ONE * 0.03)
	var box := held.transform * model.mesh.get_aabb()
	held.position = muzzle - Vector3(box.get_center().x, box.get_center().y, box.position.z)
	return held


func bolt() -> Node3D:
	if not view_model(4):
		return null
	var model := _model("crossbow_bolt")
	if not model:
		return null
	# Rotate the parent with velocity. Keep the model's +X tip on the swept point.
	var flight := Node3D.new()
	var shaft := MeshInstance3D.new()
	shaft.mesh = model.mesh
	shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shaft.basis = Model.AXES.scaled(Vector3.ONE * 0.03)
	shaft.position.z = model.mesh.get_aabb().end.x * 0.03
	flight.add_child(shaft)
	return flight


func pickup(kind: int, floor_offset: float) -> MeshInstance3D:
	var weapon := Inventory.weapon_type(kind)
	var model := _model("w_" + WEAPONS[weapon] if weapon else PICKUPS[kind])
	if not model:
		return null
	var item := MeshInstance3D.new()
	item.mesh = model.mesh
	item.basis = Basis(Vector3.UP, PI) * Model.AXES
	var box := item.transform * model.mesh.get_aabb()
	var length := 0.85 if weapon >= 2 else 0.43
	var factor := length / maxf(box.size.x, box.size.z)
	item.scale = Vector3.ONE * factor
	item.position = -Vector3(box.get_center().x, box.position.y, box.get_center().z) * factor
	item.position.y -= floor_offset
	return item


func sound(stem: String) -> AudioStreamWAV:
	if not sounds.has(stem):
		var path := directory.path_join("sound/" + stem + ".wav")
		var file := FileAccess.open(path, FileAccess.READ)
		var stream: AudioStreamWAV
		if file and file.get_length() >= 44 and file.get_length() <= 1048576:
			var bytes := file.get_buffer(file.get_length())
			if bytes.slice(0, 4).get_string_from_ascii() == "RIFF" and bytes.decode_u32(4) + 8 == bytes.size() \
					and bytes.slice(8, 12).get_string_from_ascii() == "WAVE":
				stream = AudioStreamWAV.load_from_buffer(bytes)
		sounds[stem] = stream
	return sounds[stem]
