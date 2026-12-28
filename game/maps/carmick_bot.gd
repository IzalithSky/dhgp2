extends RefCounted

const Motor = preload("res://game/motor.gd")
const VIEW_DISTANCE := 30.0
const NEAR_DISTANCE := 3.0
const MEMORY_TICKS := 300
const WINDUP_TICKS := 18
const FLEE_HEALTH := 25
const FLEE_RANGE := 35.0
const CORNER_RADIUS := 0.22
const REPATH_TICKS := 15
const PROGRESS_TICKS := 45

enum Move { PATROL, CHASE, APPROACH, ATTACK, DODGE, FLEE }

var move := Move.PATROL
var patrol_index := 0
var target_id := 0
var last_seen := Vector3.ZERO
var forget_at := 0
var windup_until := 0
var path := PackedVector3Array()
var corner := 0
var next_route := 0
var route_goal := Vector3.INF
var progress_at := 0
var progress_position := Vector3.ZERO
var rng := RandomNumberGenerator.new()


func _init(id: int, now: int, patrol_count: int) -> void:
	rng.seed = absi(id) + now * 31
	patrol_index = (absi(id) - 1) % patrol_count
	next_route = now + absi(id) % REPATH_TICKS


static func feet(motor: Motor) -> Vector3:
	return motor.global_position - Vector3.UP * Motor.STANDING_HEIGHT * 0.5


func remember(id: int, at: Vector3, now: int) -> void:
	target_id = id
	last_seen = at
	forget_at = now + MEMORY_TICKS


func navigate(map: RID, at: Vector3, now: int, action: Move, goal: Vector3,
		patrol: Array[Vector3], speed: float) -> Vector3:
	var changed := move != action
	if changed:
		move = action
		path.clear()
		corner = 0
		next_route = now
		route_goal = Vector3.INF
		progress_at = now + PROGRESS_TICKS
		progress_position = at
	if move == Move.ATTACK:
		if changed:
			windup_until = now + WINDUP_TICKS
		return Vector3.ZERO

	_advance(at)
	if now >= next_route:
		var stalled := false
		if now >= progress_at:
			stalled = corner < path.size() and at.distance_squared_to(progress_position) < 0.16
			progress_at = now + PROGRESS_TICKS
			progress_position = at
		match move:
			Move.PATROL:
				if route_goal == patrol[patrol_index] and (corner >= path.size() or stalled):
					patrol_index = (patrol_index + 1) % patrol.size()
				if route_goal != patrol[patrol_index]:
					_set_route(_route(map, at, patrol[patrol_index], true))
					route_goal = patrol[patrol_index]
			Move.CHASE:
				if stalled or path.is_empty() or route_goal.distance_squared_to(goal) > 0.36:
					_set_route(_route(map, at, goal))
					route_goal = goal
			_:
				if stalled or corner >= path.size() or (move == Move.FLEE
						and route_goal.distance_squared_to(goal) > 4.0):
					_set_route(_maneuver(map, at, goal))
					route_goal = goal
		next_route = now + REPATH_TICKS + (rng.randi_range(0, 4) if move == Move.PATROL else 0)

	_advance(at)
	if corner >= path.size():
		return Vector3.ZERO
	var offset := Motor.horizontal(path[corner] - at)
	# Ground friction needs more room to brake as the movement speed increases.
	var slow_radius := speed / Motor.GROUND_FRICTION
	var direction := offset.normalized()
	var distance := offset.length()
	# Triangulation adds points even along straight stretches. Brake for the turn.
	for index in range(corner + 1, path.size()):
		if distance >= slow_radius:
			break
		var segment := Motor.horizontal(path[index] - path[index - 1])
		if segment.length_squared() < 0.0001:
			continue
		if direction.dot(segment.normalized()) < 0.99:
			break
		distance += segment.length()
	return direction * minf(1.0, distance / slow_radius)


func _maneuver(map: RID, at: Vector3, goal: Vector3) -> PackedVector3Array:
	var toward := Motor.horizontal(goal - at).normalized()
	var side := toward.cross(Vector3.UP)
	var side_sign := -1.0 if rng.randf() < 0.5 else 1.0
	for attempt in 3:
		var offset := side * side_sign * rng.randf_range(1.0, 2.4)
		match move:
			Move.FLEE:
				offset -= toward * (8.0 - attempt * 2.5)
			Move.APPROACH:
				offset += toward * rng.randf_range(2.0, 3.6)
		var candidate := at + offset
		var route := _route(map, at, candidate, true)
		if route.size() >= 2 and route[-1].distance_squared_to(at) > 0.6:
			if move != Move.FLEE or route[-1].distance_squared_to(goal) > at.distance_squared_to(goal):
				return route
		side_sign = -side_sign
	if move == Move.APPROACH:
		return _route(map, at, goal)
	return PackedVector3Array()


static func _route(map: RID, at: Vector3, goal: Vector3, require_destination := false) -> PackedVector3Array:
	var start := NavigationServer3D.map_get_closest_point(map, at)
	var end := NavigationServer3D.map_get_closest_point(map, goal)
	if absf(start.y - at.y) > 0.55 or Motor.horizontal(start - at).length_squared() > 2.25:
		return PackedVector3Array()
	if absf(end.y - goal.y) > 0.75 or Motor.horizontal(end - goal).length_squared() > 2.25:
		return PackedVector3Array()
	var route := NavigationServer3D.map_get_path(map, start, end, true)
	if require_destination and (route.is_empty() or route[-1].distance_squared_to(end) > 0.04):
		return PackedVector3Array()
	return route


func _set_route(route: PackedVector3Array) -> void:
	path = route
	corner = 0


func _advance(at: Vector3) -> void:
	while corner < path.size() and absf(path[corner].y - at.y) < 0.45 \
			and Motor.horizontal(path[corner] - at).length_squared() < CORNER_RADIUS ** 2:
		corner += 1
