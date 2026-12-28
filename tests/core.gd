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
	_camera_effects()
	await _combat()
	await _carmick_mission()
	await _carmick_navigation()
	await _menus()
	finish("movement, combat, menus and persisted bindings")


func _carmick_mission() -> void:
	var arena := Arena.new()
	arena.map_id = Arena.MapId.CARMICK
	root.add_child(arena)
	await frames(2)
	var mission := arena.mission
	var rules = Arena.CarmickMission
	arena.tick()
	check(mission.phase == rules.Phase.WAITING and arena.actors.is_empty(),
		"Carmick waits for players before starting objectives and the first wave")
	arena.add_actor(1, Arena.Kind.PLAYER, Arena.CARMICK_SPAWNS[0])
	arena.tick()
	check(mission.capture_points.get_child_count() == 16 and mission.enemy_spawns.get_child_count() == 3
		and mission.active.size() == rules.ACTIVE_POINTS, "Carmick starts three of the sixteen original capture points")
	var first_wave_size := arena.actors.size()
	check(arena.actors.has(-1) and arena.actors.has(-9) and arena.actors.has(-17)
		and first_wave_size <= 1 + 3 * rules.ENEMIES_PER_SPAWN, "the wave uses all three spawners with a fixed enemy cap")
	if not arena.actors.has(-1) or mission.active.is_empty():
		arena.free()
		return
	var enemy := arena.actors[-1]
	arena._eliminate(enemy)
	arena.tick_number = mission.next_wave - 2
	arena.tick()
	check(enemy.health == 0, "Carmick enemies wait for the next wave")
	arena.tick()
	check(enemy.health > 0 and arena.actors.size() <= 1 + 3 * rules.ENEMIES_PER_SPAWN,
		"the wave replenishes enemies without accumulating unlimited actors")
	for id in arena.actors.keys():
		if id < 0:
			arena.remove_actor(id)
	var player := arena.actors[1].motor
	var index: int = mission.active.keys()[0]
	player.reset(mission.capture_points.get_child(index).position + Vector3.UP * 0.87)
	arena.tick()
	player.reset(mission.extraction.position + Vector3.UP * 0.87)
	arena.tick()
	check(mission.active[index] == 1 and mission.extraction_ticks == 0,
		"capture progress is retained outside the zone and extraction starts locked")
	for i in rules.CAPTURE_LIMIT:
		if mission.active.is_empty():
			break
		index = mission.active.keys()[0]
		player.reset(mission.capture_points.get_child(index).position + Vector3.UP * 0.87)
		for tick in rules.CAPTURE_TICKS - mission.active[index]:
			arena.tick()
	check(mission.captured == rules.CAPTURE_LIMIT and mission.phase == rules.Phase.EXTRACTION and mission.active.is_empty(),
		"ten completed captures unlock extraction and turn off the capture points")
	var next_wave := mission.next_wave
	arena.tick_number = next_wave
	arena.tick()
	check(arena.actors.size() == 1 and mission.next_wave == next_wave, "unlocking extraction stops new waves")
	player.reset(mission.extraction.position + Vector3.UP * 0.87)
	arena.tick()
	player.reset(Arena.CARMICK_SPAWNS[0])
	arena.tick()
	check(mission.extraction_ticks == 0, "leaving extraction resets the continuous hold")
	player.reset(mission.extraction.position + Vector3.UP * 0.87)
	for tick in rules.EXTRACTION_TICKS:
		arena.tick()
	check(mission.phase == rules.Phase.VICTORY, "holding extraction for five seconds wins the mission")
	arena.free()

	arena = Arena.new()
	arena.map_id = Arena.MapId.CARMICK
	root.add_child(arena)
	await frames(2)
	arena.add_actor(1, Arena.Kind.PLAYER, Arena.CARMICK_SPAWNS[0])
	arena.add_actor(2, Arena.Kind.PLAYER, Arena.CARMICK_SPAWNS[1])
	arena.tick()
	arena._eliminate(arena.actors[1])
	arena.tick_number += Arena.RESPAWN_TICKS
	arena.tick()
	check(arena.actors[1].health == 0 and arena.mission.phase == rules.Phase.CAPTURE,
		"a dead teammate stays eliminated while another player is alive")
	arena._eliminate(arena.actors[2])
	arena.tick()
	check(arena.mission.phase == rules.Phase.DEFEAT, "losing the full team ends the mission")
	arena.free()


func _carmick_navigation() -> void:
	var arena := Arena.new()
	arena.map_id = Arena.MapId.CARMICK
	root.add_child(arena)
	var region := arena.carmick_region
	var map := region.get_navigation_map()
	for i in 90:
		await physics_frame
		if NavigationServer3D.map_get_closest_point_owner(map, Arena.CARMICK_SPAWNS[0]) == region.get_rid():
			break
	for site: Marker3D in arena.mission.enemy_spawns.get_children():
		check(not Arena.CarmickBot._route(map, site.position, arena.patrol_points[1], true).is_empty(),
			"Carmick's %s connects to the courtyard on the baked mesh" % site.name)

	var curb_start := Vector3(-33.06, 2.37, 3.53)
	var curb_top := Vector3(-33.06, 2.81, 6.13)
	for route in [
		[Vector3(-21, 2.37, 12), Vector3(-26, 2.78, 12), "around the courtyard wall", 1850],
		[Vector3(8.5, 2.37, -5), Vector3(8.5, 9.23, 8.3), "up the stairs", 470],
		[Vector3(-26, 19.4, 3.0258), Vector3(-15.5, 19.4, 3.0258), "across the rooftop bridge", 350],
		[Vector3(-22.5, 2.37, 6.5), Vector3(-25.9, 2.79, 6.5), "over the courtyard curb", 150],
		[curb_start, curb_top, "over the west spawn curb", 150],
	]:
		arena.add_actor(-1, Arena.Kind.MELEE_AI, route[0])
		var mob := arena.actors[-1]
		var destination: Vector3 = route[1]
		arena.patrol_points[0] = destination - Vector3.UP * Motor.STANDING_HEIGHT * 0.5
		var reached := false
		for i in route[3]:
			arena.tick()
			var height_error := absf(mob.motor.position.y - destination.y)
			if mob.motor.grounded and height_error < Motor.STEP_HEIGHT and mob.motor.position.distance_to(destination) < 0.65:
				reached = true
				break
		check(reached, "a Carmick mob follows the navigation route %s using the motor" % route[2])
		arena.remove_actor(-1)

	arena.add_actor(1, Arena.Kind.PLAYER, curb_start)
	var player_motor := arena.actors[1].motor
	for sequence in range(1, 91):
		player_motor.apply_command(Command.make(sequence, Vector2.DOWN, 0.0, 0.0, false, 0), arena.pad)
	check(player_motor.grounded and player_motor.position.z > curb_start.z + 0.25
		and absf(player_motor.position.y - curb_start.y) < 0.03, "the west curb still stops a walking player")
	arena.remove_actor(1)

	var corridor_north := Vector3(-39.25, 2.82, -2.8)
	var corridor_south := Vector3(-39.25, 2.82, 4.3)
	arena.patrol_points[0] = corridor_south - Vector3.UP * Motor.STANDING_HEIGHT * 0.5
	arena.patrol_points[1] = corridor_north - Vector3.UP * Motor.STANDING_HEIGHT * 0.5
	arena.add_actor(-1, Arena.Kind.MELEE_AI, corridor_north)
	arena.add_actor(-2, Arena.Kind.RANGED_AI, corridor_south)
	var passed := false
	for i in 150:
		arena.tick()
		if arena.actors[-1].motor.position.z > corridor_south.z - 1.0 \
				and arena.actors[-2].motor.position.z < corridor_north.z + 1.0:
			passed = true
			break
	check(passed, "opposing Carmick mobs pass each other and complete their routes through a narrow corridor")
	arena.remove_actor(-1)
	arena.remove_actor(-2)

	var start := Vector3(-67, 2.37, 20)
	arena.patrol_points[0] = Vector3(-67, 1.5, -10)
	arena.add_actor(-1, Arena.Kind.MELEE_AI, start)
	arena.add_actor(1, Arena.Kind.PLAYER, Vector3(-67, 2.37, 28))
	var enemy := arena.actors[-1]
	var player := arena.actors[1]
	var moves = Arena.CarmickBot.Move
	arena.mission.phase = Arena.CarmickMission.Phase.EXTRACTION
	arena.tick()
	check(enemy.nav.target_id == 0 and enemy.nav.move == moves.PATROL,
		"a distant player behind a Carmick mob stays outside its view cone")
	var patrol_speed := 0.0
	for i in 30:
		arena.tick()
		patrol_speed = maxf(patrol_speed, Motor.horizontal(enemy.motor.velocity).length())
	check(absf(patrol_speed - Motor.WALK_SPEED) < 0.02,
		"Carmick patrol reaches player walk speed")
	enemy.motor.reset(start)
	player.motor.reset(Vector3(-67, 2.37, -5))
	arena.tick()
	check(enemy.nav.target_id == 1 and enemy.nav.move == moves.CHASE and not enemy.nav.path.is_empty(),
		"a Carmick mob sees a player in front and computes a chase route")
	var chase_speed := 0.0
	for i in 30:
		arena.tick()
		chase_speed = maxf(chase_speed, Motor.horizontal(enemy.motor.velocity).length())
	check(absf(chase_speed - Motor.SPRINT_SPEED) < 0.02,
		"Carmick chase reaches player sprint speed")
	enemy.motor.reset(start)
	player.motor.reset(Vector3(-67, 2.37, 15))
	arena.tick()
	check(enemy.nav.move == moves.APPROACH and not enemy.nav.path.is_empty()
		and absf(enemy.nav.path[-1].x - start.x) > 0.5, "a nearby Carmick mob plans a dodging approach")
	var last_seen := enemy.nav.last_seen
	player.motor.reset(Vector3(-67, 2.37, 54))
	arena.tick()
	check(enemy.nav.move == moves.CHASE and enemy.nav.last_seen == last_seen,
		"a Carmick mob pursues the last seen position after losing the player")

	enemy.motor.reset(start)
	player.motor.reset(Vector3(-67, 2.37, 18.7))
	for i in Arena.CarmickBot.WINDUP_TICKS + 1:
		arena.tick()
	check(player.health == Arena.MAX_HEALTH - Arena.DAMAGE[Arena.Attack.MELEE],
		"a Carmick melee mob attacks after the windup")
	arena.tick()
	check(enemy.nav.move == moves.DODGE and not enemy.nav.path.is_empty(),
		"a Carmick mob picks a dodge route while its attack cools down")
	enemy.health = Arena.CarmickBot.FLEE_HEALTH
	var distance := enemy.motor.position.distance_to(player.motor.position)
	for i in 60:
		arena.tick()
	check(enemy.nav.move == moves.FLEE and enemy.motor.position.distance_to(player.motor.position) > distance + 2.0,
		"a wounded Carmick mob retreats along the navmesh")
	arena.free()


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

	check(is_equal_approx(Motor.SPEED_CAP / Motor.QUAKE_UNIT, 368.0), "movement cap matches HL2 sprint plus 15 percent")
	motor.reset(Vector3(-4, 0.85, 1))
	for i in range(30):
		_move(Vector2.UP)
	check(is_equal_approx(Motor.horizontal(motor.velocity).length() / Motor.QUAKE_UNIT, 150.0),
		"default walking reaches HL2 walk speed")

	motor.reset(Vector3(4, 0.85, 10))
	for seq in range(1, 31):
		var sprint_command := Command.make(seq, Vector2.UP, 0.0, 0.0, false, 0, false, false, 2, true)
		check(Command.valid(sprint_command), "sprint and weapon selection form a valid command")
		motor.apply_command(sprint_command, Map.PAD)
	check(absf(Motor.horizontal(motor.velocity).length() / Motor.QUAKE_UNIT - 320.0) < 0.01,
		"holding sprint reaches HL2's sprint value at the arena scale")
	for seq in range(31, 61):
		motor.apply_command(Command.make(seq, Vector2.UP, 0.0, 0.0, false, 0, false, true, 2, true), Map.PAD)
	check(motor.crouched and absf(Motor.horizontal(motor.velocity).length() - Motor.CROUCH_SPEED) < 0.01,
		"crouch speed takes priority when sprint is held")

	motor.reset(Vector3(-2, 4, 8))
	motor.velocity = Vector3(8, 0, -6)
	_move(Vector2.UP)
	check(motor.velocity.x < 8.0, "CPM forward air control steers toward aim")

	# Forward input still wants to accelerate because its projection is below run speed.
	motor.reset(Vector3(-2, 4, 8))
	motor.velocity = Vector3(sqrt(Motor.SPEED_CAP ** 2 - 9.0), 0.0, -3.0)
	_move(Vector2.UP)
	check(absf(Motor.horizontal(motor.velocity).length() - Motor.SPEED_CAP) < 0.001 and motor.velocity.z < -3.0,
		"air input steers at the 368 u/s limit")

	motor.reset(Vector3(-4, 0.85, 1))
	motor.grounded = true
	motor.velocity = Vector3.FORWARD * 9.0
	_move()
	check(absf(motor.velocity.length() - 7.8) < 0.001, "CPM ground friction drops 9 m/s to 7.8 m/s in one tick")

	motor.reset(Vector3(-4, 0.85, 1))
	motor.grounded = true
	var landings := 0
	var overspeed := false
	for i in range(240):
		var was_grounded := motor.grounded
		motor.tick(Vector2.RIGHT, i * 0.075, true, Map.PAD)
		overspeed = overspeed or Motor.horizontal(motor.velocity).length() > Motor.SPEED_CAP + 0.01
		if not was_grounded and motor.grounded:
			landings += 1
	check(landings >= 3, "holding jump repeats hops when landing")
	check(not overspeed, "CPM caps input gain across repeated landing and takeoff")

	motor.reset(Vector3(0, 0.85, -5.5))
	motor.grounded = true
	var before := motor.save_state()
	_move()
	var after := motor.save_state()
	check(Motor.horizontal(motor.velocity).length() > Motor.SPEED_CAP and motor.velocity.y > 0,
		"launch pad exceeds the input speed cap")
	_move(Vector2.RIGHT)
	check(motor.velocity.length() < 25.0, "pad occupancy does not reapply impulse")
	motor.restore(before)
	_move()
	check(after == motor.save_state(), "restore and replay applies the same impulse once")
	motor.restore(after)
	_move(Vector2.DOWN)
	check(motor.velocity.z > -23.0 and motor.velocity.z < -Motor.SPEED_CAP,
		"above-cap launch can brake without being snapped to the cap")

	motor.reset(Vector3(-4, 0.85, 1))
	motor.grounded = true
	var floor_y := motor.position.y
	var apex := floor_y
	for i in range(44):
		_move(Vector2.ZERO, i == 0)
		apex = maxf(apex, motor.position.y)
	var jump_height := Motor.JUMP_SPEED * Motor.JUMP_SPEED / (2.0 * Motor.GRAVITY)
	check(absf(apex - floor_y - jump_height) < 0.01, "jump follows the ballistic arc at fixed tick rate")

	motor.reset(Vector3(-2, 1.8, -19.65))
	motor.velocity = Vector3(0, 0, -9.6)
	var upward := 0.0
	for i in range(22):
		_move(Vector2.UP)
		upward = maxf(upward, motor.velocity.y)
	check(upward > 1.0, "CPM carries upward velocity off a steep ramp")

	motor.reset(Vector3(27, 0.85, 2))
	motor.velocity = Vector3(8, 0, 8)
	for i in range(18):
		_move(Vector2(1, 1))
	check(motor.position.x < 28.17 and absf(motor.velocity.x) < 0.1 and motor.velocity.z > 2.0,
		"wall removes inward speed and preserves tangent")

	motor.reset(Vector3(9, 0.85, -10))
	for i in range(120):
		_move(Vector2.UP)
	check(motor.position.z < -17.5, "grounded step solver climbs the stair fixture, reaches %s" % motor.position)

	motor.reset(Vector3(-21, 0.85, 10))
	var highest := 0.0
	for i in range(110):
		_move(Vector2.UP)
		highest = maxf(highest, motor.position.y)
	check(highest > 1.8, "motor climbs the walkable ramp")
	motor.reset(Vector3(-16, 0.87, -17))
	var slope_speed := 0.0
	var left_crest := false
	for i in range(170):
		var on_slope := motor.grounded and motor.ground_normal.y < 0.8
		_move(Vector2.UP)
		if motor.grounded and motor.ground_normal.y < 0.8:
			slope_speed = maxf(slope_speed, motor.velocity.length())
		if on_slope and not motor.grounded and motor.velocity.y > 0.0:
			left_crest = true
	check(absf(slope_speed - Motor.WALK_SPEED) < 0.02, "ramp speed follows the surface without a free boost")
	check(left_crest, "upward movement leaves the ramp at its crest")
	motor.reset(Vector3(-21, 6, 6))
	var max_landing_speed := 0.0
	for i in range(45):
		_move()
		max_landing_speed = maxf(max_landing_speed, Motor.horizontal(motor.velocity).length())
	check(max_landing_speed < 0.01, "slope landing does not convert fall velocity into speed")
	motor.reset(Vector3(-2, 4, -22))
	for i in range(140):
		_move()
	check(motor.grounded and motor.velocity.is_zero_approx() and motor.position.z > -20.0,
		"gravity slides the player down a steep ramp")


func _move(axis := Vector2.ZERO, jump := false) -> void:
	motor.tick(axis, 0.0, jump, Map.PAD)


func _crouch() -> void:
	var roof := Map.CROUCH_TUNNEL
	motor.reset(Vector3(roof.x, Motor.STANDING_HEIGHT * 0.5, roof.z + 2.8))
	for i in range(30):
		_move(Vector2.UP)
	check(motor.position.z > roof.z + 1.8, "standing hull cannot enter the crouch tunnel")
	var body_height := motor.position.y
	var standing_eye := motor.eye_position().y
	for i in range(80):
		motor.tick(Vector2.UP, 0.0, false, Map.PAD, Motor.WALK_SPEED, false, true)
	check(motor.crouched and absf(motor.position.z - roof.z) < 1.0, "crouched hull fits under the tunnel")
	check(absf(motor.position.y - body_height) < 0.01 and motor.eye_position().y < standing_eye - 0.4,
		"crouching lowers the eyes and keeps the feet planted")
	check(absf(Motor.horizontal(motor.velocity).length() / Motor.QUAKE_UNIT - 190.0 / 3.0) < 0.01,
		"grounded crouch reaches HL2 crouch speed")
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
	world.tick()
	check(actor.motor.grounded, "a missing command does not trigger a jump")
	world.submit(3, Command.make(60, Vector2.ZERO, 0, 0, true, 0))
	for i in range(3):
		world.tick()
	check(actor.motor.velocity.y > 0.0, "a held jump takes off when commands resume")
	actor.motor.reset(actor.spawn)
	world.tick()

	var before := actor.pending.size()
	world.submit(3, Command.make(61, Vector2.ZERO, 0, 0, false, 4))
	world.submit(3, Command.make(61, Vector2.ZERO, NAN, 0, false, 0))
	world.submit(3, Command.make(61, Vector2.ZERO, 0, 0, false, 0, false, false, 4))
	world.submit(3, Command.make(1000000, Vector2.ZERO, 0, 0, false, 1))
	check(actor.pending.size() == before, "invalid fire, angles, selection and future sequence are rejected")

	for seq in range(61, 91):
		world.submit(3, Command.make(seq, Vector2.UP, 0, 0, false, 1 if seq == 61 else 0))
	var effects := world.next_effect
	world.tick()
	check(actor.ack == 91 - Arena.RECOVERY_COMMANDS and world.next_effect == effects,
		"an old shot in an oversized backlog expires and the server catches up")
	check(Motor.horizontal(actor.motor.velocity).length() <= Motor.WALK_SPEED * Motor.GROUND_ACCEL * Motor.DT + 0.01, "a backlog cannot accelerate through several ticks at once")
	for seq in range(91, 111):
		world.submit(3, Command.make(seq, Vector2.ZERO, 0, 0, false, 0, seq == 105))
	world.tick()
	check(actor.ack == 105 and actor.motor.velocity.y > 0.0, "a recent wheel jump survives recovery from a backlog")
	for i in range(410):
		world.tick()
	world.submit(3, Command.make(500, Vector2.ZERO, 0, 0, false, 0))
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
			first.tick(Vector2.UP, 0, false, Map.PAD)
			second.tick(Vector2.DOWN, 0, false, Map.PAD)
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
		world._damage_hit({"collider": victim.motor.solid_body}, Arena.Attack.REVOLVER)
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
	var death := [[old, Vector3.ZERO, Vector3.UP, 0], 0.0, 0.0, 0, Arena.Attack.REVOLVER, 1, -1,
		[28, 0.0, 0.0], Vector3.ZERO, 28]
	var before := death.duplicate()
	before[3] = Arena.MAX_HEALTH
	before[7] = []
	before[9] = -1
	var respawn := [[spawn, Vector3.ZERO, Vector3.UP, 0], 0.0, 0.0, Arena.MAX_HEALTH, Arena.Attack.REVOLVER, 2, -1,
		[], Vector3.ZERO, -1]
	# The player's death snapshot is missing while the mob's death is received.
	view.push(60, 1, roster, {2: before, -1: death}, {}, {})
	view.push(63, 1, roster, {2: respawn, -1: respawn}, {}, {})
	view.clock = 61.5
	view._process(0.0)
	check(view.actors[2].visible and view.actors[2].position.is_equal_approx(old) and view.actors[-1].visible,
		"both the old pose and the corpse stay visible until respawn")
	var body: Node3D = view.mobs.get(-1, view.actors[-1].get_node("Hull"))
	check(body.rotation.x > 1.4 and not view.weapons[-1].visible, "a dead mob settles into a fallen pose")
	view.clock = 63.0
	view._process(0.0)
	for id in roster:
		check(view.actors[id].visible and view.actors[id].position.is_equal_approx(spawn),
			"respawned actor appears directly at the new lifetime position")
	check(is_zero_approx(body.rotation.x), "respawn restores the upright mob pose")
	view.free()


func _camera_effects() -> void:
	var view := View.new()
	var stationary := Motor.new()
	view.jump_time = 0.045
	view.land_time = 0.055
	view.land_strength = 1.0
	var jump := view.local_camera_motion(stationary, 0.0, 0.0, 1.0, 0.4, 0.0)
	var land := view.local_camera_motion(stationary, 0.0, 0.0, 1.0, 0.0, 0.4)
	var disabled := view.local_camera_motion(stationary, 0.0, 0.0, 1.0, 0.0, 0.0)
	check(jump.x > 0.0 and land.x < 0.0 and disabled.is_zero_approx(),
		"jump and landing strength independently control height and pitch")
	stationary.grounded = true
	stationary.velocity = Vector3.FORWARD * Motor.WALK_SPEED
	view.local_camera_motion(stationary, 0.0, 0.5, 1.0, 0.0, 0.0)
	var walking_bob := view.bob_weight
	stationary.velocity = Vector3.FORWARD * Motor.SPRINT_SPEED
	view.local_camera_motion(stationary, 0.0, 0.5, 1.0, 0.0, 0.0)
	check(view.bob_weight > walking_bob and view.bob_weight < walking_bob * 1.3,
		"sprint bob stays close to walking amplitude")
	stationary.free()
	view.free()


func _combat() -> void:
	world.add_actor(1, Arena.Kind.PLAYER, Vector3(14, 0.87, 6))
	world.add_actor(2, Arena.Kind.PLAYER, Vector3(14, 0.87, 1))
	var shooter := world.actors[1]
	var target := world.actors[2]
	await frames(2)
	var press := Command.make(1, Vector2.ZERO, 0, 0, false, Arena.Attack.REVOLVER)
	world.submit(1, press)
	world.submit(1, press)
	world.tick()
	var bullet := world.projectiles.get(world.next_effect - 1) as Arena.Projectile
	var eye := shooter.motor.eye_position()
	check(target.health == 100 and world.projectiles.size() == 1 and bullet != null,
		"one revolver press spawns one bullet with time of flight")
	check(bullet != null and is_equal_approx(bullet.velocity.length(), 225.0)
		and bullet.origin.is_equal_approx(Weapon.muzzle_at(eye, 0.0, 0.0)) and bullet.origin.y < eye.y,
		"the revolver bullet starts below the eye at its period muzzle speed")
	if bullet:
		var initial := bullet.velocity
		world.tick()
		check(bullet.velocity.length() < initial.length() and bullet.velocity.y < initial.y
			and bullet.position.y < bullet.origin.y + initial.y * Motor.DT,
			"revolver flight loses speed and bends downward")
	world.submit(1, press)
	for i in range(5):
		world.tick()
	check(target.health == 72 and world.next_effect == 2, "redundant revolver input deals damage once")

	var shotgun := Command.make(2, Vector2.ZERO, 0, 0, false, Arena.Attack.SHOTGUN)
	world.submit(1, shotgun)
	world.submit(1, shotgun)
	world.tick()
	check(world.projectiles.size() == Arena.PELLET_COUNT and target.health == 72,
		"one shotgun press spawns a full volley before damage")
	var directions := {}
	for pellet in world.projectiles.values():
		check(is_equal_approx(pellet.velocity.length(), 265.0), "shotgun pellet uses its period muzzle speed")
		directions[pellet.velocity.normalized()] = true
	check(directions.size() == Arena.PELLET_COUNT, "pellets disperse in different directions")
	for i in range(6):
		world.tick()
	check(target.health == 36 and world.projectiles.is_empty() and world.next_effect == 2 + Arena.PELLET_COUNT,
		"the close shotgun volley deals its total damage once")

	# The crosshair just grazes the left-hand target, closer than the offset barrel.
	target.motor.reset(Vector3(13.67, 0.87, 5.28))
	target.health = Arena.MAX_HEALTH
	for weapon in [Arena.Attack.REVOLVER, Arena.Attack.SHOTGUN, Arena.Attack.MELEE]:
		var previous_health := target.health
		var effect := world.next_effect
		world.attack(1, weapon)
		for i in range(3):
			world.tick()
		check(target.health < previous_health, "point-blank weapon %d hits the aimed target" % weapon)
		check(world.traces.has(effect) and world.traces[effect][0].z > world.traces[effect][1].z,
			"weapon %d leaves a trace on a close impact" % weapon)
		world.projectiles.clear()

	# The eye clears the low combat barrier but the barrel does not.
	shooter.motor.reset(Vector3(19, 0.87, -15.95))
	target.motor.reset(Vector3(19, 0.87, -18.0))
	var protected_health := target.health
	for weapon in [Arena.Attack.REVOLVER, Arena.Attack.SHOTGUN, Arena.Attack.MELEE]:
		world.attack(1, weapon)
		for i in range(5):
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
	var legacy_view := ConfigFile.new()
	legacy_view.set_value("view", "normal_fov", 95.0)
	legacy_view.set_value("view", "zoom_fov", 25.0)
	legacy_view.save(ViewSettings.PATH)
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
	check(ui.default_fov_input.value == 95.0 and ui.zoom_fov_input.value == 25.0
		and ui.jump_effect_input.value == 40.0 and ui.land_effect_input.value == 40.0,
		"older view settings keep their FOV and get the softer camera defaults")
	ui.default_fov_input.value = 100.0
	ui.zoom_fov_input.value = 32.5
	ui.jump_effect_input.value = 0.0
	ui.land_effect_input.value = 65.0
	_press(ui, "Apply")
	var view := ViewSettings.new()
	view.load_saved()
	check(view.normal_fov == 100.0 and view.zoom_fov == 32.5, "both FOV settings persist")
	check(view.jump_effect == 0.0 and view.land_effect == 65.0, "both impact strengths persist independently")
	ui._input(escape_event)
	check(ui.page == "main", "Escape backs out of settings")
	_press(ui, "Singleplayer")
	_press(ui, "StartSingleplayer")
	await frames(5)
	check(ui.page == "" and ui.session.own == 1, "Singleplayer enters the authoritative map")
	var fire := InputEventMouseButton.new()
	fire.button_index = MOUSE_BUTTON_LEFT
	fire.pressed = true
	ui._unhandled_input(fire)
	await frames(24)
	check(ui.session.arena.next_effect == 2, "held revolver input produces one shot")
	ui.weapon = Arena.Attack.SHOTGUN
	ui._unhandled_input(fire)
	await frames(24)
	check(ui.session.arena.next_effect == 2 + Arena.PELLET_COUNT, "held shotgun input produces one volley")
	var menu_event := InputEventKey.new()
	menu_event.physical_keycode = KEY_ESCAPE
	menu_event.pressed = true
	var paused_tick: int = ui.session.arena.tick_number
	ui._input(menu_event)
	await frames(5)
	check(ui.page == "pause" and paused and ui.session.arena.tick_number == paused_tick,
		"the Singleplayer game menu pauses simulation")
	_press(ui, "KeyBindings")
	await frames(5)
	check(ui.session.arena.tick_number == paused_tick, "the Singleplayer bindings submenu stays paused")
	_press(ui, "Back")
	check(ui.page == "pause", "in-game bindings return to the game menu")
	_press(ui, "Resume")
	await frames(5)
	check(ui.page == "" and not paused and ui.session.arena.tick_number > paused_tick,
		"Resume restarts the arena simulation")
	var audio: Node = ui.session.view.audio
	ui._input(menu_event)
	_press(ui, "Leave")
	check(ui.page == "main" and ui.session.own == 0 and not paused, "Leave returns to the unpaused main menu")
	await create_timer(0.12).timeout
	check(not is_instance_valid(audio), "leaving the arena frees its ambience and effects players")
	_press(ui, "Singleplayer")
	var maps := ui.find_child("Map", true, false) as OptionButton
	maps.select(maps.get_item_index(Arena.MapId.CARMICK))
	maps.item_selected.emit(maps.selected)
	_press(ui, "Back")
	_press(ui, "Join")
	ui.address.text = " 192.0.2.12 "
	_press(ui, "Back")
	ui.queue_free()
	await frames(2)
	var reopened := Main.instantiate()
	root.add_child(reopened)
	_press(reopened, "Singleplayer")
	maps = reopened.find_child("Map", true, false) as OptionButton
	check(maps.get_selected_id() == Arena.MapId.CARMICK, "Singleplayer restores the previous game's map choice")
	_press(reopened, "Back")
	_press(reopened, "Host")
	maps = reopened.find_child("Map", true, false) as OptionButton
	check(maps.get_selected_id() == Arena.MapId.CARMICK, "Host shares the saved map choice")
	_press(reopened, "Back")
	_press(reopened, "Join")
	check(reopened.address.text == "192.0.2.12", "Join prefills the address saved by the previous game instance")
	reopened.queue_free()
	await frames(2)


func _press(ui: Node, id: String) -> void:
	var button: Button = ui.find_child(id, true, false)
	check(button != null, "menu contains " + id)
	if button:
		button.pressed.emit()
