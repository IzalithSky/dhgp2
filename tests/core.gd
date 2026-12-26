extends "res://tests/checks.gd"

const Motor = preload("res://game/motor.gd")
const Arena = preload("res://game/arena.gd")
const Map = preload("res://game/test_map.gd")
const Main = preload("res://ui/main.tscn")
const Command = preload("res://game/command.gd")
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
	motor.reset(Vector3(-21, 6, 6))
	var max_landing_speed := 0.0
	for i in range(45):
		_move()
		max_landing_speed = maxf(max_landing_speed, Motor.horizontal(motor.velocity).length())
	check(max_landing_speed < 0.01, "slope landing does not convert fall velocity into speed")
	motor.free()


func _move(axis := Vector2.ZERO, jump := false, profile := 0) -> void:
	motor.tick(axis, 0.0, jump, profile, Map.PAD)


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
	for i in range(24):
		world.tick()
	check(target.health == 36 and world.projectiles.is_empty(), "one projectile sweeps to target and deals full damage")

	var lost := Command.make(500, Vector2.ZERO, 0, 0, false, 0, Arena.Attack.NONE)
	world.submit(1, lost)
	for i in range(4):
		world.tick()
	check(shooter.ack == 500, "long input gap resumes after a bounded wait")
	world.remove_actor(2)
	world.add_actor(-1, Arena.Kind.MELEE_AI, Vector3(14, 0.87, 4.6))
	world.add_actor(-2, Arena.Kind.RANGED_AI, Vector3(14, 0.87, 10))
	var melee := world.actors[-1]
	var ranged := world.actors[-2]
	await frames(2)
	world.attack(1, Arena.Attack.MELEE)
	check(melee.health == 78, "player melee deals full damage to AI")
	melee.next_attack = 0
	ranged.next_attack = 200
	world.tick()
	check(shooter.health == 78, "melee AI attacks in reach for full damage")
	melee.motor.reset(Vector3(14, 0.87, 1))
	melee.next_attack = 200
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
	var ui := Main.instantiate()
	root.add_child(ui)
	_press(ui, "KeyBindings")
	_press(ui, "forward")
	var key := InputEventKey.new()
	key.pressed = true
	key.physical_keycode = KEY_UP
	ui._input(key)
	check(ui.bindings.values.forward == KEY_UP, "binding capture updates local input")
	var reloaded := Bindings.new()
	reloaded.load_saved()
	check(reloaded.values.forward == KEY_UP and InputMap.action_has_event("forward", key),
		"binding persists and reloads into InputMap")
	_press(ui, "Back")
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
	ui._unhandled_input(menu_event)
	check(ui.page == "pause", "menu input opens game menu")
	_press(ui, "KeyBindings")
	_press(ui, "Back")
	check(ui.page == "pause", "in-game bindings return to the game menu")
	_press(ui, "Resume")
	check(ui.page == "", "Resume returns to the arena")
	ui._unhandled_input(menu_event)
	_press(ui, "Leave")
	check(ui.page == "main" and ui.session.own == 0, "Leave returns to main and clears session")
	ui.queue_free()
	await frames(2)


func _press(ui: Node, id: String) -> void:
	var button: Button = ui.find_child(id, true, false)
	check(button != null, "menu contains " + id)
	if button:
		button.pressed.emit()
