extends RefCounted
## Read-only access to the original PC Prepare to Die Edition (Steam build 1480646).
## Check the edition and the packed inputs before using version-specific offsets
## in the Havok and FLVER readers.

const FOLDER := "Dark Souls Prepare to Die Edition"
const MAP := "/map/m10_01_00_00/"
const INDEX_HASH := "48f8df35af7dbece0805994fe699e6e8ff99351022d135b0ea49e1a119078107"
const COLLISION_HASH := "d68a9e5c57d4bb768d7b210710e76dbcecb209c9d8da31d97cdfa23800548e0f"
const TEXTURE_INDEX_HASH := "a877f41bc8b33c5f22a4ec02270927b1b3c066b8703c2397b77b59ea2738c39e"

var data: FileAccess
var entries: Dictionary[int, Vector2i] = {}
var textures: Dictionary[String, Vector2i] = {}


static func data_dir(install: String) -> String:
	if not install.is_absolute_path():
		return ""
	var directory := install.replace("\\", "/").trim_suffix("/")
	if directory.get_file() != "DATA":
		directory = directory.path_join("DATA")
	var index := directory.path_join("dvdbnd0.bhd5")
	var file := FileAccess.open(directory.path_join("dvdbnd0.bdt"), FileAccess.READ)
	if file and file.get_length() == 1780677290 and FileAccess.file_exists(index) \
			and FileAccess.get_sha256(index) == INDEX_HASH:
		return directory
	return ""


static func find_install(configured := "") -> String:
	if OS.has_environment("DHGP2_PLACEHOLDERS"):
		return ""
	if not configured.is_empty():
		return data_dir(configured)
	if OS.has_environment("DHGP2_DARK_SOULS"):
		return data_dir(OS.get_environment("DHGP2_DARK_SOULS"))
	return preload("res://game/steam_install.gd").find_folder(FOLDER, data_dir)


func open(directory: String) -> bool:
	if directory.is_empty():
		return false
	data = FileAccess.open(directory.path_join("dvdbnd0.bdt"), FileAccess.READ)
	var index := directory.path_join("dvdbnd0.bhd5")
	if not data or FileAccess.get_sha256(index) != INDEX_HASH:
		return false
	var header := FileAccess.get_file_as_bytes(index)
	# BHD5 buckets contain (path hash, length, 64-bit archive offset).
	for bucket in header.decode_u32(16):
		var at := 24 + bucket * 8
		var start := header.decode_u32(at + 4)
		for i in header.decode_u32(at):
			var entry := start + i * 16
			entries[header.decode_u32(entry)] = Vector2i(header.decode_u64(entry + 8), header.decode_u32(entry + 4))
	return true


func _entry(path: String) -> Vector2i:
	var key := 0
	for byte in path.to_lower().to_ascii_buffer():
		key = (key * 37 + byte) & 0xffffffff
	return entries.get(key, Vector2i.ZERO)


func _read(span: Vector2i) -> PackedByteArray:
	data.seek(span.x)
	return data.get_buffer(span.y)


func read_file(path: String) -> PackedByteArray:
	return _read(_entry(path))


static func matches(files: Array, expected: String) -> bool:
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	for file: PackedByteArray in files:
		digest.update(file)
	return digest.finish().hex_encode() == expected


static func unpack(bytes: PackedByteArray) -> PackedByteArray:
	# DFLT DCX contains a zlib stream and big-endian lengths.
	if bytes.size() < 78 or bytes.decode_u32(0) != 0x00584344 or bytes.decode_u32(40) != 0x544c4644:
		return PackedByteArray()
	var size := bytes[28] << 24 | bytes[29] << 16 | bytes[30] << 8 | bytes[31]
	if size <= 0 or size > 16777216:
		return PackedByteArray()
	return bytes.slice(76).decompress(size, FileAccess.COMPRESSION_DEFLATE)


static func _binder(header: PackedByteArray, base: int) -> Dictionary[String, Vector2i]:
	# The BHF3 index names each entry relative to its companion BDF3.
	var result: Dictionary[String, Vector2i] = {}
	for i in header.decode_u32(16):
		var at := 32 + 24 * i
		var start := header.decode_u32(at + 16)
		var path := header.slice(start, header.find(0, start)).get_string_from_ascii()
		var stem := path.replace("\\", "/").get_file().get_slice(".", 0).to_lower()
		result[stem] = Vector2i(base + header.decode_u32(at + 8), header.decode_u32(at + 4))
	return result


func collision_faces() -> PackedVector3Array:
	var prefix := MAP + "h10_01_00_00.hkx"
	var header := read_file(prefix + "bhd")
	var body := read_file(prefix + "bdt")
	var faces := PackedVector3Array()
	if not matches([header, body], COLLISION_HASH):
		return faces
	var chunks := _binder(header, 0)
	for stem in chunks:
		# Parish only. Omit the adjacent Burg, forest, event volumes and alternate states.
		var id := stem.substr(1, 4).to_int()
		if not (1004 <= id and id <= 1043) and id not in [1052, 1071, 1080]:
			continue
		var span := chunks[stem]
		var hkx := unpack(body.slice(span.x, span.x + span.y))
		_append_havok(faces, hkx, 0.04 if id == 1036 else 0.0)
	return faces


static func _append_havok(faces: PackedVector3Array, hkx: PackedByteArray, height: float) -> void:
	# hk_2010.2, 32-bit little endian. Local fixups point from each hkArray to
	# its storage. Virtual fixups identify the mesh subparts by class name.
	var classes := hkx.decode_u32(84)
	var base := hkx.decode_u32(180)
	var pointers: Dictionary[int, int] = {}
	for at in range(base + hkx.decode_u32(184), base + hkx.decode_u32(188), 8):
		pointers[base + hkx.decode_u32(at)] = base + hkx.decode_u32(at + 4)
	for at in range(base + hkx.decode_u32(192), base + hkx.decode_u32(196) - 11, 12):
		if hkx.decode_s32(at) < 0:
			break
		var start := classes + hkx.decode_u32(at + 8)
		if hkx.slice(start, hkx.find(0, start)).get_string_from_ascii() != "hkpStorageExtendedMeshShapeMeshSubpartStorage":
			continue
		var part := base + hkx.decode_u32(at)
		var vertices := pointers[part + 8]
		var indices := pointers[part + 32]
		# Reflect Z into Godot coordinates and reverse the triangle winding.
		for triangle in range(indices, indices + hkx.decode_u32(part + 36) * 2, 8):
			for offset in [0, 4, 2]:
				var v := vertices + 16 * hkx.decode_u16(triangle + offset)
				faces.append(Vector3(hkx.decode_float(v), hkx.decode_float(v + 4) + height, -hkx.decode_float(v + 8)))


func index_textures() -> bool:
	var headers := []
	for i in 4:
		headers.append(read_file("/map/m10/m10_%04d.tpfbhd" % i))
	if not matches(headers, TEXTURE_INDEX_HASH):
		return false
	for i in 4:
		var span := _entry("/map/m10/m10_%04d.tpfbdt" % i)
		textures.merge(_binder(headers[i], span.x))
	return true


func texture(stem: String, cutout := false) -> ImageTexture:
	if not textures.has(stem):
		return null
	var tpf := unpack(_read(textures[stem]))
	if tpf.size() < 36 or tpf.decode_u32(0) != 0x00465054:
		return null
	var start := tpf.decode_u32(16)
	var end := start + tpf.decode_u32(20)
	if end > tpf.size() or end < start + 128:
		return null
	return dds_texture(tpf, start, end, cutout)


static func dds_texture(bytes: PackedByteArray, start: int, end: int, cutout: bool) -> ImageTexture:
	if bytes.decode_u32(start) != 0x20534444:
		return null
	# PTDE stores BC1/BC3 with partial mip chains. Godot expects all levels.
	var width := bytes.decode_u32(start + 16)
	var height := bytes.decode_u32(start + 12)
	var format := bytes.decode_u32(start + 84)
	if format not in [0x31545844, 0x35545844] or width < 4 or height < 4 or maxi(width, height) > 4096:
		return null
	var bc1 := format == 0x31545844
	var pixels := bytes.slice(start + 128, end)
	var w := width
	var h := height
	var length := 0
	var previous := 0
	while true:
		var level := ((w + 3) >> 2) * ((h + 3) >> 2) * (8 if bc1 else 16)
		if length == pixels.size() and length > 0:
			pixels.append_array(pixels.slice(previous, previous + level))
		previous = length
		length += level
		if w == 1 and h == 1:
			break
		w = maxi(1, w >> 1)
		h = maxi(1, h >> 1)
	if pixels.size() != length:
		return null
	var image := Image.create_from_data(width, height, true, Image.FORMAT_DXT1 if bc1 else Image.FORMAT_DXT5, pixels)
	# Godot uploads BC1 as RGB. Decode cutouts on the CPU to retain the
	# one-bit alpha mask on leaves, ivy and rubble.
	if bc1 and cutout:
		image.decompress()
		image.generate_mipmaps()
	return ImageTexture.create_from_image(image)
