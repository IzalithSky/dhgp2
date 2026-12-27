extends SceneTree

const FILES := {
	"western_revolver": ["weapons/western/SM_Wep_Revolver_01.fbx", "western/PolygonWestern_Texture_01.png"],
	"western_shotgun": ["weapons/western/SM_Wep_Shotgun_01.fbx", "western/PolygonWestern_Texture_01.png"],
	"sword": ["weapons/sword/SM_Wep_Sword_01.fbx", "sword/T_Polygon_Dummy_01.png"],
	"bow": ["weapons/bow/Wep_LongBow_01.fbx", "bow/AnimationBowCombat_Texture_01_A.png"],
	"arrow": ["weapons/bow/arrow/Wep_Arrow_Fantasy_01.fbx", "bow/AnimationBowCombat_Texture_01_A.png"],
	"melee": ["mobs/melee/Chr_Skeleton_01.fbx", "dungeon-realms/Dungeons_2_Texture_01_A.png"],
	"ranged": ["mobs/ranged/Chr_Skeleton_03.fbx", "dungeon-realms/Dungeons_2_Texture_01_A.png"],
}
const CLIPS := {
	"idle": "locomotion/idle/A_POLY_GBL_Idle_Standing_Neut.fbx",
	"run": "locomotion/run/A_POLY_GBL_Run_F_Neut.fbx",
	"sword_idle": "sword/idle/A_Idle_Base_Sword.fbx",
	"slash": "sword/attack/A_Attack_LightCombo01A_ReturnToIdle_Sword.fbx",
	"draw": "bow/draw/A_POLY_BOW_Stand_Aiming_ToDrawn_Neut.fbx",
	"release": "bow/shot/A_POLY_BOW_Stand_Shoot_ToAiming_Neut.fbx",
}
const SAMPLE_RATE := 30.0
const MOB_HEIGHT := 1.70
const MAX_ATLAS_SIZE := 1024
const AXIS_CHILDREN := {
	"Hips": ["Spine_01", "UpperLeg_L"],
	"Spine_03": ["Neck", "Clavicle_L"],
	"Head": ["Jaw", "Eyes"],
	"Hand_L": ["Finger_01", "Thumb_01"],
	"Hand_R": ["Finger_01_2", "Thumb_01_2"],
}

var output := OS.get_environment("DHGP2_ASSET_OUTPUT")
var failed := false


func _initialize() -> void:
	call_deferred("_prepare")


func _prepare() -> void:
	for name in FILES:
		for path in ["res://" + FILES[name][0], "res://textures/" + FILES[name][1]]:
			if not ResourceLoader.exists(path):
				printerr("Missing Synty input ", path)
				quit(1)
				return
	for path in CLIPS.values():
		if not ResourceLoader.exists("res://animations/" + path):
			printerr("Missing Synty clip ", path)
			quit(1)
			return

	for name in ["western_revolver", "western_shotgun", "sword", "arrow"]:
		var model := _prop(name)
		_save(model, name)
		model.free()

	for role in ["melee", "ranged"]:
		var model := _mob(role)
		_save(model, role)
		model.free()
	if not failed:
		print("Prepared Synty combat scenes")
	quit(int(failed))


func _instance(path: String) -> Node3D:
	var model := (load("res://" + path) as PackedScene).instantiate() as Node3D
	# Pack the converted nodes themselves without a dependency on the FBX.
	model.scene_file_path = ""
	root.add_child(model)
	return model


func _skeleton(model: Node3D) -> Skeleton3D:
	return model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


func _model(name: String) -> Node3D:
	var model := _instance(FILES[name][0])
	for player in model.find_children("*", "AnimationPlayer", true, false):
		player.free()
	var image := Image.new()
	if image.load_png_from_buffer(FileAccess.get_file_as_bytes("res://textures/" + FILES[name][1])) != OK:
		printerr("Could not read texture for ", name)
		failed = true
	else:
		var size := image.get_size()
		var longest := maxi(size.x, size.y)
		if longest > MAX_ATLAS_SIZE:
			var ratio := float(MAX_ATLAS_SIZE) / longest
			image.resize(maxi(1, roundi(size.x * ratio)), maxi(1, roundi(size.y * ratio)), Image.INTERPOLATE_LANCZOS)
		image.generate_mipmaps()
	var material := StandardMaterial3D.new()
	material.albedo_texture = ImageTexture.create_from_image(image)
	material.roughness = 0.75
	if name == "melee":
		material.albedo_color = Color(1.0, 0.76, 0.67)
	elif name == "ranged":
		material.albedo_color = Color(1.0, 0.94, 0.72)
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		# Copy mesh and skin data into the local packed scene. FBX references
		# to PSDs and authoring paths are replaced by the staged PNG atlas.
		var mesh := part.mesh.duplicate() as ArrayMesh
		for surface in mesh.get_surface_count():
			mesh.surface_set_material(surface, material)
			part.set_surface_override_material(surface, null)
		part.mesh = mesh
		part.material_override = null
		if part.skin:
			part.skin = part.skin.duplicate()
		if name == "bow" and not str(part.name) in ["Wep_Longbow_01", "Wep_Longbow_String_01"]:
			part.hide()
	return model


func _prop(name: String) -> Node3D:
	var model := _model(name)
	var wrapper := Node3D.new()
	wrapper.name = name.capitalize()
	root.add_child(wrapper)
	model.reparent(wrapper, false)
	match name:
		"western_revolver", "western_shotgun": model.rotation.y = PI
		"sword", "arrow": model.rotation.x = -PI / 2.0
	if name == "bow":
		return wrapper
	var bounds := _bounds(wrapper)
	var length: float = {"western_revolver": 0.35, "western_shotgun": 0.68, "sword": 0.56, "arrow": 0.36}[name]
	model.scale *= length / bounds.size.z
	bounds = _bounds(wrapper)
	# Weapon scenes have their origin at the muzzle or blade tip. Projectile
	# scenes also put their tip at the origin and trail behind the hit point.
	var center_y := bounds.get_center().y
	if name in ["western_revolver", "western_shotgun"]:
		center_y = (0.055 if name == "western_revolver" else 0.049) * model.scale.y
	model.position -= Vector3(bounds.get_center().x, center_y, bounds.position.z)
	return wrapper


func _bounds(model: Node3D) -> AABB:
	var result := AABB()
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if part.visible:
			var bounds := model.global_transform.affine_inverse() * part.global_transform * part.get_aabb()
			result = result.merge(bounds) if result.has_volume() else bounds
	return result


func _mob(role: String) -> Node3D:
	var model := _model(role)
	var bounds := _bounds(model)
	model.scale *= MOB_HEIGHT / bounds.size.y
	model.rotation.y = PI
	var actor := Node3D.new()
	actor.name = "SkeletonMob"
	root.add_child(actor)
	model.reparent(actor, false)
	var skeleton := _skeleton(model)
	skeleton.reset_bone_poses()

	var player := AnimationPlayer.new()
	player.name = "AnimationPlayer"
	actor.add_child(player)
	var library := AnimationLibrary.new()
	player.add_animation_library("", library)
	var clips := ["idle", "run", "sword_idle", "slash"] if role == "melee" else ["idle", "run", "draw", "release"]
	for name in clips:
		var source := _instance("animations/" + CLIPS[name])
		var source_player := source.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
		var animation := _retarget(actor.get_path_to(skeleton), skeleton, _skeleton(source), source_player)
		if name in ["idle", "run", "sword_idle"]:
			animation.loop_mode = Animation.LOOP_LINEAR
		library.add_animation(name, animation)
		source.free()

	var hand := BoneAttachment3D.new()
	hand.bone_name = "Hand_R" if role == "melee" else "Hand_L"
	skeleton.add_child(hand)
	var carried := _prop("sword" if role == "melee" else "bow")
	carried.reparent(hand, false)
	if role == "melee":
		carried.position = Vector3(0.48, -0.03, 0.03)
		carried.rotation = Vector3(0.0, -PI / 2.0, 0.0)
	else:
		carried.scale = Vector3.ONE * 0.60
		carried.rotation = Vector3(0.0, 0.0, -PI / 2.0)
	return actor


func _retarget(path: NodePath, target: Skeleton3D, source: Skeleton3D, player: AnimationPlayer) -> Animation:
	var clip: StringName = player.get_animation_list()[0]
	player.play(clip)
	player.advance(0.0)
	var animation := Animation.new()
	animation.length = player.get_animation(clip).length
	var hips := target.find_bone("Hips")
	var tracks: Array[int] = []
	var source_bones: Array[int] = []
	var corrections: Array[Basis] = []
	for bone in target.get_bone_count():
		var name := target.get_bone_name(bone)
		var source_bone := _find_bone(source, name)
		var track := -1
		if name != "Root" and source_bone >= 0 and not target.get_bone_children(bone).is_empty():
			track = animation.add_track(Animation.TYPE_ROTATION_3D)
			animation.track_set_path(track, NodePath("%s:%s" % [path, name]))
		tracks.append(track)
		source_bones.append(source_bone)
		corrections.append(_joint_axes(target, bone, source))
	var translation := animation.add_track(Animation.TYPE_POSITION_3D)
	animation.track_set_path(translation, NodePath("%s:Hips" % path))
	var sampled: Array[Basis] = []
	sampled.resize(target.get_bone_count())
	var frames := ceili(animation.length * SAMPLE_RATE)
	for step in range(frames + 1):
		var time := minf(step / SAMPLE_RATE, animation.length)
		player.seek(time, true)
		source.force_update_all_bone_transforms()
		for bone in target.get_bone_count():
			var parent := target.get_bone_parent(bone)
			var parent_basis := sampled[parent] if parent >= 0 else Basis.IDENTITY
			var local := target.get_bone_rest(bone).basis.orthonormalized()
			if tracks[bone] >= 0:
				var pose := source.get_bone_global_pose(source_bones[bone]).basis.orthonormalized()
				local = parent_basis.inverse() * pose * corrections[bone]
				animation.rotation_track_insert_key(tracks[bone], time, local.get_rotation_quaternion().normalized())
			sampled[bone] = parent_basis * local
		# Keep pelvis bob and sway. The server owns translation across the map.
		var pelvis := source.get_bone_pose_position(source_bones[hips])
		pelvis.x = clampf(pelvis.x, -0.16, 0.16)
		pelvis.z = clampf(pelvis.z, -0.16, 0.16)
		animation.position_track_insert_key(translation, time, pelvis)
	return animation


func _find_bone(skeleton: Skeleton3D, name: String) -> int:
	var index := skeleton.find_bone(name)
	if index < 0 and name.ends_with("_2"):
		index = skeleton.find_bone(name.trim_suffix("_2") + "_1")
	return index


func _joint_axes(target: Skeleton3D, bone: int, source: Skeleton3D) -> Basis:
	var authored := PackedStringArray()
	for child in target.get_bone_children(bone):
		authored.append(target.get_bone_name(child))
	var names: Array = AXIS_CHILDREN.get(target.get_bone_name(bone), Array(authored))
	var src := PackedVector3Array()
	var dst := PackedVector3Array()
	for name: String in names:
		var index := _find_bone(source, name)
		if index >= 0:
			var source_axis := source.get_bone_pose_position(index).normalized()
			var target_axis := target.get_bone_rest(target.find_bone(name)).origin.normalized()
			if not source_axis.is_zero_approx() and not target_axis.is_zero_approx():
				src.append(source_axis)
				dst.append(target_axis)
	if src.is_empty():
		return Basis.IDENTITY
	if src.size() >= 2 and src[0].cross(src[1]).length_squared() > 0.01 and dst[0].cross(dst[1]).length_squared() > 0.01:
		var src_z := src[0].cross(src[1]).normalized()
		var dst_z := dst[0].cross(dst[1]).normalized()
		return Basis(src[0], src_z.cross(src[0]), src_z) * Basis(dst[0], dst_z.cross(dst[0]), dst_z).inverse()
	return Basis(Quaternion(dst[0], src[0]))


func _set_owner(node: Node, parent: Node) -> void:
	for child in node.get_children():
		child.owner = parent
		_set_owner(child, parent)


func _save(scene: Node3D, name: String) -> void:
	_set_owner(scene, scene)
	var packed := PackedScene.new()
	if packed.pack(scene) != OK or ResourceSaver.save(packed, output.path_join(name + ".scn"), ResourceSaver.FLAG_COMPRESS) != OK:
		printerr("Could not save Synty scene ", name)
		failed = true
