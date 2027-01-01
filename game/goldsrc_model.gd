extends RefCounted
## Read the v10 Studio subset used by the stock Half-Life weapons and ammo.
## Only the first skin/body variant and unblended, embedded sequences are used.

const AXES := Basis(Vector3.FORWARD, Vector3.LEFT, Vector3.UP)
const CHROME = preload("res://game/goldsrc_chrome.gdshader")

class Clip:
	var fps: float
	var frames: int
	var poses: Array[Transform3D] = []

	func duration() -> float:
		return (frames - 1) / fps

	func apply(skeleton: Skeleton3D, seconds: float) -> void:
		var frame := clampf(seconds * fps, 0.0, frames - 1.0)
		var bones := skeleton.get_bone_count()
		var first := floori(frame) * bones
		var last := ceili(frame) * bones
		for bone in bones:
			skeleton.set_bone_pose(bone, poses[first + bone].interpolate_with(poses[last + bone], fmod(frame, 1.0)))


var mesh := ArrayMesh.new()
var bone_names := PackedStringArray()
var parents := PackedInt32Array()
var clips: Dictionary[String, Clip] = {}
var _data: PackedByteArray
var _materials: Array[Material] = []
var _sizes: Array[Vector2] = []
var _static_pose: Array[Transform3D] = []


static func _read(path: String) -> PackedByteArray:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file or file.get_length() < 244 or file.get_length() > 4194304:
		return []
	var bytes := file.get_buffer(file.get_length())
	if bytes.slice(0, 4).get_string_from_ascii() != "IDST" or bytes.decode_s32(4) != 10 \
			or bytes.decode_s32(72) != bytes.size():
		return []
	return bytes


func parse(path: String, sequences: Array) -> bool:
	_data = _read(path)
	if _data.is_empty():
		return false
	var textures := _data
	if _data.decode_s32(180) == 0:
		textures = _read(path.get_basename() + "t.mdl")
	if textures.is_empty() or not _read_skins(textures):
		return false
	var bones := _data.decode_s32(140)
	var start := _data.decode_s32(144)
	if bones < 1 or bones > 128 or not _fits(start, bones * 112):
		return false
	for bone in bones:
		var header := start + 112 * bone
		var parent := _data.decode_s32(header + 32)
		if parent < -1 or parent >= bone:
			return false
		bone_names.append(_data.slice(header, header + 32).get_string_from_ascii())
		parents.append(parent)
	var count := _data.decode_s32(164)
	var offset := _data.decode_s32(168)
	if count < 1 or count > 64 or not _fits(offset, count * 176):
		return false
	for index in count:
		var seq := offset + 176 * index
		var label := _data.slice(seq, seq + 32).get_string_from_ascii()
		if sequences.is_empty() or label in sequences:
			var clip := _sequence(start, seq)
			if not clip or (not sequences.is_empty() and clip.frames < 2):
				return false
			if sequences.is_empty():
				# World models never change pose. Bake once and share the mesh.
				for bone in bones:
					var pose := clip.poses[bone]
					if parents[bone] >= 0:
						pose = _static_pose[parents[bone]] * pose
					_static_pose.append(pose)
				break
			clips[label] = clip
	if clips.size() != sequences.size():
		return false
	var parts := _data.decode_s32(204)
	var body := _data.decode_s32(208)
	if parts < 1 or parts > 32 or not _fits(body, parts * 76):
		return false
	for part in parts:
		var model := _data.decode_s32(body + part * 76 + 72)
		if not _read_model(model):
			return false
	_data.clear()
	return mesh.get_surface_count() > 0


func _fits(start: int, length: int) -> bool:
	return start >= 0 and length >= 0 and start + length <= _data.size()


func _read_skins(bytes: PackedByteArray) -> bool:
	var count := bytes.decode_s32(180)
	var base := bytes.decode_s32(184)
	var refs := bytes.decode_s32(192)
	var skin := bytes.decode_s32(200)
	if count < 1 or count > 64 or base < 0 or base + count * 80 > bytes.size() \
			or refs < 1 or refs > 64 or skin < 0 or skin + refs * 2 > bytes.size():
		return false
	for slot in refs:
		var index := bytes.decode_u16(skin + slot * 2)
		if index >= count:
			return false
		var header := base + index * 80
		var flags := bytes.decode_s32(header + 64)
		var width := bytes.decode_s32(header + 68)
		var height := bytes.decode_s32(header + 72)
		var pixels := bytes.decode_s32(header + 76)
		var palette := pixels + width * height
		if width <= 0 or height <= 0 or width > 1024 or height > 1024 \
				or pixels < 0 or palette + 768 > bytes.size():
			return false
		var rgb := PackedByteArray()
		rgb.resize(width * height * 3)
		for i in width * height:
			var color := palette + bytes[pixels + i] * 3
			rgb[3 * i] = bytes[color]
			rgb[3 * i + 1] = bytes[color + 1]
			rgb[3 * i + 2] = bytes[color + 2]
		var image := Image.create_from_data(width, height, false, Image.FORMAT_RGB8, rgb)
		image.generate_mipmaps()
		var texture := ImageTexture.create_from_image(image)
		_sizes.append(Vector2(width, height))
		if flags & 2:
			var chrome := ShaderMaterial.new()
			chrome.shader = CHROME
			chrome.set_shader_parameter("chrome_map", texture)
			_materials.append(chrome)
		else:
			var material := StandardMaterial3D.new()
			material.albedo_texture = texture
			material.roughness = 0.9
			_materials.append(material)
	return true


func _sequence(bones: int, seq: int) -> Clip:
	var clip := Clip.new()
	clip.fps = _data.decode_float(seq + 32)
	clip.frames = _data.decode_s32(seq + 56)
	var anim := _data.decode_s32(seq + 124)
	if clip.frames < 1 or clip.frames > 256 or not is_finite(clip.fps) or clip.fps <= 0.0 or clip.fps > 240.0 \
			or _data.decode_s32(seq + 120) != 1 or _data.decode_s32(seq + 156) != 0 \
			or not _fits(anim, parents.size() * 12):
		return null
	clip.poses.resize(clip.frames * parents.size())
	for bone in parents.size():
		var channels: Array[PackedFloat32Array] = []
		for axis in 6:
			var track := _channel(bones + 112 * bone, anim + 12 * bone, axis, clip.frames)
			if track.is_empty():
				return null
			channels.append(track)
		for frame in clip.frames:
			var pos := Vector3(channels[0][frame], channels[1][frame], channels[2][frame])
			var angles := Vector3(channels[3][frame], channels[4][frame], channels[5][frame])
			clip.poses[frame * parents.size() + bone] = Transform3D(Basis.from_euler(angles, EULER_ORDER_ZYX), pos)
	return clip


func _channel(bone: int, anim: int, axis: int, frames: int) -> PackedFloat32Array:
	var base := _data.decode_float(bone + 64 + axis * 4)
	var scale := _data.decode_float(bone + 88 + axis * 4)
	var offset := _data.decode_u16(anim + axis * 2)
	var values := PackedFloat32Array()
	if not is_finite(base) or not is_finite(scale):
		return []
	if offset == 0:
		values.resize(frames)
		values.fill(base)
		return values
	# Each run stores 'valid' signed deltas, repeating the last to fill 'total'.
	var cursor := anim + offset
	while values.size() < frames:
		if not _fits(cursor, 2):
			return []
		var valid := _data[cursor]
		var total := _data[cursor + 1]
		cursor += 2
		if valid == 0 or valid > total or not _fits(cursor, valid * 2):
			return []
		for i in mini(total, frames - values.size()):
			var delta := _data.decode_s16(cursor + mini(i, valid - 1) * 2)
			values.append(base + delta * scale)
		cursor += valid * 2
	return values


func _read_model(model: int) -> bool:
	if not _fits(model, 112):
		return false
	var surfaces := _data.decode_s32(model + 72)
	var start := _data.decode_s32(model + 76)
	if surfaces < 0 or surfaces > 64 or not _fits(start, surfaces * 20):
		return false
	for i in surfaces:
		var header := start + i * 20
		var skin := _data.decode_s32(header + 8)
		if skin < 0 or skin >= _materials.size() or not _surface(model, _data.decode_s32(header + 4), skin):
			return false
	return true


func _vec(at: int) -> Vector3:
	return Vector3(_data.decode_float(at), _data.decode_float(at + 4), _data.decode_float(at + 8))


func _surface(model: int, cursor: int, skin: int) -> bool:
	var bone_table := _data.decode_s32(model + 84)
	var vertices := _data.decode_s32(model + 88)
	var normals := _data.decode_s32(model + 100)
	var positions := PackedVector3Array()
	var directions := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	while true:
		if not _fits(cursor, 2):
			return false
		var command := _data.decode_s16(cursor)
		cursor += 2
		if command == 0:
			break
		var count := absi(command)
		var first := positions.size()
		if count < 3 or first + count > 16384 or not _fits(cursor, count * 8):
			return false
		for i in count:
			var vertex := _data.decode_u16(cursor)
			var normal := _data.decode_u16(cursor + 2)
			if not _fits(bone_table + vertex, 1) or not _fits(vertices + vertex * 12, 12) \
					or not _fits(normals + normal * 12, 12):
				return false
			var bone := _data[bone_table + vertex]
			if bone >= parents.size():
				return false
			var point := _vec(vertices + vertex * 12)
			var direction := _vec(normals + normal * 12)
			if not point.is_finite() or not direction.is_finite():
				return false
			if _static_pose.is_empty():
				# Studio stores vertices in the local space of their one influencing bone.
				bones.append_array(PackedInt32Array([bone, 0, 0, 0]))
				weights.append_array(PackedFloat32Array([1, 0, 0, 0]))
			else:
				point = _static_pose[bone] * point
				direction = _static_pose[bone].basis * direction
			positions.append(point)
			directions.append(direction)
			uvs.append(Vector2(_data.decode_s16(cursor + 4), _data.decode_s16(cursor + 6)) / _sizes[skin])
			cursor += 8
			if i >= 2:
				# Negative commands are triangle fans, positive ones are strips.
				var end := first + i
				indices.append(first if command < 0 else end - 2)
				var reverse := command > 0 and i % 2 == 1
				indices.append(end if reverse else end - 1)
				indices.append(end - 1 if reverse else end)
	if indices.is_empty():
		return false
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_NORMAL] = directions
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	if not bones.is_empty():
		arrays[Mesh.ARRAY_BONES] = bones
		arrays[Mesh.ARRAY_WEIGHTS] = weights
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(mesh.get_surface_count() - 1, _materials[skin])
	return true
