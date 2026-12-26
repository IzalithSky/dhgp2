extends "res://tests/checks.gd"

const Motor = preload("res://game/motor.gd")
const View = preload("res://game/session_view.gd")
const Arena = preload("res://game/arena.gd")
const Map = preload("res://game/test_map.gd")
const Main = preload("res://ui/main.tscn")
const Command = preload("res://game/command.gd")
const Weapon = preload("res://game/weapon.gd")
const ViewSettings = preload("res://ui/view_settings.gd")
const Bindings = preload("res://ui/bindings.gd")

var world: Arena
var motor: Motor


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	world = Arena.new()
	root.add_child(world)
	motor = Motor.new()
	world.add_child(motor)
	await frames(2)
	_movement()
	_crouch()
	motor.free()
	_command_stream()
	await _actor_collisions_and_spawn()
	_spawn_presentation()
	await _combat()
	await _menus()
	finish("movement, combat, menus and persisted bindings")


func _movement() -> void:
	check(Motor.accelerate(Vector3.ZERO, Vector3.FORWARD, 9.6, 10).is_equal_approx(Vector3.FORWARD * 1.6),
		"projection acceleration from rest")
	check(Motor.accelerate(Vector3.FORWARD * 12.0, Vector3.FORWARD, 9.6, 10) == Vector3.FORWARD * 12.0,
		"air acceleration saturates along the wish direction")

	motor.reset(Vector3(-4, 4, 1))
	for i in range(70):
		_move()
	check(motor.grounded and absf(motor.position.y - 0.85) < 0.02 and motor.velocity.is_zero_approx(),
		"land and idle without creating speed")

	for profile in range(2):
		motor.reset(Vector3(-2, 4, 8))
		motor.velocity = Vector3(12, 0, -8)
		_move(Vector2.UP, false, profile)
		if profile == 0:
			check(is_equal_approx(motor.velocity.x, 12.0), "VQ3 preserves lateral drift")
		else:
			check(motor.velocity.x < 12.0, "CPM forward air control steers toward aim")
		motor.reset(Vector3(-4, 0.85, 1))
		motor.grounded = true
		var landings := 0
		var overspeed := false
		for i in range(240):
			var was_grounded := motor.grounded
			var direction := Vector2.RIGHT
			motor.tick(direction, i * 0.075, profile == 1 or (was_grounded and not motor.jump_held),
				profile, Map.PAD)
			overspeed = overspeed or Motor.horizontal(motor.velocity).length() > Motor.SPEED_CAP + 0.01
			if not was_grounded and motor.grounded:
				landings += 1
		check(landings >= 3, "profile %d repeats hops and receives real landings" % profile)
		check(not overspeed, "profile %d caps input gain across repeated landing and takeoff" % profile)

		motor.reset(Vector3(0, 0.85, -5.5))
		motor.grounded = true
		var before := motor.save_state()
		_move(Vector2.ZERO, false, profile)
		var after := motor.save_state()
		check(Motor.horizontal(motor.velocity).length() > Motor.SPEED_CAP and motor.velocity.y > 0,
			"profile %d launch exceeds the cap" % profile)
		_move(Vector2.RIGHT, false, profile)
		check(motor.velocity.length() < 25.0, "pad occupancy does not reapply impulse")
		motor.restore(before)
		_move(Vector2.ZERO, false, profile)
		check(after == motor.save_state(), "restore and replay applies the same impulse once")
		motor.restore(after)
		_move(Vector2.DOWN, false, profile)
		check(motor.velocity.z > -23.0 and motor.velocity.z < -Motor.SPEED_CAP,
			"above-cap launch can brake without being snapped to the cap")

	motor.reset(Vector3(-4, 0.85, 1))
	motor.grounded = true
	var launches := 0
	for i in range(120):
		var was_grounded := motor.grounded
		_move(Vector2.ZERO, true)
		launches += int(was_grounded and not motor.grounded)
	check(launches == 1, "VQ3 requires release for the next jump")
	_move(Vector2.ZERO, false)
	var floor_y := motor.position.y
	var apex := floor_y
	for i in range(45):
		_move(Vector2.ZERO, i == 0 or i >= 36)
		apex = maxf(apex, motor.position.y)
	var jump_height := Motor.JUMP_SPEED * Motor.JUMP_SPEED / (2.0 * Motor.GRAVITY)
	check(absf(apex - floor_y - jump_height) < 0.01, "jump follows the ballistic arc at fixed tick rate")
	check(motor.velocity.y > 6.0, "a fresh VQ3 press held before landing jumps on touchdown")

	var climb := []
	for profile in range(2):
		motor.reset(Vector3(-2, 1.8, -19.65))
		motor.velocity = Vector3(0, 0, -9.6)
		var upward := 0.0
		for i in range(22):
			_move(Vector2.UP, false, profile)
			upward = maxf(upward, motor.velocity.y)
		climb.append(upward)
	check(climb[0] < 0.05 and climb[1] > 1.0, "CPM carries upward velocity off a steep ramp: %s" % [climb])

	motor.reset(Vector3(27, 0.85, 2))
	motor.velocity = Vector3(8, 0, 8)
	for i in range(18):
		_move(Vector2(1, 1))
	check(motor.position.x < 28.17 and absf(motor.velocity.x) < 0.1 and motor.velocity.z > 2.0,
		"wall removes inward speed and preserves tangent")

	motor.reset(Vector3(9, 0.85, -10))
	for i in range(75):
		_move(Vector2.UP)
	check(motor.position.z < -17.5, "grounded step solver climbs the stair fixture")

	motor.reset(Vector3(-21, 0.85, 10))
	var highest := 0.0
	for i in range(69):
		_move(Vector2.UP)
		highest = maxf(highest, motor.position.y)
	check(highest > 1.8, "motor climbs the walkable ramp")
	motor.reset(Vector3(-16, 0.87, -17))
	var slope_speed := 0.0
	for i in range(65):
		_move(Vector2.UP)
		if motor.grounded and motor.ground_normal.y < 0.8:
			slope_speed = maxf(slope_speed, motor.velocity.length())
	check(absf(slope_speed - Motor.RUN_SPEED) < 0.02, "ramp speed follows the surface without a free boost")
	check(not motor.grounded and motor.velocity.y > 0.0, "upward movement leaves the ramp at its crest")
	motor.reset(Vector3(-21, 6, 6))
	var max_landing_speed := 0.0
	for i in range(45):
		_move()
		max_landing_speed = maxf(max_landing_speed, Motor.horizontal(motor.velocity).length())
	check(max_landing_speed < 0.01, "slope landing does not convert fall velocity into speed")
	motor.reset(Map.PLAYER_SPAWNS[0])
	for i in range(140):
		_move(Vector2.UP if i < 75 else Vector2.ZERO)
	check(motor.grounded and motor.velocity.is_zero_approx() and motor.position.z < -18.0,
		"gravity slides the player down the steep face at the end of the pad lane")


func _move(axis := Vector2.ZERO, jump := false, profile := 0) -> void:
	motor.tick(axis, 0.0, jump, profile, Map.PAD)


func _crouch() -> void:
	var roof := Map.CROUCH_TUNNEL
	motor.reset(Vector3(roof.x, Motor.STANDING_HEIGHT * 0.5, roof.z + 2.8))
	for i in range(30):
		_move(Vector2.UP)
	check(motor.position.z > roof.z + 1.8, "standing hull cannot enter the crouch tunnel")
	var body_height := motor.position.y
	var standing_eye := motor.eye_position().y
	for i in range(50):
		motor.tick(Vector2.UP, 0.0, false, 0, Map.PAD, Motor.RUN_SPEED, false, true)
	check(motor.crouched and absf(motor.position.z - roof.z) < 1.0, "crouched hull fits under the tunnel")
	check(absf(motor.position.y - body_height) < 0.01 and motor.eye_position().y < standing_eye - 0.4,
		"crouching lowers the eyes and keeps the feet planted")
	check(Motor.horizontal(motor.velocity).length() <= Motor.RUN_SPEED * Motor.CROUCH_SPEED_SCALE + 0.01,
		"crouch limits grounded input speed")
	_move()
	check(motor.crouched, "releasing crouch under the roof cannot stand up")
	var state := motor.save_state()
	motor.reset(Vector3.ZERO)
	motor.restore(state)
	check(motor.crouched and motor.save_state() == state, "motor snapshots restore crouch")
	for i in range(90):
		_move(Vector2.UP)
	check(not motor.crouched and motor.position.z < roof.z - 1.8, "standing resumes after clearing the roof")


func _command_stream() -> void:
	world.add_actor(3, Arena.Kind.PLAYER, Vector3(6, 0.87, 14))
	var actor := world.actors[3]
	world.tick()
	for seq in range(1, 61):
		if seq != 20:
			world.submit(3, Command.make(seq, Vector2.ZERO, 0, 0, true, 0, 0))
		world.tick()
	check(actor.motor.grounded and actor.motor.jump_held, "lost input does not release a held VQ3 jump")
	var before := actor.pending.size()
	world.submit(3, Command.make(61, Vector2.ZERO, 0, 0, false, 0, 4))
	world.submit(3, Command.make(61, Vector2.ZERO, NAN, 0, false, 0, 0))
	world.submit(3, Command.make(61, Vector2.ZERO, 0, 0, false, 0, 0, false, false, 4))
	world.submit(3, Command.make(1000000, Vector2.ZERO, 0, 0, false, 0, 1))
	check(actor.pending.size() == before, "invalid fire, angles, selection and future sequence are rejected")

	for seq in range(61, 91):
		world.submit(3, Command.make(seq, Vector2.UP, 0, 0, false, 0, 1 if seq == 61 else 0))
	var effects := world.next_effect
	world.tick()
	check(actor.ack == 91 - Arena.RECOVERY_COMMANDS and world.next_effect == effects,
		"an old shot in an oversized backlog expires and the server catches up")
	check(Motor.horizontal(actor.motor.velocity).length() <= 1.61, "a backlog cannot accelerate through several ticks at once")
	for seq in range(91, 111):
		world.submit(3, Command.make(seq, Vector2.ZERO, 0, 0, false, 0, 0, seq == 105))
	world.tick()
	check(actor.ack == 105 and actor.motor.velocity.y > 0.0, "a recent wheel jump survives recovery from a backlog")
	for i in range(410):
		world.tick()
	world.submit(3, Command.make(500, Vector2.ZERO, 0, 0, false, 0, 0))
	for i in range(4):
		world.tick()
	check(actor.ack == 500, "long input gap resumes after a bounded wait")
	actor.motor.reset(Vector3(0, Map.FALL_LIMIT - 1.0, -32))
	world.tick()
	check(actor.health == 0 and actor.motor.solid_body.collision_layer == 0, "leaving the arena starts respawn")
	for i in range(Arena.RESPAWN_TICKS):
		world.tick()
	check(actor.life == 2 and actor.motor.position.distance_to(actor.spawn) < 0.03, "falling out returns to spawn")
	world.remove_actor(3)


func _actor_collisions_and_spawn() -> void:
	var spawn := Vector3(6, 0.87, 14)
	var other_spawn := Vector3(6, 0.87, 10)
	for kinds in [[Arena.Kind.PLAYER, Arena.Kind.PLAYER], [Arena.Kind.PLAYER, Arena.Kind.MELEE_AI],
			[Arena.Kind.MELEE_AI, Arena.Kind.RANGED_AI]]:
		world.add_actor(10, kinds[0], spawn)
		world.add_actor(11, kinds[1], other_spawn)
		var first := world.actors[10].motor
		var second := world.actors[11].motor
		await frames(2)
		for i in range(45):
			first.tick(Vector2.UP, 0, false, 0, Map.PAD)
			second.tick(Vector2.DOWN, 0, false, 0, Map.PAD)
		check(first.position.z - second.position.z >= Motor.BODY_WIDTH - 0.02
			and first.position.z - second.position.z < Motor.BODY_WIDTH + 0.10,
			"actor types %s block each other on contact (%s against %s)" % [kinds, first.position, second.position])
		world.remove_actor(10)
		world.remove_actor(11)

	world.add_actor(10, Arena.Kind.PLAYER, spawn)
	world.add_actor(11, Arena.Kind.PLAYER, other_spawn)
	var victim := world.actors[10]
	var life := victim.life
	victim.motor.reset(Vector3(6, 0.87, 19))
	world.actors[11].motor.reset(spawn)
	for i in range(4):
		world._damage_hit({"collider": victim.motor.solid_body}, Arena.Attack.HITSCAN)
	for i in range(Arena.RESPAWN_TICKS + 2):
		world.tick()
	check(victim.health == 0 and victim.motor.solid_body.collision_layer == 0, "occupied spawn delays respawn (%s versus %s)" % [victim.motor.position, world.actors[11].motor.position])
	world.remove_actor(11)
	world.tick()
	check(victim.health == Arena.MAX_HEALTH and victim.life == life + 1
		and victim.motor.position.distance_to(spawn) < 0.03, "free spawn starts a new life at the spawn point")
	world.remove_actor(10)
	await frames(2)


func _spawn_presentation() -> void:
	var view := View.new()
	root.add_child(view)
	view.set_process(false)
	var roster := {2: Arena.Kind.PLAYER, -1: Arena.Kind.MELEE_AI}
	var old := Vector3(5, 0.85, 5)
	var spawn := Vector3(-7, 0.85, -5)
	var death := [[old, Vector3.ZERO, Vector3.UP, 0], 0.0, 0.0, 0, 0, Arena.Attack.HITSCAN, 1]
	var before := death.duplicate()
	before[3] = Arena.MAX_HEALTH
	var respawn := [[spawn, Vector3.ZERO, Vector3.UP, 0], 0.0, 0.0, Arena.MAX_HEALTH, 0, Arena.Attack.HITSCAN, 2]
	# The player's death snapshot is missing while the mob's death is received.
	view.push(60, 1, roster, {2: before, -1: death}, {}, {})
	view.push(63, 1, roster, {2: respawn, -1: respawn}, {}, {})
	view.clock = 61.5
	view._process(0.0)
	check(view.actors[2].visible and view.actors[2].position.is_equal_approx(old) and not view.actors[-1].visible,
		"actor visibility and location stay in the old lifetime between snapshots")
	view.clock = 63.0
	view._process(0.0)
	for id in roster:
		check(view.actors[id].visible and view.actors[id].position.is_equal_approx(spawn),
			"respawned actor appears directly at the new lifetime position")
	view.free()


func _combat() -> void:
	world.add_actor(1, Arena.Kind.PLAYER, Vector3(14, 0.87, 6))
	world.add_actor(2, Arena.Kind.PLAYER, Vector3(14, 0.87, 1))
	var shooter := world.actors[1]
	var target := world.actors[2]
	await frames(2)
	var press := Command.make(1, Vector2.ZERO, 0, 0, false, 0, Arena.Attack.HITSCAN)
	world.submit(1, press)
	world.submit(1, press)
	world.tick()
	world.submit(1, press)
	for i in range(5):
		world.tick()
	check(target.health == 72 and world.next_effect == 2, "repeated hitscan command deals one full player hit")
	world.submit(1, Command.make(2, Vector2.ZERO, 0, 0, false, 0, Arena.Attack.PROJECTILE))
	world.tick()
	var shot: Array = world.projectiles.get(world.next_effect - 1, [])
	var eye := shooter.motor.position + Motor.EYE
	check(not shot.is_empty() and shot[4].is_equal_approx(Weapon.muzzle_at(eye, 0.0, 0.0))
		and shot[4].y < eye.y, "server projectile starts at the weapon muzzle below the eye")
	for i in range(23):
		world.tick()
	check(target.health == 36 and world.projectiles.is_empty(), "one projectile sweeps to target and deals full damage")

	# The crosshair just grazes the left-hand target, closer than the offset barrel.
	target.motor.reset(Vector3(13.67, 0.87, 5.28))
	target.health = Arena.MAX_HEALTH
	for weapon in [Arena.Attack.HITSCAN, Arena.Attack.PROJECTILE, Arena.Attack.MELEE]:
		var previous_health := target.health
		var effect := world.next_effect
		world.attack(1, weapon)
		world.tick()
		check(target.health == previous_health - Arena.DAMAGE[weapon], "point-blank weapon %d hits the aimed target" % weapon)
		check(world.traces.has(effect) and world.traces[effect][0].z > world.traces[effect][1].z,
			"weapon %d leaves a forward effect even on a same-tick impact" % weapon)

	# The eye clears the low combat barrier but the barrel does not.
	shooter.motor.reset(Vector3(19, 0.87, -15.95))
	target.motor.reset(Vector3(19, 0.87, -18.0))
	var protected_health := target.health
	for weapon in [Arena.Attack.HITSCAN, Arena.Attack.PROJECTILE, Arena.Attack.MELEE]:
		world.attack(1, weapon)
		world.tick()
	check(target.health == protected_health and world.projectiles.is_empty(), "cover between grip and muzzle blocks attacks")
	shooter.motor.reset(Vector3(14, 0.87, 6))
	world.remove_actor(2)
	world.add_actor(-1, Arena.Kind.MELEE_AI, Vector3(14, 0.87, 4.6))
	world.add_actor(-2, Arena.Kind.RANGED_AI, Vector3(14, 0.87, 10))
	var melee := world.actors[-1]
	var ranged := world.actors[-2]
	await frames(2)
	world.attack(1, Arena.Attack.MELEE)
	check(melee.health == 78, "player melee deals full damage to AI")
	melee.next_attack = 0
	ranged.next_attack = world.tick_number + 200
	world.tick()
	check(shooter.health == 78, "melee AI attacks in reach for full damage")
	melee.motor.reset(Vector3(14, 0.87, 1))
	melee.next_attack = world.tick_number + 200
	for i in range(25):
		world.tick()
	check(melee.motor.position.z > 1.5, "melee AI approaches a player outside its reach")
	ranged.next_attack = 0
	for i in range(25):
		world.tick()
	check(shooter.health == 42, "ranged AI projectile damages a player at distance")
	melee.motor.reset(Vector3(14, 0.87, 8.7))
	await frames(2)
	ranged.yaw = 0.0
	world.attack(-2, Arena.Attack.MELEE)
	check(melee.health == 56, "AI hit on another AI deals full damage")
	world.queue_free()


func _menus() -> void:
	var legacy := ConfigFile.new()
	legacy.set_value("bindings", "jump", KEY_SPACE)
	legacy.save(Bindings.PATH)
	var ui := Main.instantiate()
	root.add_child(ui)
	check(ui.find_child("Exit", true, false) != null, "main menu has Exit Game")
	check(ui.bindings.values.jump == [KEY_SPACE, -MOUSE_BUTTON_WHEEL_DOWN], "older bindings gain the default alternate")
	_press(ui, "KeyBindings")
	_press(ui, "forward2")
	var key := InputEventKey.new()
	key.pressed = true
	key.physical_keycode = KEY_UP
	ui._input(key)
	check(ui.bindings.values.forward == [KEY_W, KEY_UP], "binding capture updates local input")
	_press(ui, "projectile2")
	var scroll := InputEventMouseButton.new()
	scroll.pressed = true
	scroll.button_index = MOUSE_BUTTON_WHEEL_UP
	ui._input(scroll)
	check(ui.bindings.values.projectile == [KEY_2, -MOUSE_BUTTON_WHEEL_UP],
		"scroll is bindable in an alternate slot")
	var reloaded := Bindings.new()
	reloaded.load_saved()
	check(reloaded.values.forward == [KEY_W, KEY_UP] and InputMap.action_has_event("forward", key)
		and InputMap.action_has_event("projectile", scroll),
		"binding persists and reloads into InputMap")
	var escape_event := InputEventKey.new()
	escape_event.physical_keycode = KEY_ESCAPE
	escape_event.pressed = true
	_press(ui, "forward2")
	ui._input(escape_event)
	check(ui.page == "bindings" and ui.bindings.values.forward == [KEY_W, KEY_UP], "Escape cancels binding capture")
	ui._input(escape_event)
	check(ui.page == "main", "Escape backs out of bindings")
	_press(ui, "Settings")
	ui.default_fov_input.value = 100.0
	ui.zoom_fov_input.value = 32.5
	_press(ui, "Apply")
	var view := ViewSettings.new()
	view.load_saved()
	check(view.normal_fov == 100.0 and view.zoom_fov == 32.5, "both FOV settings persist")
	ui._input(escape_event)
	check(ui.page == "main", "Escape backs out of settings")
	_press(ui, "Singleplayer")
	await frames(5)
	check(ui.page == "" and ui.session.own == 1, "Singleplayer enters the authoritative map")
	var fire := InputEventMouseButton.new()
	fire.button_index = MOUSE_BUTTON_LEFT
	fire.pressed = true
	ui._unhandled_input(fire)
	await frames(24)
	check(ui.session.arena.next_effect == 2, "held hitscan produces one shot")
	ui.weapon = Arena.Attack.PROJECTILE
	ui._unhandled_input(fire)
	await frames(24)
	check(ui.session.arena.next_effect == 3, "held projectile input produces one shot")
	var menu_event := InputEventKey.new()
	menu_event.physical_keycode = KEY_ESCAPE
	menu_event.pressed = true
	ui._input(menu_event)
	check(ui.page == "pause", "menu input opens game menu")
	_press(ui, "KeyBindings")
	_press(ui, "Back")
	check(ui.page == "pause", "in-game bindings return to the game menu")
	_press(ui, "Resume")
	check(ui.page == "", "Resume returns to the arena")
	ui._input(menu_event)
	_press(ui, "Leave")
	check(ui.page == "main" and ui.session.own == 0, "Leave returns to main and clears session")
	_press(ui, "Join")
	ui.address.text = " 192.0.2.12 "
	_press(ui, "Back")
	ui.queue_free()
	await frames(2)
	var reopened := Main.instantiate()
	root.add_child(reopened)
	_press(reopened, "Join")
	check(reopened.address.text == "192.0.2.12", "Join prefills the address saved by the previous game instance")
	reopened.queue_free()
	await frames(2)


func _press(ui: Node, id: String) -> void:
	var button: Button = ui.find_child(id, true, false)
	check(button != null, "menu contains " + id)
	if button:
		button.pressed.emit()
