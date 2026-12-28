extends Node3D

const Motor = preload("res://game/motor.gd")
const Map = preload("res://game/test_map.gd")
const Weapon = preload("res://game/weapon.gd")
const Command = preload("res://game/command.gd")
const AlderLanding = preload("res://game/maps/alder_landing.gd")
const CarmickMission = preload("res://game/maps/carmick_mission.gd")
const CarmickBot = preload("res://game/maps/carmick_bot.gd")

enum Kind { PLAYER, MELEE_AI, RANGED_AI }
enum Attack { NONE, REVOLVER, SHOTGUN, MELEE, BOW }
enum Cue { REVOLVER, SHOTGUN, SWING, BOW, BODY_HIT, WORLD_HIT }
enum MapId { TEST, CARMICK, ALDER_LANDING }

const CARMICK_SPAWNS := [
	Vector3(-21, 2.37, 12), Vector3(-18.5, 2.37, 12), Vector3(-21, 2.37, 8), Vector3(-18.5, 2.37, 8),
	Vector3(-21, 2.37, 4), Vector3(-18.5, 2.37, 4), Vector3(-21, 2.37, 0), Vector3(-18.5, 2.37, 0),
]
const DAMAGE := [0, 28, 6, 22, 36]
const PELLET_COUNT := 6
const PELLET_ANGLE := deg_to_rad(2.2)
const REVOLVER_SPEED := 225.0
const SHOTGUN_SPEED := 265.0
const ARROW_SPEED := 28.0
const PROJECTILE_GRAVITY := Vector3(0, -9.81, 0)
const MAX_HEALTH := 100
const MOB_STEP_HEIGHT := 0.55
const RESPAWN_TICKS := 120
const MAX_PROJECTILES := 256
const SNAPSHOT_INTERVAL := 3
const RECOVERY_COMMANDS := 3
const ATTACK_CUES := {
	Attack.REVOLVER: Cue.REVOLVER, Attack.SHOTGUN: Cue.SHOTGUN,
	Attack.BOW: Cue.BOW,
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
	var health := MAX_HEALTH
	var damage_from := Vector3.ZERO
	var damage_tick := -1
	var respawn_at := 0
	var life := 0
	var death: Array = []
	var next_attack := 0
	var shot_tick := -1
	var yaw := 0.0
	var pitch := 0.0
	var weapon := Attack.REVOLVER
	var nav: CarmickBot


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
var traces := {}
var tick_number := 0
var next_effect := 1
var sound_events: Array[Array] = []
var next_sound := 1
var spawn_probe := PhysicsShapeQueryParameters3D.new()
var map_id := MapId.TEST
var pad := Map.PAD
var mission: CarmickMission
var carmick_region: NavigationRegion3D
var patrol_points: Array[Vector3] = []
var mob_side_probe := PhysicsShapeQueryParameters3D.new()


static func player_spawns(id: MapId) -> Array:
	match id:
		MapId.CARMICK:
			return CARMICK_SPAWNS
		MapId.ALDER_LANDING:
			return AlderLanding.PLAYER_SPAWNS
	return Map.PLAYER_SPAWNS


static func map_available(id: MapId) -> bool:
	match id:
		MapId.TEST, MapId.CARMICK:
			return true
		MapId.ALDER_LANDING:
			return AlderLanding.available()
	return false


func _ready() -> void:
	var spawn_box := BoxShape3D.new()
	spawn_box.size = Vector3(Motor.BODY_WIDTH, Motor.STANDING_HEIGHT, Motor.BODY_WIDTH)
	spawn_probe.shape = spawn_box
	spawn_probe.collision_mask = Motor.ACTOR_LAYER
	match map_id:
		MapId.CARMICK:
			carmick_region = preload("res://game/maps/carmick.tscn").instantiate()
			add_child(carmick_region)
			mission = carmick_region.get_node("SpawnerController")
			for point: Marker3D in carmick_region.get_node("PatrolPoints").get_children():
				patrol_points.append(point.global_position)
		MapId.ALDER_LANDING:
			add_child(preload("res://game/maps/alder_landing.tscn").instantiate())
		_:
			add_child(preload("res://game/test_map.tscn").instantiate())
	if map_id != MapId.TEST:
		pad = AABB()


func spawn_bots() -> void:
	if mission:
		return
	if map_id == MapId.ALDER_LANDING:
		add_actor(-1, Kind.MELEE_AI, Vector3(31.1, 1.18, -7.5))
		add_actor(-2, Kind.RANGED_AI, Vector3(-36.6, 2.89, 51.8))
	else:
		add_actor(-1, Kind.MELEE_AI, Map.MELEE_SPAWN)
		add_actor(-2, Kind.RANGED_AI, Map.RANGED_SPAWN)


func add_actor(id: int, kind: int, spawn: Vector3) -> void:
	var actor := Actor.new()
	actor.spawn = spawn
	actor.kind = kind
	actor.last_command_tick = tick_number
	if kind == Kind.RANGED_AI:
		actor.weapon = Attack.BOW
	elif kind == Kind.MELEE_AI:
		actor.weapon = Attack.MELEE
	actor.motor = Motor.new()
	if kind != Kind.PLAYER:
		actor.motor.step_height = MOB_STEP_HEIGHT
	add_child(actor.motor)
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
	actor.health = MAX_HEALTH
	actor.damage_from = Vector3.ZERO
	actor.damage_tick = -1
	actor.motor.set_solid(true)
	actor.life += 1
	actor.death = []
	actor.shot_tick = -1
	if mission and actor.kind != Kind.PLAYER:
		actor.nav = CarmickBot.new(actor.motor.solid_body.get_meta("actor_id"), tick_number, patrol_points.size())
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
	while not sound_events.is_empty() and tick_number - sound_events.front()[1] >= SOUND_HISTORY_TICKS:
		sound_events.pop_front()
	if mission and mission.phase >= CarmickMission.Phase.VICTORY:
		return
	for id in actors:
		var actor := actors[id]
		if actor.health <= 0 and tick_number >= actor.respawn_at and (
				not mission or (actor.kind == Kind.PLAYER and actor.life == 0)):
			_try_spawn(actor)
		if actor.kind == Kind.PLAYER:
			_player_tick(id, actor)
		elif actor.health > 0:
			if actor.nav:
				_carmick_bot_tick(id, actor)
			else:
				_bot_tick(id, actor)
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
		_tick_carmick()


func _tick_carmick() -> void:
	var players: Array[Vector3] = []
	for actor in actors.values():
		if actor.kind == Kind.PLAYER and actor.health > 0:
			players.append(actor.motor.global_position)
	if mission.tick(players, tick_number):
		_spawn_carmick_wave()
	if mission.phase >= CarmickMission.Phase.VICTORY:
		projectiles.clear()
		traces.clear()


func _spawn_carmick_wave() -> void:
	for site: Marker3D in mission.enemy_spawns.get_children():
		# Offset the original single spawn point so solid hulls can enter the map together.
		var center := to_local(site.global_position)
		var candidates: Array[Vector3] = [center]
		for radius in [1.3, 2.7, 4.1]:
			for angle in range(8):
				candidates.append(center + Vector3(radius, 0, 0).rotated(Vector3.UP, angle * TAU / 8.0))
		for index in CarmickMission.ENEMIES_PER_SPAWN:
			var id := -1 - site.get_index() * CarmickMission.ENEMIES_PER_SPAWN - index
			if actors.has(id) and actors[id].health > 0:
				continue
			while not candidates.is_empty():
				var at := _carmick_spawn_position(candidates.pop_front())
				if at == Vector3.INF or not _spawn_clear(at, Motor.SOLID_LAYERS):
					continue
				if actors.has(id):
					actors[id].spawn = at
					_try_spawn(actors[id])
				else:
					add_actor(id, Kind.RANGED_AI if index % 3 == 0 else Kind.MELEE_AI, at)
				break


func _carmick_spawn_position(near: Vector3) -> Vector3:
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
			if queued[Command.ATTACK] != Attack.NONE or int(queued[5]) & Command.JUMP_PRESSED:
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
		var selected := (int(command[5]) >> Command.WEAPON_SHIFT) & Command.WEAPON_MASK
		if selected != Attack.NONE:
			actor.weapon = selected as Attack
		attack(id, int(command[Command.ATTACK]))


func _bot_tick(id: int, actor: Actor) -> void:
	var target_eye := Vector3.ZERO
	var offset := Vector3.ZERO
	var nearest := 17.0
	for target in actors.values():
		if target.kind != Kind.PLAYER or target.health <= 0:
			continue
		var candidate: Vector3 = target.motor.position - actor.motor.position
		if candidate.length() < nearest:
			target_eye = target.motor.eye_position()
			offset = candidate
			nearest = candidate.length()

	var axis := Vector2.ZERO
	var attack_range := 1.65 if actor.kind == Kind.MELEE_AI else 13.0
	if not offset.is_zero_approx():
		actor.yaw = atan2(-offset.x, -offset.z)
		var eye := actor.motor.eye_position()
		actor.pitch = atan2(target_eye.y - eye.y, Motor.horizontal(offset).length())
		var obstruction := _ray(eye, target_eye, id)
		var blocked: bool = not obstruction.is_empty() and not obstruction.collider.has_meta("actor_id")
		if nearest > attack_range or blocked:
			axis = Vector2(0, -1)
		elif tick_number >= actor.next_attack:
			attack(id, Attack.MELEE if actor.kind == Kind.MELEE_AI else Attack.BOW)
			actor.next_attack = tick_number + (48 if actor.kind == Kind.MELEE_AI else 82)
	actor.motor.tick(axis, actor.yaw, false, pad, Motor.SPRINT_SPEED)


func _carmick_bot_tick(id: int, actor: Actor) -> void:
	var map := carmick_region.get_navigation_map()
	if NavigationServer3D.map_get_iteration_id(map) == 0:
		actor.motor.coast(pad)
		return
	var nav := actor.nav
	var target := _carmick_visible_target(actor)
	if not actors.has(nav.target_id) or actors[nav.target_id].health <= 0 or tick_number >= nav.forget_at:
		nav.target_id = 0
	if target:
		nav.remember(target.motor.solid_body.get_meta("actor_id"), CarmickBot.feet(target.motor), tick_number)

	var at := CarmickBot.feet(actor.motor)
	var distance := at.distance_to(nav.last_seen)
	var attack_range := 1.65 if actor.kind == Kind.MELEE_AI else 13.0
	var approach_range := 10.0 if actor.kind == Kind.MELEE_AI else 19.0
	var action := CarmickBot.Move.PATROL
	if nav.target_id != 0:
		if actor.health <= CarmickBot.FLEE_HEALTH and distance < CarmickBot.FLEE_RANGE:
			action = CarmickBot.Move.FLEE
		elif target and distance <= attack_range:
			action = CarmickBot.Move.DODGE if tick_number < actor.next_attack else CarmickBot.Move.ATTACK
		elif target and distance < approach_range:
			action = CarmickBot.Move.APPROACH
		else:
			action = CarmickBot.Move.CHASE

	var speed := Motor.WALK_SPEED if action == CarmickBot.Move.PATROL else Motor.SPRINT_SPEED
	var heading := nav.navigate(map, at, tick_number, action, nav.last_seen, patrol_points, speed)
	if not heading.is_zero_approx() and actor.motor.grounded:
		heading = _carmick_pass(actor, heading, speed)
	var facing := heading
	if target and action != CarmickBot.Move.FLEE:
		facing = target.motor.eye_position() - actor.motor.eye_position()
	if facing.length_squared() > 0.0001:
		actor.yaw = atan2(-facing.x, -facing.z)
		actor.pitch = atan2(facing.y, Motor.horizontal(facing).length())
	if action == CarmickBot.Move.ATTACK and tick_number >= nav.windup_until:
		attack(id, Attack.MELEE if actor.kind == Kind.MELEE_AI else Attack.BOW)
		actor.next_attack = tick_number + (48 if actor.kind == Kind.MELEE_AI else 82)
	var local := heading.rotated(Vector3.UP, -actor.yaw)
	actor.motor.tick(Vector2(local.x, local.z), actor.yaw, false, pad, speed)


func _carmick_pass(actor: Actor, heading: Vector3, speed: float) -> Vector3:
	var path := actor.nav.path
	var corner := actor.nav.corner
	if corner == 0:
		return heading
	var forward := Motor.horizontal(path[corner] - path[corner - 1]).normalized()
	if forward.dot(heading.normalized()) < 0.7:
		return heading

	var right := forward.cross(Vector3.UP)
	# The axis-aligned box takes more space across a diagonal corridor.
	var spacing := Motor.BODY_WIDTH * (absf(right.x) + absf(right.z))
	var ahead := speed / Motor.GROUND_FRICTION + spacing
	var side := 0.0
	var found := false
	for other: Actor in actors.values():
		if other == actor or other.kind == Kind.PLAYER or other.health <= 0:
			continue
		var delta := other.motor.global_position - actor.motor.global_position
		var along := delta.dot(forward)
		var across := delta.dot(right)
		if absf(delta.y) < Motor.STANDING_HEIGHT * 0.6 and along > -spacing \
				and along < ahead and absf(across) < spacing + 0.35:
			ahead = along
			side = across
			found = true
	if not found:
		return heading

	# Keep the side the mob is already on and break a head-on tie to the right.
	var side_direction := -1.0 if side > 0.12 else 1.0
	var shift := clampf((spacing + 0.14 + side * side_direction) * 0.5, 0.0, 0.45)
	var side_axis := right * side_direction
	var sideways := _carmick_side_clearance(actor.motor, side_axis * shift) * Motor.GROUND_FRICTION
	var forward_speed := heading.length() * speed
	if absf(side) < spacing + 0.06:
		forward_speed = minf(forward_speed, maxf(0.0, ahead - spacing) * Motor.GROUND_FRICTION)
	return (forward * forward_speed + side_axis * sideways).limit_length(speed) / speed


func _carmick_side_clearance(motor: Motor, offset: Vector3) -> float:
	if offset.is_zero_approx():
		return 0.0
	var space := get_world_3d().direct_space_state
	mob_side_probe.shape = motor.hull.shape
	mob_side_probe.collision_mask = Motor.WORLD_LAYER
	mob_side_probe.transform = Transform3D(Basis.IDENTITY, motor.global_position + Vector3.UP * 0.02)
	mob_side_probe.motion = offset
	var sidestep := offset * space.cast_motion(mob_side_probe)[0]
	var foot := CarmickBot.feet(motor) + sidestep
	var floor_hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(
		foot + Vector3.UP * 0.15, foot - Vector3.UP * 0.2, Motor.WORLD_LAYER))
	return sidestep.length() if not floor_hit.is_empty() and floor_hit.normal.y >= Motor.WALKABLE else 0.0


func _carmick_visible_target(actor: Actor) -> Actor:
	var closest: Actor
	var nearest := CarmickBot.VIEW_DISTANCE ** 2
	var eye := actor.motor.eye_position()
	var forward := aim(actor.yaw, 0.0)
	for id in actors:
		var target := actors[id]
		if target.kind != Kind.PLAYER or target.health <= 0:
			continue
		var target_eye := target.motor.eye_position()
		var offset := target_eye - eye
		var distance := offset.length_squared()
		if distance >= nearest:
			continue
		if distance > CarmickBot.NEAR_DISTANCE ** 2 and forward.dot(Motor.horizontal(offset).normalized()) < 0.5:
			continue
		var sight := PhysicsRayQueryParameters3D.create(to_global(eye), to_global(target_eye), Motor.WORLD_LAYER)
		sight.hit_from_inside = true
		if get_world_3d().direct_space_state.intersect_ray(sight).is_empty():
			closest = target
			nearest = distance
	return closest


func attack(id: int, weapon: int) -> void:
	if weapon == Attack.NONE or not actors.has(id) or actors[id].health <= 0:
		return
	var actor := actors[id]
	actor.weapon = weapon as Attack
	actor.shot_tick = tick_number
	var eye := actor.motor.eye_position()
	var forward := aim(actor.yaw, actor.pitch)
	var muzzle := Weapon.muzzle_at(eye, actor.yaw, actor.pitch)
	var end := eye + forward * (2.05 if weapon == Attack.MELEE else 90.0)
	var sight := _ray(eye, end, id)
	if not sight.is_empty():
		end = sight.position

	# Retract the origin when the target or cover is closer than the barrel.
	var grip := eye + Basis.from_euler(Vector3(actor.pitch, actor.yaw, 0)) * Vector3(0, Weapon.MUZZLE.y, 0)
	if (end - muzzle).dot(forward) <= 0.0:
		muzzle = grip
	else:
		var obstruction := _ray(grip, muzzle, id)
		if not obstruction.is_empty():
			muzzle = grip
			end = obstruction.position

	if weapon != Attack.MELEE:
		var direction := muzzle.direction_to(end)
		_fire_projectiles(id, weapon, muzzle, direction if not direction.is_zero_approx() else forward)
		return

	_sound(Cue.SWING, muzzle, id)
	var hit := _ray(muzzle, end + muzzle.direction_to(end) * 0.02, id)
	if not hit.is_empty():
		_impact(hit, weapon, id, hit.position.direction_to(muzzle))
		end = hit.position
	traces[next_effect] = [muzzle, end, tick_number + 8, weapon]
	next_effect += 1


func _fire_projectiles(source: int, weapon: int, muzzle: Vector3, direction: Vector3) -> void:
	var count := PELLET_COUNT if weapon == Attack.SHOTGUN else 1
	if projectiles.size() + count > MAX_PROJECTILES:
		return
	_sound(ATTACK_CUES[weapon], muzzle, source)
	var pellet_impacts := PelletImpacts.new() if count > 1 else null
	var speed := REVOLVER_SPEED if weapon == Attack.REVOLVER else (SHOTGUN_SPEED if weapon == Attack.SHOTGUN else ARROW_SPEED)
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
		shot.expiry_tick = tick_number + (180 if weapon == Attack.BOW else 90)
		shot.pellet_impacts = pellet_impacts
		projectiles[next_effect] = shot
		next_effect += 1


func _step_projectile(id: int, shot: Projectile) -> void:
	var next_velocity := shot.velocity
	if shot.weapon != Attack.BOW:
		# Quadratic drag and a mean-velocity sweep. Pellets shed speed
		# faster than the revolver bullet in this game model.
		var drag := 0.0015 if shot.weapon == Attack.REVOLVER else 0.009
		next_velocity /= 1.0 + drag * shot.velocity.length() * Motor.DT
		next_velocity += PROJECTILE_GRAVITY * Motor.DT
	var end := shot.position + (shot.velocity + next_velocity) * (0.5 * Motor.DT)
	var hit := _ray(shot.position, end, shot.source)
	if hit.is_empty():
		shot.position = end
		shot.velocity = next_velocity
	else:
		_impact(hit, shot.weapon, shot.source, end.direction_to(shot.position), shot.pellet_impacts)
		# Keep a short trail for impacts that happen between snapshots.
		var trace_start := shot.position
		if trace_start.distance_squared_to(hit.position) < 0.0001:
			trace_start -= shot.velocity.normalized() * 0.08
		traces[id] = [trace_start, hit.position, tick_number + 8, shot.weapon]
		projectiles.erase(id)


static func aim(yaw: float, pitch: float) -> Vector3:
	return Vector3.FORWARD.rotated(Vector3.RIGHT, pitch).rotated(Vector3.UP, yaw)


func _ray(start: Vector3, end: Vector3, source: int) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(start, end, Motor.SOLID_LAYERS)
	query.hit_from_inside = true
	if actors.has(source):
		query.exclude = [actors[source].motor.solid_body.get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(query)


func _sound(cue: Cue, origin: Vector3, centered_for := 0) -> void:
	if sound_events.size() >= MAX_SOUND_EVENTS:
		sound_events.pop_front()
	sound_events.append([next_sound, tick_number, cue, origin, centered_for])
	next_sound += 1


func _impact(hit: Dictionary, weapon: int, attacker: int, damage_from: Vector3, pellets: PelletImpacts = null) -> void:
	var target := _damage_hit(hit, weapon, attacker, damage_from)
	# Each volley can hit several actors, but overlapping pellets need one cue per target.
	if pellets:
		if pellets.targets.has(target):
			return
		pellets.targets[target] = true
	_sound(Cue.WORLD_HIT if target == 0 else Cue.BODY_HIT, hit.position, target)


func _damage_hit(hit: Dictionary, weapon: int, attacker := 0, damage_from := Vector3.ZERO) -> int:
	if not hit.collider.has_meta("actor_id"):
		return 0
	var id: int = hit.collider.get_meta("actor_id")
	if not actors.has(id):
		return 0
	var target := actors[id]
	if target.health <= 0:
		return id
	target.health = maxi(0, target.health - DAMAGE[weapon])
	target.damage_from = damage_from
	target.damage_tick = tick_number
	if target.health == 0:
		_eliminate(target, attacker)
	return id


func _eliminate(actor: Actor, attacker := 0) -> void:
	actor.health = 0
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
