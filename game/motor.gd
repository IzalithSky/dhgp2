extends CharacterBody3D

const Command = preload("res://game/command.gd")

const WORLD_LAYER := 1
const ACTOR_LAYER := 2
const SOLID_LAYERS := WORLD_LAYER | ACTOR_LAYER
const DT := 1.0 / 60.0
const QUAKE_UNIT := 0.03
const WALK_SPEED := 150.0 * QUAKE_UNIT
const CROUCH_SPEED := (190.0 / 3.0) * QUAKE_UNIT
const SPRINT_SPEED := 320.0 * QUAKE_UNIT
const BHOP_CAP := 5000.0 * QUAKE_UNIT
const AI_SPEED_LIMIT := SPRINT_SPEED * 1.15
const STEEP_SLIDE_SPEED_LIMIT := SPRINT_SPEED * 1.15
const GROUND_ACCEL := 12.0
const GROUND_FRICTION := 8.0
const STOP_SPEED := 0.4
const JUMP_SPEED := 8.4
const GRAVITY := 24.0
const STEP_HEIGHT := 0.36
const WALKABLE := 0.70
const LAUNCH := Vector3(0, 8.5, -23)
const BODY_WIDTH := 0.7
const HULL_MARGIN := 0.005
const STANDING_HEIGHT := 1.7
const CROUCH_HEIGHT := STANDING_HEIGHT * (40.0 / 56.0)
const HEIGHT_CHANGE := STANDING_HEIGHT - CROUCH_HEIGHT
const GROUNDED_STATE := 1
const CROUCH_STATE := 8
const SPRINT_STATE := 16
const SPRINT_INPUT_STATE := 32
const EYE_DROP := STANDING_HEIGHT * (14.0 / 56.0)
const EYE := Vector3(0, 0.61, 0)
const PITCH_LIMIT := 1.55

var grounded := false
var ground_normal := Vector3.UP
var step_height := STEP_HEIGHT
var on_pad := false
var crouched := false
var sprinting := false
var sprint_input := false
var external_speed := 0.0
var ai_controlled := false
var hull: CollisionShape3D
var solid_body: StaticBody3D
var solid_hull: CollisionShape3D
var headroom: PhysicsShapeQueryParameters3D


func _ready() -> void:
	collision_layer = 0
	collision_mask = SOLID_LAYERS
	hull = CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(BODY_WIDTH, STANDING_HEIGHT, BODY_WIDTH)
	# Jolt rounds the box corners by the margin. Keep tread edges from
	# acting like short ramps that launch the player into the next riser.
	box.margin = HULL_MARGIN
	hull.shape = box
	add_child(hull)

	# Kinematic motion can defer its physics transform until the next step.
	# Publish a static hull immediately for the next actor's sweep and weapon rays.
	solid_body = StaticBody3D.new()
	solid_body.collision_layer = ACTOR_LAYER
	solid_body.collision_mask = 0
	solid_hull = CollisionShape3D.new()
	solid_hull.shape = box
	solid_body.add_child(solid_hull)
	add_child(solid_body)
	add_collision_exception_with(solid_body)

	var upper_hull := BoxShape3D.new()
	upper_hull.size = Vector3(BODY_WIDTH, HEIGHT_CHANGE, BODY_WIDTH)
	headroom = PhysicsShapeQueryParameters3D.new()
	headroom.shape = upper_hull
	headroom.collision_mask = collision_mask
	headroom.exclude = [solid_body.get_rid()]


func set_solid(active: bool) -> void:
	solid_body.collision_layer = ACTOR_LAYER if active else 0


func reset(at: Vector3) -> void:
	position = at
	velocity = Vector3.ZERO
	grounded = false
	ground_normal = Vector3.UP
	on_pad = false
	sprinting = false
	sprint_input = false
	external_speed = 0.0
	_set_crouched(false)
	solid_body.force_update_transform()


func save_state() -> Array:
	var flags := int(grounded) * GROUNDED_STATE | (int(on_pad) << 2) | int(crouched) * CROUCH_STATE
	flags |= int(sprinting) * SPRINT_STATE | int(sprint_input) * SPRINT_INPUT_STATE
	return [position, velocity, ground_normal, flags, external_speed]


func restore(state: Array) -> void:
	position = state[0]
	velocity = state[1]
	ground_normal = state[2]
	var flags: int = state[3]
	grounded = bool(flags & GROUNDED_STATE)
	on_pad = bool(flags & 4)
	sprinting = bool(flags & SPRINT_STATE)
	sprint_input = bool(flags & SPRINT_INPUT_STATE)
	external_speed = state[4]
	_set_crouched(bool(flags & CROUCH_STATE))
	solid_body.force_update_transform()


func eye_position() -> Vector3:
	return position + EYE - Vector3.UP * (EYE_DROP if crouched else 0.0)


func _set_crouched(active: bool) -> void:
	if crouched == active:
		return
	crouched = active
	var box := hull.shape as BoxShape3D
	box.size.y = CROUCH_HEIGHT if active else STANDING_HEIGHT
	# Keep the bottom of both hulls at the same height relative to the body.
	hull.position.y = -HEIGHT_CHANGE * 0.5 if active else 0.0
	solid_hull.position.y = hull.position.y


func _can_stand() -> bool:
	var upper_center := global_position + Vector3.UP * (CROUCH_HEIGHT * 0.5)
	headroom.transform = Transform3D(Basis.IDENTITY, upper_center)
	return get_world_3d().direct_space_state.intersect_shape(headroom, 1).is_empty()


static func accelerate(current: Vector3, wish: Vector3, speed: float, rate: float) -> Vector3:
	var gain := clampf(speed - current.dot(wish), 0.0, speed * rate * DT)
	return current + wish * gain


static func horizontal(value: Vector3) -> Vector3:
	return Vector3(value.x, 0, value.z)


func apply_command(command: PackedFloat32Array, pad: AABB) -> void:
	var buttons := int(command[5])
	tick(Vector2(command[1], command[2]), command[3], bool(buttons & Command.JUMP_HELD),
		pad, WALK_SPEED, bool(buttons & Command.JUMP_PRESSED), bool(buttons & Command.CROUCH_HELD),
		bool(buttons & Command.SPRINT_HELD))


func coast(pad: AABB) -> void:
	tick(Vector2.ZERO, 0.0, false, pad, WALK_SPEED, false, crouched, sprint_input)


func tick(axis: Vector2, yaw: float, jump: bool, pad: AABB, speed := WALK_SPEED, jump_press := false,
		crouch := false, sprint := false) -> void:
	if crouch or (crouched and _can_stand()):
		_set_crouched(crouch)
	sprint_input = sprint and not crouched
	var cap := AI_SPEED_LIMIT if ai_controlled else BHOP_CAP
	var flat := horizontal(velocity)
	var speed_budget := maxf(cap, flat.length() if ai_controlled else external_speed)
	if grounded and (jump or jump_press):
		velocity.y = JUMP_SPEED + maxf(velocity.y, 0.0)
		grounded = false

	sprinting = sprint_input and grounded and not axis.is_zero_approx()
	var wish := Vector3(axis.x, 0, axis.y).rotated(Vector3.UP, yaw).normalized()
	if grounded:
		if crouched:
			speed = minf(speed, CROUCH_SPEED)
		elif sprinting:
			speed = SPRINT_SPEED
	var wish_speed := minf(axis.length(), 1.0) * speed
	var gravity_delta := 0.0
	if grounded:
		# Accelerate along the surface. Adding the rise on top of a full
		# horizontal run speed creates a free boost at the crest of a ramp.
		var along := velocity.slide(ground_normal)
		var length := along.length()
		if length > 0.0:
			var remaining := maxf(0.0, length - maxf(length, STOP_SPEED) * GROUND_FRICTION * DT) / length
			along *= remaining
			external_speed *= remaining
		speed_budget = maxf(cap, horizontal(along).length() if ai_controlled else external_speed)
		var tangent := wish.slide(ground_normal).normalized()
		flat = horizontal(accelerate(along, tangent, wish_speed, GROUND_ACCEL))
	else:
		var rate := 1.0
		if absf(axis.y) < 0.001:
			rate = 70.0
			wish_speed = minf(wish_speed, 0.9)
		elif flat.dot(wish) < 0.0:
			rate = 2.5
		flat = accelerate(flat, wish, wish_speed, rate)
		if absf(axis.x) < 0.001 and flat.dot(wish) > 0.0:
			var alignment := flat.normalized().dot(wish)
			flat = flat.lerp(wish * flat.length(), 2.5 * alignment * alignment * DT).normalized() * flat.length()
		gravity_delta = GRAVITY * DT
		velocity.y -= gravity_delta

	# Input may steer or brake existing impulse speed. Apply a new pad impulse afterwards.
	flat = flat.limit_length(speed_budget)
	external_speed = minf(external_speed, flat.length())
	velocity = Vector3(flat.x, velocity.y, flat.z)
	if grounded:
		velocity.y = -flat.dot(ground_normal) / ground_normal.y
	var touching_pad := pad.has_point(position)
	if touching_pad and not on_pad:
		velocity += LAUNCH
		external_speed = horizontal(velocity).length()
		grounded = false
	on_pad = touching_pad

	var collision_speed_limit := horizontal(velocity).length()
	var can_step := grounded
	var start := transform
	# Sweep with the mean vertical speed, retain the end-of-tick velocity.
	var motion := (velocity + Vector3.UP * (gravity_delta * 0.5)) * DT
	var collision := move_and_collide(motion)
	grounded = false
	if collision and can_step and collision.get_normal().y < WALKABLE:
		var obstacle := collision.get_collider() as CollisionObject3D
		if obstacle and obstacle.collision_layer & WORLD_LAYER and _step(start, motion):
			collision = null
	for bounce in range(4):
		if not collision:
			break
		var normal := collision.get_normal()
		if velocity.dot(normal) < 0.0:
			velocity = velocity.slide(normal)
			if normal.y >= WALKABLE:
				grounded = true
				ground_normal = normal
		if bounce < 3:
			collision = move_and_collide(collision.get_remainder().slide(normal))

	if not grounded and (velocity.y <= 0.0 or can_step):
		var snap_distance := 0.025
		if can_step:
			# Follow a tread down, allowing for tiny upward velocities from flat mesh normals.
			snap_distance = step_height if velocity.y <= 0.01 else 0.12
		_find_floor(snap_distance)
	var post_slide := horizontal(velocity)
	# Walkable landings cannot turn fall speed into horizontal gain.
	# On a steep face, gravity must still be able to slide us downhill.
	if not grounded:
		if not ai_controlled and post_slide.length() > collision_speed_limit + 0.001:
			external_speed = post_slide.length()
		collision_speed_limit = maxf(collision_speed_limit, STEEP_SLIDE_SPEED_LIMIT)
	if post_slide.length() > collision_speed_limit:
		post_slide = post_slide.limit_length(collision_speed_limit)
		velocity.x = post_slide.x
		velocity.z = post_slide.z
	if grounded and velocity.y < 0.0:
		velocity.y = -post_slide.dot(ground_normal) / ground_normal.y
	# An input-driven sprint can exceed a fading impulse without replenishing it.
	external_speed = minf(external_speed, post_slide.length())
	# Against a wall, sprint input may produce no movement at all.
	sprinting = sprinting and horizontal(position - start.origin).length_squared() > 0.001 ** 2
	solid_body.force_update_transform()


func _step(start: Transform3D, motion: Vector3) -> bool:
	var blocked := transform
	transform = start
	if move_and_collide(Vector3.UP * step_height):
		transform = blocked
		return false
	if move_and_collide(horizontal(motion)) or not _find_floor(step_height + 0.04, true):
		transform = blocked
		return false
	return true


func _find_floor(distance: float, allow_step_edge := false) -> bool:
	var motion := Vector3.DOWN * distance
	var probe := move_and_collide(motion, true)
	if not probe:
		return false
	var normal := probe.get_normal()
	# A down sweep onto a stair's rounded edge can hit before its flat top.
	# Keep the safe step position and let the next tick find walkable ground.
	if normal.y < WALKABLE and (not allow_step_edge or normal.y <= 0.0):
		return false
	if velocity.y > 0.0 and velocity.dot(normal) > 0.3:
		return false
	move_and_collide(motion)
	ground_normal = normal
	grounded = normal.y >= WALKABLE
	return true
