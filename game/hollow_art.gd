extends "res://game/mob_art.gd"
## Play the local in-place clips on the same timeline as the interpolated mob.

const Arena = preload("res://game/arena.gd")
# Metres per second from the reference motion of each locomotion clip.
const ARCHER_SPEEDS := Vector2(0.885, 2.91)
const SOLDIER_SPEEDS := Vector2(0.695, 3.65)

var joints: Dictionary[String, int] = {}


func attach(model: Node3D, is_ranged: bool) -> void:
	ranged = is_ranged
	model.rotation.y = PI
	add_child(model)
	skeleton = model.get_node("Skeleton3D")
	player = model.get_node("AnimationPlayer")
	hips = skeleton.find_bone("Pelvis")
	for i in skeleton.get_bone_count():
		joints[skeleton.get_bone_name(i)] = i


func present(delta: float, speed: float, crouch: float, current_life: int, shot_tick: int, clock: float,
		windup_progress: float) -> void:
	position.y = -Motor.STANDING_HEIGHT * 0.5
	scale.y = 1.0 - crouch * Motor.HEIGHT_CHANGE / Motor.STANDING_HEIGHT
	if life != current_life:
		life = current_life
		player.stop()
	var contact := (Arena.BOW_WINDUP_TICKS if ranged else Arena.Mob.WINDUP_TICKS) * Motor.DT
	var time := -1.0
	if windup_progress >= 0.0:
		time = windup_progress * contact
	elif shot_tick >= 0 and shot_tick <= clock:
		time = contact + (clock - shot_tick) * Motor.DT
	if time >= 0.0 and time < player.get_animation(&"attack").length:
		if player.assigned_animation != &"attack":
			player.play(&"attack")
		player.seek(time, true)
	else:
		var rates := ARCHER_SPEEDS if ranged else SOLDIER_SPEEDS
		var clip := &"idle"
		var rate := 1.0
		if speed > 0.15:
			clip = &"walk" if speed < 1.6 else &"run"
			rate = speed / (rates.x if clip == &"walk" else rates.y)
		if player.assigned_animation != clip or not player.is_playing():
			player.play(clip, 0.12 if player.is_playing() else 0.0)
		player.advance(delta * rate)
	if ranged:
		# The nocked arrow shares the bow surface, weighted to the sword joint.
		var visible_arrow := windup_progress > 0.12
		skeleton.set_bone_pose_scale(joints["sword"], Vector3.ONE if visible_arrow else Vector3.ONE * 0.001)


func prepare_ragdoll() -> void:
	super.prepare_ragdoll()
	if ranged:
		var idle := player.get_animation(&"idle")
		var track := idle.find_track(NodePath("Skeleton3D:bow_string"), Animation.TYPE_POSITION_3D)
		skeleton.set_bone_pose_position(joints["bow_string"], idle.position_track_interpolate(track, 0.0))
		skeleton.set_bone_pose_scale(joints["sword"], Vector3.ONE * 0.001)
