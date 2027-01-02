extends "res://tests/checks.gd"

const Game = preload("res://ui/main.tscn")
const Arena = preload("res://game/arena.gd")
const Session = preload("res://game/session.gd")
const Fortress = Arena.Fortress
const Mission = Arena.CarmickMission
const MAP_ID := Arena.MapId.ELVEN_FORTRESS


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var game := Game.instantiate()
	root.add_child(game)
	var directory := Fortress.Packages.find_install()
	if not directory.is_empty():
		game._show("settings")
		game.lineage_dialog.dir_selected.emit(directory)
		game.menu.get_node("Apply").pressed.emit()
		var saved := preload("res://ui/view_settings.gd").new()
		saved.load_saved()
		check(saved.lineage_path == directory, "persist the selected High Five installation")
	game._show("singleplayer")
	var picker := game.menu.get_node("Map") as OptionButton
	picker.select(picker.get_item_index(MAP_ID))
	game.menu.get_node("StartSingleplayer").pressed.emit()
	var session: Session = game.session
	if not Fortress.available():
		check(session.mode == Session.Mode.CLOSED and session.arena == null
			and "assets required" in picker.get_item_text(picker.selected)
			and Fortress.INSTALL_MESSAGE in game.notice.text, "missing installation leaves the menu usable")
		game.free()
		finish("Elven Fortress missing-install handling")
		return
	var arena := session.arena
	check(session.mode == Session.Mode.SINGLEPLAYER and arena and arena.map_id == MAP_ID,
		"Singleplayer starts the fortress mission")
	if not arena:
		finish("Elven Fortress startup")
		return
	await frames(8)
	session.set_physics_process(false)
	var mission := arena.mission
	var player := arena.actors[1].motor
	var start_region: int = mission.region_at(player.global_position)
	check(player.grounded and arena.actors.size() == 7 and arena.pickups.size() == 32
		and mission.regions.size() == 4 and mission.regions[start_region].active.size() == 3,
		"the occupied region starts six mobs and three objectives, with supplies at all eight starts")
	var map := arena.navigation_region.get_navigation_map()
	var anchor: Vector3 = mission.regions[2].enemy_spawns.get_node("Crypt").position
	for frame in 90:
		if NavigationServer3D.map_get_iteration_id(map) > 0 \
				and NavigationServer3D.map_get_closest_point_owner(map, anchor) == arena.navigation_region.get_rid():
			break
		await physics_frame
	for spawn: Vector3 in Fortress.PLAYER_SPAWNS:
		_check_site(arena, map, anchor, spawn - Vector3.UP * 0.9)
	for region: Mission in mission.regions:
		check(region.enemy_spawns.get_child_count() == 3 and region.capture_limit == 10
			and region.capture_points.get_child_count() >= region.capture_limit,
			"%s has three spawners and enough sites for ten captures" % region.name)
		for point in region.capture_points.get_children() + region.enemy_spawns.get_children() + [region.extraction]:
			check(mission.region_at(point.global_position) == region.get_index(), "%s belongs to %s" % [point.name, region.name])
			_check_site(arena, map, anchor, point.position)
	_check_gatehouse_clearance(arena)
	for id in arena.pickups:
		var at: Vector3 = arena.pickups[id][0]
		var reachable := false
		for spawn: Vector3 in Fortress.PLAYER_SPAWNS:
			var eye := spawn + Arena.Motor.EYE
			if Arena.pickup_target(arena.pickups, eye, eye.direction_to(at), arena.get_world_3d().direct_space_state) == id:
				reachable = true
				break
		check(reachable, "collect supplies from a start at %s" % at)

	_check_waves(arena)
	_check_region_boundary(arena)
	_check_vault_chase(arena, mission.regions[2])
	var gatehouse: Mission = mission.regions[3]
	_check_regional_captures(arena, gatehouse, player)
	check(mission.regions[0].phase == Mission.Phase.CAPTURE,
		"ten captures in Gatehouse open only its extraction")
	for index in [0, 1, 2]:
		_check_regional_captures(arena, mission.regions[index], player)
	session._publish()
	check(session.view.extraction_markers.size() == 4
		and session.view.extraction_markers.all(func(marker: Label3D): return marker.visible),
		"all four extractions are active and marked at the same time")
	var west: Mission = mission.regions[0]
	player.reset(west.extraction.position + Vector3.UP * 0.9)
	for tick in Mission.EXTRACTION_TICKS - 1:
		arena.tick()
	check(west.extraction_ticks == Mission.EXTRACTION_TICKS - 1 and gatehouse.extraction_ticks == 0,
		"holding one extraction leaves the other extraction timers untouched")
	player.reset(Vector3(260, 13.1525, gatehouse.extraction.position.z))
	for tick in 720:
		if player.position.x >= gatehouse.extraction.position.x - 1.5:
			break
		player.tick(Vector2.RIGHT, 0, false, AABB())
	for tick in Mission.EXTRACTION_TICKS:
		arena.tick()
	check(mission.phase == Mission.Phase.VICTORY and west.extraction_ticks == 0,
		"switching regions resets the old hold, and the first region cleared can still extract")
	var collider := arena.navigation_region.get_node("Masonry").get_child(0) as CollisionShape3D
	var collision := (collider.shape as ConcavePolygonShape3D).get_faces()
	session._publish()
	game._show("result")
	game.menu.get_node("Retry").pressed.emit()
	check(session.arena != arena and session.arena.map_id == MAP_ID
		and session.arena.mission.regions.all(func(region: Mission): return region.captured == 0),
		"retry starts a fresh fortress mission")
	session.stop()
	game.queue_free()
	await create_timer(0.2).timeout

	var geometry := Fortress.Geometry.new()
	var art := Node3D.new()
	check(geometry.build(directory, art) and geometry.textures.has("oren_hed_t2.hed_wall01")
		and geometry.materials.has("fx_e_t.flameset.default_flame_final")
		and art.get_child_count() > 2000, "read wall textures, props and lights on the visual path")
	check(geometry.faces == collision, "visual and headless imports agree on the scaled collision")
	var seated_skeleton: StandardMaterial3D = geometry.materials.get("field_deco_t.corpse.skeleton_skin01")
	var skeleton_height := 0.0
	for node in art.get_children():
		var prop := node as MeshInstance3D
		if prop and prop.mesh.surface_get_material(0) == seated_skeleton:
			skeleton_height = prop.get_aabb().size.y
			break
	check(skeleton_height > 0.8 and skeleton_height < 0.9, "seated skeleton prop has the calibrated scale")
	art.free()
	finish("Elven Fortress navigation, waves, supplies, extraction, retry and local scenery")


func _check_regional_captures(arena: Arena, region: Mission, player: Arena.Motor) -> void:
	var first: Marker3D = region.capture_points.get_child(0)
	player.reset(first.position + Vector3.UP * 0.9)
	arena.tick()
	for captured in range(region.captured, 10):
		check(region.phase == Mission.Phase.CAPTURE and not region.active.is_empty(),
			"%s still requires a capture at %d of 10" % [region.name, captured])
		if region.active.is_empty():
			break
		var point: Marker3D = region.capture_points.get_child(region.active.keys()[0])
		player.reset(point.position + Vector3.UP * 0.9)
		for tick in Mission.CAPTURE_TICKS:
			arena.tick()
	check(region.captured == 10 and region.phase == Mission.Phase.EXTRACTION and region.active.is_empty(),
		"%s opens its extraction after exactly ten captures" % region.name)


func _check_waves(arena: Arena) -> void:
	var player := arena.actors[1].motor
	for id in arena.actors.keys():
		if id < 0:
			arena.remove_actor(id)
	for region: Mission in arena.mission.regions:
		region.next_wave = arena.tick_number + 1
	player.reset(Vector3(0, 80, 0))
	arena.tick()
	check(arena.actors.size() == 1, "no region spawns while the living player is outside the fortress")
	var west: Mission = arena.mission.regions[0]
	player.reset(west.enemy_spawns.get_child(0).position + Vector3.UP * 0.9)
	arena.tick()
	check(arena.actors.size() == 7 and arena.actors.has_all([-4, -5, -6, -7, -8, -9]),
		"only the occupied region spawns and its nearest spawner sits out")
	if not arena.actors.has_all([-4, -7]):
		return
	var newly_nearest := arena.actors[-4]
	var farther := arena.actors[-7]
	arena._eliminate(newly_nearest)
	arena._eliminate(farther)
	player.reset(west.enemy_spawns.get_child(1).position + Vector3.UP * 0.9)
	west.next_wave = arena.tick_number + 1
	arena.tick()
	check(arena.actors.has_all([-1, -2, -3]) and newly_nearest.health == 0 and farther.life == 2,
		"the wave uses the player's new position, skips the newly nearest spawner and refills the others")
	for id in arena.actors.keys():
		if id < 0:
			arena.remove_actor(id)
	for region: Mission in arena.mission.regions:
		region.next_wave = 100000


func _check_region_boundary(arena: Arena) -> void:
	var player := arena.actors[1]
	var west := arena._ammo_floor(Vector3(-212, 20.5, 13), 2.0) + Vector3.UP * 0.82
	var player_start := arena._ammo_floor(Vector3(-205, 20.5, 13), 3.0) + Vector3.UP * 0.82
	player.motor.reset(player_start)
	arena.add_actor(-1, Arena.Kind.MELEE_AI, west)
	var mob := arena.actors[-1]
	arena.tick()
	check(mob.nav.target_id == 0, "a nearby player across the region boundary is ignored")
	player.motor.reset(west + Vector3.LEFT * 3)
	arena.tick()
	check(mob.nav.target_id == 1, "the mob acquires a player inside its home region")
	player.motor.reset(player_start)
	mob.nav.windup_until = arena.tick_number + 5
	arena.tick()
	check(mob.nav.target_id == 0 and mob.nav.path.is_empty() and mob.nav.windup_until == 0,
		"crossing the boundary cancels pursuit and attack windup")
	for tick in 110:
		mob.motor.tick(Vector2.RIGHT, 0, false, AABB())
	check(arena.mission.region_at(mob.motor.global_position) == 0, "mob movement stops at the region seam")
	arena.remove_actor(-1)
	for tick in 110:
		player.motor.tick(Vector2.LEFT, 0, false, AABB())
	check(arena.mission.region_at(player.motor.global_position) == 0, "players can walk through the same seam")


func _check_vault_chase(arena: Arena, mission: Mission) -> void:
	var player := arena.actors[1]
	var vault: Marker3D = mission.capture_points.get_node("SouthVault")
	var crypt: Marker3D = mission.enemy_spawns.get_node("Crypt")
	player.motor.reset(vault.position + Vector3.UP * 0.9)
	player.health = Arena.MAX_HEALTH
	arena.add_actor(-1, Arena.Kind.MELEE_AI, crypt.position + Vector3.UP * 0.9)
	for tick in 2400:
		arena.tick()
		if player.health < Arena.MAX_HEALTH:
			break
	check(player.health < Arena.MAX_HEALTH, "a melee enemy can follow the route inside its home region")
	arena.remove_actor(-1)
	player.health = Arena.MAX_HEALTH


func _check_gatehouse_clearance(arena: Arena) -> void:
	# Check that the BSP uses the same scale as the props and mission layout.
	var at := Vector3(240.5, 13.03333, 13)
	var space := arena.get_world_3d().direct_space_state
	var floor_at := arena._ammo_floor(at, 2.0) - Vector3.UP * Arena.PICKUP_HEIGHT
	var ray := PhysicsRayQueryParameters3D.create(at, at + Vector3.UP * 10.0, Arena.Motor.WORLD_LAYER)
	var ceiling := space.intersect_ray(ray)
	check(not ceiling.is_empty() and absf(ceiling.position.y - floor_at.y - 7.28) < 0.08,
		"gatehouse clearance matches the converted fortress scale")


func _check_site(arena: Arena, map: RID, anchor: Vector3, at: Vector3) -> void:
	var start := anchor if at != anchor else Vector3(-48.75, 1.8525, -32.5)
	var route := Arena.Mob._route(map, start, at, Fortress.NAV_SEARCH_POLYGONS)
	var ground := arena._ammo_floor(at + Vector3.UP * 0.5, 1.0)
	check(route.size() >= 2 and route[-1].distance_to(at) < 0.25
		and absf(ground.y - at.y - Arena.PICKUP_HEIGHT) < 0.05
		and arena._spawn_clear(at + Vector3.UP * 0.9, Arena.Motor.WORLD_LAYER),
		"clear and connected fortress floor at %s" % at)
