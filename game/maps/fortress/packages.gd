extends RefCounted
## High Five package reader. Check every input before using build-specific
## layouts. A headless server needs just the map and the structural meshes.

const BRIDGE := "res://game/maps/fortress/FortressPackages.java"
const READER_HASH := "791dcac3354e9eddc9b997ef69e649757d751d6569074535f76f5eaacdb0ed64"
const WORLD := {
	"MAPS/20_20.unr": "fb08fc8a28143c28a7dae1aeb138940b7f52b9802f773299831bc8098925737b",
	"StaticMeshes/Oren_HED_S.usx": "c06a85088a92b4e28461cf895e9720036fa706c086e4eea6a438856a99ba363f",
}
const SCENERY := {
	"StaticMeshes/Dungeon_deco_S.usx": "68104219ba2d061be75f885d2548412ca02745a94e06e0659f0f478fb080073d",
	"StaticMeshes/interior_B_elf_s.usx": "8ecdd9010391fd8fb756a4c0f8e66517e8d3a636f18dca81ff303074f941c036",
	"StaticMeshes/field_deco_S.usx": "7ac947b6b1554692c6d69244bf0b3ec3c431ada2f9f1100200dbf85c047daa61",
	"StaticMeshes/FX_E_S.usx": "d852176482c00a5995376723a69cb7f291887dc3b02984979c7b6a2294184e2c",
	"Textures/Oren_HED_T2.utx": "d7be802b74e96bb43e3f7ac8d557301a4c7434df00b1edaebd6d7bfbe6ee3805",
	"Textures/interior_B_elf_t.utx": "2cb304f3e057b18b36cf8eec45d63dfbbe07c3d69166fcd77e7029755d1c7ad1",
	"Textures/Dungeon_Deco_T.utx": "dcecf958276e6f6657577c5a9bb0b312abbd9a9ace863a38326323a1caaceec8",
	"Textures/field_deco_T.utx": "5f55a15930bf11925733f006ac5e1cff7227e74dc3c24330856880e4249f23e4",
	"Textures/FX_E_T.utx": "fbee40ccdfb161fb8dead02ec0bd36622e9ca9db6099853523d0c51b77494587",
}


static func _local_path(key: String, variable: String) -> String:
	if OS.has_environment(variable):
		return OS.get_environment(variable)
	var paths := ConfigFile.new()
	if paths.load("res://local_assets/lineage.local") == OK:
		return str(paths.get_value("lineage", key, ""))
	return ""


static func find_install(configured := "") -> String:
	if OS.has_environment("DHGP2_PLACEHOLDERS"):
		return ""
	var directory := configured if configured else _local_path("client", "DHGP2_LINEAGE2")
	if directory.is_absolute_path() and _matches(directory, WORLD):
		return directory
	return ""


static func reader() -> String:
	var jar := _local_path("reader", "DHGP2_L2PE")
	if jar.is_absolute_path() and FileAccess.file_exists(jar) and FileAccess.get_sha256(jar) == READER_HASH:
		return jar
	return ""


static func _matches(directory: String, required: Dictionary) -> bool:
	for relative: String in required:
		var file := directory.path_join(relative)
		if not FileAccess.file_exists(file) or FileAccess.get_sha256(file) != required[relative]:
			return false
	return true


static func load_packages(directory: String, render: bool, consume: Callable) -> bool:
	var jar := reader()
	if directory.is_empty() or jar.is_empty() or (render and not _matches(directory, SCENERY)):
		return false
	var files := WORLD.keys()
	if render:
		# Resolve diffuse materials before building the meshes that use them.
		for path: String in SCENERY:
			if path.ends_with(".utx"):
				files.push_front(path)
			else:
				files.append(path)
	var args := PackedStringArray(["-XX:-UsePerfData", "-cp", jar, ProjectSettings.globalize_path(BRIDGE),
		directory, "render" if render else "collision"])
	args.append_array(PackedStringArray(files))
	var process := OS.execute_with_pipe("java", args, true)
	if process.is_empty():
		return false
	var pipe: FileAccess = process.stdio
	for file in files:
		var header := pipe.get_buffer(4)
		if header.size() != 4:
			return false
		var size := header.decode_u32(0)
		if size <= 0 or size > 16 * 1024 * 1024:
			return false
		var bytes := PackedByteArray()
		while bytes.size() < size:
			var block := pipe.get_buffer(mini(65536, size - bytes.size()))
			if block.is_empty():
				return false
			bytes.append_array(block)
		var records := StreamPeerBuffer.new()
		records.data_array = bytes
		var names := records.get_utf8_string().split("\n")
		var objects := records.get_utf8_string().split("\n")
		while records.get_available_bytes() > 0:
			var object := objects[records.get_32()]
			var type := records.get_utf8_string()
			var data: PackedByteArray = records.get_data(records.get_u32())[1]
			consume.call(object, type, Record.new(data, names, objects))
	return true


class Record:
	var data: PackedByteArray
	var names: PackedStringArray
	var objects: PackedStringArray
	var pos := 0

	func _init(bytes: PackedByteArray, name_table: PackedStringArray, object_table: PackedStringArray) -> void:
		data = bytes
		names = name_table
		objects = object_table

	# UE2 compact indices reserve sign and continuation bits in the first byte.
	func index() -> int:
		var first := data[pos]
		pos += 1
		var value := first & 63
		if first & 64:
			var shift := 6
			while true:
				var part := data[pos]
				pos += 1
				value |= (part & 127) << shift
				if part < 128:
					break
				shift += 7
		return -value if first & 128 else value

	func vectors() -> PackedVector3Array:
		var count := index()
		var start := pos
		pos += count * 12
		return data.slice(start, pos).to_vector3_array()

	func properties() -> Dictionary:
		var fields := {}
		while true:
			var key := names[index()]
			if key == "None":
				break
			var tag := data[pos]
			pos += 1
			var kind := tag & 15
			var structure := names[index()] if kind == 10 else ""
			var code := (tag >> 4) & 7
			var length: int = [1, 2, 4, 12, 16, 0, 0, 0][code]
			if code >= 5:
				length = data.decode_u32(pos) & [0xff, 0xffff, 0xffffffff][code - 5]
				pos += 1 << (code - 5)
			if kind == 3:
				fields[key] = bool(tag & 128)
				continue
			if tag & 128:
				var slot := data[pos]
				pos += 1 if slot < 128 else (2 if slot < 192 else 4)
			var end := pos + length
			match kind:
				1: fields[key] = data[pos]
				2: fields[key] = data.decode_s32(pos)
				4: fields[key] = data.decode_float(pos)
				5: fields[key] = objects[index()]
				9:
					if key == "Materials":
						var materials: Array[Dictionary] = []
						for i in index():
							materials.append(properties())
						fields[key] = materials
				10:
					if key == "Region":
						fields.Zone = data[end - 2]
					elif structure == "Vector":
						fields[key] = Vector3(data.decode_float(pos), data.decode_float(pos + 4), data.decode_float(pos + 8))
					elif structure == "Rotator":
						fields[key] = Vector3(data.decode_s32(pos), data.decode_s32(pos + 4), data.decode_s32(pos + 8))
			pos = end
		return fields
