extends CharacterBody3D

enum Profile { VQ3, WARSOW_CLASSIC }

const DT := 1.0 / 60.0
const RUN_SPEED := 9.6
const SPEED_CAP := 16.0
const JUMP_SPEED := 8.4
const GRAVITY := 24.0
const STEP_HEIGHT := 0.36
const WALKABLE := 0.70
const LAUNCH := Vector3(0, 8.5, -23)
const EYE := Vector3(0, 0.61, 0)
const PITCH_LIMIT := 1.55

var grounded := false
var ground_normal := Vector3.UP
var jump_held := false
var on_pad := false


func _ready() -> void:
	collision_layer = 2
	collision_mask = 1
	var hull := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.7, 1.7, 0.7)
	hull.shape = box
	add_child(hull)


func reset(at: Vector3) -> void:
	position = at
	velocity = Vector3.ZERO
	grounded = false
	ground_normal = Vector3.UP
	jump_held = false
	on_pad = false


func save_state() -> Array:
	return [position, velocity, ground_normal, int(grounded) | (int(jump_held) << 1) | (int(on_pad) << 2)]


func restore(state: Array) -> void:
	position = state[0]
	velocity = state[1]
	ground_normal = state[2]
	var flags: int = state[3]
	grounded = bool(flags & 1)
	jump_held = bool(flags & 2)
	on_pad = bool(flags & 4)


static func accelerate(current: Vector3, wish: Vector3, speed: float, rate: float) -> Vector3:
	var gain := clampf(speed - current.dot(wish), 0.0, speed * rate * DT)
	return current + wish * gain


static func horizontal(value: Vector3) -> Vector3:
	return Vector3(value.x, 0, value.z)


func tick(axis: Vector2, yaw: float, jump: bool, profile: int, pad: AABB, speed := RUN_SPEED) -> void:
	var classic := profile == Profile.WARSOW_CLASSIC
	var flat := horizontal(velocity)
	var speed_budget := maxf(SPEED_CAP, flat.length())
	var jumping := grounded and jump and (classic or not jump_held)
	jump_held = jump
	if jumping:
		velocity.y = JUMP_SPEED + (maxf(velocity.y, 0.0) if classic else 0.0)
		grounded = false

	var wish := Vector3(axis.x, 0, axis.y).rotated(Vector3.UP, yaw).normalized()
	var wish_speed := minf(axis.length(), 1.0) * speed
	if grounded:
		var length := flat.length()
		var friction := 8.0 if classic else 6.0
		var stop_speed := 0.4 if classic else 3.0
		if length > 0.0:
			flat *= maxf(0.0, length - maxf(length, stop_speed) * friction * DT) / length
		speed_budget = maxf(SPEED_CAP, flat.length())
		flat = accelerate(flat, wish, wish_speed, 12.0 if classic else 10.0)
	else:
		var rate := 1.0
		if classic:
			if absf(axis.y) < 0.001:
				rate = 70.0
				wish_speed = minf(wish_speed, 0.9)
			elif flat.dot(wish) < 0.0:
				rate = 2.5
		flat = accelerate(flat, wish, wish_speed, rate)
		if classic and absf(axis.x) < 0.001 and flat.dot(wish) > 0.0:
			var alignment := flat.normalized().dot(wish)
			flat = flat.lerp(wish * flat.length(), 2.5 * alignment * alignment * DT).normalized() * flat.length()
		velocity.y -= GRAVITY * DT

	# Input may steer or brake existing impulse speed. Apply a new pad impulse afterwards.
	flat = flat.limit_length(speed_budget)
	velocity = Vector3(flat.x, velocity.y, flat.z)
	if grounded:
		velocity.y = -flat.dot(ground_normal) / ground_normal.y
	var touching_pad := pad.has_point(position)
	if touching_pad and not on_pad:
		velocity += LAUNCH
		grounded = false
	on_pad = touching_pad

	var collision_speed_limit := horizontal(velocity).length()
	var can_step := grounded
	var start := transform
	var motion := velocity * DT
	var collision := move_and_collide(motion)
	grounded = false
	if collision and can_step and collision.get_normal().y < WALKABLE and _step(start, motion):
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
			elif normal.y > 0.05 and not classic:
				velocity.y = minf(velocity.y, 0.0)
		if bounce < 3:
			collision = move_and_collide(collision.get_remainder().slide(normal))

	if not grounded and (velocity.y <= 0.0 or can_step):
		_find_floor(0.12 if can_step else 0.025)
	var post_slide := horizontal(velocity)
	if post_slide.length() > collision_speed_limit:
		# Landing and slope projection must not turn falling speed into horizontal gain.
		post_slide = post_slide.limit_length(collision_speed_limit)
		velocity.x = post_slide.x
		velocity.z = post_slide.z
	if grounded and velocity.y < 0.0:
		velocity.y = 0.0


func _step(start: Transform3D, motion: Vector3) -> bool:
	var blocked := transform
	transform = start
	if move_and_collide(Vector3.UP * STEP_HEIGHT):
		transform = blocked
		return false
	if move_and_collide(horizontal(motion)) or not _find_floor(STEP_HEIGHT + 0.04):
		transform = blocked
		return false
	return true


func _find_floor(distance: float) -> bool:
	var motion := Vector3.DOWN * distance
	var probe := move_and_collide(motion, true)
	if not probe or probe.get_normal().y < WALKABLE:
		return false
	move_and_collide(motion)
	ground_normal = probe.get_normal()
	grounded = true
	return true
