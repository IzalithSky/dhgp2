extends Node3D

const Motor = preload("res://game/motor.gd")
const Map = preload("res://game/test_map.gd")
const Command = preload("res://game/command.gd")

enum Kind { PLAYER, MELEE_AI, RANGED_AI }
enum Attack { NONE, HITSCAN, PROJECTILE, MELEE }

const DAMAGE := [0, 28, 36, 22]
const MAX_HEALTH := 100
const RESPAWN_TICKS := 120
const MAX_PROJECTILES := 256


class Actor:
	var motor: Motor
	var kind: int
	var spawn: Vector3
	var ack := 0
	var pending := {}
	var missing_ticks := 0
	var health := MAX_HEALTH
	var respawn_at := 0
	var next_attack := 0
	var yaw := 0.0
	var pitch := 0.0
	var profile := 0


var actors: Dictionary[int, Actor] = {}
var projectiles := {}
var traces := {}
var tick_number := 0
var next_effect := 1


func _ready() -> void:
	add_child(preload("res://game/test_map.tscn").instantiate())


func start() -> void:
	add_actor(-1, Kind.MELEE_AI, Map.MELEE_SPAWN)
	add_actor(-2, Kind.RANGED_AI, Map.RANGED_SPAWN)


func add_actor(id: int, kind: int, spawn: Vector3) -> void:
	var actor := Actor.new()
	actor.spawn = spawn
	actor.kind = kind
	actor.motor = Motor.new()
	actor.motor.set_meta("actor_id", id)
	add_child(actor.motor)
	actor.motor.reset(spawn)
	actors[id] = actor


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
	for offset in range(0, batch.size(), Command.WIDTH):
		var command := batch.slice(offset, offset + Command.WIDTH)
		if not Command.valid(command):
			continue
		var seq := int(command[0])
		if seq > actor.ack and actor.pending.size() < Command.WINDOW and not actor.pending.has(seq):
			actor.pending[seq] = command


func tick() -> void:
	tick_number += 1
	for id in actors:
		var actor := actors[id]
		if actor.health <= 0 and tick_number >= actor.respawn_at:
			actor.health = MAX_HEALTH
			actor.motor.collision_layer = 2
			actor.motor.reset(actor.spawn)
		if actor.kind == Kind.PLAYER:
			_player_tick(id, actor)
		elif actor.health > 0:
			_bot_tick(id, actor)

	for id in projectiles.keys():
		var shot: Array = projectiles[id]
		var end: Vector3 = shot[0] + shot[1] * Motor.DT
		var hit := _ray(shot[0], end, shot[2])
		if not hit.is_empty():
			_damage_hit(hit, Attack.PROJECTILE)
			projectiles.erase(id)
		elif tick_number >= shot[3]:
			projectiles.erase(id)
		else:
			shot[0] = end
	for id in traces.keys():
		if tick_number >= traces[id][2]:
			traces.erase(id)


func _player_tick(id: int, actor: Actor) -> void:
	var seq := actor.ack + 1
	if not actor.pending.has(seq) and not actor.pending.is_empty():
		actor.missing_ticks += 1
		if actor.missing_ticks >= 3:
			seq = int(actor.pending.keys().min())
	var command: PackedFloat32Array = actor.pending.get(seq, PackedFloat32Array())
	if command.is_empty():
		if actor.health > 0:
			actor.motor.tick(Vector2.ZERO, actor.yaw, false, actor.profile, Map.PAD)
		return
	actor.ack = seq
	actor.pending.erase(seq)
	actor.missing_ticks = 0
	actor.yaw = command[3]
	actor.pitch = command[4]
	actor.profile = int(command[6])
	if actor.health > 0:
		actor.motor.tick(Vector2(command[1], command[2]), actor.yaw, bool(command[5]), actor.profile, Map.PAD)
		attack(id, int(command[7]))


func _bot_tick(id: int, actor: Actor) -> void:
	var offset := Vector3.ZERO
	var nearest := 17.0
	for target in actors.values():
		if target.kind != Kind.PLAYER or target.health <= 0:
			continue
		var candidate: Vector3 = target.motor.position - actor.motor.position
		if candidate.length() < nearest:
			offset = candidate
			nearest = candidate.length()

	var axis := Vector2.ZERO
	var attack_range := 1.65 if actor.kind == Kind.MELEE_AI else 13.0
	if not offset.is_zero_approx():
		actor.yaw = atan2(-offset.x, -offset.z)
		actor.pitch = atan2(offset.y, Motor.horizontal(offset).length())
		var target_eye := actor.motor.position + Motor.EYE + offset
		var obstruction := _ray(actor.motor.position + Motor.EYE, target_eye, id)
		var blocked: bool = not obstruction.is_empty() and not obstruction.collider.has_meta("actor_id")
		if nearest > attack_range or blocked:
			axis = Vector2(0, -1)
		elif tick_number >= actor.next_attack:
			attack(id, Attack.MELEE if actor.kind == Kind.MELEE_AI else Attack.PROJECTILE)
			actor.next_attack = tick_number + (48 if actor.kind == Kind.MELEE_AI else 82)
	actor.motor.tick(axis, actor.yaw, false, 0, Map.PAD, 4.0)


func attack(id: int, weapon: int) -> void:
	if weapon == Attack.NONE:
		return
	var actor := actors[id]
	var start := actor.motor.position + Motor.EYE
	var forward := aim(actor.yaw, actor.pitch)
	if weapon == Attack.PROJECTILE:
		if projectiles.size() < MAX_PROJECTILES:
			projectiles[next_effect] = [start, forward * 28.0, id, tick_number + 180]
			next_effect += 1
		return

	var end := start + forward * (2.05 if weapon == Attack.MELEE else 90.0)
	var hit := _ray(start, end, id)
	if not hit.is_empty():
		_damage_hit(hit, weapon)
		end = hit.position
	traces[next_effect] = [start, end, tick_number + 8, weapon]
	next_effect += 1


static func aim(yaw: float, pitch: float) -> Vector3:
	return Vector3.FORWARD.rotated(Vector3.RIGHT, pitch).rotated(Vector3.UP, yaw)


func _ray(start: Vector3, end: Vector3, source: int) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(start, end, 3)
	query.hit_from_inside = true
	if actors.has(source):
		query.exclude = [actors[source].motor.get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(query)


func _damage_hit(hit: Dictionary, weapon: int) -> void:
	if not hit.collider.has_meta("actor_id"):
		return
	var id: int = hit.collider.get_meta("actor_id")
	if not actors.has(id):
		return
	var target := actors[id]
	if target.health <= 0:
		return
	target.health = maxi(0, target.health - DAMAGE[weapon])
	if target.health == 0:
		target.respawn_at = tick_number + RESPAWN_TICKS
		target.motor.collision_layer = 0
