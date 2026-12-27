extends "res://tests/checks.gd"

const BASE_SIZE := Vector2i(1280, 720)
const Arena = preload("res://game/arena.gd")
const CombatArt = preload("res://game/combat_art.gd")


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
			and root.get_visible_rect().encloses(panel.get_global_rect()),
			"the rendered binding menu fits its crouch and sprint rows and navigation (%s within %s)" % [
				panel.get_global_rect(), root.get_visible_rect()])
		game.find_child("Back", true, false).pressed.emit()

	_send_key(KEY_ENTER, true)
	_send_key(KEY_ENTER, false)
	await frames(5)
	var maps := game.find_child("Map", true, false) as OptionButton
	check(game.page == "singleplayer" and maps != null and maps.selected == maps.get_item_index(Arena.MapId.TEST)
		and maps.get_item_index(Arena.MapId.CARMICK) >= 0, "Singleplayer offers both maps and defaults to Test Arena")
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
	var status := game.hud_status as Label
	check(status.is_visible_in_tree() and status.text.ends_with(" FPS")
		and status.text.trim_suffix(" FPS").rsplit(" ", false, 1)[-1].is_valid_int(),
		"gameplay HUD shows a numeric FPS counter")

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
	_send_key(KEY_W, true)
	await frames(25)
	_send_key(KEY_W, false)
	check(game.session.camera_position().z < start.z - 0.7, "default forward key moves the player in the arena")
	_send_key(KEY_S, true)
	_send_key(KEY_SHIFT, true)
	await frames(24)
	check(is_equal_approx(game.session.local_speed(), 9.6), "holding Shift reaches sprint speed in the running game")
	_send_key(KEY_SHIFT, false)
	await frames(24)
	check(is_equal_approx(game.session.local_speed(), 4.5), "releasing Shift returns to walking speed")
	_send_key(KEY_S, false)
	var jump_start: float = game.session.camera_position().y
	_send_mouse(MOUSE_BUTTON_WHEEL_DOWN, true)
	_send_mouse(MOUSE_BUTTON_WHEEL_DOWN, false)
	await frames(8)
	check(game.session.camera_position().y > jump_start + 0.3, "a single wheel-down pulse jumps")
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
	if rendered:
		await RenderingServer.frame_post_draw
		check(_has_visible_content(root.get_texture().get_image()), "arena renders visible content")
		await _check_weapon_overlay(game)
	await _check_combat_art(game)
	await _check_death_view(game)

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
	var arena: Arena = game.session.arena
	check(arena != null and arena.has_node("Carmick/FortGeometry"), "Carmick loads the Blender-exported map")
	if not arena or not arena.actors.has(1):
		game.session.stop()
		return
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
	await _check_carmick_perimeter(player)
	game.session.stop()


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
	for slot in [KEY_1, KEY_2]:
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
	var direction := signf(end.x - player.position.z)
	var grounded := true
	var min_speed := speed
	var camera_lag := 0.0
	_send_key(key, true)
	for i in range(240):
		await physics_frame
		grounded = grounded and player.grounded
		if i > 10:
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
		var at := Vector2(player.position.x, player.position.z)
		check(at.distance_to(edge[3]) < 0.08 and player.grounded,
			"Carmick's %s glass wall keeps the player on the map" % edge[0])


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
	await frames(2)
	check(game.view_weapon.is_processing(), "the active first-person weapon animates on attack")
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


func _send_mouse(button_index: MouseButton, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button_index
	event.pressed = pressed
	Input.parse_input_event(event)


func _check_death_view(game: Node) -> void:
	var arena: Arena = game.session.arena
	var actor := arena.actors[game.session.own]
	actor.motor.reset(Vector3(6, 0.87, 6))
	arena.actors[-2].motor.reset(Vector3(12, 0.87, 6))
	await frames(4)
	var eye_before: float = game.camera.position.y
	for i in range(4):
		arena._damage_hit({"collider": actor.motor.solid_body}, Arena.Attack.REVOLVER, -2)
	await frames(33)
	check(game.camera.position.y < eye_before - 1.0 and absf(game.camera.position.y - 0.24) < 0.035,
		"the dead camera settles just above the floor")
	check(absf(game.camera.rotation.z - deg_to_rad(40)) < 0.05 and absf(game.camera.rotation.y + PI * 0.5) < 0.07,
		"the dead camera rolls and turns toward the attacker")
	check(not game.view_weapon.visible and not game.hud_crosshair.visible, "death hides the weapon and reticle")
	await frames(Arena.RESPAWN_TICKS)
	check(actor.health > 0 and is_zero_approx(game.camera.rotation.z) and game.hud_crosshair.visible,
		"respawn restores the normal view and reticle")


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
