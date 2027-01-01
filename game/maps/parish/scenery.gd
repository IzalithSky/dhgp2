extends RefCounted
## Static FLVER2 map pieces only. These Parish and distant scenery parts all
## have identity transforms in MapStudio. No characters, events or game logic.

const Archive = preload("res://game/maps/parish/archive.gd")
const Stone = preload("res://game/maps/parish/stone.gdshader")
# Exclude distant substitutes for the playable area (2380, 2390, 2510)
# and the sealed vestibule (3301). Those hide open routes in close views.
const MODELS := [
	2370, 2371, 2400, 2430, 2500,
	3000, 3001, 3002, 3003, 3004, 3010, 3020, 3030, 3100, 3105, 3110, 3111, 3120, 3121, 3125,
	3130, 3135, 3136, 3140, 3150, 3155, 3156, 3160, 3170, 3180, 3190, 3200, 3205, 3210, 3220,
	3221, 3222, 3223, 3300, 3310, 3320, 3325, 3330, 3340, 3350, 3360, 3370, 3380, 3400,
	3500, 3510, 3520, 3530, 3600, 3601, 3602, 3603, 3700,
]
const MODELS_HASH := "e882eba3a3eccf275adc81cd13f70d58d0a2d5653391f79a07fe50056ab6a9c8"

var archive: Archive
var textures: Dictionary[String, ImageTexture] = {}


func build(source: Archive, parent: Node3D) -> bool:
	archive = source
	if not archive.index_textures():
		return false
	var files: Array[PackedByteArray] = []
	for id in MODELS:
		files.append(archive.read_file(Archive.MAP + "m%dB1A10.flver.dcx" % id))
	if not Archive.matches(files, MODELS_HASH):
		return false
	for i in MODELS.size():
		var mesh := _model(Archive.unpack(files[i]))
		if mesh.get_surface_count() == 0:
			continue
		var instance := MeshInstance3D.new()
		instance.name = "m%d" % MODELS[i]
		instance.mesh = mesh
		if MODELS[i] < 3000:
			instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(instance)
	return true


func _model(f: PackedByteArray) -> ArrayMesh:
	# One static bone, one vertex buffer per mesh. Use the first (full detail)
	# face set even when the file contains additional LOD strips.
	var result := ArrayMesh.new()
	var data := f.decode_u32(12)
	var meshes := 128 + f.decode_u32(24) * 32 + 128
	var faces := meshes + f.decode_u32(32) * 48
	var buffers := faces + f.decode_u32(80) * 32
	var layouts := buffers + f.decode_u32(36) * 32
	var slots := layouts + f.decode_u32(84) * 16
	for i in f.decode_u32(32):
		var mesh := meshes + i * 48
		var material := _material(f, 128 + f.decode_u32(mesh + 4) * 32, slots)
		if not material:
			continue
		var face := faces + f.decode_u32(f.decode_u32(mesh + 36)) * 32
		var buffer := buffers + i * 32
		var layout := layouts + f.decode_u32(buffer + 4) * 16
		var attributes := f.decode_u32(layout + 12)
		var uv := attributes
		while f.decode_u32(uv + 12) != 5:
			uv += 20
		var arrays := _vertices(f, data + f.decode_u32(buffer + 28), f.decode_u32(buffer + 12),
			f.decode_u32(buffer + 8), f.decode_u32(uv + 4))
		arrays[Mesh.ARRAY_INDEX] = _triangles(f, data + f.decode_u32(face + 12), f.decode_u32(face + 8))
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		result.surface_set_material(result.get_surface_count() - 1, material)
	return result


static func _vertices(f: PackedByteArray, start: int, count: int, stride: int, uv: int) -> Array:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var light_uvs := PackedVector2Array()
	points.resize(count)
	normals.resize(count)
	colors.resize(count)
	uvs.resize(count)
	light_uvs.resize(count)
	var has_light := uv + 8 <= stride
	for i in count:
		var v := start + i * stride
		points[i] = Vector3(f.decode_float(v), f.decode_float(v + 4), -f.decode_float(v + 8))
		normals[i] = Vector3(f[v + 16] - 127, f[v + 17] - 127, 127 - f[v + 18]).normalized()
		var t := v + uv
		colors[i] = Color8(f[t - 4], f[t - 3], f[t - 2], f[t - 1])
		uvs[i] = Vector2(f.decode_s16(t), f.decode_s16(t + 2)) / 1024.0
		if has_light:
			light_uvs[i] = Vector2(f.decode_s16(t + 4), f.decode_s16(t + 6)) / 1024.0
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = light_uvs
	return arrays


static func _triangles(f: PackedByteArray, start: int, count: int) -> PackedInt32Array:
	var indices := PackedInt32Array()
	var a := 65535
	var b := 65535
	var flip := false
	for pos in range(start, start + count * 2, 2):
		var c := f.decode_u16(pos)
		if c == 65535:
			a = 65535
			b = 65535
			flip = false
			continue
		if a != 65535:
			if a != b and b != c and c != a:
				indices.append(a if flip else b)
				indices.append(b if flip else a)
				indices.append(c)
			flip = not flip
		a = b
		b = c
	return indices


static func _string(f: PackedByteArray, pointer: int) -> String:
	var start := f.decode_u32(pointer)
	var end := start
	while f.decode_u16(end) != 0:
		end += 2
	return f.slice(start, end).get_string_from_utf16().replace("\\", "/").get_file()


func _material(f: PackedByteArray, at: int, slots: int) -> ShaderMaterial:
	var template := _string(f, at + 4)
	var material := ShaderMaterial.new()
	material.shader = Stone
	material.set_shader_parameter("cutout", "_Edge" in template)
	material.set_shader_parameter("decal", "_Alp" in template)
	var first := slots + 32 * f.decode_u32(at + 12)
	for i in f.decode_u32(at + 8):
		var slot := first + i * 32
		var usage := _string(f, slot + 4)
		if usage != "g_Diffuse" and usage != "g_Lightmap":
			continue
		var stem := _string(f, slot).get_basename().to_lower()
		if not textures.has(stem):
			textures[stem] = archive.texture(stem, usage == "g_Diffuse")
		if usage == "g_Diffuse" and not textures[stem]:
			return null
		material.set_shader_parameter("diffuse" if usage == "g_Diffuse" else "lighting", textures[stem])
	return material
