extends Node3D

const LabArena = preload("res://tests/crowd_lab_arena.gd")
const Motor = preload("res://game/motor.gd")

@onready var camera: Camera3D = $FreeCamera

var arena: LabArena
var director_label: Label
var mode_label: Label
var metrics_label: Label
var roster: GridContainer
var benchmark := false
var rendered := false
var use_director := true
var one_way := false
var paused := false
var ready_to_run := false
var mob_count := 16
var tick_limit := 720
var crossed := {}
var first_cross_tick := 0
var stalled_mob_ticks := 0
var path_queries := 0
var path_query_usec := 0
var max_paths_per_tick := 0
var peak_memory := 0.0
var tick_samples := PackedFloat64Array()
var frame_samples := PackedFloat64Array()
var render_cpu_samples := PackedFloat64Array()
var render_gpu_samples := PackedFloat64Array()
var draw_call_samples := PackedFloat64Array()
var last_frame_usec := 0


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	benchmark = args.has("--benchmark")
	use_director = not args.has("--direct")
	one_way = args.has("--one-way")
	rendered = DisplayServer.get_name() != "headless"
	mob_count = _option(args, "--mobs", 16)
	tick_limit = _option(args, "--ticks", 720)
	if mob_count < 4 or mob_count > 64 or mob_count % 4 != 0 or tick_limit <= 0:
		push_error("Crowd lab needs 4–64 mobs in multiples of four and a positive tick count.")
		get_tree().quit(1)
		return
	if not benchmark and not rendered:
		push_error("Open the crowd lab with rendering for free camera, or pass --benchmark for a headless run.")
		get_tree().quit(1)
		return
	camera.position = Vector3(0, 26.5, 5)
	camera.look_at(Vector3.ZERO)
	if rendered:
		_hud()
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if not benchmark else Input.MOUSE_MODE_VISIBLE
		if benchmark:
			RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
			RenderingServer.frame_post_draw.connect(_sample_frame)
	_restart()


func _restart() -> void:
	ready_to_run = false
	paused = false
	if arena:
		remove_child(arena)
		arena.queue_free()
	arena = LabArena.new()
	arena.crowd_director_enabled = use_director
	arena.profile_mob_paths = true
	add_child(arena)
	if rendered:
		_update_mode_label()
		metrics_label.text = ""
		roster.hide()
	crossed.clear()
	first_cross_tick = 0
	stalled_mob_ticks = 0
	path_queries = 0
	path_query_usec = 0
	max_paths_per_tick = 0
	peak_memory = 0
	tick_samples.clear()
	frame_samples.clear()
	render_cpu_samples.clear()
	render_gpu_samples.clear()
	draw_call_samples.clear()
	last_frame_usec = 0
	var map := arena.navigation_region.get_navigation_map()
	var left := LabArena.target_feet(-1)
	var right := LabArena.target_feet(1)
	for attempt in 120:
		await get_tree().physics_frame
		if NavigationServer3D.map_get_iteration_id(map) > 0 \
				and NavigationServer3D.map_get_closest_point_owner(map, left) == arena.navigation_region.get_rid():
			break
	var path := NavigationServer3D.map_get_path(map, left, right, true)
	if path.is_empty() or path[-1].distance_to(right) > 0.2:
		push_error("Crowd lab failed to connect the two rooms on the navigation mesh.")
		get_tree().quit(1)
		return
	arena.populate(mob_count, one_way)
	for id in arena.actors:
		if arena.actors[id].health <= 0:
			push_error("Crowd lab spawn %d is obstructed." % id)
			get_tree().quit(1)
			return
	arena.show_actors()
	if rendered:
		_update_roster()
		_update_metrics()
	ready_to_run = true


func _physics_process(_delta: float) -> void:
	if not ready_to_run or paused:
		return
	var started := Time.get_ticks_usec()
	arena.tick()
	var duration := Time.get_ticks_usec() - started
	if benchmark:
		tick_samples.append(duration)
		peak_memory = maxf(peak_memory, Performance.get_monitor(Performance.MEMORY_STATIC))
	var queries := 0
	var query_time := 0
	for id in arena.directions:
		var actor := arena.actors[id]
		var at := actor.motor.position
		var direction := arena.directions[id]
		queries += actor.nav.path_queries
		query_time += actor.nav.path_query_usec
		actor.nav.path_queries = 0
		actor.nav.path_query_usec = 0
		if at.x * direction > LabArena.EXIT_X + Motor.BODY_WIDTH:
			if not crossed.has(id):
				crossed[id] = arena.tick_number
				if first_cross_tick == 0:
					first_cross_tick = arena.tick_number
		elif absf(at.x) < LabArena.EXIT_X + 2.5 and not actor.nav.heading.is_zero_approx() \
				and Motor.horizontal(actor.motor.velocity).length_squared() < 1.0:
			stalled_mob_ticks += 1
	max_paths_per_tick = maxi(max_paths_per_tick, queries)
	path_queries += queries
	path_query_usec += query_time
	if rendered:
		arena.show_actors()
		_update_metrics()
	if benchmark and arena.tick_number >= tick_limit:
		_finish()


func _hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 8)
	_hud_panel(layer, stack, Control.PRESET_TOP_LEFT)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	stack.add_child(header)
	director_label = Label.new()
	director_label.add_theme_font_size_override("font_size", 20)
	director_label.add_theme_color_override("font_color", Color("#0f1924"))
	header.add_child(director_label)
	mode_label = Label.new()
	mode_label.add_theme_font_size_override("font_size", 18)
	header.add_child(mode_label)
	metrics_label = Label.new()
	metrics_label.modulate = Color("#c6d5e7")
	stack.add_child(metrics_label)
	roster = GridContainer.new()
	roster.columns = 3
	roster.add_theme_constant_override("h_separation", 18)
	_hud_panel(layer, roster, Control.PRESET_TOP_RIGHT)
	if not benchmark:
		var controls := Label.new()
		controls.text = "T director  ·  F traffic  ·  Space pause  ·  R reset  ·  Esc quit\nWASD fly  ·  Q/E lower/raise  ·  Shift fast  ·  Tab mouse"
		controls.modulate = Color("#a9bfce")
		_hud_panel(layer, controls, Control.PRESET_BOTTOM_LEFT)


func _hud_panel(layer: CanvasLayer, content: Control, anchor: Control.LayoutPreset) -> void:
	var panel := PanelContainer.new()
	layer.add_child(panel)
	var background := StyleBoxFlat.new()
	background.bg_color = Color("#131c27f5")
	background.set_corner_radius_all(6)
	background.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel", background)
	panel.add_child(content)
	panel.set_anchors_and_offsets_preset(anchor, Control.PRESET_MODE_MINSIZE, 20)
	if anchor == Control.PRESET_TOP_RIGHT:
		panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	elif anchor == Control.PRESET_BOTTOM_LEFT:
		panel.grow_vertical = Control.GROW_DIRECTION_BEGIN


func _update_roster() -> void:
	for child in roster.get_children():
		roster.remove_child(child)
		child.queue_free()
	_roster_row("Spawns", "A  Archers", "M  Melee", Color("#c6d5e7"))
	for direction: int in [1, -1]:
		var archers := 0
		var melee := 0
		for id in arena.directions:
			if arena.directions[id] == direction:
				if arena.actors[id].kind == LabArena.Kind.RANGED_AI:
					archers += 1
				else:
					melee += 1
		if archers + melee > 0:
			var blue := direction == 1
			_roster_row("Blue" if blue else "Yellow", str(archers), str(melee), LabArena.TEAL if blue else LabArena.AMBER)
	roster.show()
	roster.get_parent().reset_size()


func _roster_row(group: String, archers: String, melee: String, tint: Color) -> void:
	for value in [group, archers, melee]:
		var label := Label.new()
		label.text = value
		label.modulate = tint
		if value != group:
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		roster.add_child(label)


func _update_metrics() -> void:
	metrics_label.text = "%d / %d crossed    %.1f s    %d path queries\nTarget hits    %d melee    %d arrows" % [
		crossed.size(), mob_count, arena.tick_number * Motor.DT, path_queries,
		arena.target_hits.get(LabArena.Attack.MELEE, 0), arena.target_hits.get(LabArena.Attack.BOW, 0)]


func _process(delta: float) -> void:
	if benchmark or not rendered:
		return
	var x := float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
	var z := float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
	var y := float(Input.is_physical_key_pressed(KEY_E)) - float(Input.is_physical_key_pressed(KEY_Q))
	var direction := camera.basis * Vector3(x, 0, z) + Vector3.UP * y
	var speed := 28.0 if Input.is_physical_key_pressed(KEY_SHIFT) else 12.0
	camera.position += direction.limit_length(1.0) * speed * delta


func _input(event: InputEvent) -> void:
	if benchmark:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var angles := camera.rotation
		angles.y -= event.relative.x * 0.0025
		angles.x = clampf(angles.x - event.relative.y * 0.0025, -1.55, 1.55)
		camera.rotation = angles
	if event is not InputEventKey or not event.pressed or event.echo:
		return
	var key: int = event.physical_keycode if event.physical_keycode else event.keycode
	match key:
		KEY_ESCAPE:
			get_tree().quit()
		KEY_TAB:
			get_viewport().set_input_as_handled()
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED
		KEY_SPACE:
			paused = not paused
			_update_mode_label()
		KEY_R, KEY_T, KEY_F:
			if ready_to_run:
				if key == KEY_T:
					use_director = not use_director
				if key == KEY_F:
					one_way = not one_way
				_restart()


func _update_mode_label() -> void:
	var enabled := arena.crowd_director_enabled
	director_label.text = "DIRECTOR ON" if enabled else "DIRECTOR OFF"
	var status := StyleBoxFlat.new()
	status.bg_color = Color("#85efbb") if enabled else Color("#ff9f99")
	status.set_corner_radius_all(4)
	status.set_content_margin_all(5)
	director_label.add_theme_stylebox_override("normal", status)
	mode_label.text = "One-way" if one_way else "Opposing"
	if paused:
		mode_label.text += "  ·  Paused"


func _sample_frame() -> void:
	if not ready_to_run:
		return
	var now := Time.get_ticks_usec()
	if last_frame_usec > 0:
		frame_samples.append((now - last_frame_usec) / 1000.0)
	last_frame_usec = now
	var viewport := get_viewport().get_viewport_rid()
	draw_call_samples.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var cpu := RenderingServer.viewport_get_measured_render_time_cpu(viewport)
	var gpu := RenderingServer.viewport_get_measured_render_time_gpu(viewport)
	if cpu > 0.0:
		render_cpu_samples.append(cpu)
	if gpu > 0.0:
		render_gpu_samples.append(gpu)


func _finish() -> void:
	ready_to_run = false
	if path_queries == 0 or (use_director and max_paths_per_tick > 1):
		push_error("Crowd lab did not exercise the expected path-query policy.")
		get_tree().quit(1)
		return
	var first_cross_s: Variant = null
	if first_cross_tick > 0:
		first_cross_s = first_cross_tick * Motor.DT
	var result := {
		"director": use_director, "mobs": mob_count, "ticks": arena.tick_number,
		"crossed": crossed.size(), "first_cross_s": first_cross_s,
		"melee_hits": arena.target_hits.get(LabArena.Attack.MELEE, 0),
		"arrow_hits": arena.target_hits.get(LabArena.Attack.BOW, 0),
		"stalled_mob_ticks": stalled_mob_ticks, "path_queries": path_queries, "max_paths_per_tick": max_paths_per_tick,
		"path_total_ms": path_query_usec / 1000.0,
		"tick_median_us": _percentile(tick_samples, 0.50), "tick_p95_us": _percentile(tick_samples, 0.95),
		"tick_max_us": _percentile(tick_samples, 1.0),
		"heap_mib": peak_memory / 1048576.0,
		"frame_p95_ms": _percentile(frame_samples, 0.95),
		"render_cpu_p95_ms": _percentile(render_cpu_samples, 0.95),
		"render_gpu_p95_ms": _percentile(render_gpu_samples, 0.95),
		"draw_calls": _percentile(draw_call_samples, 0.50),
	}
	print("CROWD_RESULT ", JSON.stringify(result))
	get_tree().quit()


static func _percentile(values: PackedFloat64Array, percentile: float) -> Variant:
	if values.is_empty():
		return null
	values.sort()
	return values[ceili(percentile * values.size()) - 1]


static func _option(args: PackedStringArray, flag: String, fallback: int) -> int:
	var index := args.find(flag)
	if index < 0:
		return fallback
	if index + 1 >= args.size() or not args[index + 1].is_valid_int():
		return -1
	return int(args[index + 1])
