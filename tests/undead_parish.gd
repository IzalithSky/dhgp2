extends "res://tests/checks.gd"

const Game = preload("res://ui/main.tscn")
const Arena = preload("res://game/arena.gd")
const Session = preload("res://game/session.gd")
const Motor = Arena.Motor
const Parish = Arena.Parish
const Mission = Arena.CarmickMission
const MAP_ID := Arena.MapId.UNDEAD_PARISH


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var game := Game.instantiate()
	root.add_child(game)
	var directory := Parish.Archive.find_install()
	if not directory.is_empty():
		game._show("settings")
		game.dark_souls_dialog.dir_selected.emit(directory.get_base_dir())
		game.menu.get_node("Apply").pressed.emit()
		var settings := preload("res://ui/view_settings.gd").new()
		settings.load_saved()
		check(settings.dark_souls_path == directory.get_base_dir()
			and Parish.Archive.data_dir(settings.dark_souls_path) == directory,
			"selecting the game folder persists and resolves to DATA")
	game._show("singleplayer")
	var picker := game.menu.get_node("Map") as OptionButton
	picker.select(picker.get_item_index(MAP_ID))
	game.menu.get_node("StartSingleplayer").pressed.emit()
	var session: Session = game.session
	if not Parish.available():
		check(session.mode == Session.Mode.CLOSED and session.arena == null
			and "assets required" in picker.get_item_text(picker.selected)
			and Parish.INSTALL_MESSAGE in game.notice.text, "missing local data leaves the menu playable")
		game.free()
		finish("Undead Parish missing-install handling")
		return
	check(session.mode == Session.Mode.SINGLEPLAYER and session.arena.map_id == MAP_ID,
		"Singleplayer loads Undead Parish")
	if not session.arena:
		finish("Undead Parish startup")
		return
	await frames(6)
	var arena := session.arena
	await _wait_for_navigation(arena.navigation_region)
	session.set_physics_process(false)
	check(arena.actors.size() == 7 and arena.pickups.size() == 32 and arena.actors[1].motor.grounded,
		"six enemies, three ammo types and a medkit at each of eight player starts")
	for id in arena.pickups:
		var at: Vector3 = arena.pickups[id][0]
		var in_reach := false
		for spawn: Vector3 in Parish.PLAYER_SPAWNS:
			var eye := spawn + Motor.EYE
			if Arena.pickup_target(arena.pickups, eye, eye.direction_to(at), arena.get_world_3d().direct_space_state) == id:
				in_reach = true
				break
		check(in_reach, "a player can collect the supply at %s from a spawn" % at)
	check(arena.mission.capture_points.get_child_count() == 16 and session.mission_state.points.size() == 3,
		"three live capture sites out of sixteen")
	for id in arena.actors.keys():
		if id < 0:
			arena.remove_actor(id)
	# The chase probes stand on each objective for several seconds. Keep
	# them from completing a random subset of the mission before the test.
	arena.mission.active.clear()
	arena.mission.remaining_points.clear()
	arena.mission.next_wave = 100000
	_check_routes(arena, arena.navigation_region.get_navigation_map())
	_check_walks(arena.actors[1].motor)
	arena.mission.phase = Mission.Phase.WAITING
	arena.tick()
	_check_victory(arena)
	session._publish()
	game._show("result")
	game.menu.get_node("Retry").pressed.emit()
	check(session.arena != arena and session.arena.map_id == MAP_ID and session.arena.mission.captured == 0,
		"retry opens a new Parish mission")
	await _wait_for_navigation(session.arena.navigation_region)
	_check_rampart_wave(session.arena)
	session.stop()
	game.queue_free()
	await create_timer(0.15).timeout
	_check_art()
	finish("Undead Parish geometry, navigation, supplies, waves, capture and extraction")


func _wait_for_navigation(region: NavigationRegion3D) -> void:
	var map := region.get_navigation_map()
	for i in 90:
		if NavigationServer3D.map_get_iteration_id(map) > 0 and NavigationServer3D.map_get_closest_point_owner(
				map, Parish.PLAYER_SPAWNS[0]) == region.get_rid():
			return
		await physics_frame
	check(false, "the navigation map contains the current Parish region")


func _check_routes(arena: Arena, map: RID) -> void:
	var nave := Vector3(10.75, 28.47, -98)
	# A path can end early on a disconnected island. Check the endpoint of
	# every baked triangle, including surfaces well away from mission sites.
	var mesh := arena.navigation_region.navigation_mesh
	var vertices := mesh.vertices
	var disconnected := 0
	for i in mesh.get_polygon_count():
		var tri := mesh.get_polygon(i)
		var center := (vertices[tri[0]] + vertices[tri[1]] + vertices[tri[2]]) / 3.0
		var route := NavigationServer3D.map_get_path(map, nave, center, true)
		if route.is_empty() or route[-1].distance_to(center) > 0.1:
			disconnected += 1
	check(mesh.get_polygon_count() > 0 and disconnected == 0,
		"every navigable surface connects to the nave (%d unreachable)" % disconnected)
	for spawn: Vector3 in Parish.PLAYER_SPAWNS:
		var feet := spawn - Vector3.UP * 0.9
		var path := NavigationServer3D.map_get_path(map, nave, feet, true)
		check(arena._spawn_clear(spawn, Motor.WORLD_LAYER) and path.size() > 1
			and path[-1].distance_to(feet) < 0.25, "player start connects to nave at %s" % spawn)
	for point: Marker3D in arena.mission.capture_points.get_children() + [arena.mission.extraction]:
		var at := point.position
		var start := nave if at.distance_to(nave) > 2 else Vector3(10.75, 27.97, -78)
		var path := NavigationServer3D.map_get_path(map, start, at, true)
		var ground := arena._ammo_floor(at + Vector3.UP * 0.6, 1.0)
		check(path.size() > 1 and path[-1].distance_to(at) < 0.25 and absf(ground.y - at.y - Arena.PICKUP_HEIGHT) < 0.05
			and arena._spawn_clear(at + Vector3.UP * 0.91, Motor.WORLD_LAYER), "%s has a reachable floor" % point.name)
		_check_chase(arena, start, at, point.name)
	# A crowd can push a chaser just outside the mesh at the choir pillar.
	# It needs to return to the first path point before turning for the exit.
	var points := arena.mission.capture_points
	_check_chase(arena, Vector3(6.80247, 38.16759, -124.5035), points.get_node("Bridgehead").position,
		"the bridge from the choir pillar")
	_check_chase(arena, points.get_node("Gatehouse").position, points.get_node("Rampart").position,
		"the rampart from the gatehouse")


func _check_chase(arena: Arena, start: Vector3, goal: Vector3, label: String) -> void:
	var player := arena.actors[1]
	player.motor.reset(goal + Vector3.UP * 0.9)
	player.health = Arena.MAX_HEALTH
	arena.add_actor(-1, Arena.Kind.MELEE_AI, start + Vector3.UP * 0.9)
	for tick in 1600:
		arena.tick()
		if player.health < Arena.MAX_HEALTH:
			break
	check(player.health == Arena.MAX_HEALTH - Arena.MOB_MELEE_DAMAGE,
		"a chaser reaches %s and lands a melee hit" % label)
	arena.remove_actor(-1)


func _check_rampart_wave(arena: Arena) -> void:
	# The reinforcements used to jam at the gatehouse pillar and the short
	# waypoints on the rising stair even when a lone chaser could pass.
	for id in arena.actors.keys():
		if id < 0:
			arena.remove_actor(id)
	var player := arena.actors[1]
	var rampart: Vector3 = arena.mission.capture_points.get_node("Rampart").position
	player.motor.reset(rampart + Vector3.UP * 0.9)
	arena.mission.next_wave = arena.tick_number + 1
	var arrived := {}
	for tick in 1900:
		player.health = Arena.MAX_HEALTH
		arena.tick()
		for id in arena.actors:
			var actor := arena.actors[id]
			if actor.kind == Arena.Kind.MELEE_AI and actor.motor.position.distance_to(player.motor.position) < 3.5:
				arrived[id] = true
		if arrived.size() == 4:
			break
	check(not arena.actors.has(-1) and arrived.size() == 4,
		"the four chasers from the farther spawners can reach the rampart (%d arrived)" % arrived.size())


func _check_walks(motor: Motor) -> void:
	motor.reset(Vector3(7, 16.9, -5))
	_walk(motor, [Vector2(7, -27), Vector2(7, -36), Vector2(8, -42), Vector2(10.75, -61),
		Vector2(10.75, -100), Vector2(10.75, -120)], "front gate to altar")
	motor.reset(Vector3(37.6, 30.71, -60))
	_walk(motor, [Vector2(37.6, -94), Vector2(30, -94), Vector2(30, -107)], "side passage")
	motor.reset(Vector3(88, 6.31, -109))
	_walk(motor, [Vector2(90, -104), Vector2(92.25, -104), Vector2(92.25, -110.7), Vector2(85, -110.7),
		Vector2(85, -104.75), Vector2(89, -106.45), Vector2(92.25, -106.45), Vector2(92.25, -102.9),
		Vector2(85, -102.9), Vector2(85, -112.64), Vector2(91, -112.64), Vector2(91, -108),
		Vector2(84, -107.5), Vector2(69, -107.5), Vector2(50, -107.5), Vector2(30, -107.5),
		Vector2(13, -107.5)], "workshop stairs and covered bridge")
	motor.reset(Vector3(25, 27.5, -101))
	_walk(motor, [Vector2(25, -80.5), Vector2(21.5, -80.5), Vector2(21.5, -99.5),
		Vector2(11, -99.5), Vector2(10.75, -105)], "scaffold to roof")
	check(motor.position.y > 49 and motor.grounded, "reach extraction on top of the church")


func _walk(motor: Motor, route: Array, label: String) -> void:
	for target: Vector2 in route:
		for tick in 700:
			var offset := target - Vector2(motor.position.x, motor.position.z)
			if offset.length() < 0.19:
				break
			motor.tick(Vector2.UP, atan2(-offset.x, -offset.y), false, AABB())
			if tick == 699:
				check(false, "%s blocked at %s heading for %s" % [label, motor.position, target])
				return


func _check_victory(arena: Arena) -> void:
	var mission := arena.mission
	var player := arena.actors[1].motor
	for capture in Mission.CAPTURE_LIMIT:
		if mission.active.is_empty():
			break
		var index: int = mission.active.keys()[0]
		player.reset(mission.capture_points.get_child(index).position + Vector3.UP * 0.9)
		for tick in Mission.CAPTURE_TICKS:
			arena.tick()
		check(mission.captured == capture + 1, "hold one active site for three seconds")
	check(mission.phase == Mission.Phase.EXTRACTION, "ten captures unlock rooftop extraction")
	player.reset(mission.extraction.position + Vector3.UP * 0.9)
	for tick in Mission.EXTRACTION_TICKS:
		arena.tick()
	check(mission.phase == Mission.Phase.VICTORY, "holding the ridge for five seconds wins")


func _check_art() -> void:
	# Dedicated and headless arenas normally skip the visual decoder.
	var source := Parish.Archive.new()
	var art := Node3D.new()
	var scenery := Parish.Scenery.new()
	check(source.open(Parish.Archive.find_install()) and scenery.build(source, art)
		and art.has_node("m3010") and art.has_node("m3310") and art.has_node("m3220")
		and scenery.textures.get("m10_wall_building_02") != null,
		"decode courtyard, church and workshop meshes and local textures")
	# The sealed-door and distant variants can cover a perfectly walkable
	# entrance. Check the visible triangles, independently of HKX collision.
	check(_open_view(art, Vector3(10.75, 29.43, -68), Vector3(10.75, 30.5, -110)),
		"see down the nave through the front doors")
	check(_open_view(art, Vector3(29, 28.1, -107.5), Vector3(10.75, 31, -107.5)),
		"see into the church from the east yard")
	art.free()


func _open_view(art: Node3D, start: Vector3, end: Vector3) -> bool:
	for part: MeshInstance3D in art.get_children():
		if part.mesh.get_aabb().intersects_segment(start, end) == null:
			continue
		var faces := part.mesh.get_faces()
		for i in range(0, faces.size(), 3):
			if Geometry3D.segment_intersects_triangle(start, end, faces[i], faces[i + 1], faces[i + 2]) != null:
				return false
	return true
