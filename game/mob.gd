extends RefCounted

const Motor = preload("res://game/motor.gd")
const ATTACK_GAP := 1.0
const CHASE_SPEED := 4.5
# 30 fps longsword swing. Contact at frame 27, recovery ends at frame 74.
const WINDUP_TICKS := 54
const COOLDOWN_TICKS := 94
const CORNER_RADIUS := 0.22
const REPATH_TICKS := 15
const PROGRESS_TICKS := 45
const STAGGER_TICKS := 60
const STAGGER_DECAY_TICKS := 60
const DAMAGE_UNITS_PER_HP := 3 * STAGGER_DECAY_TICKS

var windup_until := 0
var target_id := 0
var bow_side := 0.0
var path := PackedVector3Array()
var corner := 0
var next_route := 0
var route_goal := Vector3.INF
var simplify_epsilon := 0.0
var path_search_max_polygons := 0
var progress_at := 0
var progress_position := Vector3.ZERO
var motor: Motor
var heading := Vector3.ZERO
var yield_priority_until := 0
var melee_slot := -1
var melee_goal := Vector3.INF
var profile_paths := false
var path_queries := 0
var path_query_usec := 0
var stagger_damage := 0
var stagger_until := 0


func register_damage(damage: int, max_hp: int, now: int) -> bool:
	stagger_damage += damage * DAMAGE_UNITS_PER_HP
	if now < stagger_until or stagger_damage < max_hp * STAGGER_DECAY_TICKS:
		return false
	stagger_until = now + STAGGER_TICKS
	track(0)
	windup_until = 0
	heading = Vector3.ZERO
	motor.velocity = Vector3.UP * motor.velocity.y
	return true


static func feet(body: Motor) -> Vector3:
	return body.global_position - Vector3.UP * Motor.STANDING_HEIGHT * 0.5


func track(id: int) -> void:
	if target_id == id:
		return
	if target_id != 0:
		path.clear()
		corner = 0
		next_route = 0
	target_id = id
	windup_until = 0
	bow_side = 0.0
	melee_slot = -1
	melee_goal = Vector3.INF


func chase(map: RID, at: Vector3, goal: Vector3, now: int, take_path_turn: Callable) -> Vector3:
	if not map.is_valid():
		# Test Arena and Alder Landing have collision geometry but no navigation mesh.
		path = PackedVector3Array([at, goal])
		corner = 1
	elif now >= next_route:
		var stalled := now >= progress_at and at.distance_squared_to(progress_position) < 0.16
		var needs_path := stalled or corner >= path.size() or route_goal.distance_squared_to(goal) > 0.36
		if not needs_path or not take_path_turn.is_valid() or take_path_turn.call():
			if needs_path:
				var started := Time.get_ticks_usec() if profile_paths else 0
				var route := _route(map, at, goal, path_search_max_polygons)
				if simplify_epsilon > 0.0:
					route = NavigationServer3D.simplify_path(route, simplify_epsilon)
				if profile_paths:
					path_queries += 1
					path_query_usec += Time.get_ticks_usec() - started
				# Keep the original segment entry for right of way when replanning
				# from inside a passage returns the same remaining corners.
				# A simplified route can hide the turn back onto the mesh.
				var reenter := stalled and simplify_epsilon > 0.0
				if reenter or corner == 0 or route.size() < 2 or route.slice(1) != path.slice(corner):
					path = route
					corner = 0
				route_goal = goal
			if now >= progress_at:
				progress_at = now + PROGRESS_TICKS
				progress_position = at
			next_route = now + REPATH_TICKS

	_advance(at)
	if corner >= path.size():
		return Vector3.ZERO
	var offset := Motor.horizontal(path[corner] - at)
	# Ground friction needs more room to brake as the movement speed increases.
	var slow_radius := CHASE_SPEED / Motor.GROUND_FRICTION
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


static func _route(map: RID, at: Vector3, goal: Vector3, max_polygons := 0) -> PackedVector3Array:
	var start := NavigationServer3D.map_get_closest_point(map, at)
	var end := NavigationServer3D.map_get_closest_point(map, goal)
	if absf(start.y - at.y) > 0.55 or Motor.horizontal(start - at).length_squared() > 2.25:
		return PackedVector3Array()
	if absf(end.y - goal.y) > 0.75 or Motor.horizontal(end - goal).length_squared() > 2.25:
		return PackedVector3Array()
	if max_polygons > 0:
		var query := NavigationPathQueryParameters3D.new()
		query.map = map
		query.start_position = start
		query.target_position = end
		query.path_search_max_polygons = max_polygons
		query.metadata_flags = 0
		var result := NavigationPathQueryResult3D.new()
		NavigationServer3D.query_path(query, result)
		return result.get_path()
	return NavigationServer3D.map_get_path(map, start, end, true)


func _advance(at: Vector3) -> void:
	while corner < path.size() and absf(path[corner].y - at.y) < 0.45:
		# The first point brings a displaced hull back onto the mesh. Cutting
		# this corner can keep steering it into the same wall after a replan.
		var radius := CORNER_RADIUS
		if corner == 0 and simplify_epsilon > 0.0:
			radius = minf(radius, simplify_epsilon)
		if Motor.horizontal(path[corner] - at).length_squared() >= radius * radius:
			break
		corner += 1
