extends "res://game/mob_art.gd"

const LOCAL_ART := "res://local_assets/lineage_mobs"
const CONTACT_FRACTION := 0.55


static func load_model(model_name: String) -> PackedScene:
	if OS.has_environment("DHGP2_PLACEHOLDERS"):
		return null
	var folder := LOCAL_ART.path_join(model_name)
	var model := _read_scene(folder.path_join("model.gltf"))
	if not model:
		return null
	var animators := model.find_children("*", "AnimationPlayer", true, false)
	var rigs := model.find_children("*", "Skeleton3D", true, false)
	if animators.size() != 1 or rigs.size() != 1:
		model.free()
		return null
	var animator := animators[0] as AnimationPlayer
	for clip in [&"idle", &"walk", &"run", &"attack", &"death"]:
		if not animator.has_animation(clip):
			model.free()
			return null
		if clip in [&"idle", &"walk", &"run"]:
			animator.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	animator.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var rig := rigs[0] as Skeleton3D
	var bone := "Bow Bone" if model_name == "skeleton_archer" else "Sword Bone"
	if rig.find_bone(bone) >= 0:
		var equipment := _read_scene(folder.path_join("equipment.gltf"))
		if equipment:
			var socket := BoneAttachment3D.new()
			socket.name = "EquipmentMount"
			socket.bone_name = bone
			rig.add_child(socket)
			socket.add_child(equipment)
			socket.owner = model
			equipment.owner = model
			for part in equipment.find_children("*", "", true, false):
				part.owner = model
	var scene := PackedScene.new()
	var result := scene.pack(model)
	model.free()
	return scene if result == OK else null


static func _read_scene(path: String) -> Node3D:
	if not FileAccess.file_exists(path):
		return null
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	if document.append_from_file(path, state) != OK:
		return null
	return document.generate_scene(state) as Node3D


func attach(model: Node3D, is_ranged: bool) -> void:
	ranged = is_ranged
	add_child(model)
	var bounds := AABB()
	var first := true
	var socket := model.find_child("EquipmentMount", true, false)
	for instance: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if socket and socket.is_ancestor_of(instance):
			continue
		var local_bounds := model.global_transform.affine_inverse() * instance.global_transform * instance.get_aabb()
		bounds = local_bounds if first else bounds.merge(local_bounds)
		first = false
	var factor := Motor.STANDING_HEIGHT / maxf(bounds.size.y, 0.01)
	model.scale *= factor
	model.position.y = -bounds.position.y * factor
	model.rotation.y = PI
	player = model.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	skeleton = model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	position.y = -Motor.STANDING_HEIGHT * 0.5


func present(delta: float, speed: float, _crouch: float, current_life: int, shot_tick: int,
		clock: float, windup_progress: float) -> void:
	if life != current_life:
		life = current_life
		player.stop()
	var length := player.get_animation(&"attack").length
	var contact := length * CONTACT_FRACTION
	if windup_progress >= 0.0:
		_sample(&"attack", windup_progress * contact)
		return
	var age := (clock - shot_tick) * Motor.DT
	if shot_tick >= 0 and age >= 0.0 and age < length - contact:
		_sample(&"attack", contact + age)
		return
	var clip := &"idle" if speed < 0.15 else (&"walk" if speed < 1.6 else &"run")
	if player.assigned_animation != clip or not player.is_playing():
		player.play(clip, 0.10 if player.is_playing() else 0.0)
	var rate := 1.0 if clip == &"idle" else clampf(speed / (1.4 if clip == &"walk" else 4.0), 0.45, 1.65)
	player.advance(delta * rate)


func present_death(elapsed: float) -> void:
	_sample(&"death", minf(elapsed, player.get_animation(&"death").length))


func present_stagger(delta: float, elapsed: float, current_life: int) -> void:
	if elapsed < STAGGER_POSE_SECONDS:
		life = current_life
		present_death(elapsed)
	else:
		present(delta, 0.0, 0.0, current_life, -1, 0.0, -1.0)


func _sample(clip: StringName, at: float) -> void:
	if player.assigned_animation != clip or not player.is_playing():
		player.play(clip)
	player.seek(at, true)
