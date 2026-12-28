extends Node3D

const CombatArt = preload("res://game/combat_art.gd")
const Motor = preload("res://game/motor.gd")
const COLLAPSE_ANGLES := {
	"Hips": Vector3.ZERO, "Spine_01": Vector3.ZERO, "Spine_02": Vector3.ZERO,
	"Spine_03": Vector3.ZERO, "Neck": Vector3.ZERO, "Head": Vector3(0.04, 0.30, 0.0),
	"Clavicle_L": Vector3.ZERO, "Clavicle_R": Vector3.ZERO,
	"Shoulder_L": Vector3(-0.12, 0.15, -0.87), "Shoulder_R": Vector3(-0.19, -0.14, 1.03),
	"Elbow_L": Vector3(-0.22, 0.0, 0.0), "Elbow_R": Vector3(-0.28, 0.0, 0.0),
	"Hand_L": Vector3.ZERO, "Hand_R": Vector3.ZERO,
	"UpperLeg_L": Vector3(-0.12, 0.0, 0.14), "UpperLeg_R": Vector3(-0.24, 0.0, -0.07),
	"LowerLeg_L": Vector3(0.18, 0.0, 0.0), "LowerLeg_R": Vector3(0.29, 0.0, 0.0),
}

var player: AnimationPlayer
var skeleton: Skeleton3D
var ranged := false
var action_tick := -1
var life := -1
var attack_left := 0.0
var falling := false
var slump_start: Dictionary[int, Quaternion] = {}
var slump_end: Dictionary[int, Quaternion] = {}
var hips := -1
var hips_start := Vector3.ZERO


func equip(is_ranged: bool) -> bool:
	ranged = is_ranged
	var model := CombatArt.instantiate("ranged" if ranged else "melee")
	if model == null:
		return false
	add_child(model)
	player = model.get_node("AnimationPlayer") as AnimationPlayer
	skeleton = model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	hips = skeleton.find_bone("Hips")
	return true


func present(delta: float, speed: float, crouch: float, current_life: int, shot_tick: int, clock: float,
		draw_progress: float) -> void:
	position.y = -Motor.STANDING_HEIGHT * 0.5
	scale.y = 1.0 - crouch * Motor.HEIGHT_CHANGE / Motor.STANDING_HEIGHT
	var idle := &"idle" if ranged else &"sword_idle"
	if falling:
		falling = false
		rotation = Vector3.ZERO
		skeleton.reset_bone_poses()
		player.stop()
	if life != current_life:
		life = current_life
		action_tick = -1
		attack_left = 0.0
		player.play(idle)
	if shot_tick >= 0 and shot_tick != action_tick and shot_tick <= clock:
		action_tick = shot_tick
		var attack_clip := &"release" if ranged else &"slash"
		var elapsed := (clock - shot_tick) * Motor.DT
		attack_left = player.get_animation(attack_clip).length - elapsed
		if attack_left > 0.0:
			player.speed_scale = 1.0
			player.play(attack_clip)
			player.seek(elapsed, true)
	if attack_left > 0.0:
		attack_left -= delta
		return
	if draw_progress >= 0.0:
		if player.assigned_animation != &"draw":
			player.play(&"draw", 0.0)
		player.speed_scale = 0.0
		player.seek(draw_progress * player.get_animation(&"draw").length, true)
		return
	var clip := idle
	var rate := 1.0
	if speed > 0.35:
		clip = &"run"
		rate = clampf(speed / 4.0, 0.55, 1.6)
	if player.assigned_animation != clip:
		player.play(clip, 0.12)
	player.speed_scale = rate


func present_death(crouch: float, progress: float) -> void:
	if not falling:
		falling = true
		if not player.is_playing():
			player.play(&"idle" if ranged else &"sword_idle")
			player.advance(0.0)
		player.pause()
		if hips >= 0:
			hips_start = skeleton.get_bone_pose_position(hips)
		for bone_name in COLLAPSE_ANGLES:
			var bone := skeleton.find_bone(bone_name)
			if bone < 0:
				continue
			slump_start[bone] = skeleton.get_bone_pose_rotation(bone)
			var parent_rest := skeleton.get_bone_global_rest(skeleton.get_bone_parent(bone)).basis.orthonormalized()
			var bend := parent_rest.inverse() * Basis.from_euler(COLLAPSE_ANGLES[bone_name]) * parent_rest
			slump_end[bone] = (bend * skeleton.get_bone_rest(bone).basis.orthonormalized()).get_rotation_quaternion()
	var buckle := sin(progress * PI)
	scale.y = lerpf(1.0 - crouch * Motor.HEIGHT_CHANGE / Motor.STANDING_HEIGHT, 1.0, progress)
	position.y = -Motor.STANDING_HEIGHT * 0.5 + 0.14 * progress - 0.09 * buckle
	rotation = Vector3(0.5 * PI * progress, 0.0, 0.1 * buckle)
	for bone in slump_start:
		skeleton.set_bone_pose_rotation(bone, slump_start[bone].slerp(slump_end[bone], progress))
	if hips >= 0:
		skeleton.set_bone_pose_position(hips, hips_start.lerp(skeleton.get_bone_rest(hips).origin, progress))
