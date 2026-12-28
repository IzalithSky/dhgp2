extends "res://tests/checks.gd"

const Game = preload("res://ui/main.tscn")
const Arena = preload("res://game/arena.gd")
const Session = preload("res://game/session.gd")
const Motor = preload("res://game/motor.gd")
const Command = preload("res://game/command.gd")
const Map = preload("res://game/maps/alder_landing.gd")
const MAP_ID := Arena.MapId.ALDER_LANDING
const PAD := AABB()


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var game := Game.instantiate()
	root.add_child(game)
	game.selected_map = MAP_ID
	game._show("singleplayer")
	var picker := game.menu.get_node("Map") as OptionButton
	picker.select(picker.get_item_index(MAP_ID))
	game.menu.get_node("StartSingleplayer").pressed.emit()
	if not Map.available():
		check(game.session.mode == Session.Mode.CLOSED and Map.INSTALL_MESSAGE in game.notice.text,
			"the optional map explains which assets are needed")
		game.free()
		finish("Alder Landing missing-pack handling")
		return
	await frames(5)
	check(game.session.mode == Session.Mode.SINGLEPLAYER and game.session.arena.map_id == MAP_ID,
		"Singleplayer launches Alder Landing from the ordinary selection menu")
	if game.session.arena:
		_check_compounds(game.session)
	_release_audio(game.session)
	await create_timer(0.10).timeout
	game.session.stop()
	game.free()
	await frames(3)
	await _check_network()
	finish("Alder Landing playable compounds and multiplayer")


func _check_compounds(session: Session) -> void:
	session.set_physics_process(false)
	var arena := session.arena
	check(arena.actors.has(-1) and arena.actors.has(-2), "both test AI actors spawn on Alder Landing")
	arena.remove_actor(-1)
	arena.remove_actor(-2)
	var landing := arena.get_node("AlderLanding")
	var sites := ["FerryLanding", "SawmillYard", "ChapelCemetery"]
	for index in sites.size():
		var compound := landing.get_node(sites[index])
		check(compound.has_node("Fixtures") and compound.footprint().size() >= 3,
			"%s has a compound footprint and fixture collision" % compound.name)
		for other in range(index + 1, sites.size()):
			check(Geometry2D.intersect_polygons(compound.footprint(),
				landing.get_node(sites[other]).footprint()).is_empty(), "the compound footprints are separate")
	var motor: Motor = arena.actors[1].motor
	check(motor.grounded and motor.position.distance_to(Map.PLAYER_SPAWNS[0]) < 0.15,
		"the starting player stands on the ferry plot")
	_walk(motor, [Vector2(-18, -19), Vector2(-18, -23), Vector2(-18, -26)], "the trading post interior")
	motor.reset(Vector3(31, 1.13, -18))
	_walk(motor, [Vector2(31, -16), Vector2(31, -9), Vector2(31, -4), Vector2(31, -1.5)],
		"both mill doors")
	motor.reset(Vector3(32.5, 1.30, -6.1))
	if _walk(motor, [Vector2(32.5, -11.3)], "the mill's loft stairs"):
		check(motor.grounded and motor.position.y > 2.02, "the player reaches the mill loft")
	motor.reset(Vector3(-36.8, 3.38, 54))
	_walk(motor, [Vector2(-36.8, 51), Vector2(-36.8, 48), Vector2(-36.8, 45)], "the chapel interior")


func _walk(motor: Motor, route: Array, description: String) -> bool:
	for point: Vector2 in route:
		var entered := false
		for tick in range(290):
			var offset := point - Vector2(motor.position.x, motor.position.z)
			if offset.length() < 0.37:
				entered = true
				break
			motor.tick(Vector2.UP, atan2(-offset.x, -offset.y), false, PAD)
		if not entered:
			check(false, "walk through %s at %s, blocked at %s" % [description, point, motor.position])
			return false
	return true


func _check_network() -> void:
	var worlds: Array[SubViewport] = []
	var sessions: Array[Session] = []
	for index in range(3):
		var viewport := SubViewport.new()
		viewport.name = "AlderEndpoint%d" % index
		viewport.size = Vector2i(1152, 720)
		viewport.own_world_3d = true
		root.add_child(viewport)
		set_multiplayer(MultiplayerAPI.create_default_interface(), viewport.get_path())
		worlds.append(viewport)
		var game := Game.instantiate()
		viewport.add_child(game)
		sessions.append(game.session)
	var server := sessions[0]
	var first := sessions[1]
	var second := sessions[2]
	var reservation := PacketPeerUDP.new()
	var binding := reservation.bind(0, "127.0.0.1")
	var port := reservation.get_local_port()
	reservation.close()
	var started := binding == OK and server.start_server(Session.Mode.DEDICATED, port, MAP_ID) == OK
	check(started, "the dedicated server can host Alder Landing")
	if started:
		await _join_clients(server, first, second, port)
	for session in sessions:
		_release_audio(session)
	await create_timer(0.10).timeout
	for session in sessions:
		session.stop()
	for viewport in worlds:
		set_multiplayer(null, viewport.get_path())
		viewport.queue_free()
	await frames(3)


func _release_audio(session: Session) -> void:
	# The headless mixer may still hold a stream while its world is being freed.
	session.set_physics_process(false)
	if session.view:
		session.view.set_process(false)
		for player in session.view.audio.get_children():
			player.stop()
			player.stream = null


func _join_clients(server: Session, first: Session, second: Session, port: int) -> void:
	check(first.join("127.0.0.1", port) == OK and second.join("127.0.0.1", port) == OK,
		"both clients can start the join")
	for tick in range(180):
		await physics_frame
		if first.own != 0 and second.own != 0 and second.latest_rows.has(first.own):
			break
	var joined := first.own != 0 and second.own != 0 and second.latest_rows.has(first.own)
	check(joined, "two clients receive Alder Landing and the player roster")
	if not joined:
		return
	check(first.arena.map_id == MAP_ID and second.arena.map_id == MAP_ID
		and first.arena.get_node_or_null("AlderLanding") != null
		and second.arena.get_node_or_null("AlderLanding") != null,
		"both clients instantiate the same map and collision")
	var player: Motor = server.arena.actors[first.own].motor
	var start := player.position
	first.local_input = func(seq: int) -> PackedFloat32Array:
		return Command.make(seq, Vector2.UP, 0.0, 0.0, false, 0)
	await frames(36)
	first.local_input = Callable()
	await frames(18)
	var remote: Array = second.latest_rows.get(first.own, [])
	check(player.position.distance_to(start) > 1.0 and player.grounded,
		"authoritative movement moves across the ferry plot")
	check(first.predicted.position.distance_to(player.position) < 0.22 and not remote.is_empty()
		and player.position.distance_to(remote[0][0]) < 0.22,
		"the predicting client and remote snapshot converge on the ferry plot")
