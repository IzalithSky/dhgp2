extends "res://tests/checks.gd"

const BASE_SIZE := Vector2i(1280, 720)
const Arena = preload("res://game/arena.gd")
const CombatArt = preload("res://game/combat_art.gd")
const ArenaAudio = preload("res://game/arena_audio.gd")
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
			and game.find_child("reload1", true, false) != null
			and game.find_child("inventory1", true, false) != null and game.find_child("interact1", true, false) != null
			and root.get_visible_rect().encloses(panel.get_global_rect()),
			"the rendered binding menu fits its reload row and navigation (%s within %s)" % [
				panel.get_global_rect(), root.get_visible_rect()])
		game.find_child("Back", true, false).pressed.emit()
		game.find_child("Settings", true, false).pressed.emit()
		await RenderingServer.frame_post_draw
		panel = game.center.get_child(0) as Control
		check(game.find_child("JumpEffect", true, false) != null and game.find_child("LandEffect", true, false) != null
			and root.get_visible_rect().encloses(panel.get_global_rect()),
			"both camera strengths and the Settings menu fit the rendered window")
		game.find_child("Back", true, false).pressed.emit()

	_send_key(KEY_ENTER, true)
	_send_key(KEY_ENTER, false)
	# Startup can run several catch-up physics ticks before buffered input is dispatched.
	await process_frame
	await frames(5)
	var maps := game.find_child("Map", true, false) as OptionButton
	check(game.page == "singleplayer" and maps != null and maps.selected == maps.get_item_index(Arena.MapId.TEST)
		and maps.get_item_index(Arena.MapId.CARMICK) >= 0 and maps.get_item_index(Arena.MapId.ALDER_LANDING) >= 0,
		"Singleplayer offers the three arenas and defaults to Test Arena")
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
	await frames(5)
	check(game.session.own == 1 and game.session.arena.map_id == Arena.MapId.TEST
		and game.camera.is_current() and game.hud.is_visible_in_tree(), "keyboard navigation starts the Test Arena")
	if game.session.own != 1:
		finish("game launch")
		return
	var audio: ArenaAudio = game.session.view.audio
	var ambience := audio.get_child(0) as AudioStreamPlayer
	check(ambience.playing and ambience.stream.loop and ambience.bus == &"Ambience",
		"entering the arena starts a looping ambience bed")
	var status := game.hud_status as Label
	check(status.is_visible_in_tree() and status.text.ends_with(" FPS")
		and status.text.trim_suffix(" FPS").rsplit(" ", false, 1)[-1].is_valid_int(),
		"gameplay HUD shows a numeric FPS counter")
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
	check(is_equal_approx(game.session.local_speed(), 9.6), "holding Shift reaches sprint speed in the running game")
	check(is_equal_approx(game.camera.fov, 90.0), "sprint leaves the camera FOV fixed")
	_send_key(KEY_SHIFT, false)
	await frames(24)
	check(is_equal_approx(game.session.local_speed(), 4.5), "releasing Shift returns to walking speed")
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
	await _check_death_view(game, rendered)

	_send_key(KEY_ESCAPE, true)
	_send_key(KEY_ESCAPE, false)
	await frames(2)
	var resume := game.find_child("Resume", true, false) as Button
	check(not status.is_visible_in_tree(), "the FPS counter hides with the gameplay HUD")
	check(resume != null and resume.has_focus(), "Escape opens the game menu and focuses Resume")
	if rendered:
		var resized := Vector2i(1024, 768)
		root.size = resized
		await frames(4)
		await RenderingServer.frame_post_draw
		var frame := root.get_texture().get_image()
		check(root.size == resized and _has_visible_content(frame),
			"resized standalone window renders the game menu")
		check(frame.get_width() * 9 == frame.get_height() * 16,
			"4:3 window preserves a 16:9 render area, got %s" % frame.get_size())
	_send_key(KEY_ENTER, true)
	_send_key(KEY_ENTER, false)
	await frames(3)
	check(game.hud.is_visible_in_tree(), "resume returns to the running game")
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
	check(game.hud_objectives.get_parent().visible and game.hud_objectives.text.contains("0 / 10"),
		"Carmick shows its capture goal in the HUD")
	if OS.get_environment("DHGP2_DEBUG_MOBS") == "1":
		var shown: Node3D = game.session.view.actors.get(-1)
		var marker := shown.get_node_or_null("DebugMobHull") as MeshInstance3D if shown else null
		check(marker != null and marker.material_override.no_depth_test,
			"the mob debug overlay draws through walls")
	for id in arena.actors.keys():
		if id < 0:
			arena.remove_actor(id)
	var player := arena.actors[1].motor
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
	await frames(36)
	var floor_y: float = arena.actors[1].death[1]
	check(arena.mission.phase == Arena.CarmickMission.Phase.DEFEAT and game.page == ""
		and absf(game.camera.position.y - floor_y - 0.24) < 0.035
		and absf(game.camera.rotation.z - deg_to_rad(40)) < 0.05
		and not game.weapon_layer.visible and not game.hud_crosshair.visible,
		"Carmick plays the death camera with the arena visible during defeat")
	await frames(100)
	check(game.page == "", "the defeat screen stays hidden well after the camera settles")
	for i in 100:
		if game.page == "result":
			break
		await physics_frame
	check(game.page == "result" and Time.get_ticks_msec() - defeated_at >= 2950
		and game.find_child("Retry", true, false) != null,
		"Carmick opens Game Over with a Singleplayer retry after three seconds")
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
	check(host_maps.item_count == 3 and host_maps.get_selected_id() == Arena.MapId.TEST,
		"Host offers the three arenas and defaults to Test Arena after selecting a walkthrough")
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
	_send_key(key, true)
	for i in range(240):
		await physics_frame
		grounded = grounded and player.grounded
		if direction * (player.position.z - start_z) > 0.85:
			min_speed = minf(min_speed, direction * player.velocity.z)
		camera_lag = maxf(camera_lag, -direction * game.session.view.step_camera_offset)
		if direction * (player.position.z - end.x) >= 0.0:
			break
	_send_key(key, false)
	var route := "ascent" if direction > 0.0 else "descent"
	check(direction * (player.position.z - end.x) >= 0.0 and absf(player.position.y - end.y) < 0.03
		and grounded and min_speed > speed * 0.95,
		"Carmick stair %s stays grounded at pace (slowest %.2f m/s)" % [route, min_speed])
	check(camera_lag > 0.10, "the camera smooths Carmick stair %s" % route)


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


func _check_combat_art(game: Node) -> void:
	var installed := ResourceLoader.exists(CombatArt.DIRECTORY + "western_revolver.scn") and not OS.has_environment("DHGP2_PLACEHOLDERS")
	if not installed:
		check(game.view_weapon.placeholder.visible, "gameplay falls back to the placeholder weapon")
		check(game.session.view.mobs.is_empty(), "gameplay falls back to the placeholder mobs")
		return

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
	var view: Node = game.session.view
	check(view.mobs.has(-1) and view.mobs.has(-2), "running arena loads both Synty mobs")
	if not view.mobs.has(-1) or not view.mobs.has(-2):
		return
	for id in [-1, -2]:
		var skeleton := view.mobs[id].find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
		var head := skeleton.get_bone_global_pose(skeleton.find_bone("Head")).origin
		var pelvis := skeleton.get_bone_global_pose(skeleton.find_bone("Hips")).origin
		check(head.y - pelvis.y > 0.35, "retargeted skeleton %d stands upright in its idle pose" % id)

	var arena: Arena = game.session.arena
	arena.attack(-1, Arena.Attack.MELEE)
	arena.attack(-2, Arena.Attack.BOW)
	await frames(16)
	check(view.mobs[-1].player.current_animation == &"slash", "replicated melee attack plays the Synty slash")
	check(view.mobs[-2].player.current_animation == &"release", "replicated ranged attack plays the Synty bow release")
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
		"slot four equips the bundled crossbow")
	if not model:
		return
	var animation := model.get_node_or_null("AnimationPlayer") as AnimationPlayer
	check(animation != null and animation.has_animation(&"Fire"), "the Blender release animation imports")
	if not animation or not animation.has_animation(&"Fire"):
		return
	var release_seen := [false]
	animation.animation_started.connect(func(clip: StringName): release_seen[0] = clip == &"Fire", CONNECT_ONE_SHOT)
	var sphere_seen := [false]
	var observe := func(node: Node):
		if node is MeshInstance3D and node.mesh is SphereMesh:
			sphere_seen[0] = sphere_seen[0] or is_equal_approx(node.mesh.radius, Arena.CROSSBOW_RADIUS)
	game.session.view.child_entered_tree.connect(observe)
	_send_mouse(MOUSE_BUTTON_LEFT, true)
	_send_mouse(MOUSE_BUTTON_LEFT, false)
	await process_frame
	await frames(5)
	game.session.view.child_entered_tree.disconnect(observe)
	check(release_seen[0], "clicking plays the crossbow release and reset")
	check(sphere_seen[0], "the crossbow renders an apple-sized sphere")
	check(game.hud_status.text.contains("Crossbow   0 / 1"), "the HUD shows the empty crossbow")
	_send_key(KEY_R, true)
	_send_key(KEY_R, false)
	await frames(6)
	check(game.hud_status.text.contains("0 / 1   Reloading") and game.view_weapon.visual.position.y < -0.4,
		"tapping R starts a reload and lowers the first-person crossbow")
	await frames(Arena.RELOAD_TICKS[Arena.Attack.CROSSBOW])
	check(game.hud_status.text.contains("Crossbow   1 / 1") and not game.hud_status.text.contains("Reloading")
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
	check(game.hud_pickup.visible and game.hud_pickup.text.contains("Shotgun shells"),
		"looking at the spawn supplies shows the F pickup prompt")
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
		check(root.get_visible_rect().encloses(grid.get_global_rect()), "the inventory fits the rendered window")
	var source := Inventory.anchor_at(actor.inventory.stacks, 2)
	var destination := Inventory.COLUMNS + 1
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
	_send_key(KEY_R, true)
	Input.flush_buffered_events()
	await frames(35)
	_send_key(KEY_R, false)
	await frames(5)
	check(actor.ammo[Arena.Attack.REVOLVER] == 0 and actor.reload_until == 0
		and Inventory.count(actor.inventory.stacks, cartridge) == reserve + capacity,
		"holding R unloads the revolver without reloading it on release")
	_send_key(KEY_R, true)
	_send_key(KEY_R, false)
	Input.flush_buffered_events()
	await frames(Arena.RELOAD_TICKS[Arena.Attack.REVOLVER] + 6)
	check(actor.ammo[Arena.Attack.REVOLVER] == capacity and Inventory.count(actor.inventory.stacks, cartridge) == reserve,
		"tapping R loads the revolver back from inventory")


func _inventory_click(grid: Control, cell: int, button: MouseButton) -> void:
	var at: Vector2 = grid.get_global_rect().position + grid._cell_position(cell) + Vector2(12, 12)
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = at
		event.global_position = at
		event.button_index = button
		event.pressed = pressed
		root.push_input(event, true)


func _send_mouse(button_index: MouseButton, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button_index
	event.pressed = pressed
	Input.parse_input_event(event)


func _check_death_view(game: Node, rendered: bool) -> void:
	var arena: Arena = game.session.arena
	var actor := arena.actors[game.session.own]
	# Isolate the scripted hits from live AI attacks through the respawn.
	arena.projectiles.clear()
	for id in [-1, -2]:
		arena.actors[id].next_attack = arena.tick_number + Arena.RESPAWN_TICKS * 2
	actor.health = Arena.MAX_HEALTH
	actor.motor.reset(Vector3(6, 0.87, 6))
	await _check_mob_flash(game, rendered)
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


func _check_mob_flash(game: Node, rendered: bool) -> void:
	var arena: Arena = game.session.arena
	var mob := arena.actors[-2]
	mob.motor.reset(Vector3(6, 0.87, 2))
	await frames(15)
	var center := Vector2i(game.camera.unproject_position(mob.motor.position + Vector3.UP * 0.2))
	var before: Image
	if rendered:
		await RenderingServer.frame_post_draw
		before = root.get_texture().get_image()
	var mesh: MeshInstance3D = game.session.view.mob_hit_meshes[-2][0]
	arena._damage_hit({"collider": mob.motor.solid_body}, Arena.Attack.REVOLVER, game.session.own)
	for i in range(24):
		if rendered:
			await RenderingServer.frame_post_draw
		else:
			await physics_frame
		if mesh.material_overlay:
			break
	check(mesh.material_overlay != null, "a damaged mob gets a red overlay")
	if rendered and mesh.material_overlay:
		var after := root.get_texture().get_image()
		var redder_pixels := 0
		for y in range(center.y - 70, center.y + 70, 4):
			for x in range(center.x - 60, center.x + 60, 4):
				var normal := before.get_pixel(x, y)
				var hit := after.get_pixel(x, y)
				if hit.r - hit.g > normal.r - normal.g + 0.15:
					redder_pixels += 1
		check(redder_pixels > 15, "the mob flash is visible in the rendered arena (%d redder samples)" % redder_pixels)
	await frames(18)
	check(mesh.material_overlay == null, "the injured mob returns to its ordinary material")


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
