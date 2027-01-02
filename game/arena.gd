extends Node3D

const Motor = preload("res://game/motor.gd")
const Map = preload("res://game/test_map.gd")
const Weapon = preload("res://game/weapon.gd")
const Command = preload("res://game/command.gd")
const Inventory = preload("res://game/inventory.gd")
const AlderLanding = preload("res://game/maps/alder_landing.gd")
const Parish = preload("res://game/maps/undead_parish.gd")
const Fortress = preload("res://game/maps/elven_fortress.gd")
const RuntimeRegion = preload("res://game/maps/runtime_region.gd")
const CarmickMission = preload("res://game/maps/carmick_mission.gd")
const FortressMission = preload("res://game/maps/fortress_mission.gd")
const Mob = preload("res://game/mob.gd")
const CrowdDirector = preload("res://game/crowd_director.gd")

enum Kind { PLAYER, MELEE_AI, RANGED_AI }
enum Attack { NONE, REVOLVER, SHOTGUN, MELEE, CROSSBOW, BOW }
enum ShotgunReload { NONE, START, INSERT, PUMP }
enum Cue { REVOLVER, SHOTGUN, SWING, BOW, BODY_HIT, WORLD_HIT, PICKUP, MELEE_CONTACT, HEAL }
enum MapId { TEST, CARMICK, ALDER_LANDING, UNDEAD_PARISH, ELVEN_FORTRESS }

const CARMICK_SPAWNS := [
	Vector3(-50, 2.39, -35), Vector3(9, 2.39, -35),
	Vector3(-50, 2.39, 57), Vector3(-12, 2.39, 57),
	Vector3(-67, 2.39, -19), Vector3(-67, 2.39, 40),
	Vector3(25, 2.39, -19), Vector3(25, 2.39, 21),
]
const REVOLVER_DAMAGE := 28
const REVOLVER_MOB_DAMAGE := 50
const MOB_MELEE_DAMAGE := 22
const DAMAGE := [0, REVOLVER_DAMAGE, 6, REVOLVER_DAMAGE, 32, 36]
const MOB_DAMAGE := {
	Attack.REVOLVER: REVOLVER_MOB_DAMAGE, Attack.SHOTGUN: 25,
	Attack.MELEE: REVOLVER_MOB_DAMAGE, Attack.CROSSBOW: 100,
}
const AMMO_CAPACITY := [0, 6, 8, 0, 5, 0]
const AMMO_TYPE := [Inventory.Ammo.NONE, Inventory.Ammo.CARTRIDGE, Inventory.Ammo.SHELL,
	Inventory.Ammo.NONE, Inventory.Ammo.BALL, Inventory.Ammo.NONE]
# Half-Life primary fire and reload delays, in 60 Hz simulation ticks.
const ATTACK_TICKS := [0, 45, 45, 30, 45, 0]
const MELEE_CONTACT_TICKS := 15
const RELOAD_TICKS := [0, 120, 0, 0, 270, 0]
# The shotgun lowers for 0.6 s, but its first insert waits for the 1 s attack lock.
# The finishing pump is interruptible as soon as the last shell is in.
const SHOTGUN_RELOAD_TICKS := [0, 60, 30, 46]
const PICKUP_REACH := 3.0
const PICKUP_AIM := 0.89
const PICKUP_HEIGHT := 0.10
const DROP_LAYER := 4
const BOX_SIZE := Vector3(0.42, 0.19, 0.26)
const MAX_PICKUPS := 256
const PELLET_COUNT := 6
const PELLET_ANGLE := deg_to_rad(2.2)
const REVOLVER_SPEED := 225.0
const SHOTGUN_SPEED := 265.0
const CROSSBOW_SPEED := 28.0
const CROSSBOW_RADIUS := 0.04
const ARROW_SPEED := 43.0
const ARROW_RADIUS := 0.12
const ARROW_DRAG := 0.008
const ARROW_LIFETIME_TICKS := 180
const ARROW_CLEARANCE_STEP_TICKS := 4
const ARROW_CLEARANCE_MARGIN := 0.01
const FIXTURE_AGGRO_RANGE := 17.0
const RANGED_ATTACK_RANGE := 20.0
const BOW_STANDOFF := 5.0
# 30 fps bow shot. Release at frame 51, recovery ends at frame 80.
const BOW_WINDUP_TICKS := 102
const MELEE_SLOTS := 8
const MELEE_SLOT_RADIUS := 1.4
const RANGED_COOLDOWN_TICKS := 58
const MELEE_TRACE_LENGTH := 2.05
const PROJECTILE_GRAVITY := Vector3(0, -9.81, 0)
const PROJECTILE_DRAG := [0.0, 0.0015, 0.009, 0.0, 0.012, ARROW_DRAG]
const PROJECTILE_SPEED := [0.0, REVOLVER_SPEED, SHOTGUN_SPEED, 0.0, CROSSBOW_SPEED, ARROW_SPEED]
const MAX_HEALTH := 100
const MOB_HEALTH := {Kind.MELEE_AI: 100, Kind.RANGED_AI: 50}
const MEDKIT_HEAL := 25
const MOB_STEP_HEIGHT := 0.55
const RESPAWN_TICKS := 120
const MAX_PROJECTILES := 256
const MAX_HITMARKS := 96
const HITMARK_TICKS := 20 * 60
const SNAPSHOT_INTERVAL := 3
const RECOVERY_COMMANDS := 3
const ATTACK_CUES := {
	Attack.REVOLVER: Cue.REVOLVER, Attack.SHOTGUN: Cue.SHOTGUN,
	Attack.CROSSBOW: Cue.BOW, Attack.BOW: Cue.BOW,
}
const SOUND_HISTORY_TICKS := 12
const MAX_SOUND_EVENTS := 96


class Actor:
	var motor: Motor
	var kind: int
	var spawn: Vector3
	var ack := 0
	var last_command_tick := 0
	var last_command_ms := Time.get_ticks_msec()
	var newest := 0
	var pending := {}
	var missing_ticks := 0
	var health := 0
	var damage_from := Vector3.ZERO
	var damage_tick := -1
	var respawn_at := 0
	var life := 0
	var death: Array = []
	var next_attack := 0
	var shot_tick := -1
	var shot_weapon := Attack.NONE
	var yaw := 0.0
	var pitch := 0.0
	var inventory: Inventory
	var weapon := Attack.NONE:
		get:
			return inventory.weapon as Attack if inventory else weapon
	var ready_at := PackedInt32Array()
	var reload_queued := false
	var reload_until := 0
	var shotgun_reload := ShotgunReload.NONE
	var nav: Mob
	var home_region := -1
	var npc_template := 0

	func cancel_reload() -> void:
		reload_queued = false
		reload_until = 0
		shotgun_reload = ShotgunReload.NONE


class AttackTrace:
	var muzzle: Vector3
	var end: Vector3
	var hit: Dictionary


class PelletImpacts:
	var targets := {}


class Projectile:
	var weapon: int
	var source: int
	var origin: Vector3
	var position: Vector3
	var velocity: Vector3
	var birth_tick: int
	var expiry_tick: int
	var pellet_impacts: PelletImpacts


var actors: Dictionary[int, Actor] = {}
var projectiles: Dictionary[int, Projectile] = {}
var pickups: Dictionary[int, Array] = {}
var dropped_bodies: Dictionary[int, RigidBody3D] = {}
var next_pickup := 1
var supplies_placed := false
var traces := {}
var hitmarks: Dictionary[int, Array] = {}
var tick_number := 0
var next_effect := 1
var sound_events: Array[Array] = []
var next_sound := 1
var spawn_probe := PhysicsShapeQueryParameters3D.new()
var map_id := MapId.TEST
var dedicated := false
var predicting := false
var map_loaded := true
var pad := Map.PAD
var mission: CarmickMission
var navigation_region: NavigationRegion3D
var crowd_director := CrowdDirector.new()
var crowd_director_enabled := true
var profile_mob_paths := false
var mob_side_probe := PhysicsShapeQueryParameters3D.new()
var arrow_probe := PhysicsShapeQueryParameters3D.new()
var crossbow_ball := SphereShape3D.new()


static func player_spawns(id: MapId) -> Array:
	match id:
		MapId.CARMICK:
			return CARMICK_SPAWNS
		MapId.ALDER_LANDING:
			return AlderLanding.PLAYER_SPAWNS
		MapId.UNDEAD_PARISH:
			return Parish.PLAYER_SPAWNS
		MapId.ELVEN_FORTRESS:
			return Fortress.PLAYER_SPAWNS
	return Map.PLAYER_SPAWNS


func player_spawn_slot(reserved: Array) -> int:
	var spawns := player_spawns(map_id)
	var available: Array[int] = []
	for slot in spawns.size():
		if not reserved.has(slot):
			available.append(slot)
	if available.is_empty():
		return -1
	if mission:
		available.shuffle()
		for slot in available:
			if _spawn_clear(spawns[slot], Motor.ACTOR_LAYER):
				return slot
	return available[0]


static func map_available(id: MapId) -> bool:
	match id:
		MapId.TEST, MapId.CARMICK:
			return true
		MapId.ALDER_LANDING:
			return AlderLanding.available()
		MapId.UNDEAD_PARISH:
			return Parish.available()
		MapId.ELVEN_FORTRESS:
			return Fortress.available()
	return false


static func install_message(id: MapId) -> String:
	match id:
		MapId.ALDER_LANDING:
			return AlderLanding.INSTALL_MESSAGE
		MapId.UNDEAD_PARISH:
			return Parish.INSTALL_MESSAGE
		MapId.ELVEN_FORTRESS:
			return Fortress.INSTALL_MESSAGE
	return "The server is running an unknown map."


func _ready() -> void:
	var spawn_box := BoxShape3D.new()
	spawn_box.size = Vector3(Motor.BODY_WIDTH, Motor.STANDING_HEIGHT, Motor.BODY_WIDTH)
	spawn_probe.shape = spawn_box
	spawn_probe.collision_mask = Motor.ACTOR_LAYER
	_load_map()
	var arrow_shape := SphereShape3D.new()
	arrow_shape.radius = ARROW_RADIUS
	arrow_probe.shape = arrow_shape
	arrow_probe.collision_mask = Motor.WORLD_LAYER
	crossbow_ball.radius = CROSSBOW_RADIUS
	if map_id != MapId.TEST or navigation_region:
		pad = AABB()


func _load_map() -> void:
	match map_id:
		MapId.CARMICK:
			navigation_region = preload("res://game/maps/carmick.tscn").instantiate()
		MapId.UNDEAD_PARISH:
			navigation_region = preload("res://game/maps/undead_parish.tscn").instantiate()
		MapId.ELVEN_FORTRESS:
			navigation_region = preload("res://game/maps/elven_fortress.tscn").instantiate()
		MapId.ALDER_LANDING:
			add_child(preload("res://game/maps/alder_landing.tscn").instantiate())
		_:
			add_child(preload("res://game/test_map.tscn").instantiate())
	if navigation_region is RuntimeRegion:
		var render := not dedicated and DisplayServer.get_name() != "headless"
		if not navigation_region.prepare(render, not predicting):
			navigation_region.free()
			map_loaded = false
			return
	if navigation_region:
		add_child(navigation_region)
		mission = navigation_region.get_node("SpawnerController")


func spawn_bots() -> void:
	if mission:
		return
	if map_id == MapId.ALDER_LANDING:
		add_actor(-1, Kind.MELEE_AI, Vector3(31.1, 1.18, -7.5))
		add_actor(-2, Kind.RANGED_AI, Vector3(-36.6, 2.89, 51.8))
	else:
		add_actor(-1, Kind.MELEE_AI, Map.MELEE_SPAWN)
		add_actor(-2, Kind.RANGED_AI, Map.RANGED_SPAWN)


func add_actor(id: int, kind: int, spawn: Vector3, npc_template := 0) -> void:
	var actor := Actor.new()
	actor.spawn = spawn
	actor.kind = kind
	actor.npc_template = npc_template
	if kind != Kind.PLAYER and mission is FortressMission:
		actor.home_region = mission.region_at(to_global(spawn))
	actor.last_command_tick = tick_number
	if kind == Kind.PLAYER:
		actor.inventory = Inventory.new()
	elif kind == Kind.RANGED_AI:
		actor.weapon = Attack.BOW
	elif kind == Kind.MELEE_AI:
		actor.weapon = Attack.MELEE
	actor.motor = Motor.new()
	if kind != Kind.PLAYER:
		actor.motor.ai_controlled = true
		actor.motor.step_height = MOB_STEP_HEIGHT
	add_child(actor.motor)
	if actor.home_region >= 0:
		actor.motor.collision_mask |= FortressMission.MOB_BOUNDARY_LAYER
	actor.motor.solid_body.set_meta("actor_id", id)
	actors[id] = actor
	if not _try_spawn(actor):
		actor.motor.reset(spawn)
		actor.motor.set_solid(false)
		actor.health = 0
		actor.respawn_at = tick_number


func _try_spawn(actor: Actor) -> bool:
	if not _spawn_clear(actor.spawn, Motor.ACTOR_LAYER, [actor.motor.solid_body.get_rid()]):
		return false
	actor.motor.reset(actor.spawn)
	actor.health = MOB_HEALTH.get(actor.kind, MAX_HEALTH)
	actor.damage_from = Vector3.ZERO
	actor.damage_tick = -1
	actor.motor.set_solid(true)
	actor.life += 1
	actor.death = []
	actor.shot_tick = -1
	actor.shot_weapon = Attack.NONE
	actor.cancel_reload()
	if actor.kind == Kind.PLAYER:
		actor.ready_at.resize(ATTACK_TICKS.size())
		actor.ready_at.fill(0)
		actor.inventory.reset(AMMO_CAPACITY)
	else:
		actor.nav = Mob.new()
		actor.nav.motor = actor.motor
		if navigation_region is RuntimeRegion:
			# Drop tiny turns between stair triangles before the crowd
			# director interprets each pair of corners as a separate lane.
			actor.nav.simplify_epsilon = 0.10
		if map_id == MapId.ELVEN_FORTRESS:
			# The scale of the dungeon can put valid routes beyond the default search budget.
			actor.nav.path_search_max_polygons = Fortress.NAV_SEARCH_POLYGONS
		actor.nav.profile_paths = profile_mob_paths
		actor.next_attack = tick_number
	return true


func _spawn_clear(at: Vector3, mask: int, exclude: Array[RID] = []) -> bool:
	spawn_probe.transform = Transform3D(Basis.IDENTITY, to_global(at))
	spawn_probe.collision_mask = mask
	spawn_probe.exclude = exclude
	return get_world_3d().direct_space_state.intersect_shape(spawn_probe, 1).is_empty()


func remove_actor(id: int) -> void:
	if not actors.has(id):
		return
	if actors[id].nav:
		crowd_director.forget(id)
	remove_child(actors[id].motor)
	actors[id].motor.queue_free()
	actors.erase(id)


func submit(id: int, batch: PackedFloat32Array) -> void:
	if not actors.has(id) or batch.size() > Command.WIDTH * Command.HISTORY or batch.size() % Command.WIDTH != 0:
		return
	var actor := actors[id]
	# Allow a real interruption to advance the sequence, without letting a
	# single bogus future sequence displace the entire live command stream.
	var elapsed := tick_number - actor.last_command_tick
	# Godot can drop physics ticks during a long server stall.
	var real_ticks := floori((Time.get_ticks_msec() - actor.last_command_ms) * 0.001 / Motor.DT)
	var horizon := actor.ack + maxi(elapsed, real_ticks) + Command.WINDOW
	for offset in range(0, batch.size(), Command.WIDTH):
		var command := batch.slice(offset, offset + Command.WIDTH)
		if not Command.valid(command):
			continue
		var seq := int(command[0])
		if seq > actor.ack and seq <= horizon and actor.pending.size() < Command.WINDOW and not actor.pending.has(seq):
			actor.pending[seq] = command
			actor.newest = maxi(actor.newest, seq)


func tick() -> void:
	tick_number += 1
	_sync_drops()
	if not supplies_placed:
		supplies_placed = true
		_place_supplies()
	while not sound_events.is_empty() and tick_number - sound_events.front()[1] >= SOUND_HISTORY_TICKS:
		sound_events.pop_front()
	for id in hitmarks.keys():
		if tick_number - int(hitmarks[id][3]) < HITMARK_TICKS:
			break
		hitmarks.erase(id)
	if mission and mission.phase >= CarmickMission.Phase.VICTORY:
		return
	if crowd_director_enabled:
		crowd_director.begin_tick(tick_number)
		if tick_number % CrowdDirector.CHECK_TICKS == 0:
			var bots: Dictionary[int, Mob] = {}
			for id in actors:
				if actors[id].nav and actors[id].health > 0 and tick_number >= actors[id].nav.stagger_until:
					bots[id] = actors[id].nav
			crowd_director.update(bots, tick_number)
	for id in actors:
		var actor := actors[id]
		if actor.health <= 0 and tick_number >= actor.respawn_at and (
				not mission or (actor.kind == Kind.PLAYER and actor.life == 0)):
			_try_spawn(actor)
		if actor.kind == Kind.PLAYER:
			_player_tick(id, actor)
		elif actor.health > 0:
			_mob_tick(id, actor)
		if actor.health > 0 and actor.motor.position.y < Map.FALL_LIMIT:
			_eliminate(actor)

	for id in projectiles.keys():
		var shot := projectiles[id]
		if tick_number >= shot.expiry_tick:
			projectiles.erase(id)
			continue
		if shot.birth_tick < tick_number:
			_step_projectile(id, shot)
	for id in traces.keys():
		if tick_number >= traces[id][2]:
			traces.erase(id)
	if mission:
		_tick_mission()


func _tick_mission() -> void:
	var players: Array[Vector3] = []
	for actor in actors.values():
		if actor.kind == Kind.PLAYER and actor.health > 0:
			players.append(actor.motor.global_position)
	for wave in mission.waves(players, tick_number):
		_spawn_wave(wave)
	if mission.phase >= CarmickMission.Phase.VICTORY:
		projectiles.clear()
		traces.clear()


func _spawn_wave(wave: CarmickMission.Wave) -> void:
	var closest: Marker3D
	var closest_distance := INF
	for marker: Marker3D in wave.spawners:
		for player in wave.players:
			var distance := marker.global_position.distance_squared_to(player)
			if distance < closest_distance:
				closest = marker
				closest_distance = distance
	var fortress := map_id == MapId.ELVEN_FORTRESS and wave.region >= 0
	var melee_slots := Fortress.Population.MELEE_PER_SPAWN if fortress else CarmickMission.MELEE_PER_SPAWN
	var ranged_slots := Fortress.Population.RANGED_PER_SPAWN if fortress else CarmickMission.RANGED_PER_SPAWN
	var slots_per_spawn := melee_slots + ranged_slots
	var spawn_mask := Motor.SOLID_LAYERS
	if wave.region >= 0:
		spawn_mask |= FortressMission.MOB_BOUNDARY_LAYER
	for marker: Marker3D in wave.spawners:
		if marker == closest:
			continue
		var center := to_local(marker.global_position)
		var candidates: Array[Vector3] = [center]
		for radius in [1.3, 2.7, 4.1]:
			for angle in range(8):
				candidates.append(center + Vector3(radius, 0, 0).rotated(Vector3.UP, angle * TAU / 8.0))
		for slot in slots_per_spawn:
			var id := -1 - (wave.spawner_offset + marker.get_index()) * slots_per_spawn - slot
			if actors.has(id) and actors[id].health > 0:
				continue
			while not candidates.is_empty():
				var at := _wave_spawn_position(candidates.pop_front())
				if at == Vector3.INF or not _spawn_clear(at, spawn_mask):
					continue
				if wave.region >= 0 and mission.region_at(to_global(at)) != wave.region:
					continue
				if actors.has(id):
					actors[id].spawn = at
					_try_spawn(actors[id])
				else:
					var kind := Kind.MELEE_AI if slot < melee_slots else Kind.RANGED_AI
					var template := 0
					if fortress:
						template = Fortress.Population.template(wave.region, marker.get_index(), slot, kind == Kind.RANGED_AI)
					add_actor(id, kind, at, template)
				break


func _wave_spawn_position(near: Vector3) -> Vector3:
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(
		to_global(near + Vector3.UP * 0.45), to_global(near - Vector3.UP * 0.8), Motor.WORLD_LAYER))
	# Keep the wave on the marker's walking level when a ring crosses a floor edge.
	if hit.is_empty() or hit.normal.y < Motor.WALKABLE or absf(hit.position.y - to_global(near).y) > Motor.STEP_HEIGHT:
		return Vector3.INF
	return to_local(hit.position) + Vector3.UP * (Motor.STANDING_HEIGHT * 0.5 + 0.045)


func _player_tick(id: int, actor: Actor) -> void:
	var seq := actor.ack + 1
	if actor.newest - actor.ack > Command.HISTORY:
		# One simulation step per tick means a burst would otherwise add
		# permanent delay. Retain a short buffer for normal packet jitter.
		seq = actor.newest - RECOVERY_COMMANDS + 1
		# Keep recent one-shot actions along with the moves following them.
		for key in actor.pending:
			if key >= seq or key <= actor.newest - Command.HISTORY:
				continue
			var queued: PackedFloat32Array = actor.pending[key]
			if queued[Command.ATTACK] != Attack.NONE or queued[Command.ITEM] > 0 \
					or int(queued[5]) & Command.PRESSED_ACTIONS:
				seq = key
		for stale in actor.pending.keys():
			if stale < seq:
				actor.pending.erase(stale)
	if not actor.pending.has(seq) and not actor.pending.is_empty():
		actor.missing_ticks += 1
		if actor.missing_ticks >= 3:
			seq = int(actor.pending.keys().min())
	var command: PackedFloat32Array = actor.pending.get(seq, PackedFloat32Array())
	if command.is_empty():
		if actor.health > 0:
			actor.motor.coast(pad)
			_tick_reload(actor)
		return
	actor.ack = seq
	actor.last_command_tick = tick_number
	actor.last_command_ms = Time.get_ticks_msec()
	actor.pending.erase(seq)
	actor.missing_ticks = 0
	if actor.health > 0:
		actor.yaw = command[3]
		actor.pitch = command[4]
		actor.motor.apply_command(command, pad)
		_tick_reload(actor)
		var buttons := int(command[5])
		var selected := (buttons >> Command.WEAPON_SHIFT) & Command.WEAPON_MASK
		if selected != Attack.NONE:
			_select_weapon(actor, selected)
		if buttons & Command.INTERACT_PRESSED:
			_collect_item(id, actor)
		if command[Command.ITEM] > 0:
			_inventory_action(actor, int(command[Command.ITEM]), int(command[Command.DESTINATION]))
		if buttons & Command.HEAL_PRESSED and actor.health < MAX_HEALTH and actor.inventory.take(Inventory.MEDKIT, 1) > 0:
			actor.health = mini(MAX_HEALTH, actor.health + MEDKIT_HEAL)
			_sound(Cue.HEAL, actor.motor.position, id)
		if buttons & Command.UNLOAD_PRESSED:
			_unload(id, actor)
		elif buttons & Command.RELOAD_PRESSED:
			_begin_reload(actor)
		attack(id, int(command[Command.ATTACK]))


func _select_weapon(actor: Actor, weapon: int) -> bool:
	if actor.weapon == weapon:
		return true
	var slot := Inventory.weapon_slot(actor.inventory.stacks, weapon)
	if slot < 0:
		return false
	_equip_weapon(actor, actor.inventory.stacks[slot].z)
	return true


func _equip_weapon(actor: Actor, stack_id: int) -> void:
	if actor.inventory.equipped_id != stack_id:
		actor.inventory.equipped_id = stack_id
		actor.cancel_reload()


func _tick_reload(actor: Actor) -> void:
	if actor.motor.sprinting:
		actor.cancel_reload()
		return
	if actor.reload_queued and tick_number >= actor.ready_at[actor.weapon]:
		actor.reload_queued = false
		_begin_reload(actor)
	if actor.reload_until > 0 and tick_number >= actor.reload_until:
		_advance_reload(actor)


func _begin_reload(actor: Actor) -> void:
	var weapon := actor.weapon
	if actor.motor.sprinting or actor.reload_until > 0 or actor.inventory.loaded >= AMMO_CAPACITY[weapon] \
			or Inventory.count(actor.inventory.stacks, AMMO_TYPE[weapon]) == 0:
		return
	if weapon == Attack.SHOTGUN:
		if tick_number < actor.ready_at[weapon]:
			actor.reload_queued = true
			return
		_shotgun_stage(actor, ShotgunReload.START)
	else:
		actor.reload_until = tick_number + RELOAD_TICKS[weapon]


func _shotgun_stage(actor: Actor, stage: ShotgunReload) -> void:
	actor.shotgun_reload = stage
	actor.reload_until = tick_number + SHOTGUN_RELOAD_TICKS[stage]


func _advance_reload(actor: Actor) -> void:
	var weapon := actor.weapon
	var ammo: int = AMMO_TYPE[weapon]
	var needed: int = AMMO_CAPACITY[weapon] - actor.inventory.loaded
	if weapon != Attack.SHOTGUN:
		actor.inventory.loaded += actor.inventory.take(ammo, needed)
		actor.cancel_reload()
		return
	if actor.shotgun_reload == ShotgunReload.PUMP:
		actor.cancel_reload()
		return
	# Check the live inventory at each deadline. The player may have dropped a stack.
	if actor.shotgun_reload == ShotgunReload.INSERT and needed > 0:
		actor.inventory.loaded += actor.inventory.take(ammo, 1)
	if actor.inventory.loaded < AMMO_CAPACITY[weapon] and Inventory.count(actor.inventory.stacks, ammo) > 0:
		_shotgun_stage(actor, ShotgunReload.INSERT)
	else:
		_shotgun_stage(actor, ShotgunReload.PUMP)


func _unload(id: int, actor: Actor) -> void:
	var weapon := actor.weapon
	var rounds := actor.inventory.loaded
	var ammo: int = AMMO_TYPE[weapon]
	if rounds == 0 or Inventory.room_for(actor.inventory.stacks, ammo) < rounds:
		if weapon == Attack.SHOTGUN:
			actor.cancel_reload()
		return
	actor.inventory.add(ammo, rounds)
	actor.inventory.loaded = 0
	actor.cancel_reload()
	_sound(Cue.PICKUP, actor.motor.position, id)


func _place_supplies() -> void:
	var sites := Map.AMMO_SITES if map_id == MapId.TEST else player_spawns(map_id)
	for site: Vector3 in sites:
		for ammo in range(Inventory.Ammo.CARTRIDGE, Inventory.NAMES.size()):
			var offset := Vector3(float(ammo - Inventory.Ammo.SHELL) * 1.05, 0, 0)
			var ground := _ammo_floor(to_global(site + offset), 2.3)
			if ground != Vector3.INF:
				_add_pickup(ground, ammo, Inventory.STACK_LIMIT[ammo])
		var medkit := _ammo_floor(to_global(site + Vector3(0.7, 0, 0.95)), 2.3)
		if medkit != Vector3.INF:
			_add_pickup(medkit, Inventory.MEDKIT, 1)


func _ammo_floor(from: Vector3, depth: float) -> Vector3:
	var ray := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * depth, Motor.WORLD_LAYER)
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty() or hit.normal.y < Motor.WALKABLE:
		return Vector3.INF
	return hit.position + Vector3.UP * PICKUP_HEIGHT


func _add_pickup(at: Vector3, item: int, rounds: int) -> void:
	pickups[next_pickup] = [at, item, rounds]
	next_pickup += 1


static func pickup_target(items: Dictionary, eye: Vector3, direction: Vector3, space: PhysicsDirectSpaceState3D) -> int:
	var best := 0
	var best_score := INF
	for id in items:
		var at: Vector3 = items[id][0]
		var offset := at - eye
		var distance := offset.length()
		if distance > PICKUP_REACH or distance < 0.001:
			continue
		var alignment := direction.dot(offset / distance)
		var score := (1.0 - alignment) * PICKUP_REACH + distance * 0.15
		if alignment < PICKUP_AIM or score >= best_score:
			continue
		var ray := PhysicsRayQueryParameters3D.create(eye, at, Motor.WORLD_LAYER)
		if space.intersect_ray(ray).is_empty():
			best = id
			best_score = score
	return best


func _collect_item(player: int, actor: Actor) -> void:
	var id := pickup_target(pickups, actor.motor.eye_position(), aim(actor.yaw, actor.pitch),
		get_world_3d().direct_space_state)
	if id == 0:
		return
	var pickup := pickups[id]
	var remaining := 0
	if Inventory.weapon_type(pickup[1]):
		if not actor.inventory.add_weapon(pickup[1], pickup[2]):
			return
	else:
		remaining = pickup[2] - actor.inventory.add(pickup[1], pickup[2])
		if remaining == pickup[2]:
			return
	_sound(Cue.PICKUP, pickup[0], player)
	if remaining == 0:
		_remove_pickup(id)
	else:
		pickup[2] = remaining


func _inventory_action(actor: Actor, stack_id: int, destination: int) -> void:
	var slot := Inventory.slot_of(actor.inventory.stacks, stack_id)
	if slot < 0:
		return
	var box := actor.inventory.stacks[slot]
	if destination == Inventory.EQUIP:
		if Inventory.weapon_type(box.x):
			_equip_weapon(actor, box.z)
	elif destination != Inventory.DROP:
		actor.inventory.move_item(slot, destination)
	elif pickups.size() < MAX_PICKUPS and _drop_item(actor, box.x, box.y):
		actor.inventory.stacks.erase(slot)
		if box.z == actor.inventory.equipped_id:
			_equip_weapon(actor, 0)


func _drop_item(actor: Actor, item: int, amount: int) -> bool:
	var shape := BoxShape3D.new()
	shape.size = BOX_SIZE
	match Inventory.weapon_type(item):
		Attack.REVOLVER:
			shape.size = Vector3(0.18, 0.13, 0.35)
		Attack.MELEE, Attack.SHOTGUN:
			shape.size = Vector3(0.21, 0.14, 0.84)
		Attack.CROSSBOW:
			shape.size = Vector3(0.35, 0.2, 0.75)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.collision_mask = Motor.WORLD_LAYER | DROP_LAYER
	var space := get_world_3d().direct_space_state
	var start := actor.motor.eye_position() - Vector3.UP * 0.48
	# Sweep the entire item out of the player's hands, including over ledges.
	# Keep the stack in inventory if there is no room to release it.
	for offset: float in [0.0, -0.6, 0.6, -1.2, 1.2]:
		var facing := Basis(Vector3.UP, actor.yaw + offset)
		query.transform = Transform3D(facing, start)
		query.motion = Vector3.ZERO
		if not space.intersect_shape(query, 1).is_empty():
			continue
		query.motion = -facing.z * 0.6
		if space.cast_motion(query)[0] < 1.0:
			continue
		var body := RigidBody3D.new()
		body.collision_layer = DROP_LAYER
		body.collision_mask = query.collision_mask
		body.continuous_cd = true
		body.transform = Transform3D(facing, start + query.motion)
		body.linear_velocity = actor.motor.velocity - facing.z * 1.55
		body.angular_velocity = facing * Vector3(1.6, 2.0, 0.6)
		var collider := CollisionShape3D.new()
		collider.shape = shape
		body.add_child(collider)
		add_child(body)
		dropped_bodies[next_pickup] = body
		pickups[next_pickup] = [body.position, item, amount, body.quaternion]
		next_pickup += 1
		return true
	return false


func _sync_drops() -> void:
	for id in dropped_bodies.keys():
		var body := dropped_bodies[id]
		if body.position.y < Map.FALL_LIMIT:
			_remove_pickup(id)
			continue
		pickups[id][0] = body.position
		pickups[id][3] = body.quaternion


func _remove_pickup(id: int) -> void:
	pickups.erase(id)
	if dropped_bodies.has(id):
		var body := dropped_bodies[id]
		body.collision_layer = 0
		body.collision_mask = 0
		body.queue_free()
		dropped_bodies.erase(id)


func _mob_tick(id: int, actor: Actor) -> void:
	var nav := actor.nav
	nav.stagger_damage = maxi(0, nav.stagger_damage - MOB_HEALTH[actor.kind])
	if tick_number < nav.stagger_until:
		actor.motor.coast(AABB())
		return
	var target := _mob_target(actor)
	nav.track(target.motor.solid_body.get_meta("actor_id") if target else 0)
	if not target:
		nav.heading = Vector3.ZERO
		actor.motor.coast(pad)
		return

	var group := crowd_director.groups.get(id) as CrowdDirector.Group if crowd_director_enabled else null
	if group and group.leader != id and _yield_to_leader(actor, actors[group.leader].nav, group.heading):
		nav.windup_until = 0
		return
	if actor.kind == Kind.RANGED_AI:
		var clear_exit := crowd_director_enabled and crowd_director.exiting.has(id) \
			and actor.motor.position.distance_squared_to(target.motor.position) > BOW_STANDOFF ** 2
		if not clear_exit and _mob_archer_tick(id, actor, target):
			return
		nav.bow_side = 0.0
	elif _mob_melee(id, actor, target):
		nav.heading = Vector3.ZERO
		actor.motor.coast(pad)
		return

	nav.windup_until = 0
	var map := navigation_region.get_navigation_map() if navigation_region else RID()
	if map.is_valid() and NavigationServer3D.map_get_iteration_id(map) == 0:
		actor.motor.coast(pad)
		return
	var goal := Mob.feet(target.motor)
	if actor.kind == Kind.MELEE_AI:
		goal = _mob_melee_goal(actor, target)
	if goal == Vector3.INF:
		nav.heading = Vector3.ZERO
		actor.motor.coast(pad)
		return
	var take_path_turn := crowd_director.take_path_turn.bind(tick_number, id) if crowd_director_enabled else Callable()
	var heading := nav.chase(map, Mob.feet(actor.motor), goal, tick_number, take_path_turn)
	nav.heading = heading.normalized()
	if actor.motor.grounded and not heading.is_zero_approx():
		if crowd_director_enabled and nav.corner + 1 < nav.path.size() \
				and crowd_director.waiting.get(id, Vector3.INF) == nav.path[nav.corner]:
			# A planned wait is not a failed route. Still allow replans for a moving target.
			nav.progress_at = tick_number + Mob.PROGRESS_TICKS
			heading = _mob_clear_exit(nav)
		elif not group or group.leader != id:
			# Leaders already have right of way. Braking for a yielding mob can deadlock the group.
			heading = _mob_pass(actor, heading, Mob.CHASE_SPEED)
	if not heading.is_zero_approx():
		actor.yaw = atan2(-heading.x, -heading.z)
	actor.pitch = 0.0
	actor.motor.tick(Vector2(0.0, -heading.length()), actor.yaw, false, pad, Mob.CHASE_SPEED)


func _mob_clear_exit(nav: Mob) -> Vector3:
	var entry := nav.path[nav.corner]
	var lane := Motor.horizontal(nav.path[nav.corner + 1] - entry).normalized()
	var side := lane.cross(Vector3.UP)
	var across := (Mob.feet(nav.motor) - entry).dot(side)
	var shift := CrowdDirector.hull_spacing(lane) + Motor.BODY_WIDTH * 0.5 - absf(across)
	if shift <= 0.05:
		return Vector3.ZERO
	if across < 0.0:
		side = -side
	var clear := _mob_side_clearance(nav.motor, side * shift, Motor.SOLID_LAYERS)
	return side * minf(clear * Motor.GROUND_FRICTION, Motor.WALK_SPEED) / Mob.CHASE_SPEED


func _yield_to_leader(actor: Actor, leader: Mob, heading: Vector3) -> bool:
	# Head-on traffic stays aside while the leader passes. A chain of blockers
	# can link the entire queue, so let other mobs outside the lane keep moving.
	var blocking := CrowdDirector.in_lane(leader, actor.nav, heading, CrowdDirector.YIELD_DISTANCE)
	if not blocking and actor.nav.heading.dot(heading) >= -CrowdDirector.FLOW_ALIGNMENT:
		return false
	if not actor.motor.grounded or not blocking:
		actor.motor.coast(pad)
		return true
	var side := heading.cross(Vector3.UP)
	if (actor.motor.position - leader.motor.position).dot(side) < 0.0:
		side = -side
	# Step out of the lane if possible. In a narrow passage, back out along it.
	for direction: Vector3 in [side, -side, heading]:
		var needed := 0.18
		if direction != heading:
			needed = CrowdDirector.hull_spacing(heading) - (actor.motor.position - leader.motor.position).dot(direction)
		var clear := _mob_side_clearance(actor.motor, direction * maxf(needed, 0.45), Motor.SOLID_LAYERS)
		if clear >= needed - 0.01:
			var local: Vector3 = direction.rotated(Vector3.UP, -actor.yaw)
			var strength := minf(clear * Motor.GROUND_FRICTION / Motor.WALK_SPEED, 1.0)
			actor.motor.tick(Vector2(local.x, local.z) * strength, actor.yaw, false, pad)
			return true
	actor.motor.coast(pad)
	return true


func _mob_melee_goal(actor: Actor, target: Actor) -> Vector3:
	var goal := Mob.feet(target.motor)
	var at := Mob.feet(actor.motor)
	var nav := actor.nav
	if at.distance_squared_to(goal) > 16.0 or absf(at.y - goal.y) > 0.65:
		nav.melee_slot = -1
		nav.melee_goal = Vector3.INF
		return goal

	var crowded := false
	var reserved := 0
	for other in actors.values():
		if other == actor or other.kind != Kind.MELEE_AI or other.health <= 0 or other.home_region != actor.home_region:
			continue
		if Mob.feet(other.motor).distance_squared_to(goal) <= 16.0:
			crowded = true
			if other.nav.target_id == nav.target_id and other.nav.melee_slot >= 0:
				reserved |= 1 << other.nav.melee_slot
	if not crowded:
		nav.melee_slot = -1
		nav.melee_goal = Vector3.INF
		return goal
	# Spread the shape queries across the wave as the player moves.
	var id: int = actor.motor.solid_body.get_meta("actor_id")
	if posmod(tick_number + id, MELEE_SLOTS) != 0:
		return nav.melee_goal

	var angle := atan2(at.x - goal.x, at.z - goal.z)
	var angle_step := TAU / MELEE_SLOTS
	var closest := wrapi(roundi(angle / angle_step), 0, MELEE_SLOTS)
	# Keep a slot through small player movements. Otherwise try the nearest angles first.
	var candidates: Array[int] = [closest, closest + 1, closest - 1, closest + 2,
		closest - 2, closest + 3, closest - 3, closest + 4]
	if nav.melee_slot >= 0:
		candidates.push_front(nav.melee_slot)
	var space := get_world_3d().direct_space_state
	for index in candidates:
		var slot := wrapi(index, 0, MELEE_SLOTS)
		if reserved & (1 << slot):
			continue
		var point := goal + Vector3.BACK.rotated(Vector3.UP, slot * angle_step) * MELEE_SLOT_RADIUS
		if actor.home_region >= 0 and mission.region_at(point) != actor.home_region:
			continue
		var floor_hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(
			point + Vector3.UP * 0.5, point - Vector3.UP * 0.5, Motor.WORLD_LAYER))
		if floor_hit.is_empty() or floor_hit.normal.y < Motor.WALKABLE:
			continue
		var floor_position: Vector3 = floor_hit.position
		var center := floor_position + Vector3.UP * (Motor.STANDING_HEIGHT * 0.5 + 0.045)
		if not _spawn_clear(to_local(center), actor.motor.collision_mask, [actor.motor.solid_body.get_rid()]):
			continue
		var eye := floor_position + Vector3.UP * (Motor.STANDING_HEIGHT * 0.5 + Motor.EYE.y)
		var sight := PhysicsRayQueryParameters3D.create(eye, to_global(target.motor.eye_position()), Motor.WORLD_LAYER)
		sight.hit_from_inside = true
		if space.intersect_ray(sight).is_empty():
			nav.melee_slot = slot
			nav.melee_goal = floor_position
			return floor_position
	nav.melee_slot = -1
	nav.melee_goal = Vector3.INF
	return Vector3.INF


func _mob_melee(id: int, actor: Actor, target: Actor) -> bool:
	var hull := actor.motor.solid_hull
	var target_hull := target.motor.solid_hull
	var half_sizes := ((hull.shape as BoxShape3D).size + (target_hull.shape as BoxShape3D).size) * 0.5
	# Separation between the facing surfaces of the axis-aligned hitboxes.
	var gap := ((target_hull.global_position - hull.global_position).abs() - half_sizes).max(Vector3.ZERO)
	if gap.length_squared() > Mob.ATTACK_GAP ** 2:
		return false
	var facing := target.motor.eye_position() - actor.motor.eye_position()
	actor.yaw = atan2(-facing.x, -facing.z)
	actor.pitch = atan2(facing.y, Motor.horizontal(facing).length())
	# Use the same grip, muzzle and cover checks as the actual swing.
	var trace := _attack_trace(id, actor, Attack.MELEE)
	if trace.hit.is_empty() or trace.hit.collider != target.motor.solid_body:
		return false
	if tick_number >= actor.next_attack:
		var nav := actor.nav
		if nav.windup_until == 0:
			nav.windup_until = tick_number + Mob.WINDUP_TICKS
		elif tick_number >= nav.windup_until:
			_swing(id, trace)
			actor.next_attack = tick_number + Mob.COOLDOWN_TICKS
			nav.windup_until = 0
	return true


# Return false when the archer still needs to follow its navigation path.
func _mob_archer_tick(id: int, actor: Actor, target: Actor) -> bool:
	if actor.motor.position.distance_squared_to(target.motor.position) > RANGED_ATTACK_RANGE ** 2:
		return false
	var eye := actor.motor.eye_position()
	var target_eye := target.motor.eye_position()
	var sight := _ray(eye, target_eye, id)
	if sight.is_empty() or not sight.collider.has_meta("actor_id"):
		return false
	if sight.collider != target.motor.solid_body:
		# Keep routing around cover even when a mob is closer than the wall.
		var cover := PhysicsRayQueryParameters3D.create(eye, target_eye, Motor.WORLD_LAYER)
		cover.hit_from_inside = true
		if not get_world_3d().direct_space_state.intersect_ray(cover).is_empty():
			return false
		return _mob_find_angle(actor, target, sight.collider.global_position)

	var facing := target_eye - eye
	var yaw := atan2(-facing.x, -facing.z)
	var pitch := atan2(facing.y, Motor.horizontal(facing).length())
	var grip := _weapon_grip(eye, yaw, pitch)
	var muzzle := Weapon.muzzle_at(eye, yaw, pitch)
	if (sight.position - muzzle).dot(facing) <= 0.0:
		muzzle = grip
	var target_at: Vector3 = sight.position.lerp(target_eye, 0.5) - Vector3.UP * 0.2
	var offset := target_at - muzzle
	# Estimate time of flight under drag and raise the aim to account for drop.
	var travel_time := (exp(ARROW_DRAG * offset.length()) - 1.0) / (ARROW_DRAG * ARROW_SPEED)
	var direction := (offset - PROJECTILE_GRAVITY * (0.5 * travel_time ** 2)).normalized()
	var hit_id := _arrow_path_hit(id, grip, muzzle, target_at, direction)
	if hit_id != actor.nav.target_id:
		if actors.has(hit_id):
			return _mob_find_angle(actor, target, actors[hit_id].motor.global_position)
		return false
	actor.yaw = yaw
	actor.pitch = atan2(direction.y, Motor.horizontal(direction).length())
	var nav := actor.nav
	nav.bow_side = 0.0
	if tick_number >= actor.next_attack:
		if nav.windup_until == 0:
			nav.windup_until = tick_number + BOW_WINDUP_TICKS
		elif tick_number >= nav.windup_until and projectiles.size() < MAX_PROJECTILES:
			actor.shot_tick = tick_number
			actor.shot_weapon = Attack.BOW
			_fire_projectiles(id, Attack.BOW, muzzle, direction)
			actor.next_attack = tick_number + RANGED_COOLDOWN_TICKS
			nav.windup_until = 0
	nav.heading = Vector3.ZERO
	actor.motor.coast(pad)
	return true


func _mob_find_angle(actor: Actor, target: Actor, blocker: Vector3) -> bool:
	var motor := actor.motor
	var nav := actor.nav
	nav.windup_until = 0
	nav.heading = Vector3.ZERO
	if not motor.grounded:
		motor.coast(pad)
		return true

	var offset := Motor.horizontal(target.motor.global_position - motor.global_position)
	var forward := offset.normalized()
	var right := forward.cross(Vector3.UP)
	var room := offset.length() - BOW_STANDOFF
	var can_approach := room > Mob.CHASE_SPEED / Motor.GROUND_FRICTION
	actor.yaw = atan2(-forward.x, -forward.z)
	# While closing, step away from the blocker and ease out of narrow doorways.
	# Near the target keep the same side even if the sight ray alternates between mobs.
	if can_approach or nav.bow_side == 0.0:
		nav.bow_side = -1.0 if right.dot(blocker - motor.global_position) > 0.0 else 1.0
	var advance := clampf(room / Motor.WALK_SPEED, 0.0, 0.5)
	var braking := Motor.WALK_SPEED / Motor.GROUND_FRICTION
	for side: float in [nav.bow_side, -nav.bow_side]:
		var direction := (right * side + forward * advance).normalized()
		var clear := _mob_side_clearance(motor, direction * Motor.BODY_WIDTH, Motor.SOLID_LAYERS)
		var reversing := not can_approach and side != nav.bow_side
		if clear < (braking if reversing else 0.2):
			continue
		nav.bow_side = side
		var local := direction.rotated(Vector3.UP, -actor.yaw)
		motor.tick(Vector2(local.x, local.z) * minf(clear / braking, 1.0), actor.yaw, false, pad)
		return true
	# If boxed in, only resume the chase with enough room to brake.
	if can_approach:
		return false
	motor.coast(pad)
	return true


# Check the offset release and the curved flight, including actors missed by
# the eye ray. Return the first actor on the lane, or zero for cover or a miss.
func _arrow_path_hit(id: int, grip: Vector3, start: Vector3, target: Vector3, direction: Vector3) -> int:
	if not grip.is_equal_approx(start):
		if _arrow_clearance(grip, start) < 1.0:
			return 0
		var obstruction := _ray(grip, start, id)
		if not obstruction.is_empty():
			return obstruction.collider.get_meta("actor_id", 0)
	var forward := start.direction_to(target)
	var velocity := direction * ARROW_SPEED
	var at := start
	var sweep_start := start
	for step in range(1, ARROW_LIFETIME_TICKS + 1):
		var next_velocity := _projectile_velocity(velocity, ARROW_DRAG)
		var next := at + (velocity + next_velocity) * (0.5 * Motor.DT)
		var remaining := (target - next).dot(forward)
		if remaining <= 0.0 or step % ARROW_CLEARANCE_STEP_TICKS == 0:
			if remaining <= 0.0:
				var segment := next - at
				next += segment * (remaining / segment.dot(forward))
			var hit := _ray(sweep_start, next, id)
			# A small margin covers the curve between the sampled points.
			if _arrow_clearance(sweep_start, hit.get("position", next), ARROW_CLEARANCE_MARGIN) < 1.0:
				return 0
			if not hit.is_empty():
				return hit.collider.get_meta("actor_id", 0)
			if remaining <= 0.0:
				break
			sweep_start = next
		velocity = next_velocity
		at = next
	return 0


func _mob_pass(actor: Actor, heading: Vector3, speed: float) -> Vector3:
	var path := actor.nav.path
	var corner := actor.nav.corner
	if corner == 0:
		return heading
	var forward := Motor.horizontal(path[corner] - path[corner - 1]).normalized()
	if forward.dot(heading.normalized()) < 0.7:
		return heading

	var right := forward.cross(Vector3.UP)
	var spacing := CrowdDirector.hull_spacing(forward)
	var braking := speed / Motor.GROUND_FRICTION
	var ahead := braking + spacing
	var follow_speed := speed
	var side := 0.0
	var found := false
	for other: Actor in actors.values():
		if other == actor or other.kind == Kind.PLAYER or other.health <= 0:
			continue
		var delta := other.motor.global_position - actor.motor.global_position
		var along := delta.dot(forward)
		var across := delta.dot(right)
		if absf(delta.y) >= Motor.STANDING_HEIGHT * 0.6 or along <= 0.0:
			continue
		# Brake behind a queue while leaving room to stop when the front slows.
		# At a merge, order the pair along their combined heading so only one slows.
		if crowd_director_enabled and actor.nav.melee_slot < 0 \
				and along < spacing + CrowdDirector.FOLLOW_GAP + braking and absf(across) < spacing + 0.20 \
				and forward.dot(other.nav.heading) > CrowdDirector.FLOW_ALIGNMENT:
			if delta.dot(actor.nav.heading + other.nav.heading) > 0.0:
				var gap := along - spacing - CrowdDirector.FOLLOW_GAP
				follow_speed = minf(follow_speed, maxf(gap, 0.0) * Motor.GROUND_FRICTION)
			continue
		if along < ahead and absf(across) < spacing + 0.35:
			ahead = along
			side = across
			found = true
	if not found:
		return heading.limit_length(follow_speed / speed)

	# Keep the side the mob is already on and break a head-on tie to the right.
	var side_direction := -1.0 if side > 0.12 else 1.0
	var shift := clampf((spacing + 0.14 + side * side_direction) * 0.5, 0.0, 0.45)
	var side_axis := right * side_direction
	var sideways := _mob_side_clearance(actor.motor, side_axis * shift) * Motor.GROUND_FRICTION
	var forward_speed := minf(heading.length() * speed, follow_speed)
	if absf(side) < spacing + 0.06:
		forward_speed = minf(forward_speed, maxf(0.0, ahead - spacing) * Motor.GROUND_FRICTION)
	return (forward * forward_speed + side_axis * sideways).limit_length(speed) / speed


func _mob_side_clearance(motor: Motor, offset: Vector3, mask := Motor.WORLD_LAYER) -> float:
	if offset.is_zero_approx():
		return 0.0
	var space := get_world_3d().direct_space_state
	mob_side_probe.shape = motor.hull.shape
	mob_side_probe.collision_mask = mask | (motor.collision_mask & FortressMission.MOB_BOUNDARY_LAYER)
	mob_side_probe.exclude = [motor.solid_body.get_rid()]
	mob_side_probe.transform = Transform3D(Basis.IDENTITY, motor.global_position + Vector3.UP * 0.02)
	mob_side_probe.motion = offset
	var sidestep := offset * space.cast_motion(mob_side_probe)[0]
	var foot := Mob.feet(motor) + sidestep
	var floor_hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(
		foot + Vector3.UP * 0.15, foot - Vector3.UP * 0.2, Motor.WORLD_LAYER))
	return sidestep.length() if not floor_hit.is_empty() and floor_hit.normal.y >= Motor.WALKABLE else 0.0


func _mob_target(actor: Actor) -> Actor:
	var closest: Actor
	# The movement fixtures only engage nearby players. Mission mobs pursue across the map.
	var nearest := INF if navigation_region else FIXTURE_AGGRO_RANGE ** 2
	for target in actors.values():
		if target.kind != Kind.PLAYER or target.health <= 0:
			continue
		if actor.home_region >= 0 and mission.region_at(target.motor.global_position) != actor.home_region:
			continue
		var distance := actor.motor.position.distance_squared_to(target.motor.position)
		if distance < nearest:
			closest = target
			nearest = distance
	return closest


func attack(id: int, weapon: int) -> void:
	if weapon == Attack.NONE or not actors.has(id) or actors[id].health <= 0:
		return
	var actor := actors[id]
	if actor.nav and tick_number < actor.nav.stagger_until:
		return
	if actor.inventory:
		if not _select_weapon(actor, weapon) or tick_number < actor.ready_at[weapon]:
			return
	var uses_ammo: bool = actor.kind == Kind.PLAYER and AMMO_CAPACITY[weapon] > 0
	var can_interrupt := actor.shotgun_reload in [ShotgunReload.INSERT, ShotgunReload.PUMP]
	if uses_ammo and (actor.motor.sprinting or actor.inventory.loaded == 0
			or (actor.reload_until > 0 and not can_interrupt)):
		return
	var trace := _attack_trace(id, actor, weapon)
	if weapon == Attack.MELEE:
		if actor.inventory:
			var delay: int = ATTACK_TICKS[weapon] if trace.hit.is_empty() else MELEE_CONTACT_TICKS
			actor.ready_at[weapon] = tick_number + delay
		_swing(id, trace)
		return
	var direction := trace.muzzle.direction_to(trace.end)
	if direction.is_zero_approx():
		direction = aim(actor.yaw, actor.pitch)
	if _fire_projectiles(id, weapon, trace.muzzle, direction):
		actor.shot_tick = tick_number
		actor.shot_weapon = weapon as Attack
		if uses_ammo:
			actor.ready_at[weapon] = tick_number + ATTACK_TICKS[weapon]
			actor.cancel_reload()
			actor.inventory.loaded -= 1


func _attack_trace(id: int, actor: Actor, weapon: int) -> AttackTrace:
	var melee := weapon == Attack.MELEE
	var eye := actor.motor.eye_position()
	var forward := aim(actor.yaw, actor.pitch)
	var muzzle := Weapon.muzzle_at(eye, actor.yaw, actor.pitch, weapon)
	var end := eye + forward * (MELEE_TRACE_LENGTH if melee else 90.0)
	var sight := _ray(eye, end, id)
	if not sight.is_empty():
		end = sight.position

	# Retract the origin when the target or cover is closer than the barrel.
	var grip := _weapon_grip(eye, actor.yaw, actor.pitch)
	if (end - muzzle).dot(forward) <= 0.0:
		muzzle = grip
	else:
		var obstruction := _sweep_ball(grip, muzzle, id) if weapon == Attack.CROSSBOW else _ray(grip, muzzle, id)
		if not obstruction.is_empty():
			muzzle = grip
			end = obstruction.get("center", obstruction.position)

	var trace := AttackTrace.new()
	trace.muzzle = muzzle
	trace.end = end
	if melee:
		trace.hit = _ray(muzzle, end + muzzle.direction_to(end) * 0.02, id)
		if not trace.hit.is_empty():
			trace.end = trace.hit.position
	return trace


func _swing(id: int, trace: AttackTrace) -> void:
	if not actors[id].inventory:
		actors[id].weapon = Attack.MELEE
	actors[id].shot_tick = tick_number
	actors[id].shot_weapon = Attack.MELEE
	var player := actors[id].kind == Kind.PLAYER
	var cue := Cue.MELEE_CONTACT if player and not trace.hit.is_empty() else Cue.SWING
	_sound(cue, trace.muzzle, id, Attack.MELEE if player else Attack.NONE)
	if not trace.hit.is_empty():
		_impact(trace.hit, Attack.MELEE, id, trace.end.direction_to(trace.muzzle), null, next_effect)
	traces[next_effect] = [trace.muzzle, trace.end, tick_number + 8, Attack.MELEE]
	next_effect += 1


func _fire_projectiles(source: int, weapon: int, muzzle: Vector3, direction: Vector3) -> bool:
	var count := PELLET_COUNT if weapon == Attack.SHOTGUN else 1
	if projectiles.size() + count > MAX_PROJECTILES:
		return false
	_sound(ATTACK_CUES[weapon], muzzle, source, weapon)
	var pellet_impacts := PelletImpacts.new() if count > 1 else null
	var speed: float = PROJECTILE_SPEED[weapon]
	var right := direction.cross(Vector3.UP if absf(direction.y) < 0.99 else Vector3.RIGHT).normalized()
	var up := right.cross(direction)
	# A centered pellet and a ring give the game a repeatable spread.
	for index in range(count):
		var flight := direction
		if index > 0:
			var angle := TAU * float(index - 1) / float(count - 1)
			var outward := right * cos(angle) + up * sin(angle)
			flight = direction * cos(PELLET_ANGLE) + outward * sin(PELLET_ANGLE)
		var shot := Projectile.new()
		shot.weapon = weapon
		shot.source = source
		shot.origin = muzzle
		shot.position = muzzle
		shot.velocity = flight * speed
		shot.birth_tick = tick_number
		shot.expiry_tick = tick_number + (ARROW_LIFETIME_TICKS if weapon == Attack.BOW else 90)
		shot.pellet_impacts = pellet_impacts
		projectiles[next_effect] = shot
		next_effect += 1
	return true


func _step_projectile(id: int, shot: Projectile) -> void:
	var next_velocity := _projectile_velocity(shot.velocity, PROJECTILE_DRAG[shot.weapon])
	var end := shot.position + (shot.velocity + next_velocity) * (0.5 * Motor.DT)
	var hit := _sweep_ball(shot.position, end, shot.source) if shot.weapon == Attack.CROSSBOW else _ray(shot.position, end, shot.source)
	var impact_position: Vector3 = hit.get("center", hit.get("position", end))
	var clearance := _arrow_clearance(shot.position, impact_position) if shot.weapon == Attack.BOW else 1.0
	if clearance < 1.0:
		impact_position = shot.position.lerp(impact_position, clearance)
		# The arrow's wider world sweep can contact a surface before its center ray.
		arrow_probe.transform.origin = to_global(impact_position)
		arrow_probe.margin = ARROW_CLEARANCE_MARGIN
		arrow_probe.motion = Vector3.ZERO
		var surface := get_world_3d().direct_space_state.get_rest_info(arrow_probe)
		if not surface.is_empty():
			_record_hitmark(id, to_local(surface.point), surface.normal, shot.weapon)
		_sound(Cue.WORLD_HIT, impact_position, 0, shot.weapon)
	elif hit.is_empty():
		shot.position = end
		shot.velocity = next_velocity
		return
	else:
		_impact(hit, shot.weapon, shot.source, end.direction_to(shot.position), shot.pellet_impacts, id)
	# Keep a short trail for impacts that happen between snapshots.
	var trace_start := shot.position
	if trace_start.distance_squared_to(impact_position) < 0.0001:
		trace_start -= shot.velocity.normalized() * 0.08
	traces[id] = [trace_start, impact_position, tick_number + 8, shot.weapon]
	projectiles.erase(id)


static func _projectile_velocity(velocity: Vector3, drag: float) -> Vector3:
	return velocity / (1.0 + drag * velocity.length() * Motor.DT) + PROJECTILE_GRAVITY * Motor.DT


func _sweep_ball(start: Vector3, end: Vector3, source: int) -> Dictionary:
	var space := get_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = crossbow_ball
	query.collision_mask = Motor.SOLID_LAYERS
	if actors.has(source):
		query.exclude = [actors[source].motor.solid_body.get_rid()]
	query.transform = Transform3D(Basis.IDENTITY, to_global(start))
	# Shape casts skip bodies the ball already overlaps.
	var contact := space.get_rest_info(query)
	var center := start
	if contact.is_empty():
		query.motion = to_global(end) - query.transform.origin
		var fractions := space.cast_motion(query)
		if fractions[0] >= 1.0:
			return {}
		center = start.lerp(end, fractions[0])
		query.transform.origin = to_global(start.lerp(end, fractions[1]))
		query.motion = Vector3.ZERO
		query.margin = 0.001
		contact = space.get_rest_info(query)
	return {"center": center, "position": to_local(contact.get("point", to_global(center))),
		"normal": contact.get("normal", Vector3.ZERO), "collider": instance_from_id(contact.get("collider_id", 0))}


func _arrow_clearance(start: Vector3, end: Vector3, margin := 0.0) -> float:
	var space := get_world_3d().direct_space_state
	arrow_probe.transform = Transform3D(Basis.IDENTITY, to_global(start))
	arrow_probe.margin = margin
	# Shape casts skip bodies already touching the sphere at the start.
	arrow_probe.motion = Vector3.ZERO
	if not space.intersect_shape(arrow_probe, 1).is_empty():
		return 0.0
	if start.is_equal_approx(end):
		return 1.0
	arrow_probe.motion = to_global(end) - arrow_probe.transform.origin
	return space.cast_motion(arrow_probe)[0]


static func _weapon_grip(eye: Vector3, yaw: float, pitch: float) -> Vector3:
	return eye + Basis.from_euler(Vector3(pitch, yaw, 0)) * Vector3(0, Weapon.MUZZLE.y, 0)


static func aim(yaw: float, pitch: float) -> Vector3:
	return Vector3.FORWARD.rotated(Vector3.RIGHT, pitch).rotated(Vector3.UP, yaw)


func _ray(start: Vector3, end: Vector3, source: int) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(start, end, Motor.SOLID_LAYERS)
	query.hit_from_inside = true
	if actors.has(source):
		query.exclude = [actors[source].motor.solid_body.get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(query)


func _sound(cue: Cue, origin: Vector3, centered_for := 0, weapon := Attack.NONE) -> void:
	if sound_events.size() >= MAX_SOUND_EVENTS:
		sound_events.pop_front()
	sound_events.append([next_sound, tick_number, cue, origin, centered_for, weapon])
	next_sound += 1


func _record_hitmark(id: int, point: Vector3, normal: Vector3, weapon: int) -> void:
	if normal.is_zero_approx():
		return
	if hitmarks.size() >= MAX_HITMARKS:
		hitmarks.erase(hitmarks.keys().front())
	hitmarks[id] = [point, normal, weapon, tick_number]


func _impact(hit: Dictionary, weapon: int, attacker: int, damage_from: Vector3, pellets: PelletImpacts = null,
		effect_id := 0) -> void:
	var target := _damage_hit(hit, weapon, attacker, damage_from)
	if target == 0 and effect_id > 0:
		_record_hitmark(effect_id, hit.position, hit.get("normal", Vector3.ZERO), weapon)
	# Each volley can hit several actors, but overlapping pellets need one cue per target.
	if pellets:
		if pellets.targets.has(target):
			return
		pellets.targets[target] = true
	var sound_weapon := weapon
	if weapon == Attack.MELEE and actors.has(attacker) and actors[attacker].kind != Kind.PLAYER:
		sound_weapon = Attack.NONE
	_sound(Cue.WORLD_HIT if target == 0 else Cue.BODY_HIT, hit.position, target, sound_weapon)


func _damage_hit(hit: Dictionary, weapon: int, attacker := 0, damage_from := Vector3.ZERO) -> int:
	if not hit.collider or not hit.collider.has_meta("actor_id"):
		return 0
	var id: int = hit.collider.get_meta("actor_id")
	if not actors.has(id):
		return 0
	var target := actors[id]
	if target.health <= 0:
		return id
	var damage: int = DAMAGE[weapon]
	if weapon == Attack.MELEE and actors.has(attacker) and actors[attacker].kind != Kind.PLAYER:
		damage = MOB_MELEE_DAMAGE
	elif target.kind != Kind.PLAYER:
		damage = MOB_DAMAGE.get(weapon, damage)
	target.health = maxi(0, target.health - damage)
	target.damage_from = damage_from
	target.damage_tick = tick_number
	if target.health == 0:
		_eliminate(target, attacker)
	elif target.nav and target.nav.register_damage(damage, MOB_HEALTH[target.kind], tick_number):
		crowd_director.forget(id)
	return id


func _eliminate(actor: Actor, attacker := 0) -> void:
	actor.health = 0
	actor.cancel_reload()
	if actor.nav:
		actor.nav.stagger_until = 0
		actor.nav.windup_until = 0
		actor.nav.heading = Vector3.ZERO
		crowd_director.forget(actor.motor.solid_body.get_meta("actor_id"))
	actor.respawn_at = tick_number + RESPAWN_TICKS
	var origin := actor.motor.global_position
	var floor_point := origin - Vector3.UP * Motor.STANDING_HEIGHT * 0.5
	var ground := PhysicsRayQueryParameters3D.create(origin, origin + Vector3.DOWN * 24.0, Motor.WORLD_LAYER)
	var hit := get_world_3d().direct_space_state.intersect_ray(ground)
	if not hit.is_empty():
		floor_point = hit.position
	var death_yaw := actor.yaw
	if actors.has(attacker) and actors[attacker] != actor:
		var direction := Motor.horizontal(actors[attacker].motor.global_position - origin)
		if not direction.is_zero_approx():
			death_yaw = atan2(-direction.x, -direction.z)
	# Absolute tick and floor height let a client start partway into the fall
	# if the first snapshot after death was lost.
	actor.death = [tick_number, floor_point.y, death_yaw]
	actor.motor.set_solid(false)
