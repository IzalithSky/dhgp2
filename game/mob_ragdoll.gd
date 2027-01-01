extends Node3D
## Cosmetic bodies in the view's world. Only the map can affect a corpse.

const Motor = preload("res://game/motor.gd")
const MobArt = preload("res://game/mob_art.gd")

var skeleton: Skeleton3D
var hull: Node3D
var bodies: Dictionary[int, RigidBody3D] = {}
var offsets: Dictionary[int, Transform3D] = {}
var twists: Dictionary[int, int] = {}
var life: int


func start(mob: MobArt, placeholder: Node3D, current_life: int, yaw: float) -> void:
	life = current_life
	top_level = true
	global_transform = Transform3D.IDENTITY
	var push := Vector3.BACK.rotated(Vector3.UP, yaw)
	var torso: RigidBody3D
	if mob:
		mob.prepare_ragdoll()
		skeleton = mob.skeleton
		var hollow := skeleton.find_bone("Pelvis") >= 0
		torso = _segment(mob.hips, skeleton.find_bone("Neck"), 0.18, 15.0)
		var head := skeleton.find_bone("Head")
		var ball := SphereShape3D.new()
		ball.radius = 0.13
		var skull := _body(head, _pose(head).origin + Vector3.UP * 0.07, ball, 4.0)
		_connect(torso, skull, _pose(head).origin, Vector3.UP, 0.55)
		for side in ["L", "R"]:
			if hollow:
				_limb(torso, side + " Thigh", side + " Calf", side + " Foot", 0.09)
				_limb(torso, side + " UpperArm", side + " Forearm", side + " Hand", 0.065)
				# The twist bones are siblings of the forearm and calf.
				_twist(side + " ForeTwist", side + " Forearm")
				_twist(side + "CalfTwist", side + " Calf")
			else:
				_limb(torso, "UpperLeg_" + side, "LowerLeg_" + side, "Ankle_" + side, 0.09)
				_limb(torso, "Shoulder_" + side, "Elbow_" + side, "Hand_" + side, 0.065)
	else:
		hull = placeholder
		var box := BoxShape3D.new()
		box.size = Vector3(Motor.BODY_WIDTH, Motor.STANDING_HEIGHT, Motor.BODY_WIDTH)
		torso = _body(-1, hull.global_position, box, 30.0)
		torso.global_basis = hull.global_basis.orthonormalized()
	for body in bodies.values():
		body.linear_velocity = push * 1.25
	torso.angular_velocity = Vector3.UP.cross(push) * 4.0


func _pose(bone: int) -> Transform3D:
	return skeleton.global_transform * skeleton.get_bone_global_pose(bone)


func _limb(torso: RigidBody3D, upper: String, lower: String, end: String, radius: float) -> void:
	var a := skeleton.find_bone(upper)
	var b := skeleton.find_bone(lower)
	var c := skeleton.find_bone(end)
	var proximal := _segment(a, b, radius, 3.5)
	var distal := _segment(b, c, radius * 0.85, 2.0)
	# Keep hands and the ends of the feet above the floor as the limb rolls.
	var tip := _pose(c).origin
	for child in skeleton.get_bone_children(c):
		var bone_name := skeleton.get_bone_name(child)
		if "Toe0" in bone_name or "Ball_" in bone_name or "Finger1" in bone_name or "Finger_01" in bone_name:
			tip = _pose(child).origin
			break
	var contact := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = radius
	contact.shape = sphere
	contact.position = distal.to_local(tip.lerp(_pose(c).origin, 0.4))
	distal.add_child(contact)
	_connect(torso, proximal, _pose(a).origin, _pose(b).origin - _pose(a).origin, 1.35)
	_connect(proximal, distal, _pose(b).origin, _pose(c).origin - _pose(b).origin, 1.1)


func _twist(bone_name: String, source: String) -> void:
	var bone := skeleton.find_bone(bone_name)
	var driver := skeleton.find_bone(source)
	twists[bone] = driver
	offsets[bone] = bodies[driver].global_transform.affine_inverse() * _pose(bone)


func _segment(bone: int, end: int, radius: float, mass: float) -> RigidBody3D:
	var a := _pose(bone).origin
	var b := _pose(end).origin
	var capsule := CapsuleShape3D.new()
	capsule.radius = radius
	capsule.height = a.distance_to(b) + radius
	var body := _body(bone, (a + b) * 0.5, capsule, mass)
	body.get_child(0).basis = Basis(Quaternion(Vector3.UP, a.direction_to(b)))
	return body


func _body(bone: int, center: Vector3, shape: Shape3D, mass: float) -> RigidBody3D:
	var body := RigidBody3D.new()
	body.collision_layer = 0
	body.collision_mask = Motor.WORLD_LAYER
	body.mass = mass
	body.angular_damp = 1.8
	body.position = center
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	add_child(body)
	bodies[bone] = body
	if skeleton:
		offsets[bone] = body.global_transform.affine_inverse() * _pose(bone)
	return body


func _connect(parent: RigidBody3D, child: RigidBody3D, pivot: Vector3, axis: Vector3, span: float) -> void:
	var joint := ConeTwistJoint3D.new()
	joint.transform = Transform3D(Basis(Quaternion(Vector3.RIGHT, axis.normalized())), pivot)
	joint.set_param(ConeTwistJoint3D.PARAM_SWING_SPAN, span)
	joint.set_param(ConeTwistJoint3D.PARAM_TWIST_SPAN, 0.6)
	joint.node_a = NodePath("../" + parent.name)
	joint.node_b = NodePath("../" + child.name)
	add_child(joint)


func update_pose() -> void:
	if hull:
		hull.global_transform = bodies[-1].global_transform
		return
	var inverse := skeleton.global_transform.affine_inverse()
	# Parents were inserted first. Unsimulated fingers, clothing and weapons
	# retain their local pose and travel with the simulated bones.
	for bone in bodies:
		skeleton.set_bone_global_pose(bone, inverse * bodies[bone].global_transform * offsets[bone])
	for bone in twists:
		skeleton.set_bone_global_pose(bone, inverse * bodies[twists[bone]].global_transform * offsets[bone])
