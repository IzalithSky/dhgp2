extends RefCounted
## Optional, read-only client assets. All paths below the install are fixed here.

const Inventory = preload("res://game/inventory.gd")
const Model = preload("res://game/goldsrc_model.gd")
const WEAPONS := ["", "357", "shotgun", "crowbar", "crossbow"]
const PICKUPS := ["", "w_357ammobox", "w_shotbox", "w_crossbow_clip"]
# The 640 HUD atlases contain the original weapon and ammo pickup images.
const WEAPON_ICONS := [Vector3i.ZERO, Vector3i(1, 0, 90), Vector3i(1, 0, 180),
	Vector3i(1, 0, 0), Vector3i(2, 0, 0)]
const AMMO_ICONS := [Vector3i.ZERO, Vector3i(7, 24, 72), Vector3i(7, 72, 72), Vector3i(7, 96, 72)]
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
var hud_atlases: Dictionary[int, Image] = {}
var hud_icons: Dictionary[Vector2i, Texture2D] = {}


static func find_install(configured := "") -> String:
	if OS.has_environment("DHGP2_PLACEHOLDERS"):
		return ""
	if not configured.is_empty():
		return valve_dir(configured)
	if OS.has_environment("DHGP2_HALF_LIFE"):
		return valve_dir(OS.get_environment("DHGP2_HALF_LIFE"))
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
			var result := valve_dir(library.path_join("steamapps/common/Half-Life"))
			if not result.is_empty():
				return result
	return ""


static func valve_dir(install: String) -> String:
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
	var stem := "w_medkit"
	if weapon:
		stem = "w_" + WEAPONS[weapon]
	elif kind != Inventory.MEDKIT:
		stem = PICKUPS[kind]
	var model := _model(stem)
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


func inventory_icon(item: int, equipped: bool) -> Texture2D:
	if item == Inventory.MEDKIT:
		return null
	var key := Vector2i(item, int(equipped))
	if not hud_icons.has(key):
		var weapon := Inventory.weapon_type(item)
		var icon: Vector3i = WEAPON_ICONS[weapon] if weapon else AMMO_ICONS[item]
		var atlas_id := icon.x + (3 if weapon and equipped else 0)
		if not hud_atlases.has(atlas_id):
			hud_atlases[atlas_id] = _hud_atlas(atlas_id)
		var atlas := hud_atlases[atlas_id]
		var extent := Vector2i(170, 45) if weapon else Vector2i(24, 24)
		var region := Rect2i(Vector2i(icon.y, icon.z), extent)
		var texture: Texture2D
		if atlas and Rect2i(Vector2i.ZERO, atlas.get_size()).encloses(region):
			texture = ImageTexture.create_from_image(atlas.get_region(region))
		hud_icons[key] = texture
	return hud_icons[key]


func _hud_atlas(id: int) -> Image:
	var file := FileAccess.open(directory.path_join("sprites/640hud%d.spr" % id), FileAccess.READ)
	if not file or file.get_length() < 62 or file.get_length() > 1048576:
		return null
	var bytes := file.get_buffer(file.get_length())
	# The original HUD atlases are additive, with palette brightness controlling the tint.
	if bytes.slice(0, 4).get_string_from_ascii() != "IDSP" or bytes.decode_u32(4) != 2 \
			or bytes.decode_u32(12) != 1 or bytes.decode_u32(28) != 1:
		return null
	var colors := bytes.decode_u16(40)
	var frame := 42 + colors * 3
	var pixels := frame + 20
	if colors == 0 or colors > 256 or pixels > bytes.size() or bytes.decode_u32(frame) != 0:
		return null
	var width := bytes.decode_u32(frame + 12)
	var height := bytes.decode_u32(frame + 16)
	if width == 0 or height == 0 or width > 1024 or height > 1024 or pixels + width * height > bytes.size():
		return null
	var rgba := PackedByteArray()
	rgba.resize(width * height * 4)
	rgba.fill(255)
	var opacity := PackedByteArray()
	opacity.resize(256)
	for index in colors:
		var rgb := 42 + index * 3
		opacity[index] = maxi(bytes[rgb], maxi(bytes[rgb + 1], bytes[rgb + 2]))
	for index in width * height:
		rgba[index * 4 + 3] = opacity[bytes[pixels + index]]
	return Image.create_from_data(width, height, false, Image.FORMAT_RGBA8, rgba)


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
