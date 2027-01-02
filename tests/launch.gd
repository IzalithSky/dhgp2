extends "res://tests/checks.gd"

const BASE_SIZE := Vector2i(1280, 720)
const Arena = preload("res://game/arena.gd")
const HollowArt = preload("res://game/hollow_art.gd")
const CombatArt = preload("res://game/combat_art.gd")
const ArenaAudio = preload("res://game/arena_audio.gd")
const HalfLife = preload("res://game/half_life.gd")
const Walkthrough = preload("res://locations/synty_demos/walkthrough.gd")
const Inventory = preload("res://game/inventory.gd")


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var entry: String = ProjectSettings.get_setting("application/run/main_scene")
	var result := change_scene_to_file(entry)
	check(result == OK, "load the configured main scene")
	if result != OK:
		finish("game launch")
		return
	await scene_changed
	await frames(2)
	var game := current_scene
	var singleplayer := game.find_child("Singleplayer", true, false) as Button
	check(singleplayer != null and singleplayer.is_visible_in_tree(), "main menu shows Singleplayer")
	check(game.find_child("Carmick", true, false) == null, "the main menu has no map-specific button")
	check(root.content_scale_size == BASE_SIZE and root.content_scale_aspect == Window.CONTENT_SCALE_ASPECT_KEEP,
		"window uses a 1280 × 720 reference size with a fixed aspect ratio")
	if not singleplayer:
		finish("game launch")
		return

	var rendered := DisplayServer.get_name() != "headless"
	if rendered:
		check(root.size == BASE_SIZE, "standalone window starts at the configured size")
		await RenderingServer.frame_post_draw
		check(_has_visible_content(root.get_texture().get_image()), "main menu renders visible content")
		var bindings_button := game.find_child("KeyBindings", true, false) as Button
		bindings_button.pressed.emit()
		await RenderingServer.frame_post_draw
		var panel := game.center.get_child(0) as Control
		check(game.find_child("crouch1", true, false) != null and game.find_child("sprint2", true, false) != null
			and game.find_child("reload1", true, false) != null and game.find_child("heal1", true, false) != null
			and game.find_child("inventory1", true, false) != null and game.find_child("interact1", true, false) != null
			and root.get_visible_rect().encloses(panel.get_global_rect()),
			"the rendered binding menu fits its reload row and navigation (%s within %s)" % [
				panel.get_global_rect(), root.get_visible_rect()])
		game.find_child("Back", true, false).pressed.emit()
		game.find_child("Settings", true, false).pressed.emit()
		await RenderingServer.frame_post_draw
		panel = game.center.get_child(0) as Control
		check(game.find_child("MasterVolume", true, false) != null and game.find_child("HalfLifePath", true, false) != null
			and game.find_child("DarkSoulsPath", true, false) != null and game.find_child("LineagePath", true, false) != null
			and root.get_visible_rect().encloses(panel.get_global_rect()),
			"volume, local asset folders and Settings navigation fit the rendered window")
		game.find_child("Back", true, false).pressed.emit()

	_send_key(KEY_ENTER, true)
	_send_key(KEY_ENTER, false)
	# Startup can run several catch-up physics ticks before buffered input is dispatched.
	await process_frame
	await frames(5)
	var maps := game.find_child("Map", true, false) as OptionButton
	check(game.page == "singleplayer" and maps != null and maps.selected == maps.get_item_index(Arena.MapId.TEST)
		and maps.get_item_index(Arena.MapId.CARMICK) >= 0 and maps.get_item_index(Arena.MapId.ALDER_LANDING) >= 0
		and maps.get_item_index(Arena.MapId.UNDEAD_PARISH) >= 0 and maps.get_item_index(Arena.MapId.ELVEN_FORTRESS) >= 0,
		"Singleplayer offers all five arenas and defaults to Test Arena")
	_send_key(KEY_ESCAPE, true)
	_send_key(KEY_ESCAPE, false)
	await frames(2)
	check(game.page == "main", "Escape backs out of Singleplayer setup")
	if game.page != "main":
		finish("game launch")
		return
	_send_key(KEY_ENTER, true)
	_send_key(KEY_ENTER, false)
	await frames(2)
	_send_key(KEY_ENTER, true)
	_send_key(KEY_ENTER, false)
	# Loading local packages can batch several physics ticks before Enter
	# is delivered. Count the snapshot ticks after the input frame.
	await process_frame
	await frames(5)
	check(game.session.own == 1 and game.session.arena.map_id == Arena.MapId.TEST
		and game.camera.is_current() and game.hud.is_visible_in_tree(), "keyboard navigation starts the Test Arena")
	if game.session.own != 1:
		finish("game launch")
		return
	var audio: ArenaAudio = game.session.view.audio
	var ambience := audio.get_child(0) as AudioStreamPlayer
	check(ambience.playing and ambience.stream.loop and ambience.bus == &"Ambience"
		and is_equal_approx(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Ambience")), -13.0),
		"entering the arena starts the quieter ambient loop")
	check((game.sprite_hud.shows_health() or game.hud_health.text == "100 HP")
		and _ammo_shown(game, Arena.Attack.REVOLVER, 6) and game.hud_crosshair.is_visible_in_tree()
		and not game.session_info.is_visible_in_tree(), "gameplay shows health, loaded and total ammo, and the crosshair")
	check(game.hud_speed.is_visible_in_tree() and game.hud_speed.text == "0 u/s"
		and game.hud_fps.is_visible_in_tree() and game.hud_fps.text.trim_suffix(" FPS").is_valid_int(),
		"gameplay shows movement speed and a numeric FPS counter")
	if rendered:
		await RenderingServer.frame_post_draw
		_check_hud_counter_positions(game)
	if game.half_life:
		_check_half_life_hud(game)
		await _check_half_life(game)
	await _check_crossbow(game)
	await _check_inventory(game, rendered)

	var standing_eye: float = game.session.camera_position().y
	_send_key(KEY_CTRL, true)
	await frames(8)
	check(game.session.camera_position().y < standing_eye - 0.4,
		"holding Ctrl crouches in the running game (eye %s, standing %s, action %s)" % [
			game.session.camera_position().y, standing_eye, Input.is_action_pressed("crouch")])
	_send_key(KEY_CTRL, false)
	await frames(4)
	check(absf(game.session.camera_position().y - standing_eye) < 0.04, "releasing Ctrl stands in open space")

	var start: Vector3 = game.session.camera_position()
	var footsteps := [0]
	audio.child_entered_tree.connect(func(node: Node):
		if node is AudioStreamPlayer and node.stream in ArenaAudio.STEPS:
			footsteps[0] += 1)
	_send_key(KEY_W, true)
	var high := 0.0
	var low := 0.0
	for i in range(25):
		await physics_frame
		var offset: float = game.camera.position.y - standing_eye
		high = maxf(high, offset)
		low = minf(low, offset)
	_send_key(KEY_W, false)
	check(game.session.camera_position().z < start.z - 0.7, "default forward key moves the player in the arena")
	check(high > 0.008 and low < -0.008, "walking produces a rhythmic head bob")
	check(footsteps[0] == 1, "ground travel plays a centered footstep at walking cadence")
	_send_key(KEY_S, true)
	_send_key(KEY_SHIFT, true)
	await frames(24)
	check(is_equal_approx(game.session.local_speed(), 9.6) and game.hud_speed.text == "320 u/s",
		"holding Shift reaches sprint speed and updates the speed counter")
	check(game.view_weapon.sprint_pose.rotation.x < -0.2 and is_equal_approx(game.camera.fov, 90.0),
		"sprinting lowers the gun at fixed camera FOV")
	_send_key(KEY_SHIFT, false)
	await frames(24)
	check(is_equal_approx(game.session.local_speed(), 4.5) and is_zero_approx(game.view_weapon.sprint_pose.rotation.x),
		"releasing Shift returns to walking speed and raises the gun")
	_send_key(KEY_S, false)
	await frames(24)
	var jump_start: float = game.session.camera_position().y
	var steps_before_jump: int = footsteps[0]
	_send_mouse(MOUSE_BUTTON_WHEEL_DOWN, true)
	_send_mouse(MOUSE_BUTTON_WHEEL_DOWN, false)
	var jump_lift := 0.0
	for i in range(8):
		await physics_frame
		jump_lift = maxf(jump_lift, game.camera.position.y - game.session.camera_position().y)
	check(game.session.camera_position().y > jump_start + 0.3, "a single wheel-down pulse jumps")
	check(footsteps[0] == steps_before_jump, "airborne movement does not play walking sounds")
	check(jump_lift > 0.004 and jump_lift < 0.020 and is_equal_approx(game.camera.fov, 90.0),
		"jump adds a subtle lift at fixed FOV (lift %s)" % jump_lift)
	check(game.view_weapon.receiver.shading_mode == BaseMaterial3D.SHADING_MODE_PER_PIXEL
		and game.view_weapon.tip.material_override != game.view_weapon.receiver, "weapon placeholders use shaded materials")
	check(game.view_weapon.muzzle.global_position.y < game.camera.position.y,
		"visible weapon muzzle sits below the eye")
	_send_mouse(MOUSE_BUTTON_RIGHT, true)
	await create_timer(0.22).timeout
	check(absf(game.camera.fov - 22.5) < 0.1 and game._zoom_sensitivity() < 0.4,
		"holding zoom narrows FOV and scales look sensitivity")
	_send_mouse(MOUSE_BUTTON_RIGHT, false)
	await create_timer(0.22).timeout
	check(absf(game.camera.fov - 90.0) < 0.1, "releasing zoom restores the default FOV")
	var landing_dip := 0.0
	for i in range(24):
		await physics_frame
		landing_dip = minf(landing_dip, game.camera.position.y - game.session.camera_position().y)
	check(landing_dip < -0.012 and landing_dip > -0.060 and is_equal_approx(game.camera.fov, 90.0),
		"landing adds a subtle dip at fixed FOV (dip %s)" % landing_dip)
	if rendered:
		await RenderingServer.frame_post_draw
		check(_has_visible_content(root.get_texture().get_image()), "arena renders visible content")
		await _check_weapon_overlay(game)
	await _check_combat_art(game)
	await _check_wall_hitmark(game, rendered)
	await _check_death_view(game)

	_send_key(KEY_ESCAPE, true)
	_send_key(KEY_ESCAPE, false)
	await frames(2)
	var resume := game.find_child("Resume", true, false) as Button
	check(not game.hud.is_visible_in_tree() and game.info_status.is_visible_in_tree()
		and not game.info_status.text.contains(" FPS") and not game.info_status.text.contains(" u/s")
		and game.info_help.is_visible_in_tree(), "the game menu shows controls without copying the speed or FPS counters")
	check(resume != null and resume.has_focus(), "Escape opens the game menu and focuses Resume")
	if rendered:
		var resized := Vector2i(1024, 768)
		root.size = resized
		await frames(4)
		await RenderingServer.frame_post_draw
		var frame := root.get_texture().get_image()
		check(root.size == resized and _has_visible_content(frame)
			and root.get_visible_rect().encloses(game.center.get_child(0).get_global_rect()),
			"resized standalone window renders the game menu")
		check(frame.get_width() * 9 == frame.get_height() * 16,
			"4:3 window preserves a 16:9 render area, got %s" % frame.get_size())
	_send_key(KEY_ENTER, true)
	_send_key(KEY_ENTER, false)
	await frames(3)
	check(game.hud.is_visible_in_tree(), "resume returns to the running game")
	if rendered:
		await RenderingServer.frame_post_draw
		_check_hud_counter_positions(game)
	_send_key(KEY_ESCAPE, true)
	_send_key(KEY_ESCAPE, false)
	await frames(2)
	var leave := game.find_child("Leave", true, false) as Button
	if leave:
		leave.pressed.emit()
	check(game.session.own == 0 and game.find_child("Exit", true, false) != null,
		"Leave Session returns to a main menu with an Exit button")
	await _check_carmick(game)
	await _check_walkthroughs()
	# Let Godot's audio thread finish the stopped streams before testing immediate exit.
	await frames(5)
	var label := "rendered launch, resize and play" if rendered else "headless launch and play"
	if failures > 0:
		finish(label)
		return
	print("PASS: ", label)
	# Let the ordinary main-menu shortcut terminate the actual process.
	_send_key(KEY_ESCAPE, true)
	_send_key(KEY_ESCAPE, false)
	await frames(12)
	check(false, "Escape on the main menu exits the game")
	finish(label)


func _check_hud_counter_positions(game: Node) -> void:
	var viewport := root.get_visible_rect()
	var speed: Rect2 = game.hud_speed.get_parent().get_global_rect()
	var fps: Rect2 = game.hud_fps.get_parent().get_global_rect()
	check(viewport.encloses(speed) and absf(speed.get_center().x - viewport.get_center().x) < 1.0
		and absf(viewport.end.y - speed.end.y - 24.0) < 1.0,
		"the speed counter sits at bottom center")
	check(viewport.encloses(fps) and absf(viewport.end.x - fps.end.x - 24.0) < 1.0
		and absf(fps.position.y - viewport.position.y - 24.0) < 1.0,
		"the FPS counter sits at top right")


func _check_carmick(game: Node) -> void:
	game.find_child("Singleplayer", true, false).pressed.emit()
	var maps := game.find_child("Map", true, false) as OptionButton
	var start_button := game.find_child("StartSingleplayer", true, false) as Button
	if not maps or not start_button or maps.get_item_index(Arena.MapId.CARMICK) < 0:
		check(false, "Singleplayer offers Fort Carmick")
		return
	maps.select(maps.get_item_index(Arena.MapId.CARMICK))
	start_button.pressed.emit()
	await frames(8)
	await process_frame
	await process_frame
	var arena: Arena = game.session.arena
	check(arena != null and arena.has_node("Carmick/FortGeometry"), "Carmick loads the Blender-exported map")
	if not arena or not arena.actors.has(1):
		game.session.stop()
		return
	var markers: Array[Label3D] = game.session.view.capture_markers
	check(markers.any(func(marker: Label3D): return marker.visible and marker.modulate.a > 0.0 and marker.modulate.a < 1.0),
		"active capture labels are visible and translucent during play")
	game._escape()
	await frames(2)
	check(game.info_objectives.is_visible_in_tree() and game.info_objectives.text.contains("0 / 10"),
		"the game menu shows the capture goal")
	game._escape()
	if OS.get_environment("DHGP2_DEBUG_MOBS") == "1":
		var shown: Node3D = game.session.view.actors.get(-1)
		var marker := shown.get_node_or_null("DebugMobHull") as MeshInstance3D if shown else null
		check(marker != null and marker.material_override.no_depth_test,
			"the mob debug overlay draws through walls")
	for id in arena.actors.keys():
		if id < 0:
			arena.remove_actor(id)
	var player := arena.actors[1].motor
	check(arena.actors[1].spawn in Arena.CARMICK_SPAWNS and player.grounded,
		"Singleplayer starts on the ground at a Carmick perimeter spawn")
	player.reset(Vector3(-21, 2.37, 12))
	var start: Vector3 = player.position
	_send_key(KEY_W, true)
	await frames(30)
	_send_key(KEY_W, false)
	check(player.position.z < start.z - 1.0 and player.grounded and absf(player.position.y - 2.35) < 0.05,
		"Carmick's courtyard supports walking with the CPM hull")
	_send_key(KEY_A, true)
	await frames(65)
	_send_key(KEY_A, false)
	check(absf(player.position.x - (-23.95)) < 0.08 and player.grounded,
		"Carmick's north building stops the moving hull at its wall")

	player.reset(Vector3(8.5, 2.37, -5.0))
	await frames(5)
	await _check_carmick_stairs(game, player, KEY_S, Vector2(8.2, 9.22), Arena.Motor.WALK_SPEED)
	player.reset(Vector3(8.5, 9.23, 8.3))
	await frames(5)
	_send_key(KEY_SHIFT, true)
	await _check_carmick_stairs(game, player, KEY_W, Vector2(-3.5, 2.35), Arena.Motor.SPRINT_SPEED)
	_send_key(KEY_SHIFT, false)
	await frames(25)
	check(absf(game.camera.position.y - player.eye_position().y) < 0.01,
		"the stair camera settles at eye height after stopping")
	await _check_carmick_bridges(arena, player)
	await _check_carmick_perimeter(player)
	var defeated_at := Time.get_ticks_msec()
	arena._eliminate(arena.actors[1])
	await frames(8)
	_send_key(KEY_ESCAPE, true)
	_send_key(KEY_ESCAPE, false)
	await frames(6)
	check(game.page == "pause" and game.info_status.text.contains("Eliminated") and paused,
		"Escape opens the ordinary game menu during the defeat delay")
	_send_key(KEY_ESCAPE, true)
	_send_key(KEY_ESCAPE, false)
	await frames(36)
	var floor_y: float = arena.actors[1].death[1]
	check(arena.mission.phase == Arena.CarmickMission.Phase.DEFEAT and game.page == ""
		and absf(game.camera.position.y - floor_y - 0.24) < 0.035
		and absf(game.camera.rotation.z - deg_to_rad(40)) < 0.05
		and not game.weapon_layer.visible and not game.hud_crosshair.visible,
		"Carmick plays the death camera with the arena visible during defeat")
	await frames(62)
	check(game.page == "", "the defeat screen stays hidden well after the camera settles")
	game._escape()
	for i in 155:
		if game.defeat_elapsed >= 3.0:
			break
		await physics_frame
	check(game.page == "pause" and game.defeat_elapsed >= 3.0,
		"Game Over waits while the player is using the game menu")
	game._escape()
	await frames(4)
	check(game.page == "result" and Time.get_ticks_msec() - defeated_at >= 2950
		and game.find_child("Retry", true, false) != null,
		"Carmick opens Game Over with a Singleplayer retry after three seconds")
	_send_key(KEY_ESCAPE, true)
	_send_key(KEY_ESCAPE, false)
	await frames(4)
	check(game.page == "pause" and game.find_child("Leave", true, false) != null,
		"Escape opens the ordinary game menu after Game Over")
	game.session.stop()


func _check_walkthroughs() -> void:
	var game := current_scene
	for demo_id: Walkthrough.Demo in Walkthrough.Demo.values():
		game.find_child("Singleplayer", true, false).pressed.emit()
		var maps := game.find_child("Map", true, false) as OptionButton
		var index := maps.get_item_index(demo_id)
		check(index >= 0, "Singleplayer offers walkthrough %s" % Walkthrough.Demo.find_key(demo_id))
		if index < 0:
			game.find_child("Back", true, false).pressed.emit()
			continue
		maps.select(index)
		game.find_child("StartSingleplayer", true, false).pressed.emit()
		if Walkthrough.available(demo_id):
			await frames(6)
			var preview := current_scene as Walkthrough
			check(preview != null and preview.demo_id == demo_id, "the picker opens the selected walkthrough")
			if preview:
				_send_key(KEY_ESCAPE, true)
				_send_key(KEY_ESCAPE, false)
				await frames(3)
				game = current_scene
				check(game.has_node("Session") and game.page == "main", "Escape returns from the walkthrough")
		else:
			check("assets required" in maps.get_item_text(index) and game.session.arena == null
				and game.notice.text == Walkthrough.install_message(demo_id),
				"the picker explains how to install the unavailable walkthrough")
			game.find_child("Back", true, false).pressed.emit()

	game.find_child("Host", true, false).pressed.emit()
	var host_maps := game.find_child("Map", true, false) as OptionButton
	check(host_maps.item_count == Arena.MapId.size() and host_maps.get_selected_id() == Arena.MapId.TEST,
		"Host offers all five arenas and defaults to Test Arena after selecting a walkthrough")
	game.find_child("Back", true, false).pressed.emit()


func _check_weapon_overlay(game: Node) -> void:
	# Cover the arena with opaque geometry between the eye and the muzzle.
	var wall := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(2, 2)
	wall.mesh = quad
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.albedo_color = Color.CYAN
	wall.material_override = paint
	wall.position.z = -0.12
	game.camera.add_child(wall)
	for slot in [KEY_1, KEY_4, KEY_2]:
		_send_key(slot, true)
		_send_key(slot, false)
		await frames(2)
		if game.view_weapon.studio:
			await frames(32) # let the draw sequence finish
		await RenderingServer.frame_post_draw
		var with_weapon := root.get_texture().get_image()
		game.weapon_layer.modulate.a = 0.0
		await RenderingServer.frame_post_draw
		var world_only := root.get_texture().get_image()
		game.weapon_layer.modulate.a = 1.0
		var size := world_only.get_size()
		var visible_pixels := 0
		for y in range(int(size.y * 0.6), int(size.y * 0.95), 8):
			for x in range(int(size.x * 0.6), int(size.x * 0.95), 8):
				var pixel := world_only.get_pixel(x, y)
				if pixel.is_equal_approx(Color.CYAN) and not with_weapon.get_pixel(x, y).is_equal_approx(pixel):
					visible_pixels += 1
		check(visible_pixels > 20, "slot %d renders in front of the near wall" % game.weapon)
	wall.queue_free()


func _check_carmick_stairs(game: Node, player: Arena.Motor, key: Key, end: Vector2, speed: float) -> void:
	var start_z := player.position.z
	var direction := signf(end.x - start_z)
	var grounded := true
	var min_speed := speed
	var camera_lag := 0.0
	var weapon_offset := 0.0
	_send_key(key, true)
	for i in range(240):
		await physics_frame
		grounded = grounded and player.grounded
		if direction * (player.position.z - start_z) > 0.85:
			min_speed = minf(min_speed, direction * player.velocity.z)
		camera_lag = maxf(camera_lag, -direction * game.session.view.step_camera_offset)
		weapon_offset = maxf(weapon_offset, absf(game.view_weapon.position.y))
		if direction * (player.position.z - end.x) >= 0.0:
			break
	_send_key(key, false)
	var route := "ascent" if direction > 0.0 else "descent"
	check(direction * (player.position.z - end.x) >= 0.0 and absf(player.position.y - end.y) < 0.03
		and grounded and min_speed > speed * 0.95,
		"Carmick stair %s stays grounded at pace (slowest %.2f m/s)" % [route, min_speed])
	check(camera_lag > 0.10, "the camera smooths Carmick stair %s" % route)
	check(weapon_offset < 0.04, "the hands share stair smoothing during %s (offset %.3f m)" % [route, weapon_offset])


func _check_carmick_bridges(arena: Arena, player: Arena.Motor) -> void:
	var fort := arena.get_node("Carmick/FortGeometry")
	var bridges := fort.find_children("Bridge *", "MeshInstance3D", true, false)
	check(bridges.size() == 8, "Carmick imports all eight bridge meshes")
	for bridge in bridges:
		check(bridge.find_children("*", "CollisionShape3D", true, false).size() == 1,
			"%s imports a bridge collider" % bridge.name)

	player.reset(Vector3(-26.0, 19.5, 3.025835))
	await frames(8)
	_send_key(KEY_D, true)
	await frames(170)
	_send_key(KEY_D, false)
	check(player.grounded and player.position.x > -15.5 and player.position.y > 19.1,
		"players walk from the north roof across the bridge to the south roof")

	player.reset(Vector3(12.53933, 10.88, 25.42584))
	await frames(8)
	_send_key(KEY_S, true)
	await frames(55)
	_send_key(KEY_S, false)
	check(player.grounded and player.position.z > 28.0 and player.position.y > 11.2,
		"players gain height walking up the sloped bridge")


func _check_carmick_perimeter(player: Arena.Motor) -> void:
	for edge in [
		["north", Vector3(-65, 2.37, -37.5), KEY_W, Vector2(-65, -38.645)],
		["south", Vector3(-65, 2.37, 59.5), KEY_S, Vector2(-65, 60.645)],
		["west", Vector3(-69.5, 2.37, 0), KEY_A, Vector2(-70.645, 0)],
		["east", Vector3(27.5, 2.37, 0), KEY_D, Vector2(28.645, 0)],
	]:
		player.reset(edge[1])
		await frames(5)
		_send_key(edge[2], true)
		await frames(38)
		_send_key(edge[2], false)
		Input.flush_buffered_events()
		var at := Vector2(player.position.x, player.position.z)
		check(at.distance_to(edge[3]) < 0.08 and player.grounded,
			"Carmick's %s glass wall keeps the player on the map (position %s, expected %s, grounded %s)" % [
				edge[0], at, edge[3], player.grounded])


func _send_key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)


func _check_half_life_hud(game: Node) -> void:
	var hud: Control = game.sprite_hud
	var atlas: String = game.half_life.directory.path_join("sprites/640hud7.spr")
	if not FileAccess.file_exists(atlas):
		return
	check(hud.shows_health() and hud.health == Arena.MAX_HEALTH and not game.hud_health.is_visible_in_tree(),
		"the local health cross and digits replace the text counter")
	check(hud.shows_ammo() and hud.loaded == 6 and hud.total == 6 + Inventory.STARTER_AMMO[Inventory.Ammo.CARTRIDGE],
		"the local ammo HUD shows the current weapon load and total")
	hud.update_values(25, Inventory.Ammo.NONE, 0, 0)
	check(hud.shows_health() and not hud.shows_ammo(), "a weapon without ammo hides only the ammo counter")
	hud.update_values(0, Inventory.Ammo.CARTRIDGE, 0, 0)
	check(not hud.shows_health() and not hud.shows_ammo(), "death hides both sprite counters")


func _ammo_shown(game: Node, weapon: int, loaded: int) -> bool:
	var ammo: int = Arena.AMMO_TYPE[weapon]
	var total := loaded + Inventory.count(game.session.local_inventory(), ammo)
	if game.sprite_hud.shows_ammo():
		return game.sprite_hud.ammo == ammo and game.sprite_hud.loaded == loaded and game.sprite_hud.total == total
	return game.hud_ammo.is_visible_in_tree() and game.hud_ammo.text == "%d / %d" % [loaded, total]


func _check_half_life(game: Node) -> void:
	var pack: HalfLife = game.half_life
	var view: Node = game.session.view
	check(view.audio.half_life == pack, "the arena uses the client's local weapon effects")
	check(view.pickup_models.size() >= 3, "the local art test sees the spawn ammo")
	for id in view.pickup_models:
		var ammo: int = game.session.arena.pickups[id][1]
		var mesh := view.pickup_models[id].get_child(0) as MeshInstance3D
		var asset := pack.models["w_medkit" if ammo == Inventory.MEDKIT else HalfLife.PICKUPS[ammo]]
		if asset:
			check(mesh and mesh.mesh == asset.mesh and mesh.mesh.get_surface_count() > 0,
				"the ground pickup uses the matching local ammo mesh")
	for ammo in range(Inventory.Ammo.CARTRIDGE, Inventory.Ammo.BALL + 1):
		if FileAccess.file_exists(pack.directory.path_join("sprites/640hud7.spr")):
			check(pack.inventory_icon(ammo, false) != null, "the installed ammo pickup sprite decodes")
	for weapon in range(1, 5):
		var kind := Inventory.weapon_item(weapon)
		var atlas: int = HalfLife.WEAPON_ICONS[weapon].x
		for equipped in [false, true]:
			if FileAccess.file_exists(pack.directory.path_join("sprites/640hud%d.spr" % (atlas + 3 * int(equipped)))):
				check(pack.inventory_icon(kind, equipped) != null, "the installed weapon selection sprite decodes")
		game._choose_weapon(weapon)
		await process_frame
		await process_frame
		var gun: Node = game.view_weapon.studio
		if not pack.view_model(weapon):
			var path := pack.directory.path_join("models/v_" + HalfLife.WEAPONS[weapon] + ".mdl")
			check(not FileAccess.file_exists(path), "the installed view model in slot %d decodes" % weapon)
			check(not gun, "an unavailable Studio model uses the normal weapon")
			continue
		check(gun and gun.get_bone_count() > 1 and not game.view_weapon.placeholder.visible,
			"the local Studio weapon is rigged in slot %d" % weapon)
		if not gun:
			continue
		gun.idle()
		if weapon == Arena.Attack.SHOTGUN:
			await _check_half_life_shotgun(game, gun, pack)
			continue
		game.view_weapon.play_attack(weapon)
		check(gun.sequence == ["", "fire1", "shoot", "attack1miss", "fire1"][weapon],
			"slot %d uses its primary attack sequence" % weapon)
		if weapon == Arena.Attack.MELEE:
			check(not game.hud_ammo.is_visible_in_tree() and not game.sprite_hud.shows_ammo(),
				"the equipped crowbar has no ammo counter")
			game.view_weapon.play_attack(weapon, true)
			check(gun.sequence == "attack2hit", "contact selects the crowbar hit sequence")
	game._choose_weapon(Arena.Attack.REVOLVER)
	await process_frame


func _check_half_life_shotgun(game: Node, gun: Node, pack: HalfLife) -> void:
	check(_ammo_shown(game, Arena.Attack.SHOTGUN, 8), "the shotgun HUD starts at eight shells")
	var shell_bone: int = gun.shell_bone
	check(shell_bone >= 0, "the stock shotgun exposes a reload shell bone")
	if shell_bone >= 0:
		check(gun.get_bone_pose_scale(shell_bone).is_zero_approx(), "idle hides the shotgun shell parked by the camera")
	var fired := []
	var listen := func(node: Node):
		if node is AudioStreamPlayer:
			fired.append(node.stream)
	var audio: ArenaAudio = game.session.view.audio
	audio.child_entered_tree.connect(listen)
	_send_mouse(MOUSE_BUTTON_RIGHT, true)
	await frames(3)
	_send_mouse(MOUSE_BUTTON_RIGHT, false)
	check(game.session.local_ammo(Arena.Attack.SHOTGUN) == 8 and fired.is_empty(),
		"right-click with the shotgun only zooms")
	for i in 2:
		_send_mouse(MOUSE_BUTTON_LEFT, true)
		_send_mouse(MOUSE_BUTTON_LEFT, false)
		Input.flush_buffered_events()
		await frames(5)
		await process_frame
		check(gun.sequence == "shoot", "the confirmed shotgun volley uses the single-shot animation")
		if shell_bone >= 0:
			check(gun.get_bone_pose_scale(shell_bone).is_zero_approx(), "firing keeps the loose shell hidden")
		await frames(Arena.ATTACK_TICKS[Arena.Attack.SHOTGUN])
	audio.child_entered_tree.disconnect(listen)
	var single := pack.sound("weapons/sbarrel1")
	if single:
		check(fired == [single, single], "each click plays the local single-barrel sound once")
	check(game.session.local_ammo(Arena.Attack.SHOTGUN) == 6, "two clicks consume two shells")
	_send_key(KEY_R, true)
	_send_key(KEY_R, false)
	Input.flush_buffered_events()
	# Several catch-up physics ticks can precede a single presentation frame.
	for i in range(12):
		await process_frame
		if game.view_weapon.reloading:
			break
	check(gun.sequence == "start_reload", "the shotgun begins by lowering into the loading position")
	var deadline := 0
	var inventory := Inventory.Ammo.SHELL
	var reserve := Inventory.count(game.session.local_inventory(), inventory)
	for loaded in [6, 7]:
		for i in range(80):
			await physics_frame
			if gun.sequence == "reload" and game.view_weapon.reload_deadline > deadline:
				break
		check(gun.sequence == "reload" and game.view_weapon.reload_deadline > deadline
			and _ammo_shown(game, Arena.Attack.SHOTGUN, loaded)
			and Inventory.count(game.session.local_inventory(), inventory) == reserve - (loaded - 6),
			"each visible shell insertion starts with the matching loaded and reserve counts")
		if shell_bone >= 0:
			check(gun.get_bone_pose_scale(shell_bone).is_equal_approx(Vector3.ONE), "insertion shows the shell in the hand")
		deadline = game.view_weapon.reload_deadline
	for i in range(55):
		await physics_frame
		if gun.sequence == "pump":
			break
	check(gun.sequence == "pump" and _ammo_shown(game, Arena.Attack.SHOTGUN, 8)
		and Inventory.count(game.session.local_inventory(), inventory) == reserve - 2,
		"only the final insertion pumps the shotgun and the HUD shows both transferred shells")
	if shell_bone >= 0:
		check(gun.get_bone_pose_scale(shell_bone).is_zero_approx(), "the pump hides the inserted shell")
	await frames(Arena.SHOTGUN_RELOAD_TICKS[Arena.ShotgunReload.PUMP] + 6)
	check(not game.view_weapon.reloading and gun.sequence == "sm_idle", "the shotgun returns to idle after pumping")


func _check_combat_art(game: Node) -> void:
	if game.half_life:
		game._escape()
		game.find_child("Settings", true, false).pressed.emit()
		game.half_life_input.button_pressed = false
		game.find_child("Apply", true, false).pressed.emit()
		game._escape()
		game._escape()
		await frames(5)
		check(not game.view_weapon.studio and not game.session.view.audio.half_life,
			"disabling the local pack restores the normal models and audio during play")
	var installed := ResourceLoader.exists(CombatArt.DIRECTORY + "western_revolver.scn") and not OS.has_environment("DHGP2_PLACEHOLDERS")
	if not installed:
		check(game.view_weapon.placeholder.visible, "gameplay falls back to the placeholder weapon")
	else:
		await _check_synty_weapons(game)
	await _check_mob_models(game)


func _check_synty_weapons(game: Node) -> void:
	for slot in [KEY_1, KEY_2, KEY_3]:
		_send_key(slot, true)
		_send_key(slot, false)
		await process_frame
		await process_frame
		check(not game.view_weapon.placeholder.visible, "installed weapon in slot %d displays its Synty model" % game.weapon)
		if slot == KEY_2:
			check(game.view_weapon.models[Arena.Attack.SHOTGUN].scale.is_equal_approx(Vector3.ONE),
				"the first-person shotgun uses the full prepared model scale")
	_send_mouse(MOUSE_BUTTON_LEFT, true)
	_send_mouse(MOUSE_BUTTON_LEFT, false)
	for i in range(8):
		await process_frame
		if game.view_weapon.attack_weapon == Arena.Attack.MELEE:
			break
	check(game.view_weapon.attack_weapon == Arena.Attack.MELEE, "the active first-person weapon animates on attack")


func _check_mob_models(game: Node) -> void:
	var view: Node = game.session.view
	var has_dark_souls := Arena.Parish.available()
	for id in [-1, -2]:
		var ranged: bool = id == -2
		var asset := "ranged" if ranged else "melee"
		var has_synty := not OS.has_environment("DHGP2_PLACEHOLDERS") \
			and ResourceLoader.exists(CombatArt.DIRECTORY + asset + ".scn", "PackedScene")
		var mob = view.mobs.get(id)
		var hull: MeshInstance3D = view.actors[id].get_node("Hull")
		if has_dark_souls:
			var model_name := "HollowArcher" if ranged else "HollowSwordsman"
			check(mob is HollowArt and mob.has_node(model_name) and not hull.visible
				and mob.ranged == ranged, "test arena uses the local %s" % model_name)
			if mob is HollowArt and not ranged:
				var mesh: ArrayMesh = mob.skeleton.get_node("Character").mesh
				var sword := false
				var shield := false
				for surface in mesh.get_surface_count():
					var bones: PackedInt32Array = mesh.surface_get_arrays(surface)[Mesh.ARRAY_BONES]
					sword = sword or mob.skeleton.find_bone("R_weapon3") in bones
					shield = shield or mob.skeleton.find_bone("L_shield") in bones
				check(sword and not shield, "the Hollow Soldier carries a longsword without a shield")
		elif has_synty:
			check(mob != null and mob.player != null and not hull.visible and mob.ranged == ranged,
				"test arena uses the Synty %s fallback" % asset)
		else:
			check(mob == null and hull.visible, "test arena uses the %s placeholder" % asset)
		if mob:
			var skeleton: Skeleton3D = mob.skeleton
			var head := skeleton.get_bone_global_pose(skeleton.find_bone("Head")).origin
			var pelvis := skeleton.get_bone_global_pose(mob.hips).origin
			check(head.y - pelvis.y > 0.35, "mob %d stands upright in its idle pose" % id)

	var arena: Arena = game.session.arena
	var swordsman = view.mobs.get(-1)
	var archer = view.mobs.get(-2)
	var sword_idle := Quaternion.IDENTITY
	var bow_idle := Quaternion.IDENTITY
	if swordsman is HollowArt and archer is HollowArt:
		sword_idle = swordsman.skeleton.get_bone_pose_rotation(swordsman.joints["R Hand"])
		bow_idle = archer.skeleton.get_bone_pose_rotation(archer.joints["L UpperArm"])
	arena.attack(-1, Arena.Attack.MELEE)
	arena.attack(-2, Arena.Attack.BOW)
	await frames(16)
	if swordsman is HollowArt:
		check(not sword_idle.is_equal_approx(swordsman.skeleton.get_bone_pose_rotation(swordsman.joints["R Hand"])),
			"a replicated melee attack moves the Hollow Soldier's sword arm")
	elif swordsman:
		check(swordsman.player.current_animation == &"slash", "replicated melee attack plays the Synty slash")
	if archer is HollowArt:
		check(not bow_idle.is_equal_approx(archer.skeleton.get_bone_pose_rotation(archer.joints["L UpperArm"])),
			"a replicated ranged attack moves the Hollow archer's bow arm")
	elif archer:
		check(archer.player.current_animation == &"release", "replicated ranged attack plays the Synty bow release")
	if not OS.has_environment("DHGP2_PLACEHOLDERS") and ResourceLoader.exists(CombatArt.DIRECTORY + "arrow.scn"):
		var arrow_seen := false
		for shot in view.projectiles.values():
			arrow_seen = arrow_seen or str(shot.name).begins_with("Arrow")
		check(arrow_seen, "the ranged mob projectile displays the Synty arrow")


func _check_crossbow(game: Node) -> void:
	_send_key(KEY_4, true)
	_send_key(KEY_4, false)
	var model: Node3D
	for i in range(12):
		await physics_frame
		model = game.view_weapon.models.get(Arena.Attack.CROSSBOW)
		if model and game.view_weapon.selected == Arena.Attack.CROSSBOW:
			break
	check(game.weapon == Arena.Attack.CROSSBOW and model != null and model.visible,
		"slot four equips the crossbow")
	if not model:
		return
	var ball := model.find_child("Loaded grey ball", true, false) as MeshInstance3D
	var sling := model.find_child("Leather sling pad", true, false) as MeshInstance3D
	var seat := model.find_child("Sling seat", true, false) as MeshInstance3D
	var studio: Node = game.view_weapon.studio
	if not studio:
		check(ball and sling and seat, "the crossbow includes the loaded ball, sling and seat")
	if ball and sling and seat:
		# The imported model points down -Z. The cup supports the ball from behind.
		var round_bounds := ball.transform * ball.get_aabb()
		var cup_bounds := sling.transform * sling.get_aabb()
		var seat_bounds := seat.transform * seat.get_aabb()
		check(round_bounds.get_center().z < cup_bounds.position.z
			and round_bounds.intersects(cup_bounds)
			and absf(round_bounds.position.y - seat_bounds.end.y) < 0.002,
			"the ball rests on the seat in front of the drawn sling")
	var animation := model.get_node_or_null("AnimationPlayer") as AnimationPlayer
	var release_seen := [false]
	if not studio:
		check(animation != null and animation.has_animation(&"Fire"), "the Blender release animation imports")
		if not animation or not animation.has_animation(&"Fire"):
			return
		animation.animation_started.connect(func(clip: StringName): release_seen[0] = clip == &"Fire", CONNECT_ONE_SHOT)
	var projectile_seen := [false]
	var bolt: bool = studio != null and FileAccess.file_exists(game.half_life.directory.path_join("models/crossbow_bolt.mdl"))
	var observe := func(node: Node):
		if bolt and node.get_child_count() == 1 and node.get_child(0) is MeshInstance3D:
			var asset = game.half_life.models.get("crossbow_bolt")
			if asset and node.get_child(0).mesh == asset.mesh:
				projectile_seen[0] = true
		elif not bolt and node is MeshInstance3D and node.mesh is SphereMesh:
			projectile_seen[0] = projectile_seen[0] or is_equal_approx(node.mesh.radius, Arena.CROSSBOW_RADIUS)
	game.session.view.child_entered_tree.connect(observe)
	_send_mouse(MOUSE_BUTTON_LEFT, true)
	_send_mouse(MOUSE_BUTTON_LEFT, false)
	await process_frame
	await frames(5)
	game.session.view.child_entered_tree.disconnect(observe)
	check(studio.sequence == "fire1" if studio else release_seen[0], "clicking plays the crossbow release")
	check(projectile_seen[0], "the crossbow uses the installed bolt or the bundled ball")
	check(_ammo_shown(game, Arena.Attack.CROSSBOW, 4), "the HUD shows one bolt spent")
	_send_key(KEY_R, true)
	_send_key(KEY_R, false)
	await frames(6)
	var reload_pose: bool = studio.sequence == "reload" if studio else game.view_weapon.visual.position.y < -0.4
	check(_ammo_shown(game, Arena.Attack.CROSSBOW, 4) and not game.session_info.is_visible_in_tree()
		and game.session.local_reload_weapon() == Arena.Attack.CROSSBOW and reload_pose,
		"tapping R starts the first-person crossbow reload")
	await frames(Arena.RELOAD_TICKS[Arena.Attack.CROSSBOW])
	check(_ammo_shown(game, Arena.Attack.CROSSBOW, 5) and game.session.local_reload_weapon() == Arena.Attack.NONE
		and game.view_weapon.visual.position.is_zero_approx(),
		"reload completion restores the loaded count and raises the crossbow")
	_send_key(KEY_1, true)
	_send_key(KEY_1, false)


func _check_inventory(game: Node, rendered: bool) -> void:
	var ammo := Inventory.Ammo.SHELL
	var cartridge := Inventory.Ammo.CARTRIDGE
	var arena: Arena = game.session.arena
	var actor := arena.actors[game.session.own]
	var before := Inventory.count(actor.inventory.stacks, ammo)
	game.pitch = -0.5
	await frames(4)
	check(not game.info_pickup.is_visible_in_tree(), "looking at supplies leaves the gameplay HUD clear")
	game._set_inventory(true)
	await frames(4)
	await process_frame
	await process_frame
	check(game.info_pickup.is_visible_in_tree() and game.info_pickup.text.contains("Shotgun shells")
		and game.info_help.is_visible_in_tree(), "the inventory shows the targeted supplies and controls")
	check(not game.hud_speed.is_visible_in_tree() and not game.hud_fps.is_visible_in_tree()
		and not game.info_status.text.contains(" FPS") and not game.info_status.text.contains(" u/s"),
		"the inventory omits the speed and FPS counters")
	game._set_inventory(false)
	_send_key(KEY_F, true)
	_send_key(KEY_F, false)
	Input.flush_buffered_events()
	await frames(5)
	check(Inventory.count(actor.inventory.stacks, ammo) == before + Inventory.STACK_LIMIT[ammo],
		"F collects the targeted ground box into inventory stacks (shells %d, originally %d)" % [
			Inventory.count(actor.inventory.stacks, ammo), before])
	_send_key(KEY_TAB, true)
	_send_key(KEY_TAB, false)
	Input.flush_buffered_events()
	await frames(4)
	await process_frame
	await process_frame
	check(game.inventory_layer.visible and not game.hud_crosshair.visible,
		"Tab opens the grid and releases the gameplay pointer")
	var grid: Control = game.inventory_grid
	if rendered:
		await RenderingServer.frame_post_draw
		check(root.get_visible_rect().encloses(grid.get_parent().get_global_rect()),
			"the grid and inventory information fit the rendered window")
	var source := -1
	for slot in actor.inventory.stacks:
		var item: Vector3i = actor.inventory.stacks[slot]
		if item.x == ammo and item.y < Inventory.STACK_LIMIT[ammo]:
			source = slot
	var destination := Inventory.CELLS - 4
	var dropped := arena.next_pickup
	var stack: Vector3i = actor.inventory.stacks[source]
	_inventory_click(grid, source, MOUSE_BUTTON_LEFT)
	_inventory_click(grid, destination, MOUSE_BUTTON_LEFT)
	await frames(5)
	await process_frame
	await process_frame
	check(Inventory.slot_of(actor.inventory.stacks, stack.z) == destination, "the grid moves a stack to the chosen cells")
	_inventory_click(grid, destination, MOUSE_BUTTON_RIGHT)
	await frames(5)
	check(arena.pickups.has(dropped) and Inventory.slot_of(actor.inventory.stacks, stack.z) < 0,
		"right-click drops that stack back into the arena (pickup %s, slot %d)" % [
			arena.pickups.has(dropped), Inventory.slot_of(actor.inventory.stacks, stack.z)])
	_send_key(KEY_TAB, true)
	_send_key(KEY_TAB, false)
	Input.flush_buffered_events()
	game.pitch = -0.78
	await frames(4)
	_send_key(KEY_F, true)
	_send_key(KEY_F, false)
	Input.flush_buffered_events()
	await frames(5)
	check(not game.inventory_layer.visible and not arena.pickups.has(dropped)
		and Inventory.count(actor.inventory.stacks, ammo) == before + Inventory.STACK_LIMIT[ammo],
		"the dropped stack can be picked back up without losing rounds")
	game.pitch = 0.0

	var capacity: int = Arena.AMMO_CAPACITY[Arena.Attack.REVOLVER]
	var reserve := Inventory.count(actor.inventory.stacks, cartridge)
	var pickup: AudioStream = game.half_life.sound("items/9mmclip1") if game.half_life else null
	var clips := [pickup] if pickup else ArenaAudio.WORLD_HITS
	var unload_sounds := [0]
	var listen := func(node: Node):
		if node is AudioStreamPlayer and node.stream in clips:
			unload_sounds[0] += 1
	var audio: ArenaAudio = game.session.view.audio
	audio.child_entered_tree.connect(listen)
	_send_key(KEY_R, true)
	Input.flush_buffered_events()
	await frames(35)
	_send_key(KEY_R, false)
	await frames(5)
	audio.child_entered_tree.disconnect(listen)
	check(actor.inventory.loaded == 0 and actor.reload_until == 0 and unload_sounds[0] == 1
		and Inventory.count(actor.inventory.stacks, cartridge) == reserve + capacity,
		"holding R unloads the revolver, plays one pickup sound and does not reload on release")
	_send_key(KEY_R, true)
	_send_key(KEY_R, false)
	Input.flush_buffered_events()
	await frames(Arena.RELOAD_TICKS[Arena.Attack.REVOLVER] + 6)
	check(actor.inventory.loaded == capacity and Inventory.count(actor.inventory.stacks, cartridge) == reserve,
		"tapping R loads the revolver back from inventory")
	_send_key(KEY_TAB, true)
	_send_key(KEY_TAB, false)
	Input.flush_buffered_events()
	await frames(5)
	await process_frame
	var gun_slot := Inventory.weapon_slot(actor.inventory.stacks, Arena.Attack.SHOTGUN)
	var gun_id: int = actor.inventory.stacks[gun_slot].z
	_inventory_click(grid, gun_slot + Inventory.COLUMNS, MOUSE_BUTTON_LEFT, true)
	await frames(6)
	await process_frame
	check(game.weapon == Arena.Attack.SHOTGUN and actor.weapon == game.weapon
		and Inventory.slot_of(actor.inventory.stacks, gun_id) == gun_slot and grid.equipped_id == gun_id,
		"double-clicking a weapon equips it in place and highlights it in the grid")
	dropped = arena.next_pickup
	_inventory_click(grid, gun_slot + Inventory.COLUMNS, MOUSE_BUTTON_RIGHT)
	await frames(6)
	await process_frame
	check(arena.pickups.has(dropped) and game.weapon == Arena.Attack.NONE and not game.view_weapon.visible,
		"dropping the equipped gun removes it from the grid and hides the first-person model")
	_send_key(KEY_TAB, true)
	_send_key(KEY_TAB, false)
	Input.flush_buffered_events()
	game.pitch = -0.78
	await frames(5)
	await process_frame
	await _check_pickup_info(game, "Shotgun", "8 loaded")
	_send_key(KEY_F, true)
	_send_key(KEY_F, false)
	Input.flush_buffered_events()
	await frames(6)
	await process_frame
	check(not arena.pickups.has(dropped) and game.weapon == Arena.Attack.SHOTGUN
		and actor.inventory.loaded == 8 and game.view_weapon.visible, "F re-equips the dropped shotgun when unarmed")
	game.pitch = 0.0
	game._choose_weapon(Arena.Attack.REVOLVER)
	await frames(3)
	await _check_medkit(game, actor, arena, grid)


func _check_medkit(game: Node, actor: Arena.Actor, arena: Arena, grid: Control) -> void:
	var medkit := 0
	for id in arena.pickups:
		var pickup := arena.pickups[id]
		if pickup[1] == Inventory.MEDKIT and actor.motor.eye_position().distance_to(pickup[0]) < Arena.PICKUP_REACH:
			medkit = id
			break
	check(medkit != 0, "a medkit is within reach at the start of the Test Arena")
	if medkit == 0:
		return
	var direction := actor.motor.eye_position().direction_to(arena.pickups[medkit][0])
	game.yaw = atan2(-direction.x, -direction.z)
	game.pitch = asin(direction.y)
	await frames(4)
	await _check_pickup_info(game, "Medkit")
	_send_key(KEY_F, true)
	_send_key(KEY_F, false)
	Input.flush_buffered_events()
	await frames(6)
	var reserve := Inventory.count(actor.inventory.stacks, Inventory.MEDKIT)
	check(not arena.pickups.has(medkit) and reserve == 1 and actor.health == Arena.MAX_HEALTH,
		"F stores the medkit (on ground %s, in inventory %d, health %d)" % [
			arena.pickups.has(medkit), reserve, actor.health])
	var heal_clip: AudioStream = game.half_life.sound("items/smallmedkit1") if game.half_life else null
	if game.half_life and FileAccess.file_exists(game.half_life.directory.path_join("sound/items/smallmedkit1.wav")):
		check(heal_clip != null, "the installed Half-Life medkit sound decodes")
	var healed_cues := [0]
	var listen := func(node: Node):
		if heal_clip and node is AudioStreamPlayer and node.stream == heal_clip:
			healed_cues[0] += 1
	var audio: ArenaAudio = game.session.view.audio
	audio.child_entered_tree.connect(listen)
	_send_key(KEY_V, true)
	_send_key(KEY_V, false)
	await frames(5)
	check(Inventory.count(actor.inventory.stacks, Inventory.MEDKIT) == 1 and healed_cues[0] == 0,
		"V keeps the medkit and stays quiet at full health")
	_send_key(KEY_TAB, true)
	_send_key(KEY_TAB, false)
	await frames(5)
	var dropped := arena.next_pickup
	for slot in actor.inventory.stacks:
		if actor.inventory.stacks[slot].x == Inventory.MEDKIT:
			_inventory_click(grid, slot, MOUSE_BUTTON_RIGHT)
			break
	await frames(5)
	check(Inventory.count(actor.inventory.stacks, Inventory.MEDKIT) == 0 and arena.pickups.has(dropped),
		"right-click drops the medkit from the grid")
	_send_key(KEY_TAB, true)
	_send_key(KEY_TAB, false)
	if arena.pickups.has(dropped):
		direction = actor.motor.eye_position().direction_to(arena.pickups[dropped][0])
		game.yaw = atan2(-direction.x, -direction.z)
		game.pitch = asin(direction.y)
		actor.health = 90
		_send_key(KEY_F, true)
		_send_key(KEY_F, false)
		await frames(6)
		check(actor.health == 90 and Inventory.count(actor.inventory.stacks, Inventory.MEDKIT) == 1,
			"picking up a medkit at low health saves it for later")
		_send_key(KEY_V, true)
		_send_key(KEY_V, false)
		await frames(5)
		check(actor.health == Arena.MAX_HEALTH and Inventory.count(actor.inventory.stacks, Inventory.MEDKIT) == 0,
			"V consumes one medkit and caps healing at full health")
		if heal_clip:
			check(healed_cues[0] == 1, "a successful heal plays the installed Half-Life medkit sound once")
	audio.child_entered_tree.disconnect(listen)
	game.yaw = 0.0
	game.pitch = 0.0


func _inventory_click(grid: Control, cell: int, button: MouseButton, double := false) -> void:
	var at: Vector2 = grid.get_global_rect().position + grid._cell_position(cell) + Vector2(12, 12)
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = at
		event.global_position = at
		event.button_index = button
		event.pressed = pressed
		event.double_click = double and pressed
		root.push_input(event, true)


func _send_mouse(button_index: MouseButton, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button_index
	event.pressed = pressed
	Input.parse_input_event(event)


func _check_pickup_info(game: Node, item: String, detail := "") -> void:
	game._escape()
	await frames(2)
	await process_frame
	await process_frame
	check(game.info_pickup.is_visible_in_tree() and game.info_pickup.text.contains(item)
		and (detail.is_empty() or game.info_pickup.text.contains(detail)),
		"the game menu shows the nearby %s pickup" % item)
	game._escape()


func _check_wall_hitmark(game: Node, rendered: bool) -> void:
	var arena: Arena = game.session.arena
	var actor := arena.actors[game.session.own]
	actor.motor.reset(Vector3(25.8, 0.87, 10))
	game.yaw = -PI / 2.0
	game.pitch = 0.0
	_send_key(KEY_1, true)
	_send_key(KEY_1, false)
	await frames(5)
	var id := arena.next_effect
	_send_mouse(MOUSE_BUTTON_LEFT, true)
	_send_mouse(MOUSE_BUTTON_LEFT, false)
	await frames(18)
	var mark: MeshInstance3D = game.session.view.hitmark_nodes.get(id)
	check(mark and mark.visible and absf(mark.position.x - 28.5) < 0.01
		and mark.basis.z.normalized().dot(Vector3.LEFT) > 0.999 and not arena.traces.has(id),
		"a revolver impact marks the wall beyond the lifetime of the tracer")
	if rendered and mark:
		await RenderingServer.frame_post_draw
		var frame := root.get_texture().get_image()
		var center := Vector2i(game.camera.unproject_position(mark.position))
		var chip := frame.get_pixelv(center + Vector2i(3, 2))
		var wall := frame.get_pixelv(center + Vector2i(28, 0))
		check(chip.get_luminance() < wall.get_luminance() - 0.1, "the wall mark is visible in the rendered arena")
	actor.motor.reset(Vector3(27.25, 0.87, 10))
	_send_key(KEY_3, true)
	_send_key(KEY_3, false)
	await frames(5)
	var swing_id := arena.next_effect
	_send_mouse(MOUSE_BUTTON_LEFT, true)
	_send_mouse(MOUSE_BUTTON_LEFT, false)
	await frames(5)
	check(actor.shot_weapon == Arena.Attack.MELEE and arena.hitmarks.has(swing_id)
		and not arena.traces.has(swing_id) and not game.session.view.traces.has(swing_id),
		"a melee hit leaves a wall mark without a rendered beam")
	game.yaw = 0.0


func _check_death_view(game: Node) -> void:
	var arena: Arena = game.session.arena
	var actor := arena.actors[game.session.own]
	# Isolate the scripted hits from live AI attacks through the respawn.
	arena.projectiles.clear()
	for id in [-1, -2]:
		arena.actors[id].next_attack = arena.tick_number + Arena.RESPAWN_TICKS * 2
	actor.health = Arena.MAX_HEALTH
	actor.motor.reset(Vector3(6, 0.87, 6))
	await _check_enemy_steps(game, arena)
	await _check_mob_stagger(game)
	arena.actors[-2].motor.reset(Vector3(12, 0.87, 6))
	await frames(4)
	var eye_before: float = game.camera.position.y
	arena._damage_hit({"collider": actor.motor.solid_body}, Arena.Attack.REVOLVER, -2, Vector3.RIGHT)
	for i in range(12):
		await physics_frame
		if game.camera.rotation.z > deg_to_rad(1.0):
			break
	check(game.camera.rotation.z > deg_to_rad(1.0) and is_equal_approx(game.yaw, 0.0)
		and is_equal_approx(game.pitch, 0.0) and is_equal_approx(game.camera.fov, 90.0),
		"a right-side hit rolls the camera at fixed aim and FOV (roll %s, aim %s/%s, FOV %s)" % [
			game.camera.rotation.z, game.yaw, game.pitch, game.camera.fov])
	var aim_point: Vector3 = actor.motor.eye_position() + Vector3.FORWARD * 90.0
	var reticle_center: Vector2 = game.hud_crosshair.get_global_rect().get_center()
	check(reticle_center.distance_to(game.camera.unproject_position(aim_point)) < 0.5,
		"the reticle tracks the aim through camera flinch")
	check(game.view_weapon.muzzle.global_position.distance_to(
		Arena.Weapon.muzzle_at(actor.motor.eye_position(), 0.0, 0.0)) < 0.005,
		"camera flinch preserves the weapon's muzzle alignment")
	var flash_texture: GradientTexture2D = game.damage_flash.texture
	check(game.damage_flash.visible and game.damage_flash.self_modulate.a > 0.1
		and flash_texture.gradient.sample(0.0).a < 0.04 and flash_texture.gradient.sample(1.0).a < 0.3,
		"damage flashes the edges while keeping the aiming area clear")
	await frames(24)
	check(absf(game.camera.rotation.z) < 0.001 and not game.damage_flash.visible,
		"damage tint and flinch settle while health stays reduced")
	for i in range(3):
		arena._damage_hit({"collider": actor.motor.solid_body}, Arena.Attack.REVOLVER, -2)
	await frames(33)
	check(game.camera.position.y < eye_before - 1.0 and absf(game.camera.position.y - 0.24) < 0.035,
		"the dead camera settles just above the floor")
	check(absf(game.camera.rotation.z - deg_to_rad(40)) < 0.05 and absf(game.camera.rotation.y + PI * 0.5) < 0.07,
		"the dead camera rolls and turns toward the attacker")
	check(not game.view_weapon.visible and not game.hud_crosshair.visible, "death hides the weapon and reticle")
	await frames(Arena.RESPAWN_TICKS)
	check(actor.health > 0 and is_zero_approx(game.camera.rotation.z) and game.hud_crosshair.visible,
		"respawn restores the normal view and reticle (health %s, roll %s, visible %s)" % [
			actor.health, game.camera.rotation.z, game.hud_crosshair.visible])


func _check_enemy_steps(game: Node, arena: Arena) -> void:
	var mob := arena.actors[-1]
	var original := mob.motor.save_state()
	mob.motor.reset(Vector3(16, 0.87, 6))
	var heard := [false]
	var audio: ArenaAudio = game.session.view.audio
	var listen := func(node: Node):
		if node is AudioStreamPlayer3D and node.stream in ArenaAudio.STEPS:
			heard[0] = node.bus == &"Effects" and node.max_distance >= 26.0 and node.volume_db > 0.0
	audio.child_entered_tree.connect(listen)
	for i in 40:
		await physics_frame
		if heard[0]:
			break
	audio.child_entered_tree.disconnect(listen)
	mob.motor.restore(original)
	check(heard[0], "an approaching enemy plays a louder positional footstep in the arena")


func _check_mob_stagger(game: Node) -> void:
	var arena: Arena = game.session.arena
	var mob := arena.actors[-2]
	mob.motor.reset(Vector3(6, 0.87, 2))
	await frames(15)
	var view: Node = game.session.view
	var body: Node3D = view.mobs.get(-2, view.actors[-2].get_node("Hull"))
	view.set_process(false)
	var start := arena.tick_number
	arena._damage_hit({"collider": mob.motor.solid_body}, Arena.Attack.SHOTGUN, game.session.own)
	await frames(14)
	view.clock = start + 9
	view._process(0.0)
	check(body.rotation.x < -0.3, "the rendered mob recoils at the replicated stagger tick")
	var mesh := body as MeshInstance3D
	if not mesh:
		mesh = body.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	check(mesh.material_overlay == null, "stagger does not tint the mob")
	await frames(12)
	view.clock = start + 21
	view._process(0.0)
	check(is_zero_approx(body.rotation.x) and mob.nav.stagger_until > arena.tick_number,
		"the mob returns to idle before stagger expires")
	view.set_process(true)


func _has_visible_content(frame: Image) -> bool:
	var size := frame.get_size()
	if size.x < 64 or size.y < 64:
		return false
	var corner := frame.get_pixelv(Vector2i(Vector2(size) * 0.125))
	for row in range(2, 7):
		for column in range(2, 7):
			var point := Vector2i(Vector2(size) * Vector2(column, row) * 0.125)
			var sample := frame.get_pixelv(point)
			if not sample.is_equal_approx(corner):
				return true
	return false
