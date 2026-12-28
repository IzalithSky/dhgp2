extends RefCounted

const Motor = preload("res://game/motor.gd")
const Mob = preload("res://game/mob.gd")
const CHECK_TICKS := 6
const STALL_TICKS := 36
const PROGRESS_DISTANCE := 0.25
const BLOCK_DISTANCE := 0.4
const YIELD_DISTANCE := 2.4
const FOLLOW_GAP := 0.6
# Allow for a sprint between checks, braking, and room for exiting traffic.
const APPROACH_DISTANCE := Motor.SPRINT_SPEED * (CHECK_TICKS * Motor.DT + 1.0 / Motor.GROUND_FRICTION) \
	+ Motor.BODY_WIDTH + FOLLOW_GAP
const FLOW_ALIGNMENT := 0.5


class Group:
	var leader: int
	var heading: Vector3
	var last_progress: Vector3
	var deadline: int


var groups: Dictionary[int, Group] = {}
var waiting: Dictionary[int, Vector3] = {}
var exiting: Dictionary[int, bool] = {}
var route_queue: Array[int] = []
var route_requested: Dictionary[int, int] = {}
var path_used := false


func begin_tick(now: int) -> void:
	path_used = false
	while not route_queue.is_empty() and route_requested[route_queue.front()] < now - 1:
		route_requested.erase(route_queue.pop_front())


func forget(id: int) -> void:
	if route_requested.erase(id):
		route_queue.erase(id)
	waiting.erase(id)
	exiting.erase(id)
	for member in groups.keys():
		if member == id or groups[member].leader == id:
			groups.erase(member)


func take_path_turn(now: int, id: int) -> bool:
	if not route_requested.has(id):
		route_queue.append(id)
	route_requested[id] = now
	if path_used or route_queue.front() != id:
		return false
	route_queue.pop_front()
	route_requested.erase(id)
	path_used = true
	return true


func update(bots: Dictionary[int, Mob], now: int) -> void:
	var blockers: Dictionary[int, int] = {}
	var neighbors: Dictionary[int, Array] = {}
	waiting.clear()
	exiting.clear()
	for id in bots:
		var bot := bots[id]
		if bot.heading.is_zero_approx():
			continue
		if _should_wait(bots, id):
			waiting[id] = bot.path[bot.corner]
			continue
		var blocker := _blocker(bots, id)
		if blocker != 0:
			blockers[id] = blocker
			_link(neighbors, id, blocker)

	# Keep an established right of way while a yielding mob is still ahead.
	for id in groups:
		var group := groups[id]
		if id == group.leader or not bots.has(id) or not bots.has(group.leader):
			continue
		var leader := bots[group.leader]
		if not leader.heading.is_zero_approx() and in_lane(leader, bots[id], group.heading, YIELD_DISTANCE):
			_link(neighbors, group.leader, id)

	var next_groups: Dictionary[int, Group] = {}
	var visited := {}
	for id in neighbors:
		if visited.has(id):
			continue
		visited[id] = true
		var members: Array[int] = [id]
		var index := 0
		while index < members.size():
			for neighbor: int in neighbors[members[index]]:
				if not visited.has(neighbor):
					visited[neighbor] = true
					members.append(neighbor)
			index += 1
		var group := _leader(bots, blockers, members, now)
		if group == null:
			continue
		for member in members:
			next_groups[member] = group
	groups = next_groups


func _leader(bots: Dictionary[int, Mob], blockers: Dictionary[int, int], members: Array[int], now: int) -> Group:
	for id in members:
		var previous := groups.get(id) as Group
		if previous == null or previous.leader != id or bots[id].heading.is_zero_approx() or waiting.has(id):
			continue
		var position := bots[id].motor.global_position
		if position.distance_squared_to(previous.last_progress) >= PROGRESS_DISTANCE ** 2:
			previous.last_progress = position
			previous.deadline = now + STALL_TICKS
		if now < previous.deadline:
			previous.heading = bots[id].heading
			return previous
		bots[id].yield_priority_until = now + STALL_TICKS

	var leader := 0
	for id in members:
		var bot := bots[id]
		if bot.heading.is_zero_approx() or waiting.has(id) or now < bot.yield_priority_until:
			continue
		# Prefer the front of the queue. Use the actor ID to settle a head-on tie.
		if leader == 0 or (blockers.has(leader) and not blockers.has(id)) \
				or (blockers.has(leader) == blockers.has(id) and id > leader):
			leader = id
	if leader == 0:
		return null
	var group := Group.new()
	group.leader = leader
	group.heading = bots[leader].heading
	group.last_progress = bots[leader].motor.global_position
	group.deadline = now + STALL_TICKS
	return group


func _should_wait(bots: Dictionary[int, Mob], id: int) -> bool:
	var bot := bots[id]
	if bot.corner + 1 >= bot.path.size():
		return false
	var entry := bot.path[bot.corner]
	var exit := bot.path[bot.corner + 1]
	var distance_sq := Mob.feet(bot.motor).distance_squared_to(entry)
	if distance_sq > APPROACH_DISTANCE ** 2 or entry.distance_squared_to(exit) < (2.0 * Motor.BODY_WIDTH) ** 2:
		return false

	var following := false
	var give_way := false
	var occupied := false
	for other in bots:
		var peer := bots[other]
		if other == id or peer.corner >= peer.path.size():
			continue
		var goal := peer.path[peer.corner]
		# A stopped archer still occupies the lane. Keep the exit clear until
		# the mob has actually moved beyond the corner, even between shots.
		if entry.distance_squared_to(goal) < Motor.BODY_WIDTH ** 2 and peer.corner > 0 \
				and exit.distance_squared_to(peer.path[peer.corner - 1]) < Motor.BODY_WIDTH ** 2:
			var at := Mob.feet(peer.motor)
			var nearest := Geometry3D.get_closest_point_to_segment(at, entry, exit)
			if at.distance_squared_to(nearest) < (2.0 * Motor.BODY_WIDTH) ** 2:
				exiting[other] = true
				occupied = true
			continue
		if peer.corner >= 2 and entry.distance_squared_to(peer.path[peer.corner - 1]) < Motor.BODY_WIDTH ** 2 \
				and exit.distance_squared_to(peer.path[peer.corner - 2]) < Motor.BODY_WIDTH ** 2 \
				and Mob.feet(peer.motor).distance_squared_to(entry) < (2.0 * Motor.BODY_WIDTH) ** 2:
			exiting[other] = true
			occupied = true
			continue
		if peer.heading.is_zero_approx() or exit.distance_squared_to(goal) >= Motor.BODY_WIDTH ** 2:
			continue
		if peer.corner > 0 and entry.distance_squared_to(peer.path[peer.corner - 1]) < Motor.BODY_WIDTH ** 2:
			following = true
			continue
		# Mobh sides are approaching an empty segment. The closer mob enters first.
		if peer.corner + 1 < peer.path.size() and entry.distance_squared_to(peer.path[peer.corner + 1]) < Motor.BODY_WIDTH ** 2:
			var remaining_sq := Mob.feet(peer.motor).distance_squared_to(goal)
			if remaining_sq < distance_sq or (remaining_sq == distance_sq and other > id):
				give_way = true
	return occupied or (give_way and not following)


static func _blocker(bots: Dictionary[int, Mob], id: int) -> int:
	var bot := bots[id]
	var stalled := Motor.horizontal(bot.motor.velocity).length_squared() < 1.0
	var nearest := INF
	var result := 0
	for other in bots:
		if other == id:
			continue
		var alignment := bot.heading.dot(bots[other].heading)
		# Resolve head-on encounters while both mobs are still moving. Same-way
		# queues already brake every motor tick, so intervene only at close quarters.
		var gap := BLOCK_DISTANCE
		if alignment < -FLOW_ALIGNMENT:
			gap = YIELD_DISTANCE
		elif not stalled:
			continue
		elif alignment > FLOW_ALIGNMENT:
			gap *= 0.5
		if in_lane(bot, bots[other], bot.heading, gap):
			var distance := bot.motor.position.distance_squared_to(bots[other].motor.position)
			if distance < nearest:
				nearest = distance
				result = other
	return result


# The axis-aligned box projects wider on a diagonal.
static func hull_spacing(heading: Vector3) -> float:
	return Motor.BODY_WIDTH * (absf(heading.x) + absf(heading.z))


static func in_lane(leader: Mob, other: Mob, heading: Vector3, distance: float) -> bool:
	var delta := other.motor.global_position - leader.motor.global_position
	var along := delta.dot(heading)
	var spacing := hull_spacing(heading)
	return absf(delta.y) < 1.1 and along > 0.0 and along < spacing + distance \
		and absf(delta.dot(heading.cross(Vector3.UP))) < spacing - 0.06


static func _link(neighbors: Dictionary[int, Array], first: int, second: int) -> void:
	if not neighbors.has(first):
		neighbors[first] = []
	if not neighbors.has(second):
		neighbors[second] = []
	neighbors[first].append(second)
	neighbors[second].append(first)
