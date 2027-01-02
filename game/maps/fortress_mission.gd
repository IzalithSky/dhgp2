extends "res://game/maps/carmick_mission.gd"

const RegionMission = preload("res://game/maps/carmick_mission.gd")
const BOUNDARIES := [Vector2(-209.0, 0.0), Vector2(-82.0, 0.045), Vector2(120.0, 0.0)]
const FOOTPRINT := AABB(Vector3(-320, -10, -155), Vector3(645, 50, 310))
const MOB_BOUNDARY_LAYER := 8

@onready var regions: Array[RegionMission] = []


func _ready() -> void:
	regions.assign($Regions.get_children())


func region_at(world_position: Vector3) -> int:
	var at := to_local(world_position)
	if not FOOTPRINT.has_point(at):
		return -1
	for index in BOUNDARIES.size():
		var boundary: Vector2 = BOUNDARIES[index]
		if at.x < boundary.x + boundary.y * at.z:
			return index
	return BOUNDARIES.size()


func add_mob_boundaries() -> void:
	# Use the same seams for region membership and mob-only collision, including sidesteps.
	var body := StaticBody3D.new()
	body.name = "MobBoundaries"
	body.collision_layer = MOB_BOUNDARY_LAYER
	body.collision_mask = 0
	for boundary: Vector2 in BOUNDARIES:
		var collider := CollisionShape3D.new()
		var wall := BoxShape3D.new()
		wall.size = Vector3(0.05, FOOTPRINT.size.y, FOOTPRINT.size.z * Vector2(1.0, boundary.y).length())
		collider.shape = wall
		collider.position = Vector3(boundary.x, FOOTPRINT.get_center().y, 0.0)
		collider.rotation.y = atan(boundary.y)
		body.add_child(collider)
	add_child(body)


func waves(players: Array[Vector3], now: int) -> Array[Wave]:
	var result: Array[Wave] = []
	if players.is_empty():
		if phase != Phase.WAITING:
			phase = Phase.DEFEAT
		return result
	phase = Phase.CAPTURE
	var occupants: Array[Array] = []
	for region in regions:
		var positions: Array[Vector3] = []
		occupants.append(positions)
	for player in players:
		var index := region_at(player)
		if index >= 0:
			occupants[index].append(player)
	var offset := 0
	for index in regions.size():
		var region := regions[index]
		if occupants[index].is_empty():
			region.extraction_ticks = 0
		else:
			var due := region.tick(occupants[index], now)
			if region.phase == Phase.VICTORY:
				phase = Phase.VICTORY
				return []
			if due:
				result.append(Wave.new(region.enemy_spawns, occupants[index], offset, index))
		offset += region.enemy_spawns.get_child_count()
	return result


func state() -> Dictionary:
	var states: Array[Dictionary] = []
	for region in regions:
		states.append(region.state())
	return {"phase": phase, "regions": states}
