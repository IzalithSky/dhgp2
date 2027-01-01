extends RefCounted
## The two PTDE character binders contain their equipment as separate FLVER surfaces.

const Archive = preload("res://game/maps/parish/archive.gd")
const Flver = preload("res://game/maps/parish/flver.gd")
const Motion = preload("res://game/maps/parish/havok_motion.gd")
const ARCHER := "c2500"
const SWORDSMAN := "c2550"
const ARCHER_SKIN := "c2509"
const BINDER_HASHES := {
	ARCHER: "9ba98dfc89b4fefdf797195e378f2a2797513f8e8f1dcc62c4a3f53e95902541",
	SWORDSMAN: "4c67fa9233fcd63ac91515192e80b89bad4f08f22260455d01d6d7e65be316e1",
	ARCHER_SKIN: "d439a648d10a71530f2d0d5dfc2960a23d8fb5e0f95a2d14a60568c8b92cf629",
}
# Keep body surfaces, then the archer's bow or the soldier's longsword.
const ARCHER_MATERIALS := [0, 1, 4]
const SWORDSMAN_MATERIALS := [0, 1, 2, 3, 4, 7]
const REFLECT_Z := Basis(Vector3.RIGHT, Vector3.UP, Vector3.FORWARD)

var archive := Archive.new()
var models: Dictionary[bool, PackedScene] = {}


func instantiate(ranged: bool) -> Node3D:
	if not models.has(ranged):
		models[ranged] = _load_model(ranged)
	var scene := models[ranged]
	if scene:
		return scene.instantiate() as Node3D
	return null


func _load_model(ranged: bool) -> PackedScene:
	var binder := _character(ARCHER if ranged else SWORDSMAN)
	if binder.is_empty():
		return null
	var texture_packs: Array[PackedByteArray] = [binder[100]]
	if ranged:
		var skin := _character(ARCHER_SKIN)
		if skin.is_empty():
			return null
		texture_packs.append(skin[100])
	var root := Node3D.new()
	root.name = "HollowArcher" if ranged else "HollowSwordsman"
	var f: PackedByteArray = binder[200]
	var skeleton := _skeleton(f)
	root.add_child(skeleton)
	skeleton.owner = root
	skeleton.reset_bone_poses()
	var clips := Motion.new().load_clips(archive, ARCHER if ranged else SWORDSMAN, skeleton)
	if not clips:
		root.free()
		return null
	var player := AnimationPlayer.new()
	player.name = "AnimationPlayer"
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	player.add_animation_library(&"", clips)
	root.add_child(player)
	player.owner = root
	var model := MeshInstance3D.new()
	model.name = "Character"
	model.mesh = _mesh(f, texture_packs, ARCHER_MATERIALS if ranged else SWORDSMAN_MATERIALS)
	if model.mesh.get_surface_count() == 0:
		model.free()
		root.free()
		return null
	skeleton.add_child(model)
	model.owner = root
	model.skeleton = NodePath("..")
	model.skin = skeleton.create_skin_from_rest_transforms()
	# The bind-pose AABB cannot contain every draw and swing.
	model.extra_cull_margin = 0.75
	var scene := PackedScene.new()
	var packed := scene.pack(root)
	root.free()
	return scene if packed == OK else null


func _character(id: String) -> Dictionary[int, PackedByteArray]:
	var packed := archive.read_file("/chr/%s.chrbnd.dcx" % id)
	var files: Dictionary[int, PackedByteArray] = {}
	if not Archive.matches([packed], BINDER_HASHES[id]):
		return files
	var bytes := Archive.unpack(packed)
	if bytes.size() < 32 or bytes.decode_u32(0) != 0x33444e42:
		return files
	# This PC BND3 format has 24-byte records. Only TPF and FLVER are needed.
	for i in bytes.decode_u32(16):
		var entry := 32 + 24 * i
		var id_in_binder := bytes.decode_u32(entry + 12)
		if id_in_binder in [100, 200]:
			var offset := bytes.decode_u32(entry + 8)
			files[id_in_binder] = bytes.slice(offset, offset + bytes.decode_u32(entry + 4))
	return files


static func _skeleton(f: PackedByteArray) -> Skeleton3D:
	var skeleton := Skeleton3D.new()
	skeleton.name = "Skeleton3D"
	var start := 128 + f.decode_u32(20) * 64 + f.decode_u32(24) * 32
	for i in f.decode_u32(28):
		var at := start + i * 128
		skeleton.add_bone(Flver.filename(f, at + 12))
		var angles := Vector3(f.decode_float(at + 16), f.decode_float(at + 20), f.decode_float(at + 24))
		# The file applies X, then Z, then Y in row-vector order.
		var basis := Basis.from_euler(angles, EULER_ORDER_YZX)
		var rest_scale := Vector3(f.decode_float(at + 32), f.decode_float(at + 36), f.decode_float(at + 40))
		var origin := Vector3(f.decode_float(at), f.decode_float(at + 4), -f.decode_float(at + 8))
		skeleton.set_bone_rest(i, Transform3D(REFLECT_Z * basis.scaled_local(rest_scale) * REFLECT_Z, origin))
	for i in skeleton.get_bone_count():
		skeleton.set_bone_parent(i, f.decode_s16(start + i * 128 + 28))
	return skeleton


static func _mesh(f: PackedByteArray, packs: Array[PackedByteArray], selected: Array) -> ArrayMesh:
	var materials := 128 + f.decode_u32(20) * 64
	var meshes := materials + f.decode_u32(24) * 32 + f.decode_u32(28) * 128
	var faces := meshes + f.decode_u32(32) * 48
	var buffers := faces + f.decode_u32(80) * 32
	var layouts := buffers + f.decode_u32(36) * 32
	var slots := layouts + f.decode_u32(84) * 16
	var data := f.decode_u32(12)
	var material_cache: Dictionary[int, StandardMaterial3D] = {}
	var mesh := ArrayMesh.new()
	for i in f.decode_u32(32):
		var entry := meshes + i * 48
		var material_index := f.decode_u32(entry + 4)
		if material_index not in selected:
			continue
		if not material_cache.has(material_index):
			material_cache[material_index] = _material(f, materials + material_index * 32, slots, packs)
		var material := material_cache[material_index]
		if material == null:
			return ArrayMesh.new()
		var face := faces + 32 * f.decode_u32(f.decode_u32(entry + 36))
		var buffer := buffers + 32 * f.decode_u32(f.decode_u32(entry + 44))
		var arrays := _vertices(f, data, buffer, f.decode_u32(entry + 28))
		arrays[Mesh.ARRAY_INDEX] = Flver.strip_indices(f, data + f.decode_u32(face + 12), f.decode_u32(face + 8))
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, material)
	return mesh


static func _vertices(f: PackedByteArray, data: int, buffer: int, palette: int) -> Array:
	var start := data + f.decode_u32(buffer + 28)
	var count := f.decode_u32(buffer + 12)
	var stride := f.decode_u32(buffer + 8)
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	points.resize(count)
	normals.resize(count)
	uvs.resize(count)
	bones.resize(count * 4)
	weights.resize(count * 4)
	# These character layouts share byte bone indices, four signed 16-bit
	# weights and a packed normal. The shorter bow layout omits tangents.
	for i in count:
		var v := start + i * stride
		points[i] = Vector3(f.decode_float(v), f.decode_float(v + 4), -f.decode_float(v + 8))
		normals[i] = Vector3(f[v + 24] - 127, f[v + 25] - 127, 127 - f[v + 26]).normalized()
		uvs[i] = Vector2(f.decode_s16(v + stride - 4), f.decode_s16(v + stride - 2)) / 1024.0
		for j in 4:
			var weight := f.decode_s16(v + 16 + j * 2)
			if weight > 0:
				bones[i * 4 + j] = f.decode_u32(palette + 4 * f[v + 12 + j])
				weights[i * 4 + j] = weight / 32767.0
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	return arrays


static func _material(f: PackedByteArray, at: int, slots: int, packs: Array[PackedByteArray]) -> StandardMaterial3D:
	var cutout := "_Edge" in Flver.filename(f, at + 4)
	var first := slots + 32 * f.decode_u32(at + 12)
	for i in f.decode_u32(at + 8):
		var slot := first + i * 32
		if Flver.filename(f, slot + 4) != "g_Diffuse":
			continue
		var stem := Flver.filename(f, slot).get_basename()
		for tpf in packs:
			var texture := _texture(tpf, stem, cutout)
			if texture:
				var material := StandardMaterial3D.new()
				material.albedo_texture = texture
				material.roughness = 0.9
				if cutout:
					material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
					material.cull_mode = BaseMaterial3D.CULL_DISABLED
				return material
	return null


static func _texture(tpf: PackedByteArray, stem: String, cutout: bool) -> ImageTexture:
	# Unlike the map's single-texture packs, these PC TPFs use 20-byte records.
	for i in tpf.decode_u32(8):
		var at := 16 + i * 20
		var name := tpf.decode_u32(at + 12)
		if tpf.slice(name, tpf.find(0, name)).get_string_from_ascii() == stem:
			var start := tpf.decode_u32(at)
			return Archive.dds_texture(tpf, start, start + tpf.decode_u32(at + 4), cutout)
	return null
