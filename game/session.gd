extends Node3D

signal entered
signal ended(reason: String)

const Arena = preload("res://game/arena.gd")
const Inventory = preload("res://game/inventory.gd")
const Command = preload("res://game/command.gd")
const Motor = preload("res://game/motor.gd")
const View = preload("res://game/session_view.gd")
const DEFAULT_PORT := 27020
const CONNECT_TIMEOUT := 8.0
const LEAVE_TIMEOUT := 2.0
const SNAPSHOT_PART_BYTES := 1100
const MAX_SNAPSHOT_BYTES := 256 * 1024

enum Mode { CLOSED, SINGLEPLAYER, HOST, DEDICATED, CLIENT }

var mode := Mode.CLOSED
var arena: Arena
var view: View
var predicted: Motor
var blockers: Dictionary[int, Motor] = {}
var own := 0
var local_input := Callable()
var history: Array[PackedFloat32Array] = []
var roster := {}
var spawn_slots := {}
var sequence := 0
var ack := 0
var server_tick := 0
var snapshot_tick := 0
var snapshot_part := 0
var snapshot_bytes := PackedByteArray()
var pending_snapshot: Array = []
var latest_rows := {}
var latest_pickups := {}
var connect_time := 0.0
var leave_time := 0.0
var mission_state := {}
var local_mission: Arena.CarmickMission
var local_objectives := {}


func _ready() -> void:
	# The server sends roster changes itself. Clients never relay traffic
	# to each other, including when several disconnect in one ENet poll.
	multiplayer.server_relay = false
	multiplayer.peer_connected.connect(_add_player)
	multiplayer.peer_disconnected.connect(_remove_player)
	multiplayer.connection_failed.connect(func(): stop("Could not connect to the server."))
	multiplayer.server_disconnected.connect(func(): stop("" if leave_time > 0.0 else "Connection to the server lost."))


func start_server(kind: Mode, port := DEFAULT_PORT, map_id := Arena.MapId.TEST) -> Error:
	if mode != Mode.CLOSED:
		return ERR_ALREADY_IN_USE
	if not Arena.map_available(map_id):
		return ERR_FILE_NOT_FOUND
	if kind != Mode.SINGLEPLAYER:
		var peer := ENetMultiplayerPeer.new()
		var result := peer.create_server(port, Arena.player_spawns(map_id).size() - int(kind == Mode.HOST), 3)
		if result != OK:
			return result
		multiplayer.multiplayer_peer = peer
	mode = kind
	if not _create_arena(map_id):
		stop()
		return ERR_FILE_NOT_FOUND
	arena.spawn_bots()
	for id in arena.actors:
		roster[id] = arena.actors[id].kind
	if mode != Mode.DEDICATED:
		own = 1
		_add_player(own)
		entered.emit()
	return OK


func join(address: String, port := DEFAULT_PORT) -> Error:
	if mode != Mode.CLOSED:
		return ERR_ALREADY_IN_USE
	var peer := ENetMultiplayerPeer.new()
	var result := peer.create_client(address, port, 3)
	if result != OK:
		return result
	mode = Mode.CLIENT
	multiplayer.multiplayer_peer = peer
	connect_time = CONNECT_TIMEOUT
	return OK


func leave() -> void:
	if mode != Mode.CLIENT or own == 0:
		stop()
	elif leave_time <= 0.0:
		# Keep polling ENet until the server acknowledges the disconnect.
		leave_time = LEAVE_TIMEOUT
		multiplayer.multiplayer_peer.disconnect_peer(1)


func stop(reason := "") -> void:
	leave_time = 0.0
	mode = Mode.CLOSED
	if multiplayer.has_multiplayer_peer():
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	if is_instance_valid(arena):
		if view:
			view.audio.stop()
		remove_child(arena)
		arena.queue_free()
	arena = null
	view = null
	predicted = null
	blockers.clear()
	own = 0
	sequence = 0
	ack = 0
	server_tick = 0
	snapshot_tick = 0
	snapshot_part = 0
	snapshot_bytes.clear()
	roster.clear()
	spawn_slots.clear()
	history.clear()
	pending_snapshot.clear()
	latest_rows.clear()
	latest_pickups.clear()
	mission_state.clear()
	local_mission = null
	local_objectives = {}
	ended.emit(reason)


func _create_arena(map_id: Arena.MapId) -> bool:
	arena = Arena.new()
	arena.map_id = map_id
	arena.dedicated = mode == Mode.DEDICATED
	arena.predicting = mode == Mode.CLIENT
	add_child(arena)
	if not arena.map_loaded:
		return false
	if mode != Mode.DEDICATED:
		view = View.new()
		arena.add_child(view)
		view.audio.start()
	return true


func _add_player(id: int) -> void:
	if mode != Mode.HOST and mode != Mode.DEDICATED and mode != Mode.SINGLEPLAYER:
		return
	var slot := arena.player_spawn_slot(spawn_slots.values())
	if slot < 0:
		return
	spawn_slots[id] = slot
	var spawn: Vector3 = Arena.player_spawns(arena.map_id)[slot]
	arena.add_actor(id, Arena.Kind.PLAYER, spawn)
	roster[id] = Arena.Kind.PLAYER
	if id != 1:
		welcome.rpc_id(id, id, spawn, roster, arena.map_id)
		for existing in spawn_slots:
			if existing != 1 and existing != id:
				member.rpc_id(existing, id, Arena.Kind.PLAYER)


func _remove_player(id: int) -> void:
	if mode != Mode.HOST and mode != Mode.DEDICATED:
		return
	arena.remove_actor(id)
	spawn_slots.erase(id)
	roster.erase(id)
	# ENet can close several peers before emitting their individual signals.
	var host := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	for existing in spawn_slots:
		if existing != 1 and host.get_peer(existing).get_state() == ENetPacketPeer.STATE_CONNECTED:
			member.rpc_id(existing, id, -1)
	if arena.mission and mode == Mode.DEDICATED and spawn_slots.is_empty():
		var map_id := arena.map_id
		remove_child(arena)
		arena.queue_free()
		roster.clear()
		mission_state.clear()
		if not _create_arena(map_id):
			stop(Arena.install_message(map_id))


@rpc("authority", "call_remote", "reliable", 0)
func welcome(id: int, spawn: Vector3, members: Dictionary, map_id: Arena.MapId) -> void:
	if mode != Mode.CLIENT or own != 0:
		return
	if not Arena.map_available(map_id) or not _create_arena(map_id):
		stop(Arena.install_message(map_id))
		return
	own = id
	roster = members
	predicted = Motor.new()
	arena.add_child(predicted)
	predicted.set_solid(false)
	predicted.reset(spawn)
	entered.emit()


@rpc("authority", "call_remote", "reliable", 0)
func member(id: int, kind: int) -> void:
	if kind < 0:
		roster.erase(id)
	else:
		roster[id] = kind


@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func inputs(batch: PackedFloat32Array) -> void:
	if mode == Mode.HOST or mode == Mode.DEDICATED:
		arena.submit(multiplayer.get_remote_sender_id(), batch)


@rpc("authority", "call_remote", "unreliable_ordered", 2)
func snapshot(tick: int, acknowledged: int, raw_size: int, part: int, last: bool, data: PackedByteArray) -> void:
	if mode != Mode.CLIENT or own == 0 or tick <= server_tick or raw_size <= 0 or raw_size > MAX_SNAPSHOT_BYTES:
		return
	if part == 0:
		snapshot_tick = tick
		snapshot_part = 0
		snapshot_bytes.clear()
	# Only a complete snapshot can replace the previous authoritative state.
	if tick != snapshot_tick or part != snapshot_part or snapshot_bytes.size() + data.size() > MAX_SNAPSHOT_BYTES:
		return
	snapshot_bytes.append_array(data)
	snapshot_part += 1
	if not last:
		return
	var decoded := snapshot_bytes.decompress(raw_size, FileAccess.COMPRESSION_DEFLATE)
	snapshot_bytes.clear()
	if decoded.is_empty():
		return
	var payload: Array = bytes_to_var(decoded)
	server_tick = tick
	pending_snapshot = [acknowledged, payload[0]]
	view.push(tick, own, roster, payload[0], payload[1], payload[2])
	view.audio.receive(payload[3], own)
	_show_objectives(payload[4], payload[0])
	latest_pickups = payload[5]
	view.show_pickups(latest_pickups)
	view.show_hitmarks(payload[6])


func _physics_process(delta: float) -> void:
	if mode == Mode.CLOSED:
		return
	if leave_time > 0.0:
		leave_time -= delta
		if leave_time <= 0.0:
			stop()
		return
	if mode == Mode.CLIENT and own == 0:
		connect_time -= delta
		if connect_time <= 0:
			stop("Connection timed out.")
		return
	if mode == Mode.CLIENT:
		_reconcile()
	var local_yaw := 0.0
	if own != 0 and not mission_finished():
		# Capture only the fresh move so reconciliation cannot replay camera impulses.
		view.begin_local_motion(_local_motor())
		sequence += 1
		var command := Command.make(sequence, Vector2.ZERO, 0.0, 0.0, false, 0)
		if local_input.is_valid():
			command = local_input.call(sequence)
		local_yaw = command[3]
		if mode == Mode.CLIENT:
			_client_tick(command)
		else:
			arena.submit(own, command)

	if mode != Mode.CLIENT:
		arena.tick()
		if view:
			# Local shot animation reads the contact cue on this same tick.
			view.audio.receive(arena.sound_events, own)
		if arena.tick_number % Arena.SNAPSHOT_INTERVAL == 0:
			_publish()
	if own != 0:
		if mode == Mode.CLIENT:
			if latest_rows.has(own):
				var row: Array = latest_rows[own]
				view.sample_local_motion(predicted, row[5], row[3], row[8], local_yaw)
		else:
			var actor := arena.actors[own]
			view.sample_local_motion(actor.motor, actor.life, actor.health, actor.damage_from, local_yaw)


func _client_tick(command: PackedFloat32Array) -> void:
	history.append(command)
	if history.size() > Command.WINDOW:
		history.pop_front()
	if latest_rows.has(own) and latest_rows[own][3] > 0:
		predicted.apply_command(command, arena.pad)
	var batch := PackedFloat32Array()
	var oldest := maxi(0, history.size() - Command.HISTORY)
	for i in range(oldest, history.size()):
		batch.append_array(history[i])
	inputs.rpc_id(1, batch)


func _reconcile() -> void:
	if pending_snapshot.is_empty():
		return
	ack = pending_snapshot[0]
	latest_rows = pending_snapshot[1]
	pending_snapshot = []
	while not history.is_empty() and history.front()[0] <= ack:
		history.pop_front()
	_sync_blockers()
	if not latest_rows.has(own):
		return
	var row: Array = latest_rows[own]
	predicted.restore(row[0])
	if row[3] > 0 and not mission_finished():
		for command in history:
			predicted.apply_command(command, arena.pad)


func _sync_blockers() -> void:
	for id in blockers.keys():
		if not latest_rows.has(id) or latest_rows[id][3] <= 0:
			var blocker := blockers[id]
			blocker.set_solid(false)
			blocker.queue_free()
			blockers.erase(id)
	for id in latest_rows:
		var row: Array = latest_rows[id]
		if id == own or row[3] <= 0:
			continue
		if not blockers.has(id):
			var blocker := Motor.new()
			arena.add_child(blocker)
			blockers[id] = blocker
		blockers[id].restore(row[0])


func _publish() -> void:
	var rows := {}
	for id in arena.actors:
		var actor := arena.actors[id]
		var windup_until := actor.nav.windup_until if actor.nav else -1
		rows[id] = [actor.motor.save_state(), actor.yaw, actor.pitch, actor.health, actor.weapon, actor.life,
			actor.shot_tick, actor.death, actor.damage_from, actor.damage_tick, actor.kind, windup_until,
			actor.inventory.stacks.duplicate() if actor.inventory else {}, actor.reload_until, actor.shot_weapon]
		if actor.inventory:
			rows[id].append(actor.shotgun_reload)
			rows[id].append(actor.inventory.equipped_id)
		else:
			rows[id].append(actor.npc_template)
			rows[id].append(actor.nav.stagger_until if actor.nav else 0)
	var shots := {}
	for id in arena.projectiles:
		var shot := arena.projectiles[id]
		shots[id] = [shot.position, shot.origin, shot.birth_tick, shot.velocity.normalized(), shot.weapon]
	var objectives := arena.mission.state() if arena.mission else {}
	if mode == Mode.HOST or mode == Mode.DEDICATED:
		_send_snapshot([rows, shots, arena.traces, arena.sound_events, objectives, arena.pickups, arena.hitmarks])
	if view:
		latest_rows = rows
		view.push(arena.tick_number, own, roster, rows, shots, arena.traces)
		_show_objectives(objectives, rows)
		view.show_pickups(arena.pickups)
		view.show_hitmarks(arena.hitmarks)


func _send_snapshot(state: Array) -> void:
	if spawn_slots.size() <= int(spawn_slots.has(1)):
		return
	var raw := var_to_bytes(state)
	var compressed := raw.compress(FileAccess.COMPRESSION_DEFLATE)
	var part := 0
	for offset in range(0, compressed.size(), SNAPSHOT_PART_BYTES):
		var end := mini(offset + SNAPSHOT_PART_BYTES, compressed.size())
		var packet := compressed.slice(offset, end)
		for id in spawn_slots:
			if id != 1:
				snapshot.rpc_id(id, arena.tick_number, arena.actors[id].ack, raw.size(),
					part, end == compressed.size(), packet)
		part += 1


func _show_objectives(objectives: Dictionary, rows: Dictionary) -> void:
	if objectives.is_empty():
		return
	mission_state = objectives
	local_mission = arena.mission
	local_objectives = objectives
	if arena.mission is Arena.FortressMission:
		local_mission = null
		local_objectives = {}
		if rows.has(own):
			var index: int = arena.mission.region_at(arena.to_global(rows[own][0][0]))
			if index >= 0:
				local_mission = arena.mission.regions[index]
				local_objectives = objectives["regions"][index]
	view.show_capture_points(local_mission, local_objectives)
	view.show_extractions(arena.mission, objectives)


func mission_finished() -> bool:
	return mission_state.get("phase", Arena.CarmickMission.Phase.WAITING) >= Arena.CarmickMission.Phase.VICTORY


func camera_position() -> Vector3:
	return _local_motor().eye_position()


func camera_motion(yaw: float, delta: float, weight: float, jump_scale: float, land_scale: float) -> Vector3:
	return view.local_camera_motion(_local_motor(), yaw, delta, weight, jump_scale, land_scale)


func local_health() -> int:
	if mode == Mode.CLIENT:
		return latest_rows[own][3] if latest_rows.has(own) else Arena.MAX_HEALTH
	return arena.actors[own].health


func local_death() -> Array:
	if mode == Mode.CLIENT:
		return latest_rows[own][7] if latest_rows.has(own) else []
	return arena.actors[own].death


func local_speed() -> float:
	return Motor.horizontal(_local_motor().velocity).length()


func local_sprinting() -> bool:
	return _local_motor().sprinting


func local_ammo(weapon: int) -> int:
	return Inventory.loaded_rounds(local_inventory(), weapon, local_equipped_id())


func local_equipped_id() -> int:
	if mode == Mode.CLIENT:
		return latest_rows[own][16] if latest_rows.has(own) else 0
	return arena.actors[own].inventory.equipped_id


func local_weapon() -> int:
	if mode == Mode.CLIENT:
		return latest_rows[own][4] if latest_rows.has(own) else Arena.Attack.NONE
	return arena.actors[own].weapon


func local_inventory() -> Dictionary:
	if mode == Mode.CLIENT:
		return latest_rows[own][12] if latest_rows.has(own) else {}
	return arena.actors[own].inventory.stacks


func aimed_pickup(yaw: float, pitch: float) -> Array:
	var items: Dictionary = latest_pickups if mode == Mode.CLIENT else arena.pickups
	var id := Arena.pickup_target(items, camera_position(), Arena.aim(yaw, pitch),
		arena.get_world_3d().direct_space_state)
	return items.get(id, [])


func local_reload_weapon() -> int:
	if mode == Mode.CLIENT:
		var row: Array = latest_rows.get(own, [])
		return row[4] if not row.is_empty() and row[13] > 0 else Arena.Attack.NONE
	var actor := arena.actors[own]
	return actor.weapon if actor.reload_until > 0 else Arena.Attack.NONE


func local_shotgun_reload() -> Vector2i:
	# The deadline distinguishes consecutive insertions, even after a lost snapshot.
	if mode == Mode.CLIENT:
		var row: Array = latest_rows.get(own, [])
		return Vector2i(row[15], row[13]) if not row.is_empty() else Vector2i.ZERO
	var actor := arena.actors[own]
	return Vector2i(actor.shotgun_reload, actor.reload_until)


func local_shot() -> Vector2i:
	if mode == Mode.CLIENT:
		var row: Array = latest_rows.get(own, [])
		return Vector2i(row[6], row[14]) if not row.is_empty() else Vector2i(-1, Arena.Attack.NONE)
	var actor := arena.actors[own]
	return Vector2i(actor.shot_tick, actor.shot_weapon)


func _local_motor() -> Motor:
	return predicted if mode == Mode.CLIENT else arena.actors[own].motor
