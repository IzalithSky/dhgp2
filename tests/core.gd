extends "res://tests/checks.gd"

const Motor = preload("res://game/motor.gd")
const View = preload("res://game/session_view.gd")
const Arena = preload("res://game/arena.gd")
const CrowdLab = preload("res://tests/crowd_lab_arena.gd")
const Map = preload("res://game/test_map.gd")
const Main = preload("res://ui/main.tscn")
const Command = preload("res://game/command.gd")
const Weapon = preload("res://game/weapon.gd")
const Inventory = preload("res://game/inventory.gd")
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
	await _spawn_presentation()
	_native_attacks()
	_camera_effects()
	await _combat()
	_mob_damage()
	await _mob_stagger()
	_inventory_grid()
	await _weapon_inventory()
	await _fire_intervals()
	await _reloads()
	await _shotgun_reload()
	await _sprint_combat()
	await _ground_ammo()
	await _mob_windups()
	await _carmick_mission()
	await _carmick_navigation()
	await _crowd_queues()
	await _crowd_linked_blockers()
	await _opposing_crowds()
	await _crowd_doorway_combat()
	await _crowd_blocked_archer()
	await _carmick_ranged()
	await _menus()
	finish("movement, combat, menus and persisted bindings")


func _mob_windups() -> void:
	await frames(1)
	var arena := Arena.new()
	root.add_child(arena)
	var start := Vector3(14, 0.87, 6)
	arena.add_actor(1, Arena.Kind.PLAYER, start + Vector3.FORWARD * 1.5)
	arena.add_actor(-1, Arena.Kind.MELEE_AI, start)
	var mob := arena.actors[-1]
	await frames(2)
	for i in Arena.Mob.WINDUP_TICKS:
		arena.tick()
	check(mob.nav.windup_until == arena.tick_number + 1, "the first player is one tick from a melee hit")
	arena.add_actor(2, Arena.Kind.PLAYER, start + Vector3.RIGHT * 1.3)
	arena.tick()
	check(mob.shot_tick < 0 and mob.nav.windup_until == arena.tick_number + Arena.Mob.WINDUP_TICKS,
		"a melee mob cannot transfer a nearly finished swing to a nearer player")
	arena.remove_actor(2)
	var cover := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.12, 0.12, 0.12)
	shape.shape = box
	cover.add_child(shape)
	cover.position = mob.motor.eye_position() + Vector3(0.18, -0.22, -0.53)
	arena.add_child(cover)
	await frames(2)
	var sight := arena._ray(mob.motor.eye_position(), arena.actors[1].motor.eye_position(), -1)
	arena.tick()
	check(not sight.is_empty() and sight.collider == arena.actors[1].motor.solid_body and mob.nav.windup_until == 0,
		"cover that blocks the swing but leaves the eye line clear prevents a melee windup")
	arena.free()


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
	check(mission.capture_points.get_child_count() == 16
		and mission.active.size() == rules.ACTIVE_POINTS, "Carmick starts three of the sixteen original capture points")
	check(arena.actors.size() == 7, "Carmick's first wave contains six enemies")
	for marker: Marker3D in mission.enemy_spawns.get_children():
		var melee := 0
		var ranged := 0
		for actor in arena.actors.values():
			if actor.health <= 0 or Motor.horizontal(actor.spawn - marker.global_position).length() > 4.2:
				continue
			if actor.kind == Arena.Kind.MELEE_AI:
				melee += 1
			elif actor.kind == Arena.Kind.RANGED_AI:
				ranged += 1
		var enabled := marker.get_index() != 0
		check(melee == (2 if enabled else 0) and ranged == (1 if enabled else 0),
			"the opening wave skips the closest spawner (%s got %d melee and %d ranged)" % [marker.name, melee, ranged])
	if not arena.actors.has_all([-4, -5, -9]) or mission.active.is_empty():
		arena.free()
		return
	var enemy := arena.actors[-4]
	var archer := arena.actors[-9]
	var survivor := arena.actors[-5]
	var survivor_life := survivor.life
	arena._eliminate(enemy)
	arena._eliminate(archer)
	# This teammate starts closer to spawner 1 than player 1 is to spawner 0.
	arena.add_actor(2, Arena.Kind.PLAYER, Arena.CARMICK_SPAWNS[3])
	arena.tick_number = mission.next_wave - 2
	arena.tick()
	check(enemy.health == 0 and archer.health == 0, "both Carmick enemies wait for the next wave")
	arena.tick()
	check(enemy.health == 0
		and archer.health == Arena.MOB_HEALTH[Arena.Kind.RANGED_AI]
		and arena.actors.has_all([-1, -2, -3]) and survivor.life == survivor_life and survivor.health > 0,
		"the next wave skips the spawner closest to either player, keeps survivors and refills active slots")
	arena.remove_actor(2)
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
		var ticks_to_capture: int = rules.CAPTURE_TICKS - mission.active[index]
		if i == rules.CAPTURE_LIMIT - 1:
			arena.tick_number = mission.next_wave - ticks_to_capture
		for tick in ticks_to_capture:
			arena.tick()
	check(mission.captured == rules.CAPTURE_LIMIT and mission.phase == rules.Phase.EXTRACTION and mission.active.is_empty(),
		"ten completed captures unlock extraction and turn off the capture points")
	check(arena.actors.size() == 7 and mission.next_wave == arena.tick_number + rules.WAVE_TICKS,
		"a wave due on the last capture still spawns")
	for id in arena.actors.keys():
		if id < 0:
			arena._eliminate(arena.actors[id])
	player.reset(Arena.CARMICK_SPAWNS[0])
	arena.tick_number = mission.next_wave - 1
	arena.tick()
	var living_mobs := arena.actors.values().filter(func(actor: Arena.Actor):
		return actor.kind != Arena.Kind.PLAYER and actor.health > 0)
	check(living_mobs.size() == 6 and mission.next_wave == arena.tick_number + rules.WAVE_TICKS,
		"extraction refills vacant slots on the usual wave schedule")
	for id in arena.actors.keys():
		if id < 0:
			arena.remove_actor(id)
	player.reset(mission.extraction.position + Vector3.UP * 0.87)
	arena.tick()
	player.reset(Arena.CARMICK_SPAWNS[0])
	arena.tick()
	check(mission.extraction_ticks == 0, "leaving extraction resets the continuous hold")
	player.reset(mission.extraction.position + Vector3.UP * 0.87)
	mission.next_wave = arena.tick_number + rules.EXTRACTION_TICKS
	for tick in rules.EXTRACTION_TICKS:
		arena.tick()
	check(mission.phase == rules.Phase.VICTORY and arena.actors.size() == 1,
		"holding extraction for five seconds wins the mission and stops the wave")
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
	var region := arena.navigation_region
	var map := region.get_navigation_map()
	for i in 90:
		await physics_frame
		if NavigationServer3D.map_get_closest_point_owner(map, Arena.CARMICK_SPAWNS[0]) == region.get_rid():
			break

	arena.mission.phase = Arena.CarmickMission.Phase.EXTRACTION
	arena.mission.next_wave = 100000
	var curb_start := Vector3(-33.06, 2.37, 3.53)
	var curb_top := Vector3(-33.06, 2.81, 6.13)
	var routes := [
		[Vector3(-21, 2.37, 12), Vector3(-26, 2.78, 12), "around the courtyard wall", 1850],
		[Vector3(8.5, 2.37, -5), Vector3(8.5, 9.23, 8.3), "up the stairs", 470],
		[Vector3(-26, 19.4, 3.0258), Vector3(-15.5, 19.4, 3.0258), "across the rooftop bridge", 350],
		[Vector3(-22.5, 2.37, 6.5), Vector3(-25.9, 2.79, 6.5), "over the courtyard curb", 150],
		[curb_start, curb_top, "over the west spawn curb", 150],
		[Vector3(-31.2, 19.37, 22.35), Vector3(-31.2, 11.05, 5.65), "down through the roof opening", 250],
	]
	# Players steer through the landings. Chasers must find the turns on the baked mesh.
	var ramps := {
		"up the outer wall": [Vector3(-8.2, 2.37, -20.7), Vector3(4.8, 9.02, -20.7)],
		"up the corner ramp": [Vector3(8.2, 2.37, -7.4), Vector3(8.2, 9.02, -22)],
		"up the inner wall": [Vector3(-26.2, 2.61, -24.25), Vector3(-14, 9.02, -24.25)],
		"into the western wall": [Vector3(-3, 2.37, 39), Vector3(-3, 2.61, 44)],
		"up the north building ramps": [
			Vector3(-26.2, 2.82, 7.6), Vector3(-26.2, 7.74, -2.8), Vector3(-36.2, 11.5, -2.8)],
		"from the wall to the roof": [
			Vector3(-52.75, 9.02, -11), Vector3(-52.75, 13.72, 1.75), Vector3(-37.5, 19.37, 1.75)],
		"through the roof opening": [Vector3(-31.2, 11.05, 5.65), Vector3(-31.2, 19.37, 22.35)],
	}
	for description in ramps:
		var points: Array = ramps[description]
		_walk_carmick_ramp(arena, points, description)
		routes.append([points.front(), points.back(), description, 350])
	for route in routes:
		arena.add_actor(-1, Arena.Kind.MELEE_AI, route[0])
		arena.add_actor(1, Arena.Kind.PLAYER, route[1])
		var mob := arena.actors[-1]
		var route_target := arena.actors[1]
		# The original route budgets were measured at player sprint speed.
		var chase_ticks := ceili(route[3] * Motor.SPRINT_SPEED / Arena.Mob.CHASE_SPEED) + Arena.Mob.WINDUP_TICKS
		for i in chase_ticks:
			arena.tick()
			if route_target.health < Arena.MAX_HEALTH:
				break
		check(route_target.health == Arena.MAX_HEALTH - Arena.MOB_MELEE_DAMAGE
			and absf(mob.motor.position.y - route_target.motor.position.y) < Arena.Mob.ATTACK_GAP,
			"a Carmick chaser follows the player %s and lands a melee hit (mob %s, target %s, health %s)" % [
				route[2], mob.motor.position, route_target.motor.position, route_target.health])
		arena.remove_actor(1)
		arena.remove_actor(-1)

	arena.add_actor(1, Arena.Kind.PLAYER, curb_start)
	var player_motor := arena.actors[1].motor
	for sequence in range(1, 91):
		player_motor.apply_command(Command.make(sequence, Vector2.DOWN, 0.0, 0.0, false, 0), arena.pad)
	check(player_motor.grounded and player_motor.position.z > curb_start.z + 0.25
		and absf(player_motor.position.y - curb_start.y) < 0.03, "the west curb still stops a walking player")
	arena.remove_actor(1)

	_crowd_director(arena, map)

	var start := Vector3(-67, 2.37, 20)
	arena.add_actor(-1, Arena.Kind.MELEE_AI, start)
	arena.add_actor(1, Arena.Kind.PLAYER, Vector3(-67, 2.37, 44))
	var enemy := arena.actors[-1]
	var player := arena.actors[1]
	enemy.health = 1
	var chase_speed := 0.0
	for i in 30:
		arena.tick()
		chase_speed = maxf(chase_speed, Motor.horizontal(enemy.motor.velocity).length())
	check(absf(chase_speed - Arena.Mob.CHASE_SPEED) < 0.02 and enemy.motor.position.z > start.z + Arena.Mob.CHASE_SPEED * 0.35,
		"a wounded Carmick chaser pursues a player behind it at the mob chase speed")

	for direction in [Vector3.FORWARD, Vector3(1.0, 0.0, -1.0).normalized()]:
		var hull_spacing := Motor.BODY_WIDTH * (absf(direction.x) + absf(direction.z))
		enemy.motor.reset(start)
		player.motor.reset(start + direction * (hull_spacing + 1.01))
		arena.tick()
		check(enemy.nav.windup_until == 0, "a Carmick chaser keeps moving when the hitboxes are over 1 m apart")
		enemy.motor.reset(start)
		player.motor.reset(start + direction * (hull_spacing + 0.99))
		arena.tick()
		check(enemy.nav.windup_until > arena.tick_number, "a Carmick chaser winds up within 1 m of the hitbox")

	for i in Arena.Mob.WINDUP_TICKS - 1:
		arena.tick()
	check(player.health == Arena.MAX_HEALTH, "a Carmick chaser waits for its melee windup")
	arena.tick()
	var hit := Arena.MAX_HEALTH - Arena.MOB_MELEE_DAMAGE
	check(player.health == hit and enemy.weapon == Arena.Attack.MELEE and arena.projectiles.is_empty(),
		"a Carmick chaser deals melee damage at a 0.99 m diagonal hitbox gap")
	for i in Arena.Mob.COOLDOWN_TICKS - 1:
		arena.tick()
	check(player.health == hit and enemy.motor.position.distance_to(start) < 0.04,
		"a Carmick chaser holds position between swings")
	arena.free()


func _walk_carmick_ramp(arena: Arena, points: Array, description: String) -> void:
	arena.add_actor(1, Arena.Kind.PLAYER, points.front())
	var player := arena.actors[1].motor
	for goal: Vector3 in points.slice(1):
		for i in 300:
			var offset := Motor.horizontal(goal - player.position)
			if offset.length() < 0.4:
				break
			player.tick(Vector2(offset.x, offset.z).normalized(), 0.0, false, arena.pad)
		for i in 15:
			player.coast(arena.pad)
		check(player.grounded and player.position.distance_to(goal) < 0.5,
			"player walks %s without jumping (at %s, expected %s)" % [description, player.position, goal])
	arena.remove_actor(1)


func _crowd_director(arena: Arena, map: RID) -> void:
	var north := Vector3(-39.25, 2.82, -2.8)
	var south := Vector3(-39.25, 2.82, 4.3)
	arena.add_actor(1, Arena.Kind.PLAYER, Vector3(-67, 2.37, 44))
	arena.add_actor(-1, Arena.Kind.MELEE_AI, north)
	arena.add_actor(-2, Arena.Kind.MELEE_AI, south)
	var first := arena.actors[-1]
	var second := arena.actors[-2]
	var director := Arena.CrowdDirector.new()
	director.begin_tick(1)
	check(director.take_path_turn(1, -1) and not director.take_path_turn(1, -2),
		"the Carmick director grants only one path query per tick")
	director.begin_tick(2)
	check(not director.take_path_turn(2, -1) and director.take_path_turn(2, -2),
		"queued path requests get priority next tick")
	director.forget(-1)
	director.begin_tick(3)
	check(director.take_path_turn(3, -2), "a removed mob cannot block the next path request")
	second.motor.reset(north + Vector3.BACK * 0.8)
	first.nav.heading = Vector3.BACK
	second.nav.heading = Vector3.FORWARD
	var bots: Dictionary[int, Arena.Mob] = {-1: first.nav, -2: second.nav}
	director.update(bots, 1)
	var initial_leader: int = director.groups[-1].leader
	director.update(bots, 1 + Arena.CrowdDirector.STALL_TICKS)
	check(director.groups[-1].leader != initial_leader, "a stalled leader gives up right of way")
	director.forget(director.groups[-1].leader)
	check(director.groups.is_empty(), "removing the leader releases the yielding mobs immediately")
	first.nav.heading = Vector3.ZERO
	second.nav.heading = Vector3.ZERO
	first.nav.yield_priority_until = 0
	second.nav.yield_priority_until = 0
	second.motor.reset(south)
	first.nav.path = Arena.Mob._route(map, Arena.Mob.feet(first.motor), Arena.Mob.feet(second.motor))
	second.nav.path = first.nav.path.duplicate()
	second.nav.path.reverse()
	first.nav.next_route = arena.tick_number + 300
	second.nav.next_route = first.nav.next_route
	var coordinated := false
	var first_passed := false
	var second_passed := false
	for i in 240:
		arena.tick()
		coordinated = coordinated or arena.crowd_director.groups.has(-1)
		first_passed = first_passed or first.motor.position.z > south.z - 1.0
		second_passed = second_passed or second.motor.position.z < north.z + 1.0
		if first_passed and second_passed:
			break
	check(coordinated and first_passed and second_passed,
		"opposing Carmick mobs yield and pass in the unmarked corridor (%s and %s, coordinated %s)" % [
			first.motor.position, second.motor.position, coordinated])
	arena.remove_actor(-1)
	arena.remove_actor(-2)
	arena.remove_actor(1)

	var center := Vector3(-67, 2.37, 20)
	arena.add_actor(1, Arena.Kind.PLAYER, center)
	arena.add_actor(-1, Arena.Kind.MELEE_AI, center + Vector3.BACK * 3.0)
	arena.add_actor(-2, Arena.Kind.MELEE_AI, center + Vector3.BACK * 4.0)
	first = arena.actors[-1]
	second = arena.actors[-2]
	for i in 170:
		arena.tick()
		if first.shot_tick >= 0 and second.shot_tick >= 0:
			break
	check(first.shot_tick >= 0 and second.shot_tick >= 0 and first.nav.melee_slot != second.nav.melee_slot,
		"two Carmick melee mobs approach from separate positions and both swing")
	arena.remove_actor(-1)
	arena.remove_actor(-2)
	arena.remove_actor(1)


func _start_crowd_lab() -> CrowdLab:
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	root.add_child(viewport)
	var lab := CrowdLab.new()
	viewport.add_child(lab)
	var map := lab.navigation_region.get_navigation_map()
	for attempt in 90:
		await physics_frame
		if NavigationServer3D.map_get_iteration_id(map) > 0 \
				and NavigationServer3D.map_get_closest_point_owner(map, Vector3.ZERO) == lab.navigation_region.get_rid():
			break
	return lab


func _crowd_queues() -> void:
	for one_way: bool in [true, false]:
		var lab := await _start_crowd_lab()
		lab.populate(8, one_way)
		var spawns := {-1: 0, 1: 0}
		for id in lab.directions:
			var mob := lab.actors[id]
			var side := -1 if mob.spawn.x < 0.0 else 1
			var slot: int = spawns[side]
			var expected := Arena.Kind.MELEE_AI if slot % 2 == 0 else Arena.Kind.RANGED_AI
			check(mob.kind == expected, "each starting room alternates melee mobs and archers")
			spawns[side] += 1
		var expected_left := 8 if one_way else 4
		check(spawns[-1] == expected_left and spawns[1] == 8 - expected_left,
			"each active group spawns an equal number of melee mobs and archers")
		# Leave the exits clear in the queue test. The doorway fixture tests combat.
		lab.actors[1].motor.reset(Vector3(-30, 0.87, 0))
		lab.actors[2].motor.reset(Vector3(30, 0.87, 0))
		var crossed := {}
		var queued_before_entry := false
		var min_gap := INF
		for tick in 900:
			lab.tick()
			for id in lab.directions:
				var at := lab.actors[id].motor.position
				var forward := at.x * lab.directions[id]
				if forward > CrowdLab.EXIT_X + Motor.BODY_WIDTH:
					crossed[id] = true
				if lab.crowd_director.waiting.has(id) and forward < -CrowdLab.EXIT_X - Motor.BODY_WIDTH:
					queued_before_entry = true
				if one_way and id < -1 and not crossed.has(id):
					var ahead := lab.actors[id + 1].motor.position
					min_gap = minf(min_gap, ahead.x - at.x - Motor.BODY_WIDTH)
			if crossed.size() == lab.directions.size():
				break
		if one_way:
			check(min_gap > 0.25, "single-file followers leave braking room through the passage (gap %s)" % min_gap)
		else:
			check(queued_before_entry, "oncoming mobs yield before entering the shared path segment")
		check(crossed.size() == lab.directions.size(),
			"the entire queue gets through after traffic clears (one-way %s, crossed %s)" % [one_way, crossed.size()])
		lab.get_parent().free()


func _crowd_linked_blockers() -> void:
	var lab := await _start_crowd_lab()
	var start := Vector3(-18, 0.87, 0)
	# The first mob is blocked by the second, which faces a third mob
	# around a corner. Only the second is in the first mob's lane.
	lab.add_actor(-1, Arena.Kind.MELEE_AI, start)
	lab.add_actor(-2, Arena.Kind.MELEE_AI, start + Vector3.RIGHT * 0.8)
	lab.add_actor(-3, Arena.Kind.MELEE_AI, start + Vector3(0.8, 0, 0.8))
	lab.add_actor(1, Arena.Kind.PLAYER, start + Vector3(0.8, 0, 2.2))
	var bots: Dictionary[int, Arena.Mob] = {}
	for id in [-1, -2, -3]:
		lab.targets[id] = 1
		bots[id] = lab.actors[id].nav
	bots[-1].heading = Vector3.RIGHT
	bots[-2].heading = Vector3.BACK
	lab.crowd_director.update(bots, 0)
	var group := lab.crowd_director.groups.get(-3) as Arena.CrowdDirector.Group
	lab.tick()
	check(group != null and group.leader == -1 and bots[-3].windup_until > lab.tick_number,
		"a mob outside the leader's lane can attack while the direct blocker yields")
	lab.get_parent().free()


func _opposing_crowds() -> void:
	var lab := await _start_crowd_lab()
	lab.populate(16, false)
	var crossed := {}
	var contested := false
	for tick in 1200:
		lab.tick()
		contested = contested or not lab.crowd_director.exiting.is_empty()
		for id in lab.directions:
			var mob := lab.actors[id]
			var forward := mob.motor.position.x * lab.directions[id]
			if tick == 30:
				check(forward > mob.spawn.x * lab.directions[id],
					"each lab route approaches the doorway without detouring to the back wall")
			if forward > CrowdLab.EXIT_X + Motor.BODY_WIDTH:
				crossed[id] = true
		if crossed.size() == lab.directions.size():
			break
	check(contested and crossed.size() == lab.directions.size(),
		"both groups clear the passage with live archers at the exits (%d crossed)" % crossed.size())
	lab.get_parent().free()


func _crowd_doorway_combat() -> void:
	var lab := await _start_crowd_lab()
	lab.populate(8, true)
	var space := lab.get_world_3d().direct_space_state
	var eye_height := lab.actors[2].motor.eye_position().y
	for side: int in [-1, 1]:
		var dummy := lab.actors[1 if side < 0 else 2].motor
		var opening := Vector3(side * CrowdLab.EXIT_X, eye_height, 0)
		var corridor := opening - Vector3.RIGHT * side * CrowdLab.DOORWAY_DEPTH
		var eye_offset := CrowdLab.THROAT_HALF_WIDTH - Motor.BODY_WIDTH * 0.5
		for offset: float in [-eye_offset, 0.0, eye_offset]:
			var blocked_ray := PhysicsRayQueryParameters3D.create(corridor + Vector3.BACK * offset,
				dummy.eye_position(), Motor.WORLD_LAYER)
			check(not space.intersect_ray(blocked_ray).is_empty(), "the passage wall hides the target from the corridor")
		var open_ray := PhysicsRayQueryParameters3D.create(opening, dummy.eye_position(), Motor.WORLD_LAYER)
		check(space.intersect_ray(open_ray).is_empty(), "the room target is visible from the doorway")
	var archer_in_doorway := false
	var closest_archer := INF
	var target := lab.actors[2]
	for tick in 720:
		lab.tick()
		for id in lab.directions:
			var mob := lab.actors[id]
			if mob.kind != Arena.Kind.RANGED_AI:
				continue
			var at := mob.motor.position
			closest_archer = minf(closest_archer, at.distance_to(target.motor.position))
			if mob.nav.windup_until <= lab.tick_number:
				continue
			if absf(at.z) <= CrowdLab.THROAT_HALF_WIDTH and absf(at.x - CrowdLab.EXIT_X) <= Motor.BODY_WIDTH:
				archer_in_doorway = true
	check(archer_in_doorway, "a mob starts drawing its bow while its hull is still in the doorway")
	check(closest_archer >= Arena.BOW_STANDOFF - 0.5,
		"archers stay back as melee mobs crowd the target (closest %s m)" % closest_archer)
	check(lab.target_hits.get(Arena.Attack.MELEE, 0) > 0 and lab.target_hits.get(Arena.Attack.BOW, 0) > 0,
		"melee mobs and archers both land hits in the crowd lab")
	check(target.health == 1 and target.life == 1 and target.death.is_empty(),
		"the lab target takes damage and stays alive without respawning")
	lab.get_parent().free()


func _crowd_blocked_archer() -> void:
	var offset_lab := await _start_crowd_lab()
	var origin := Vector3(-18, 0.87, 4)
	offset_lab.add_actor(1, Arena.Kind.PLAYER, origin + Vector3.FORWARD * 8.0)
	offset_lab.add_actor(-1, Arena.Kind.RANGED_AI, origin)
	offset_lab.targets[-1] = 1
	for tick in Arena.BOW_WINDUP_TICKS:
		offset_lab.tick()
	offset_lab.add_actor(-2, Arena.Kind.MELEE_AI, origin + Vector3(0.48, 0, -2))
	var bow := offset_lab.actors[-1]
	check(bow.nav.windup_until == offset_lab.tick_number + 1, "the bow is one tick from release")
	var sight := offset_lab._ray(bow.motor.eye_position(), offset_lab.actors[1].motor.eye_position(), -1)
	offset_lab.tick()
	check(not sight.is_empty() and sight.collider == offset_lab.actors[1].motor.solid_body
		and bow.nav.windup_until == 0 and bow.shot_tick < 0 and offset_lab.projectiles.is_empty(),
		"a mob in the offset arrow path cancels release even with clear eye contact")
	offset_lab.get_parent().free()

	for director: bool in [false, true]:
		var lab := await _start_crowd_lab()
		lab.crowd_director_enabled = director
		var start := Vector3(-18, 0.87, 0)
		lab.add_actor(1, Arena.Kind.PLAYER, start + Vector3.RIGHT * 8.0)
		lab.add_actor(-1, Arena.Kind.RANGED_AI, start)
		lab.targets[-1] = 1
		var archer := lab.actors[-1]
		for tick in 20:
			lab.tick()
		check(archer.nav.windup_until > lab.tick_number, "an archer starts drawing on a clear lane")
		# Leave the blocker without a target so it stays in the original line of fire.
		lab.add_actor(-2, Arena.Kind.MELEE_AI, start + Vector3.RIGHT * 4.0)
		lab.tick()
		var interrupted := lab.tick_number
		check(archer.nav.windup_until == 0, "a mob stepping into the arrow lane interrupts the draw")
		var closest := INF
		for tick in 180:
			lab.tick()
			closest = minf(closest, archer.motor.position.distance_to(lab.actors[1].motor.position))
			if lab.target_hits.has(Arena.Attack.BOW):
				break
		check(closest >= Arena.BOW_STANDOFF - 0.5 and absf(archer.motor.position.z) > Motor.BODY_WIDTH,
			"an obstructed archer moves sideways and keeps its distance (director %s)" % director)
		check(archer.shot_tick > interrupted + Arena.BOW_WINDUP_TICKS
			and lab.target_hits.has(Arena.Attack.BOW) and lab.actors[-2].health == Arena.MAX_HEALTH,
			"the archer draws again and shoots past the blocker (director %s)" % director)
		lab.get_parent().free()


func _carmick_ranged() -> void:
	var arena := Arena.new()
	arena.map_id = Arena.MapId.CARMICK
	root.add_child(arena)
	arena.mission.phase = Arena.CarmickMission.Phase.EXTRACTION
	arena.mission.next_wave = 100000
	var start := Vector3(-67, 2.37, 20)
	arena.add_actor(-1, Arena.Kind.RANGED_AI, start)
	arena.add_actor(1, Arena.Kind.PLAYER, start + Vector3.FORWARD * 8.0)
	var archer := arena.actors[-1]
	var player := arena.actors[1]
	var corner := StaticBody3D.new()
	corner.collision_layer = Motor.WORLD_LAYER
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.2, 0.6, 0.08)
	shape.shape = box
	corner.add_child(shape)
	corner.position = start + Vector3(0.44, 0.39, -0.72)
	arena.add_child(corner)
	var region := arena.navigation_region
	var map := region.get_navigation_map()
	for i in 90:
		await physics_frame
		if NavigationServer3D.map_get_iteration_id(map) > 0 \
				and NavigationServer3D.map_get_closest_point_owner(map, start) == region.get_rid():
			break

	var eye := archer.motor.eye_position()
	var target_eye := player.motor.eye_position()
	var muzzle := Weapon.muzzle_at(eye, 0.0, 0.0)
	var sight := arena._ray(eye, target_eye, -1)
	var shot_ray := arena._ray(muzzle, target_eye, -1)
	check(not sight.is_empty() and sight.collider == player.motor.solid_body
		and not shot_ray.is_empty() and shot_ray.collider == player.motor.solid_body,
		"the corner fixture leaves the eye and muzzle rays clear")
	arena.tick()
	check(archer.nav.windup_until == 0, "a Carmick archer keeps its bow lowered while the arrow would clip the corner")
	for i in 30:
		arena.tick()
		if archer.nav.windup_until > 0:
			break
	check(archer.nav.windup_until == arena.tick_number + Arena.BOW_WINDUP_TICKS
		and archer.motor.position.z < start.z - 0.05, "the archer draws after moving past the corner")
	for i in Arena.BOW_WINDUP_TICKS - 1:
		arena.tick()
	check(archer.shot_tick < 0 and arena.projectiles.is_empty(), "the bow cannot release early")
	arena.tick()
	check(archer.shot_tick == arena.tick_number, "the archer releases on the bow release frame")
	var fired_at := archer.shot_tick
	for i in 30:
		arena.tick()
	check(player.health == Arena.MAX_HEALTH - Arena.DAMAGE[Arena.Attack.BOW]
		and archer.shot_tick == fired_at and Motor.horizontal(archer.motor.velocity).length() < 0.01,
		"the archer hits the player and holds its position during cooldown (health %s, velocity %s, shot %s)" % [
			player.health, archer.motor.velocity, archer.shot_tick])

	archer.motor.reset(start)
	archer.yaw = 0.0
	archer.pitch = 0.0
	arena.attack(-1, Arena.Attack.BOW)
	var arrow_id: int = arena.projectiles.keys()[0]
	for i in 5:
		if not arena.projectiles.has(arrow_id):
			break
		arena._step_projectile(arrow_id, arena.projectiles[arrow_id])
	check(not arena.projectiles.has(arrow_id) and arena.traces.has(arrow_id) and arena.hitmarks.has(arrow_id)
		and (arena.traces[arrow_id][1] as Vector3).distance_to(corner.position) < 0.35,
		"the flying arrow marks the corner even though its center ray misses")

	corner.free()
	archer.motor.reset(start)
	archer.next_attack = arena.tick_number
	player.health = Arena.MAX_HEALTH
	player.motor.reset(start + Vector3.BACK * 20.4)
	arena.tick()
	check(archer.nav.windup_until == 0, "a Carmick archer holds fire past 20 m")
	archer.motor.reset(start)
	player.motor.reset(start + Vector3.BACK * 19.95)
	var overhang := StaticBody3D.new()
	overhang.collision_layer = Motor.WORLD_LAYER
	var overhang_shape := CollisionShape3D.new()
	var overhang_box := BoxShape3D.new()
	overhang_box.size = Vector3(1.0, 0.12, 0.5)
	overhang_shape.shape = overhang_box
	overhang.add_child(overhang_shape)
	overhang.position = start + Vector3(0.0, 0.78, 9.95)
	arena.add_child(overhang)
	await frames(2)
	var long_sight := arena._ray(archer.motor.eye_position(), player.motor.eye_position(), -1)
	check(not long_sight.is_empty() and long_sight.collider == player.motor.solid_body,
		"the distant target is visible below the overhang")
	arena.tick()
	check(archer.nav.windup_until == 0, "a Carmick archer holds fire when the arrow's arc would clip the overhang")
	overhang.free()
	arena.tick()
	var first_draw_until := archer.nav.windup_until
	check(first_draw_until == arena.tick_number + Arena.BOW_WINDUP_TICKS,
		"the archer starts drawing when the overhang clears")
	for i in 12:
		arena.tick()
	player.motor.reset(start + Vector3.BACK * 20.4)
	arena.tick()
	check(archer.nav.windup_until == 0, "leaving the archer's range cancels its draw")
	archer.motor.reset(start)
	player.motor.reset(start + Vector3.BACK * 19.95)
	arena.tick()
	check(archer.nav.windup_until > first_draw_until, "the archer needs a fresh windup after reacquiring the player")
	for i in Arena.BOW_WINDUP_TICKS:
		arena.tick()
	var long_arrow := arena.projectiles.values().front() as Arena.Projectile if not arena.projectiles.is_empty() else null
	check(long_arrow != null and is_equal_approx(long_arrow.velocity.length(), Arena.ARROW_SPEED),
		"a Carmick archer launches an arrow at its configured speed within 20 m")
	if long_arrow:
		var initial_velocity := long_arrow.velocity
		for i in 12:
			arena.tick()
		check(long_arrow.velocity.length() < initial_velocity.length() and long_arrow.velocity.y < initial_velocity.y,
			"the arrow slows in flight and bends downward")
		for i in 25:
			arena.tick()
		check(player.health == Arena.MAX_HEALTH - Arena.DAMAGE[Arena.Attack.BOW],
			"a Carmick archer accounts for drop and hits a stationary target near 20 m")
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

	check(is_equal_approx(Motor.BHOP_CAP / Motor.QUAKE_UNIT, 5000.0), "the shared bhop cap is 5,000 u/s")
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

	# Forward input still wants to accelerate when its projection is below walk speed.
	var cap := Motor.BHOP_CAP
	for sprint in [true, false]:
		motor.reset(Vector3(-2, 4, 8))
		motor.velocity = Vector3(sqrt(cap ** 2 - 9.0), 0.0, -3.0)
		motor.tick(Vector2.UP, 0.0, false, Map.PAD, Motor.WALK_SPEED, false, false, sprint)
		check(absf(Motor.horizontal(motor.velocity).length() - cap) < 0.001 and motor.velocity.z < -3.0,
			"air input can steer at the shared speed cap (sprint %s)" % sprint)
		motor.reset(Vector3(-2, 4, 8))
		motor.velocity = Vector3.FORWARD * (cap + 8.0)
		motor.tick(Vector2.UP, 0.0, false, Map.PAD, Motor.WALK_SPEED, false, false, sprint)
		check(absf(Motor.horizontal(motor.velocity).length() - cap) < 0.001,
			"air input clamps unassisted overspeed to 5,000 u/s (sprint %s)" % sprint)

	motor.reset(Vector3(-4, 0.85, 1))
	motor.grounded = true
	motor.velocity = Vector3.FORWARD * 9.0
	motor.external_speed = 9.0
	_move()
	check(absf(motor.velocity.length() - 7.8) < 0.001, "CPM ground friction drops 9 m/s to 7.8 m/s in one tick")

	motor.reset(Vector3(-4, 0.85, 1))
	motor.grounded = true
	var landings := 0
	var overspeed := false
	for i in range(240):
		var was_grounded := motor.grounded
		motor.tick(Vector2.RIGHT, i * 0.075, true, Map.PAD)
		overspeed = overspeed or Motor.horizontal(motor.velocity).length() > cap + 0.01
		if not was_grounded and motor.grounded:
			landings += 1
	check(landings >= 3, "holding jump repeats hops when landing")
	check(not overspeed, "CPM caps input gain across repeated landing and takeoff")

	motor.reset(Vector3(0, 0.85, -5.5))
	motor.grounded = true
	var before := motor.save_state()
	_move()
	var after := motor.save_state()
	var launch_speed := Motor.horizontal(Motor.LAUNCH).length()
	check(is_equal_approx(Motor.horizontal(motor.velocity).length(), launch_speed) and motor.velocity.y > 0,
		"launch pad applies its full horizontal impulse and lifts the player")
	_move(Vector2.RIGHT)
	check(motor.velocity.length() < 25.0, "pad occupancy does not reapply impulse")
	motor.restore(before)
	_move()
	check(after == motor.save_state(), "restore and replay applies the same impulse once")
	motor.restore(after)
	_move(Vector2.DOWN)
	check(motor.velocity.z > -launch_speed and motor.velocity.z < -Motor.SPRINT_SPEED,
		"air input can brake the launch impulse")
	motor.reset(Vector3(-2, 4, 8))
	motor.velocity = Vector3.FORWARD * (cap + 8.0)
	motor.external_speed = cap + 5.0
	_move(Vector2.UP)
	check(is_equal_approx(Motor.horizontal(motor.velocity).length(), cap + 5.0),
		"the motor preserves the remaining external boost above the bhop cap")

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
	motor.external_speed = 9.6
	var upward := 0.0
	for i in range(22):
		_move(Vector2.UP)
		upward = maxf(upward, motor.velocity.y)
	check(upward > 1.0, "CPM carries upward velocity off a steep ramp")

	motor.reset(Vector3(27, 0.85, 2))
	motor.velocity = Vector3(8, 0, 8)
	motor.external_speed = Motor.horizontal(motor.velocity).length()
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
	world.submit(3, Command.make(61, Vector2.ZERO, 0, 0, false, Arena.Attack.BOW))
	world.submit(3, Command.make(61, Vector2.ZERO, NAN, 0, false, 0))
	world.submit(3, Command.make(61, Vector2.ZERO, 0, 0, false, 0, false, false, Arena.Attack.BOW))
	world.submit(3, Command.make(61, Vector2.ZERO, 0, 0, false, 0, false, false, 0, false,
		false, false, false, Vector2i(1, Inventory.CELLS)))
	world.submit(3, Command.make(1000000, Vector2.ZERO, 0, 0, false, 1))
	check(actor.pending.size() == before, "invalid fire, angles, selection, inventory cell and future sequence are rejected")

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
	var arena := Arena.new()
	root.add_child(arena)
	var view := View.new()
	root.add_child(view)
	view.set_process(false)
	var roster := {2: Arena.Kind.PLAYER, -1: Arena.Kind.MELEE_AI}
	var old := Vector3(14, 0.85, 6)
	var spawn := Vector3(-7, 0.85, -5)
	var death := [[old, Vector3.ZERO, Vector3.UP, 0], 0.0, 0.0, 0, Arena.Attack.REVOLVER, 1, -1,
		[28, 0.0, 0.0], Vector3.ZERO, 28, Arena.Kind.MELEE_AI, -1, {}, 0, Arena.Attack.NONE]
	var before := death.duplicate()
	before[3] = Arena.MAX_HEALTH
	before[7] = []
	before[9] = -1
	var respawn := [[spawn, Vector3.ZERO, Vector3.UP, 0], 0.0, 0.0, Arena.MAX_HEALTH, Arena.Attack.REVOLVER, 2, -1,
		[], Vector3.ZERO, -1, Arena.Kind.PLAYER, -1, {}, 0, Arena.Attack.NONE]
	# The player's death snapshot is missing while the mob's death is received.
	view.push(60, 1, roster, {2: before, -1: death}, {}, {})
	view.push(63, 1, roster, {2: respawn, -1: respawn}, {}, {})
	view.clock = 61.5
	view._process(0.0)
	check(view.actors[2].visible and view.actors[2].position.is_equal_approx(old) and view.actors[-1].visible,
		"both the old pose and the corpse stay visible until respawn")
	var body: Node3D = view.mobs.get(-1, view.actors[-1].get_node("Hull"))
	var ragdoll := view.ragdolls[-1]
	check(ragdoll.bodies.size() == (10 if view.mobs.has(-1) else 1) and not view.weapons[-1].visible,
		"the first death snapshot starts a physical corpse without a held player weapon")
	var torso := ragdoll.bodies.values()[0] as RigidBody3D
	await frames(70)
	view._process(0.0)
	check(torso.collision_layer == 0 and torso.position.y > 0.0 and torso.position.y < 0.55
		and torso.position.z > old.z, "the corpse falls away from the killer and rests on world collision")
	view.clock = 63.0
	view._process(0.0)
	for id in roster:
		check(view.actors[id].visible and view.actors[id].position.is_equal_approx(spawn),
			"respawned actor appears directly at the new lifetime position")
	check(view.ragdolls.is_empty() and is_zero_approx(body.rotation.x), "respawn restores the upright mob pose")
	view.free()
	arena.free()


func _native_attacks() -> void:
	var view := View.new()
	root.add_child(view)
	if view.enemy_models:
		for ranged in [false, true]:
			var mob := view._mob_art(view, ranged) as View.HollowArt
			check(mob != null, "verified local enemy clips load")
			if not mob:
				continue
			var windup := Arena.BOW_WINDUP_TICKS if ranged else Arena.Mob.WINDUP_TICKS
			var recovery := Arena.RANGED_COOLDOWN_TICKS if ranged else Arena.Mob.COOLDOWN_TICKS
			for clip in [&"idle", &"walk", &"run", &"attack"]:
				check(mob.player.has_animation(clip), "the local rig has its %s clip" % clip)
			mob.present(0.0, 0.0, 0.0, 1, -1, 0.0, 0.5)
			check(mob.player.current_animation == &"attack"
				and is_equal_approx(mob.player.current_animation_position, windup * Motor.DT * 0.5),
				"the windup seeks straight to the replicated frame")
			mob.present(0.02, Arena.Mob.CHASE_SPEED, 0.0, 1, -1, 1.0, -1.0)
			check(mob.player.current_animation == &"run", "cancelling an attack resumes locomotion")
			mob.present(0.0, 0.0, 0.0, 1, 10, 10.0, -1.0)
			check(is_equal_approx(mob.player.current_animation_position, windup * Motor.DT)
				and is_equal_approx(mob.player.current_animation_length, (windup + recovery) * Motor.DT),
				"attack contact and recovery match the simulation")
			if ranged:
				check(mob.skeleton.get_bone_pose_scale(mob.joints["sword"]).x < 0.01,
					"the nocked arrow disappears on release")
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
	check(Arena.AMMO_CAPACITY[Arena.Attack.SHOTGUN] == 8 and shooter.inventory.loaded == 7,
		"the entire shotgun volley spends one of eight shells")
	var directions := {}
	for pellet in world.projectiles.values():
		check(is_equal_approx(pellet.velocity.length(), 265.0), "shotgun pellet uses its period muzzle speed")
		directions[pellet.velocity.normalized()] = true
	check(directions.size() == Arena.PELLET_COUNT, "pellets disperse in different directions")
	for i in range(6):
		world.tick()
	check(target.health == 36 and world.projectiles.is_empty() and world.next_effect == 2 + Arena.PELLET_COUNT,
		"the close shotgun volley deals its total damage once")

	# The ball can clip the target's side, outside a center-line trace.
	target.motor.reset(Vector3(13.62, 0.87, 4))
	await frames(2)
	var crossbow := Command.make(3, Vector2.ZERO, 0, 0, false, Arena.Attack.CROSSBOW,
		false, false, Arena.Attack.CROSSBOW)
	var bow_effect := world.next_effect
	world.submit(1, crossbow)
	world.submit(1, crossbow)
	world.tick()
	var ball: Arena.Projectile = world.projectiles.get(bow_effect)
	var edge := Vector3(13.985, 1.2, 5)
	check(ball != null and ball.weapon == Arena.Attack.CROSSBOW and shooter.weapon == Arena.Attack.CROSSBOW
		and ball.origin.is_equal_approx(Weapon.muzzle_at(shooter.motor.eye_position(), 0.0, 0.0, Arena.Attack.CROSSBOW))
		and world.projectiles.size() == 1 and target.health == 36,
		"one crossbow press spawns a single authoritative ball before dealing damage")
	check(world._ray(edge, edge + Vector3.FORWARD * 2.0, 1).is_empty()
		and world._sweep_ball(edge, edge + Vector3.FORWARD * 2.0, 1).get("collider") == target.motor.solid_body,
		"the crossbow collision sweep catches a graze beyond the center line")
	target.motor.reset(Vector3(14, 0.87, 4))
	for i in range(8):
		world.tick()
	check(target.health == 36 - Arena.DAMAGE[Arena.Attack.CROSSBOW] and world.projectiles.is_empty()
		and world.next_effect == bow_effect + 1 and not world.hitmarks.has(bow_effect),
		"the crossbow ball deals damage once and leaves no wall mark on an actor")

	# The crosshair just grazes the left-hand target, closer than the offset barrel.
	target.motor.reset(Vector3(13.67, 0.87, 5.28))
	target.health = Arena.MAX_HEALTH
	shooter.inventory.reset(Arena.AMMO_CAPACITY)
	shooter.ready_at.fill(0)
	for weapon in [Arena.Attack.REVOLVER, Arena.Attack.SHOTGUN, Arena.Attack.MELEE, Arena.Attack.CROSSBOW]:
		var previous_health := target.health
		var effect := world.next_effect
		world.attack(1, weapon)
		for i in range(3):
			world.tick()
		check(target.health < previous_health, "point-blank weapon %d hits the aimed target" % weapon)
		if weapon == Arena.Attack.MELEE:
			check(not world.traces.has(effect), "a point-blank melee hit produces no beam")
		else:
			check(world.traces.has(effect) and world.traces[effect][0].z > world.traces[effect][1].z,
				"weapon %d leaves a trace on a close impact" % weapon)
		world.projectiles.clear()

	# The eye clears the low combat barrier but the barrel does not.
	shooter.motor.reset(Vector3(19, 0.87, -15.95))
	target.motor.reset(Vector3(19, 0.87, -18.0))
	var protected_health := target.health
	shooter.inventory.reset(Arena.AMMO_CAPACITY)
	shooter.ready_at.fill(0)
	for weapon in [Arena.Attack.REVOLVER, Arena.Attack.SHOTGUN, Arena.Attack.MELEE, Arena.Attack.CROSSBOW]:
		var effect := world.next_effect
		world.attack(1, weapon)
		for i in range(5):
			world.tick()
		check(world.hitmarks.has(effect) and (world.hitmarks[effect][1] as Vector3).dot(Vector3.BACK) > 0.95,
			"weapon %d leaves a surface-aligned mark on the barrier" % weapon)
	check(target.health == protected_health and world.projectiles.is_empty(), "cover between grip and muzzle blocks attacks")
	shooter.motor.reset(Vector3(14, 0.87, 6))
	world.remove_actor(2)
	world.add_actor(-1, Arena.Kind.MELEE_AI, Vector3(14, 0.87, 4.6))
	world.add_actor(-2, Arena.Kind.RANGED_AI, Vector3(14, 0.87, 10))
	var melee := world.actors[-1]
	var ranged := world.actors[-2]
	await frames(2)
	shooter.ready_at.fill(0)
	world.attack(1, Arena.Attack.MELEE)
	check(melee.health == 50, "player melee deals the same damage as the revolver to AI")
	melee.next_attack = 0
	ranged.next_attack = world.tick_number + 200
	for i in Arena.Mob.STAGGER_TICKS - 1:
		world.tick()
	for i in Arena.Mob.WINDUP_TICKS:
		world.tick()
	check(shooter.health == 100 and melee.nav.windup_until == world.tick_number + 1,
		"the test arena melee waits for the same windup as Carmick")
	world.tick()
	check(shooter.health == 78 and world.sound_events.any(func(event: Array):
		return event[1] == world.tick_number and event[2] == Arena.Cue.BODY_HIT and event[4] == 1),
		"melee AI attacks in reach for full damage and emits a body impact")
	melee.motor.reset(Vector3(14, 0.87, 1))
	melee.next_attack = world.tick_number + 200
	for i in range(25):
		world.tick()
	check(melee.motor.position.z > 1.5, "melee AI approaches a player outside its reach")
	ranged.next_attack = 0
	for i in Arena.BOW_WINDUP_TICKS:
		world.tick()
	check(ranged.shot_tick < 0 and ranged.nav.windup_until == world.tick_number + 1,
		"the test arena archer waits for the full draw")
	var heard_arrow := false
	for i in range(25):
		world.tick()
		heard_arrow = heard_arrow or world.sound_events.any(func(event: Array):
			return event[2] == Arena.Cue.BODY_HIT and event[4] == 1 and event[5] == Arena.Attack.BOW)
	check(shooter.health == 42 and heard_arrow, "ranged AI projectile damages a player and emits a bow impact")
	melee.motor.reset(Vector3(14, 0.87, 8.7))
	await frames(2)
	ranged.yaw = 0.0
	world.attack(-2, Arena.Attack.MELEE)
	check(melee.health == 28, "a mob swing against another mob deals the mob's melee damage")
	world.remove_actor(-1)
	shooter.motor.reset(Vector3(14, 0.87, 6))
	shooter.yaw = PI
	shooter.pitch = 0.0
	ranged.motor.reset(ranged.spawn)
	ranged.next_attack = world.tick_number + 200
	await frames(2)
	shooter.ready_at[Arena.Attack.REVOLVER] = 0
	world.attack(1, Arena.Attack.REVOLVER)
	for i in range(4):
		world.tick()
	check(ranged.health == 0, "one revolver bullet kills a full-health archer")
	if ranged.health == 0:
		world.tick_number = ranged.respawn_at - 1
		world.tick()
		check(ranged.health == Arena.MOB_HEALTH[Arena.Kind.RANGED_AI], "the archer respawns with its configured health")
	world.queue_free()


func _mob_damage() -> void:
	var arena := Arena.new()
	root.add_child(arena)
	arena.add_actor(1, Arena.Kind.PLAYER, Vector3(14, 0.87, 6))
	var cases := {
		Arena.Kind.MELEE_AI: {
			Arena.Attack.REVOLVER: 2, Arena.Attack.SHOTGUN: 4, Arena.Attack.MELEE: 2, Arena.Attack.CROSSBOW: 1,
		},
		Arena.Kind.RANGED_AI: {
			Arena.Attack.SHOTGUN: 2, Arena.Attack.MELEE: 1, Arena.Attack.CROSSBOW: 1,
		},
	}
	var id := -1
	for kind in cases:
		for weapon in cases[kind]:
			arena.add_actor(id, kind, Vector3(12 + id * 2, 0.87, 5))
			var mob := arena.actors[id]
			var hit := {"collider": mob.motor.solid_body, "position": mob.motor.position}
			var pellets := Arena.PelletImpacts.new() if weapon == Arena.Attack.SHOTGUN else null
			var hits_to_kill: int = cases[kind][weapon]
			for index in hits_to_kill:
				arena._impact(hit, weapon, 1, Vector3.BACK, pellets)
				var lethal := index + 1 == hits_to_kill
				check((mob.health == 0) == lethal and (not mob.death.is_empty()) == lethal,
					"mob kind %d, weapon %d, hit %d has the expected outcome" % [kind, weapon, index + 1])
			id -= 1
	arena.queue_free()


func _mob_stagger() -> void:
	await frames(1)
	var arena := Arena.new()
	root.add_child(arena)
	var start := Vector3(14, 0.87, 6)
	arena.add_actor(-1, Arena.Kind.MELEE_AI, start)
	arena.add_actor(1, Arena.Kind.PLAYER, start + Vector3.FORWARD * 24.0)
	await frames(2)
	var mob := arena.actors[-1]
	var player := arena.actors[1]
	var hit := {"collider": mob.motor.solid_body}
	arena._damage_hit(hit, Arena.Attack.SHOTGUN, 1)
	check(mob.health == 75 and mob.nav.stagger_until == 0, "one pellet wounds a melee mob below its stagger threshold")
	for tick in Arena.Mob.STAGGER_TICKS:
		arena.tick()
	check(mob.nav.stagger_damage == 0 and mob.health == 75, "stagger damage decays to zero independently of health")

	arena._try_spawn(mob)
	arena._damage_hit(hit, Arena.Attack.SHOTGUN, 1)
	for tick in 30:
		arena.tick()
	player.motor.reset(start + Vector3.FORWARD * 1.5)
	mob.nav.track(1)
	mob.nav.windup_until = arena.tick_number + 1
	mob.motor.velocity = Vector3.FORWARD * 4.0
	arena._damage_hit(hit, Arena.Attack.SHOTGUN, 1)
	var deadline := arena.tick_number + Arena.Mob.STAGGER_TICKS
	check(mob.health == 50 and mob.nav.stagger_until == deadline and mob.nav.windup_until == 0,
		"two pellets half a second apart reach the threshold exactly and interrupt a windup")
	var before := mob.nav.stagger_damage
	arena.tick()
	check(mob.nav.stagger_damage < before, "damage continues to decay during stagger")
	arena._damage_hit(hit, Arena.Attack.SHOTGUN, 1)
	check(mob.health == 25 and mob.nav.stagger_until == deadline, "staggered mobs still take damage without extending the stagger")
	while arena.tick_number < deadline - 1:
		arena.tick()
	check(mob.nav.target_id == 0 and mob.nav.windup_until == 0 and mob.shot_tick < 0
		and player.health == Arena.MAX_HEALTH and Motor.horizontal(mob.motor.position - start).length() < 0.02,
		"stagger prevents attacks and pursuit through the tick before recovery")
	arena.tick()
	check(mob.nav.target_id == 1 and mob.nav.windup_until > deadline, "the mob starts a fresh windup at recovery")

	arena.add_actor(-2, Arena.Kind.RANGED_AI, start + Vector3.RIGHT * 4.0)
	var ranged := arena.actors[-2]
	var ranged_hit := {"collider": ranged.motor.solid_body}
	arena._damage_hit(ranged_hit, Arena.Attack.SHOTGUN, 1)
	check(ranged.health == 25 and ranged.nav.stagger_until == arena.tick_number + Arena.Mob.STAGGER_TICKS,
		"one pellet exceeds the lower ranged mob threshold")
	arena._damage_hit(ranged_hit, Arena.Attack.SHOTGUN, 1)
	check(ranged.health == 0 and ranged.nav.stagger_until == 0 and not ranged.death.is_empty(),
		"lethal damage overrides stagger")
	arena._try_spawn(ranged)
	check(ranged.health == 50 and ranged.nav.stagger_damage == 0 and ranged.nav.stagger_until == 0,
		"respawn clears stagger state")
	arena.free()


func _inventory_grid() -> void:
	var inventory := Inventory.new()
	var shell := Inventory.Ammo.SHELL
	var cartridge := Inventory.Ammo.CARTRIDGE
	check(inventory.add(shell, 28) == 28 and inventory.stacks[0].y == 24 and inventory.stacks[2].y == 4,
		"shells stack to the limit and the remainder occupies another two-cell box")
	check(Inventory.anchor_at(inventory.stacks, 1) == 0 and Inventory.anchor_at(inventory.stacks, 3) == 2,
		"both cells of each box refer to the same anchor")
	inventory.move_item(2, 9)
	check(inventory.stacks.has(2) and not inventory.stacks.has(9), "a box cannot wrap across rows")
	inventory.add(cartridge, 1)
	inventory.move_item(2, 3)
	check(inventory.stacks.has(2) and not inventory.stacks.has(3), "a box cannot overlap another ammo type")
	var stack_id := inventory.stacks[2].z
	inventory.move_item(2, 11)
	check(Inventory.slot_of(inventory.stacks, stack_id) == 11, "moving a box preserves its stack ID")
	inventory.take(shell, 6)
	inventory.move_item(11, 1)
	check(not inventory.stacks.has(11) and inventory.stacks[0].y == 22,
		"placing matching ammo on either cell combines their counts")


func _weapon_inventory() -> void:
	var arena := Arena.new()
	root.add_child(arena)
	arena.add_actor(1, Arena.Kind.PLAYER, Vector3(14, 0.87, 6))
	await frames(2)
	arena.tick()
	arena.pickups.clear()
	var actor := arena.actors[1]
	var items := actor.inventory.stacks
	var revolver_slot := Inventory.weapon_slot(items, Arena.Attack.REVOLVER)
	var initial := items[revolver_slot]
	var shotgun := Arena.Attack.SHOTGUN
	var slot := Inventory.weapon_slot(items, shotgun)
	check(items.size() == 7 and actor.weapon == Arena.Attack.REVOLVER
		and Inventory.anchor_at(items, slot + Inventory.COLUMNS + 3) == slot
		and Inventory.anchor_at(items, 23) == 0 and Inventory.anchor_at(items, 32) == revolver_slot
		and Inventory.anchor_at(items, 27) == 24, "all starter weapons occupy their full footprints in the grid")
	arena._inventory_action(actor, items[8].z, Inventory.EQUIP)
	check(actor.weapon == Arena.Attack.REVOLVER, "ammo cannot be equipped as a weapon")
	arena._select_weapon(actor, shotgun)
	check(items[revolver_slot] == initial and actor.weapon == shotgun and actor.inventory.equipped_id == items[slot].z,
		"selecting a weapon leaves both grid positions unchanged")
	var misplaced := Inventory.fits(items, 29, Inventory.weapon_item(shotgun), slot)
	var too_low := Inventory.fits(items, 33, Inventory.weapon_item(shotgun), slot)
	check(not misplaced and not too_low, "a multi-row weapon cannot extend past either grid edge")
	actor.inventory.loaded = 3
	arena._begin_reload(actor)
	var gun := items[slot]
	var dropped := arena.next_pickup
	arena._inventory_action(actor, gun.z, Inventory.DROP)
	arena._inventory_action(actor, gun.z, Inventory.DROP)
	check(actor.weapon == Arena.Attack.NONE and actor.reload_until == 0 and arena.pickups.size() == 1
		and arena.pickups[dropped][2] == 3, "dropping the gun cancels its reload and preserves its load once")
	var released: Vector3 = arena.pickups[dropped][0]
	var rotation: Quaternion = arena.pickups[dropped][3]
	await frames(45)
	arena.tick()
	var landed: Vector3 = arena.pickups[dropped][0]
	check(landed.y > 0.0 and landed.y < 0.2 and released.y - landed.y > 0.5
		and not rotation.is_equal_approx(arena.pickups[dropped][3]),
		"a dropped weapon tumbles under gravity and lands on the map")
	var before := arena.next_effect
	arena.attack(1, shotgun)
	check(actor.weapon == Arena.Attack.NONE and arena.next_effect == before,
		"a forged attack cannot equip or fire a dropped weapon")
	arena._select_weapon(actor, Arena.Attack.REVOLVER)
	var direction := actor.motor.eye_position().direction_to(arena.pickups[dropped][0])
	actor.pitch = asin(direction.y)
	actor.yaw = atan2(-direction.x, -direction.z)
	arena._collect_item(1, actor)
	check(not arena.dropped_bodies.has(dropped), "collecting a dropped weapon removes its physics body")
	slot = Inventory.weapon_slot(items, shotgun)
	check(slot >= 0 and items[slot].y == 3 and items[slot].z != gun.z
		and actor.weapon == Arena.Attack.REVOLVER, "a retrieved gun keeps its load and receives a fresh ID in storage")
	arena._inventory_action(actor, gun.z, Inventory.DROP)
	check(arena.pickups.is_empty(), "an old drop request cannot remove the retrieved gun")
	arena._inventory_action(actor, items[slot].z, Inventory.DROP)
	check(actor.weapon == Arena.Attack.REVOLVER and Inventory.weapon_slot(items, shotgun) < 0,
		"dropping a stowed weapon leaves the held one alone")
	check(actor.inventory.add_weapon(initial.x, 1), "a second gun of the same kind can be stored")
	var other := -1
	for cell in items:
		if cell != revolver_slot and items[cell].x == initial.x:
			other = cell
	arena._inventory_action(actor, items[other].z, Inventory.EQUIP)
	check(actor.inventory.loaded == 1 and items[revolver_slot] == initial, "identical guns retain independent loads")
	var equipped := actor.inventory.equipped_id
	arena._inventory_action(actor, equipped, other + 1)
	check(Inventory.slot_of(items, equipped) == other + 1 and actor.inventory.loaded == 1,
		"moving an equipped weapon preserves its ID and loaded rounds")
	actor.inventory.add(Inventory.Ammo.SHELL, 1000)
	arena._collect_item(1, actor)
	check(arena.pickups.size() == 1 and Inventory.space_for(items, gun.x) < 0, "a full grid leaves a weapon on the ground")
	arena.queue_free()


func _fire_intervals() -> void:
	await frames(1)
	var arena := Arena.new()
	root.add_child(arena)
	arena.add_actor(1, Arena.Kind.PLAYER, Vector3(14, 0.87, 6))
	await frames(2)
	var actor := arena.actors[1]
	for gun in [Arena.Attack.REVOLVER, Arena.Attack.SHOTGUN, Arena.Attack.CROSSBOW, Arena.Attack.MELEE]:
		arena.attack(1, gun)
		var fired := actor.shot_tick
		var delay := 30 if gun == Arena.Attack.MELEE else 45
		check(fired == arena.tick_number and actor.weapon == gun, "weapon %d is initially ready" % gun)
		arena._select_weapon(actor, Arena.Attack.SHOTGUN if gun == Arena.Attack.REVOLVER else Arena.Attack.REVOLVER)
		for i in delay - 1:
			arena.tick()
			arena.attack(1, gun)
		check(actor.shot_tick == fired, "switching and repeated presses cannot bypass weapon %d recovery" % gun)
		arena.tick()
		arena.attack(1, gun)
		check(actor.shot_tick == fired + delay, "weapon %d fires on its first ready tick" % gun)
		if gun != Arena.Attack.MELEE:
			check(actor.inventory.loaded == Arena.AMMO_CAPACITY[gun] - 2, "only accepted shots use ammo")
	arena.add_actor(2, Arena.Kind.PLAYER, Vector3(14, 0.87, 4.6))
	await frames(2)
	for i in 30:
		arena.tick()
	arena.attack(1, Arena.Attack.MELEE)
	check(arena.actors[2].health < Arena.MAX_HEALTH and actor.ready_at[Arena.Attack.MELEE] == arena.tick_number + 15,
		"a crowbar hit recovers in a quarter second")
	check(Arena.RELOAD_TICKS[Arena.Attack.REVOLVER] == 120 and Arena.RELOAD_TICKS[Arena.Attack.CROSSBOW] == 270
		and Arena.SHOTGUN_RELOAD_TICKS[Arena.ShotgunReload.INSERT] == 30, "reload delays use Half-Life timings at 60 Hz")
	arena.queue_free()


func _clear_ammo(inventory: Inventory) -> void:
	for slot in inventory.stacks.keys():
		if not Inventory.weapon_type(inventory.stacks[slot].x):
			inventory.stacks.erase(slot)


func _reloads() -> void:
	var arena := Arena.new()
	root.add_child(arena)
	arena.add_actor(1, Arena.Kind.PLAYER, Vector3(14, 0.87, 6))
	await frames(2)
	var actor := arena.actors[1]
	var revolver := Arena.Attack.REVOLVER
	var crossbow := Arena.Attack.CROSSBOW
	var melee := Arena.Attack.MELEE
	var send := func(seq: int, selected: int, fire: int, reload_press: bool, unload_press := false):
		var input := Command.make(seq, Vector2.ZERO, 0.0, 0.0, false, fire, false, false,
			selected, false, reload_press, unload_press)
		arena.submit(1, input)
		arena.submit(1, input)
		arena.tick()

	send.call(1, revolver, Arena.Attack.NONE, true)
	check(actor.reload_until == 0, "reloading a full weapon leaves it ready")
	arena._select_weapon(actor, crossbow)
	actor.inventory.loaded = 1
	send.call(2, crossbow, crossbow, false)
	var effect := arena.next_effect
	var shot_tick := actor.shot_tick
	send.call(3, crossbow, crossbow, false)
	check(effect == 2 and arena.next_effect == effect and actor.shot_tick == shot_tick
		and actor.inventory.loaded == 0 and Inventory.loaded_rounds(actor.inventory.stacks, revolver) == Arena.AMMO_CAPACITY[revolver],
		"the crossbow stays empty after a dry press and other weapons retain their ammo")

	send.call(4, crossbow, crossbow, true)
	var deadline := actor.reload_until
	check(deadline == arena.tick_number + Arena.RELOAD_TICKS[crossbow] and arena.next_effect == effect,
		"reload starts a full tick duration and blocks fire on the same tick")
	send.call(5, crossbow, crossbow, true)
	while arena.tick_number < deadline - 1:
		arena.tick()
	check(actor.reload_until == deadline and actor.inventory.loaded == 0 and arena.next_effect == effect,
		"another press neither fires nor extends a reload")
	send.call(6, crossbow, crossbow, false)
	check(actor.reload_until == 0 and arena.next_effect == effect + 1 and actor.inventory.loaded == 3,
		"the weapon can fire on its reload completion tick")

	actor.inventory.add(Inventory.Ammo.BALL, 1)
	send.call(7, crossbow, Arena.Attack.NONE, true)
	send.call(8, melee, melee, true)
	check(actor.reload_until == 0 and Inventory.loaded_rounds(actor.inventory.stacks, crossbow) == 3 and arena.next_effect == effect + 2,
		"switching cancels the unfinished reload and melee still swings")
	send.call(9, crossbow, Arena.Attack.NONE, true)
	check(actor.reload_until > arena.tick_number, "switching back allows another reload")
	var life := actor.life
	arena._eliminate(actor)
	check(actor.reload_until == 0, "death clears the active reload")
	for i in Arena.RESPAWN_TICKS:
		arena.tick()
	check(actor.life == life + 1 and actor.weapon == revolver, "respawn equips the starter revolver")
	for slot in range(1, 5):
		check(Inventory.loaded_rounds(actor.inventory.stacks, slot) == Arena.AMMO_CAPACITY[slot],
			"respawning restores each weapon's loaded ammo")
	_clear_ammo(actor.inventory)
	var shell := Inventory.Ammo.SHELL
	actor.inventory.add(shell, Inventory.STACK_LIMIT[shell] * (Inventory.CELLS >> 1))
	var sound_id := arena.next_sound
	send.call(10, crossbow, Arena.Attack.NONE, false, true)
	check(actor.inventory.loaded == 5 and Inventory.count(actor.inventory.stacks, Inventory.Ammo.BALL) == 0
		and arena.next_sound == sound_id, "an unload with no room keeps the rounds and plays no pickup sound")
	_clear_ammo(actor.inventory)
	arena._select_weapon(actor, revolver)
	actor.inventory.loaded = 0
	send.call(11, revolver, Arena.Attack.NONE, true)
	check(actor.reload_until == 0, "a gun cannot start a reload with no compatible rounds")
	var cartridge := Inventory.Ammo.CARTRIDGE
	actor.inventory.add(cartridge, 2)
	send.call(12, revolver, Arena.Attack.NONE, true)
	for i in Arena.RELOAD_TICKS[revolver]:
		arena.tick()
	check(actor.inventory.loaded == 2 and Inventory.count(actor.inventory.stacks, cartridge) == 0,
		"a reload uses the remaining inventory ammo even when it cannot fill the weapon")
	arena.queue_free()


func _shotgun_reload() -> void:
	await frames(1)
	var arena := Arena.new()
	root.add_child(arena)
	arena.add_actor(1, Arena.Kind.PLAYER, Vector3(10, 0.87, 6))
	await frames(2)
	var actor := arena.actors[1]
	var gun := Arena.Attack.SHOTGUN
	var shell := Inventory.Ammo.SHELL
	var start: int = Arena.SHOTGUN_RELOAD_TICKS[Arena.ShotgunReload.START]
	var insert: int = Arena.SHOTGUN_RELOAD_TICKS[Arena.ShotgunReload.INSERT]
	var pump: int = Arena.SHOTGUN_RELOAD_TICKS[Arena.ShotgunReload.PUMP]
	var send := func(reload_press := false, fire := false, unload := false):
		var command := Command.make(actor.ack + 1, Vector2.ZERO, 0, 0, false, gun if fire else 0,
			false, false, gun, false, reload_press, unload)
		arena.submit(1, command)
		arena.submit(1, command)
		arena.tick()
	var advance := func(ticks: int):
		for i in ticks:
			arena.tick()
	var reserve := func(): return Inventory.count(actor.inventory.stacks, shell)
	arena._select_weapon(actor, gun)
	actor.inventory.loaded = 0
	_clear_ammo(actor.inventory)
	actor.inventory.add(shell, 3)
	send.call(true)
	var deadline := actor.reload_until
	send.call(true, true)
	check(actor.shotgun_reload == Arena.ShotgunReload.START and actor.reload_until == deadline
		and actor.shot_tick == -1, "a repeated reload or dry fire leaves the empty shotgun reload running")
	advance.call(start - 1)
	check(actor.shotgun_reload == Arena.ShotgunReload.INSERT and actor.inventory.loaded == 0
		and reserve.call() == 3, "opening the shotgun does not spend a shell")
	advance.call(insert - 1)
	check(actor.inventory.loaded == 0 and reserve.call() == 3, "the shell stays in reserve through the insertion")
	arena.tick()
	check(actor.inventory.loaded == 1 and reserve.call() == 2 and actor.reload_until == arena.tick_number + insert,
		"one shell transfers per insertion, including ticks without input")
	advance.call(insert - 1)
	send.call(false, true)
	check(actor.inventory.loaded == 1 and reserve.call() == 1 and actor.reload_until == 0
		and arena.projectiles.size() == Arena.PELLET_COUNT,
		"fire on the next insertion tick keeps the first shell and spends the second on one volley")
	advance.call(insert)
	check(actor.inventory.loaded == 1 and reserve.call() == 1, "firing leaves no pending shell transfer")
	send.call(true)
	check(actor.reload_queued and actor.reload_until == 0, "a tap during recoil waits until the shotgun can reload")
	advance.call(Arena.ATTACK_TICKS[gun] - insert - 1 + start + insert)
	check(actor.shotgun_reload == Arena.ShotgunReload.PUMP and actor.inventory.loaded == 2
		and reserve.call() == 0, "running out of shells starts the finishing pump with a partial tube")
	send.call(false, true)
	check(actor.reload_until == 0 and actor.inventory.loaded == 1, "a shot can interrupt the final pump")
	advance.call(Arena.ATTACK_TICKS[gun])
	actor.inventory.add(shell, 8)
	send.call(true)
	advance.call(start + insert + 1)
	arena.submit(1, Command.make(actor.ack + 1, Vector2.ZERO, 0, 0, false, 0, false, false, Arena.Attack.REVOLVER))
	advance.call(insert)
	check(Inventory.loaded_rounds(actor.inventory.stacks, gun) == 2 and reserve.call() == 7 and actor.shotgun_reload == Arena.ShotgunReload.NONE,
		"switching keeps finished insertions and cancels the pending one")
	send.call(true)
	advance.call(start + insert * 6)
	check(actor.inventory.loaded == 8 and reserve.call() == 1 and actor.shotgun_reload == Arena.ShotgunReload.PUMP,
		"a full tube starts one pump without taking an extra shell")
	advance.call(pump)
	var sound_id := arena.next_sound
	send.call(false, false, true)
	check(actor.inventory.loaded == 0 and reserve.call() == 9 and arena.next_sound == sound_id + 1
		and arena.sound_events.back()[2] == Arena.Cue.PICKUP, "unloading returns every inserted shell and emits one pickup cue")
	send.call(false, false, true)
	check(arena.next_sound == sound_id + 1, "unloading an empty chamber is silent")
	send.call(true)
	advance.call(start)
	actor.inventory.take(shell, 9)
	advance.call(insert + pump)
	check(actor.reload_until == 0 and actor.inventory.loaded == 0, "removing the reserve mid-insertion creates no ammo")
	arena.queue_free()


func _sprint_combat() -> void:
	var arena := Arena.new()
	root.add_child(arena)
	arena.add_actor(1, Arena.Kind.PLAYER, Vector3(10, 0.87, 6))
	await frames(2)
	arena.tick()
	var actor := arena.actors[1]
	var send := func(axis: Vector2, fire := 0, reload_press := false, crouch := false):
		arena.submit(1, Command.make(actor.ack + 1, axis, 0, 0, false, fire, false, crouch, 0, true, reload_press))
		arena.tick()
	var revolver := Arena.Attack.REVOLVER
	var revolver_rounds: int = Arena.AMMO_CAPACITY[revolver] - 1
	actor.inventory.loaded = revolver_rounds
	var effect := arena.next_effect
	send.call(Vector2.ZERO, 0, true)
	var deadline := actor.reload_until
	send.call(Vector2.ZERO)
	check(not actor.motor.sprinting and deadline > 0 and actor.reload_until == deadline,
		"holding sprint without movement allows a reload to start and continue")

	while arena.tick_number < deadline - 1:
		arena.tick()
	send.call(Vector2.UP, revolver, true)
	check(actor.motor.sprinting and actor.reload_until == 0 and actor.inventory.loaded == revolver_rounds
		and arena.next_effect == effect, "moving with sprint interrupts a reload on its deadline and blocks fire")
	var saved := actor.motor.save_state()
	actor.motor.coast(arena.pad)
	actor.motor.restore(saved)
	check(actor.motor.sprinting, "sprint state survives the snapshot used for movement replay")

	for slot in [Arena.Attack.SHOTGUN, Arena.Attack.CROSSBOW]:
		arena._select_weapon(actor, slot)
		var expected_loaded: int = Arena.AMMO_CAPACITY[slot] - 1
		actor.inventory.loaded = expected_loaded
		send.call(Vector2.UP, slot, true)
		check(actor.motor.sprinting and actor.reload_until == 0 and not actor.reload_queued
			and actor.inventory.loaded == expected_loaded and arena.next_effect == effect,
			"sprinting blocks shooting and reloading slot %d" % slot)
	send.call(Vector2.UP, Arena.Attack.MELEE)
	check(actor.motor.sprinting and actor.weapon == Arena.Attack.MELEE and arena.next_effect == effect + 1,
		"melee swings while sprinting")

	arena._select_weapon(actor, Arena.Attack.SHOTGUN)
	send.call(Vector2.UP, 0, true, true)
	check(not actor.motor.sprinting and actor.shotgun_reload == Arena.ShotgunReload.START,
		"crouching takes priority and allows a reload even with sprint and movement held")
	actor.inventory.loaded -= 1
	var first_shell: int = (Arena.SHOTGUN_RELOAD_TICKS[Arena.ShotgunReload.START]
		+ Arena.SHOTGUN_RELOAD_TICKS[Arena.ShotgunReload.INSERT])
	for i in first_shell:
		arena.tick()
	var loaded := actor.inventory.loaded
	var reserve := Inventory.count(actor.inventory.stacks, Inventory.Ammo.SHELL)
	send.call(Vector2.UP)
	arena.tick()
	check(actor.shotgun_reload == Arena.ShotgunReload.NONE and actor.reload_until == 0
		and actor.inventory.loaded == loaded and Inventory.count(actor.inventory.stacks, Inventory.Ammo.SHELL) == reserve,
		"sprint cancels a shotgun reload, preserves inserted shells and leaves it stopped after sprint")
	arena.queue_free()


func _ground_ammo() -> void:
	var arena := Arena.new()
	root.add_child(arena)
	arena.add_actor(1, Arena.Kind.PLAYER, Vector3(19, 0.87, -15.95))
	await frames(2)
	arena.tick()
	check(arena.pickups.size() == 8, "the Test Arena places ammo and a medkit at each supply site")
	arena.pickups.clear()
	var actor := arena.actors[1]
	var ammo := Inventory.Ammo.BALL
	var blocked := Vector3(19, 0.1, -17.8)
	var box_id := arena.next_pickup
	arena._add_pickup(blocked, ammo, 4)
	var pitch := actor.motor.eye_position().direction_to(blocked).angle_to(Vector3.FORWARD)
	arena.submit(1, Command.make(1, Vector2.ZERO, 0.0, -pitch, false, 0, false, false, 0, false, false, false, true))
	arena.tick()
	check(arena.pickups.get(box_id, [null, null, 0])[2] == 4, "cover blocks interaction with an aimed ammo box in reach")

	var open := Vector3(14, 0.1, 4)
	actor.motor.reset(Vector3(14, 0.87, 6))
	arena.pickups[box_id] = [open, ammo, 4]
	_clear_ammo(actor.inventory)
	actor.inventory.add(ammo, Inventory.STACK_LIMIT[ammo] - 2)
	var shell := Inventory.Ammo.SHELL
	actor.inventory.add(shell, Inventory.STACK_LIMIT[shell] * ((Inventory.CELLS >> 1) - 1))
	pitch = actor.motor.eye_position().direction_to(open).angle_to(Vector3.FORWARD)
	arena.submit(1, Command.make(2, Vector2.ZERO, 0.0, -pitch, false, 0, false, false, 0, false, false, false, true))
	arena.tick()
	check(Inventory.count(actor.inventory.stacks, ammo) == Inventory.STACK_LIMIT[ammo]
		and arena.pickups.get(box_id, [null, null, 0])[2] == 2,
		"a partial pickup fills its stack and leaves the overflow on the ground")
	arena.queue_free()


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
	check(ui.bindings.values.reload == [KEY_R, 0] and ui.bindings.values.heal == [KEY_V, 0],
		"older bindings gain the default reload and medkit keys")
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
	check(ui.half_life_input.button_pressed, "older view settings enable local Half-Life art by default")
	ui.half_life_input.button_pressed = false
	check(ui.default_fov_input.value == 95.0 and ui.zoom_fov_input.value == 25.0
		and ui.jump_effect_input.value == 40.0 and ui.land_effect_input.value == 40.0,
		"older view settings keep their FOV and get the softer camera defaults")
	ui.default_fov_input.value = 100.0
	ui.zoom_fov_input.value = 32.5
	ui.jump_effect_input.value = 0.0
	ui.land_effect_input.value = 65.0
	ui.volume_inputs["Master"].value = 50.0
	ui.volume_inputs["Effects"].value = 0.0
	ui.volume_inputs["Ambience"].value = 25.0
	DirAccess.make_dir_recursive_absolute("user://fake_install/valve/models")
	var install := ProjectSettings.globalize_path("user://fake_install")
	ui.half_life_dialog.dir_selected.emit(install)
	_press(ui, "Apply")
	var view := ViewSettings.new()
	view.load_saved()
	check(not view.use_half_life and not ui.half_life, "disabling Half-Life art applies and persists")
	check(view.half_life_path == install, "the selected Half-Life folder persists locally")
	check(view.volumes == {"Master": 50.0, "Effects": 0.0, "Ambience": 25.0}
		and is_equal_approx(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Master")), linear_to_db(0.5))
		and AudioServer.is_bus_mute(AudioServer.get_bus_index("Effects"))
		and is_equal_approx(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Ambience")), -13.0 + linear_to_db(0.25)),
		"each saved volume applies independently and preserves the ambience trim")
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
	ui._choose_weapon(Arena.Attack.SHOTGUN)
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
