extends Node3D

const CombatArt = preload("res://game/combat_art.gd")
const Motor = preload("res://game/motor.gd")
const STAGGER_POSE_SECONDS := 0.3

var player: AnimationPlayer
var skeleton: Skeleton3D
var ranged := false
var action_tick := -1
var life := -1
var attack_left := 0.0
var hips := -1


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
	if ranged and draw_progress >= 0.0:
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


func prepare_ragdoll() -> void:
	player.pause()


static func stagger_angle(elapsed: float) -> float:
	return -0.48 * sin(PI * clampf(elapsed / STAGGER_POSE_SECONDS, 0.0, 1.0))


func present_stagger(delta: float, elapsed: float, current_life: int) -> void:
	attack_left = 0.0
	present(delta, 0.0, 0.0, current_life, -1, 0.0, -1.0)
	rotation.x = stagger_angle(elapsed)
