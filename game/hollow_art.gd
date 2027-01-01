extends "res://game/mob_art.gd"
## Presentation for the locally loaded PTDE rigs. Pose the limbs from the same
## interpolated movement, attacks and life state that drive the Synty actors.

const STEP_LENGTH := 1.7
const RELEASE_SECONDS := 0.32
const SLASH_SECONDS := 0.36

var phase := 0.0
var joints: Dictionary[String, int] = {}
var rests: Dictionary[String, Basis] = {}
var pelvis_position := Vector3.ZERO
var bow_string_position := Vector3.ZERO
var right_arm_length := 0.0
var right_forearm_length := 0.0


func attach(model: Node3D, is_ranged: bool) -> void:
	ranged = is_ranged
	# The models face +Z. DHGP2 actors face -Z.
	model.rotation.y = PI
	add_child(model)
	skeleton = model.get_node("Skeleton3D") as Skeleton3D
	for bone_name in ["Pelvis", "Spine1", "Head", "L Thigh", "R Thigh", "L Calf", "R Calf",
			"L UpperArm", "R UpperArm", "L Forearm", "R Forearm", "L Hand", "R Hand",
			"L ForeTwist", "R ForeTwist", "LCalfTwist", "RCalfTwist",
			"bpw_00" if ranged else "L_shield"]:
		var bone := skeleton.find_bone(bone_name)
		joints[bone_name] = bone
		rests[bone_name] = skeleton.get_bone_global_rest(bone).basis.orthonormalized()
	hips = joints["Pelvis"]
	pelvis_position = skeleton.get_bone_rest(hips).origin
	if ranged:
		joints["sword"] = skeleton.find_bone("sword")
		rests["sword"] = skeleton.get_bone_global_rest(joints["sword"]).basis.orthonormalized()
		joints["bow_string"] = skeleton.find_bone("bow_string")
		bow_string_position = skeleton.get_bone_rest(joints["bow_string"]).origin
		right_arm_length = skeleton.get_bone_rest(joints["R Forearm"]).origin.length()
		right_forearm_length = skeleton.get_bone_rest(joints["R Hand"]).origin.length()


func present(delta: float, speed: float, crouch: float, current_life: int, shot_tick: int, clock: float,
		draw_progress: float) -> void:
	if life != current_life or falling:
		life = current_life
		falling = false
		phase = 0.0
		rotation = Vector3.ZERO
	position.y = -Motor.STANDING_HEIGHT * 0.5
	scale.y = 1.0 - crouch * Motor.HEIGHT_CHANGE / Motor.STANDING_HEIGHT

	var stride := clampf(speed / 4.0, 0.0, 1.0)
	phase = fposmod(phase + delta * speed * TAU / STEP_LENGTH, TAU)
	var step := sin(phase) * stride
	skeleton.set_bone_pose_position(hips, pelvis_position - Vector3.UP * absf(step) * 0.06)
	_bend("L Thigh", -step * 0.63)
	_bend("R Thigh", step * 0.63)
	_bend("L Calf", maxf(0.0, -step) * 0.85)
	_bend("R Calf", maxf(0.0, step) * 0.85)
	_bend("Head", -0.08 * stride)

	var elapsed := INF
	if shot_tick >= 0 and shot_tick <= clock:
		elapsed = (clock - shot_tick) * Motor.DT
	if ranged:
		_bend("Spine1", 0.15 * stride)
		_pose_bow(draw_progress, elapsed)
	else:
		_pose_sword(stride, step, elapsed)
	_follow_twist_bones()


func _pose_bow(draw_progress: float, elapsed: float) -> void:
	var release := 1.0 - smoothstep(0.0, RELEASE_SECONDS, elapsed)
	var raise := maxf(release, smoothstep(0.0, 0.45, draw_progress))
	var pull := smoothstep(0.12, 1.0, draw_progress)
	_aim("L UpperArm", Vector3(0.3, -1, 0.2).lerp(Vector3(0.1, -0.06, 1), raise))
	_aim("L Forearm", Vector3(0.1, -0.45, 1).lerp(Vector3(0.04, 0.1, 1), raise))
	_pose_rotation("bpw_00", Basis(Vector3.UP, -PI * 0.5) * Basis(Vector3.RIGHT, -1.16 - 0.41 * raise))
	var string_bone := joints["bow_string"]
	skeleton.set_bone_pose_position(string_bone, bow_string_position - Vector3.RIGHT * pull * 0.32)
	var nock := skeleton.get_bone_global_pose(string_bone).origin
	var grip := Vector3(-0.32, 1.04, 0.27).lerp(nock + Vector3.FORWARD * 0.10, raise)
	grip += Vector3(-0.09, 0.04, -0.17) * release
	_pose_draw_arm(grip)

	# The nocked arrow shares the bow surface and is weighted to the
	# right-hand "sword" joint. Hide it once the server spawns the projectile.
	var arrow := joints["sword"]
	var hand := skeleton.get_bone_global_pose(joints["R Hand"])
	skeleton.set_bone_pose_position(arrow, hand.affine_inverse() * nock)
	_pose_rotation("sword", Basis(Vector3.UP, PI * 0.5))
	skeleton.set_bone_pose_scale(arrow, Vector3.ONE if draw_progress > 0.12 else Vector3.ONE * 0.001)


func _pose_draw_arm(grip: Vector3) -> void:
	var shoulder := skeleton.get_bone_global_pose(joints["R UpperArm"]).origin
	var reach := grip - shoulder
	var direction := reach.normalized()
	var distance := clampf(reach.length(), absf(right_arm_length - right_forearm_length) + 0.01,
		right_arm_length + right_forearm_length - 0.01)
	var along := (right_arm_length ** 2 - right_forearm_length ** 2 + distance ** 2) / (2.0 * distance)
	var bend := sqrt(maxf(0.0, right_arm_length ** 2 - along ** 2))
	var elbow_side := Vector3(-0.8, -0.6, 0.0).slide(direction).normalized()
	var elbow := direction * along + elbow_side * bend
	_aim("R UpperArm", elbow)
	_aim("R Forearm", direction * distance - elbow)


func _pose_sword(stride: float, step: float, elapsed: float) -> void:
	var swing := 1.0 - smoothstep(0.0, SLASH_SECONDS, elapsed)
	_pose_rotation("Spine1", Basis(Vector3.UP, 0.55 * swing) * Basis(Vector3.RIGHT, 0.12 * stride))
	_aim("R UpperArm", Vector3(-0.32 + swing * 0.85, -0.9 + swing * 0.65, 0.08 + step * 0.42 + swing))
	_aim("R Forearm", Vector3(-0.25 + swing, -0.45, 1.0))
	_pose_rotation("R Hand", Basis(Vector3.UP, swing * 1.1 - 0.25) * Basis(Vector3.RIGHT, 0.35 - swing * 0.4))
	_aim("L UpperArm", Vector3(0.42, -1.0, 0.3))
	_aim("L Forearm", Vector3(-0.75, -0.12, 0.65))
	_pose_rotation("L_shield", Basis(Vector3.UP, 0.18) * Basis(Vector3.RIGHT, 1.35))


func present_death(crouch: float, progress: float) -> void:
	if not falling:
		if life < 0:
			present(0.0, 0.0, crouch, 0, -1, 0.0, -1.0)
		falling = true
	var buckle := sin(progress * PI)
	position.y = -Motor.STANDING_HEIGHT * 0.5 + 0.16 * progress - 0.10 * buckle
	scale.y = lerpf(1.0 - crouch * Motor.HEIGHT_CHANGE / Motor.STANDING_HEIGHT, 1.0, progress)
	rotation = Vector3(PI * 0.5 * progress, 0.0, 0.12 * buckle)
	_bend("Head", progress * 0.32)
	_bend("L Thigh", -0.5 * buckle)
	_bend("R Thigh", -0.35 * buckle)
	_bend("L Calf", 0.70 * buckle)
	_bend("R Calf", 0.50 * buckle)
	_follow_twist_bones()


func _follow_twist_bones() -> void:
	# The twist joints share the forearm and calf pivots, as siblings.
	for pair in [["L ForeTwist", "L Forearm"], ["R ForeTwist", "R Forearm"],
			["LCalfTwist", "L Calf"], ["RCalfTwist", "R Calf"]]:
		skeleton.set_bone_pose_rotation(joints[pair[0]], skeleton.get_bone_pose_rotation(joints[pair[1]]))


func _bend(joint: String, angle: float) -> void:
	var bone := joints[joint]
	var rest := skeleton.get_bone_rest(bone).basis.orthonormalized().get_rotation_quaternion()
	var axis := rests[joint].inverse() * Vector3.RIGHT
	skeleton.set_bone_pose_rotation(bone, rest * Quaternion(axis.normalized(), angle))


func _aim(joint: String, direction: Vector3) -> void:
	_pose_rotation(joint, Basis(Quaternion(rests[joint].x, direction.normalized())))


func _pose_rotation(joint: String, turn: Basis) -> void:
	var bone := joints[joint]
	var parent := skeleton.get_bone_parent(bone)
	var parent_basis := skeleton.get_bone_global_pose(parent).basis.orthonormalized()
	var local := parent_basis.inverse() * turn * rests[joint]
	skeleton.set_bone_pose_rotation(bone, local.get_rotation_quaternion())
