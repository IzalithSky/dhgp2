extends SceneTree

const Arena = preload("res://game/arena.gd")
const Command = preload("res://game/command.gd")
const Map = preload("res://game/test_map.gd")
const Motor = preload("res://game/motor.gd")
const Session = preload("res://game/session.gd")

const WARMUP := 30
const SAMPLES := 120
const MOVE_BATCH := 72
const SHOT_BATCH := 32
const REPLAY_COMMANDS := 12

var samples := {}
var session: Session


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var entry: String = ProjectSettings.get_setting("application/run/main_scene")
	if change_scene_to_file(entry) != OK:
		quit(1)
		return
	await scene_changed
	await process_frame
	current_scene.find_child("Singleplayer", true, false).pressed.emit()
	current_scene.find_child("StartSingleplayer", true, false).pressed.emit()
	session = current_scene.session
	var rendered := DisplayServer.get_name() != "headless"
	if rendered:
		await _render_frames()
	else:
		# Drive the real simulation explicitly so setup and frame pacing stay
		# outside each timed region. No remote sockets are needed for replay.
		session.set_physics_process(false)
		session.view.set_process(false)
		await physics_frame
		_movement_and_weapons()
		await _arena_ticks()
		await _prediction()

	var version := Engine.get_version_info()
	var result := {
		"engine": version.string + "." + version.hash.left(9),
		"samples": samples,
	}
	if rendered:
		result["renderer"] = [RenderingServer.get_current_rendering_method(), str(root.size)]
	var output := FileAccess.open(OS.get_environment("DHGP2_PROFILE_OUT"), FileAccess.WRITE)
	if output == null:
		printerr("Could not write performance samples.")
		quit(1)
		return
	output.store_string(JSON.stringify(result))
	output.close()
	print("PROFILE: ", "rendered" if rendered else "headless")
	session.stop()
	# Fixed FPS advances simulation time faster than the audio mixer's wall clock.
	var audio_deadline := Time.get_ticks_msec() + 150
	while Time.get_ticks_msec() < audio_deadline:
		await process_frame
	quit()


func _sample(metric: String, value: float) -> void:
	if not samples.has(metric):
		samples[metric] = []
	samples[metric].append(value)


func _movement_and_weapons() -> void:
	var arena := session.arena
	var motor := arena.actors[session.own].motor
	var commands: Array[PackedFloat32Array] = []
	for i in range(MOVE_BATCH):
		commands.append(Command.make(i + 1, Vector2.UP, sin(i * 0.12) * 0.65, 0.0,
			i % 44 == 7, 0, false, i > 56))
	for repeat in range(-WARMUP, SAMPLES):
		motor.reset(Vector3(-4, 0.87, 11))
		var start := Time.get_ticks_usec()
		for command in commands:
			motor.apply_command(command, Map.PAD)
		var elapsed := Time.get_ticks_usec() - start
		if repeat >= 0:
			_sample("cpm_tick_us", float(elapsed) / MOVE_BATCH)

	motor.reset(Map.PLAYER_SPAWNS[0])
	var shooter := arena.actors[session.own]
	for repeat in range(-WARMUP, SAMPLES):
		var start := Time.get_ticks_usec()
		for i in range(SHOT_BATCH):
			shooter.inventory.loaded = 1
			shooter.ready_at[Arena.Attack.REVOLVER] = 0
			arena.attack(session.own, Arena.Attack.REVOLVER)
		var elapsed := Time.get_ticks_usec() - start
		arena.projectiles.clear()
		if repeat >= 0:
			_sample("revolver_fire_us", float(elapsed) / SHOT_BATCH)


func _drive(seq: int, player := 1) -> PackedFloat32Array:
	var phase := seq + player * 13
	var attack := Arena.Attack.NONE
	if phase % 15 == 0:
		attack = Arena.Attack.SHOTGUN if phase % 30 == 0 else Arena.Attack.REVOLVER
	return Command.make(seq, Vector2.UP, wrapf(phase * 0.045, -PI, PI), 0.0,
		phase % 51 == 0, attack, false, phase % 90 > 78)


func _arena_ticks() -> void:
	var arena := session.arena
	for index in range(1, Map.PLAYER_SPAWNS.size()):
		arena.add_actor(index + 1, Arena.Kind.PLAYER, Map.PLAYER_SPAWNS[index])
		session.roster[index + 1] = Arena.Kind.PLAYER
	await physics_frame
	for tick in range((WARMUP + SAMPLES) * Arena.SNAPSHOT_INTERVAL):
		var batch: Array[PackedFloat32Array] = []
		for player in range(1, Map.PLAYER_SPAWNS.size() + 1):
			batch.append(_drive(tick + 1, player))
		var start := Time.get_ticks_usec()
		for index in range(batch.size()):
			arena.submit(index + 1, batch[index])
		arena.tick()
		var elapsed := Time.get_ticks_usec() - start
		var measuring := tick >= WARMUP * Arena.SNAPSHOT_INTERVAL
		if measuring:
			_sample("arena_tick_us", elapsed)
		if arena.tick_number % Arena.SNAPSHOT_INTERVAL == 0:
			start = Time.get_ticks_usec()
			session._publish()
			elapsed = Time.get_ticks_usec() - start
			if measuring:
				_sample("snapshot_view_us", elapsed)
		session.view._process(Motor.DT)
		# Allow queued effects to be freed between ticks.
		await physics_frame


func _prediction() -> void:
	# Use a stable live snapshot across all repetitions, including remote hulls.
	for actor in session.arena.actors.values():
		actor.motor.reset(actor.spawn)
		actor.health = Arena.MAX_HEALTH
	session._publish()
	var rows := session.latest_rows.duplicate(true)
	var roster := session.roster.duplicate()
	session.stop()
	await physics_frame
	session.mode = Session.Mode.CLIENT
	session.welcome(1, Map.PLAYER_SPAWNS[0], roster, Arena.MapId.TEST)
	for seq in range(1, REPLAY_COMMANDS + 1):
		session.history.append(_drive(seq))
	for repeat in range(-WARMUP, SAMPLES):
		session.pending_snapshot = [0, rows]
		var start := Time.get_ticks_usec()
		session._reconcile()
		var elapsed := Time.get_ticks_usec() - start
		if repeat >= 0:
			_sample("reconcile_12_us", elapsed)


func _render_frames() -> void:
	session.local_input = _drive
	for i in range(WARMUP):
		await RenderingServer.frame_post_draw
	# The runner fixes game time at 60 Hz. Measure real elapsed frame time,
	# including the draw, instead of reading the simulated frame delta.
	var start := Time.get_ticks_usec()
	for i in range(SAMPLES):
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		_sample("frame_ms", (now - start) / 1000.0)
		start = now
		_sample("draw_calls", Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		_sample("static_mib", Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0)
