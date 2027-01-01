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
	check(player.grounded and arena.actors.size() == 7 and arena.pickups.size() == 32
		and mission.capture_points.get_child_count() == 16 and mission.active.size() == 3,
		"grounded player, six mobs, eight supply sites and three active objectives")
	var map := arena.navigation_region.get_navigation_map()
	var anchor: Vector3 = mission.enemy_spawns.get_node("Crypt").position
	for frame in 90:
		if NavigationServer3D.map_get_iteration_id(map) > 0 \
				and NavigationServer3D.map_get_closest_point_owner(map, anchor) == arena.navigation_region.get_rid():
			break
		await physics_frame
	for spawn: Vector3 in Fortress.PLAYER_SPAWNS:
		_check_site(arena, map, anchor, spawn - Vector3.UP * 0.9)
	for point in mission.capture_points.get_children() + mission.enemy_spawns.get_children() + [mission.extraction]:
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

	var mob := arena.actors[-1] if arena.actors.has(-1) else arena.actors[-4]
	arena._eliminate(mob)
	mission.next_wave = arena.tick_number + 1
	arena.tick()
	check(mob.health > 0 and mob.life == 2, "a reinforcement wave refills a vacant enemy slot")
	for id in arena.actors.keys():
		if id < 0:
			arena.remove_actor(id)
	mission.next_wave = 100000
	_check_vault_chase(arena, mission)
	for capture in Mission.CAPTURE_LIMIT:
		if mission.active.is_empty():
			break
		var point := mission.capture_points.get_child(mission.active.keys()[0]) as Marker3D
		player.reset(point.position + Vector3.UP * 0.9)
		for tick in Mission.CAPTURE_TICKS:
			arena.tick()
	check(mission.phase == Mission.Phase.EXTRACTION, "ten captures unlock the east entrance")
	player.reset(Vector3(260, 13.1525, mission.extraction.position.z))
	for tick in 720:
		if player.position.x >= mission.extraction.position.x - 1.5:
			break
		player.tick(Vector2.RIGHT, 0, false, AABB())
	for tick in Mission.EXTRACTION_TICKS:
		arena.tick()
	check(mission.phase == Mission.Phase.VICTORY, "walk up the entrance ramp and hold extraction")
	var collider := arena.navigation_region.get_node("Masonry").get_child(0) as CollisionShape3D
	var collision := (collider.shape as ConcavePolygonShape3D).get_faces()
	session._publish()
	game._show("result")
	game.menu.get_node("Retry").pressed.emit()
	check(session.arena != arena and session.arena.map_id == MAP_ID and session.arena.mission.captured == 0,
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


func _check_vault_chase(arena: Arena, mission: Mission) -> void:
	var player := arena.actors[1]
	var vault: Marker3D = mission.capture_points.get_node("SouthVault")
	var colonnade: Marker3D = mission.enemy_spawns.get_node("Colonnade")
	player.motor.reset(vault.position + Vector3.UP * 0.9)
	player.health = Arena.MAX_HEALTH
	arena.add_actor(-1, Arena.Kind.MELEE_AI, colonnade.position + Vector3.UP * 0.9)
	for tick in 9000:
		arena.tick()
		if player.health < Arena.MAX_HEALTH:
			break
	check(player.health < Arena.MAX_HEALTH, "a melee enemy can reach the vault from the colonnade")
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
