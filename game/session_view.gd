extends Node3D

const Weapon = preload("res://game/weapon.gd")
const Motor = preload("res://game/motor.gd")
const Arena = preload("res://game/arena.gd")
const CombatArt = preload("res://game/combat_art.gd")
const MobArt = preload("res://game/mob_art.gd")
const MobRagdoll = preload("res://game/mob_ragdoll.gd")
const HollowArt = preload("res://game/hollow_art.gd")
const FortressMobArt = preload("res://game/maps/fortress/mob_art.gd")
const EnemyModels = preload("res://game/maps/parish/enemy_models.gd")
const ArenaAudio = preload("res://game/arena_audio.gd")
const Inventory = preload("res://game/inventory.gd")
const AmmoArt = preload("res://game/ammo_art.gd")
const HalfLife = preload("res://game/half_life.gd")

const TICKS_PER_SECOND := 60.0
const INTERPOLATION_TICKS := 6.0
const CORPSE_FALL_SECONDS := 0.52
const STEP_CAMERA_SECONDS := 0.05
const DAMAGE_PEAK_SECONDS := 0.045
const HITMARK_SHADER = preload("res://game/hitmark.gdshader")
# Leave the descending camera below the top of the crouched hull.
const STEP_CAMERA_HEADROOM := 0.17

var frames: Array[Array] = []
var clock := -1.0
var actors := {}
var weapons: Dictionary[int, Weapon] = {}
var mobs: Dictionary[int, MobArt] = {}
var ragdolls: Dictionary[int, MobRagdoll] = {}
var enemy_models: EnemyModels
var fortress_models: Dictionary[String, PackedScene] = {}
var seen_shot := {}
var projectiles := {}
var projectile_samples := {}
var projectile_ends := {}
var traces := {}
var hitmark_nodes := {}
var hitmark_mesh := QuadMesh.new()
var pickup_models: Dictionary[int, Node3D] = {}
var audio: ArenaAudio
var half_life: HalfLife
var local_position := Vector3.ZERO
var local_velocity := Vector3.ZERO
var local_grounded := false
var local_on_pad := false
var local_life := -1
var local_health := 0
var step_camera_offset := 0.0
var bob_phase := 0.0
var bob_weight := 0.0
var strafe_lean := 0.0
var jump_time := 1.0
var land_time := 1.0
var land_strength := 0.0
var damage_time := 1.0
var damage_angles := Vector2.ZERO
var damage_strength := 0.0
var capture_markers: Array[Label3D] = []
var extraction_markers: Array[Label3D] = []
var objective_labels_visible := false
var displayed_mission: Arena.CarmickMission
var debug_mobs := OS.is_debug_build() and OS.get_environment("DHGP2_DEBUG_MOBS") == "1"


func _ready() -> void:
	audio = ArenaAudio.new()
	add_child(audio)
	var dark_souls := EnemyModels.new()
	if dark_souls.archive.open(EnemyModels.Archive.find_install(Arena.Parish.configured_path)):
		enemy_models = dark_souls
	var material := ShaderMaterial.new()
	material.shader = HITMARK_SHADER
	hitmark_mesh.size = Vector2.ONE
	hitmark_mesh.material = material


func set_half_life(pack: HalfLife) -> void:
	if half_life == pack:
		return
	half_life = pack
	audio.half_life = pack
	for id in weapons:
		if id > 0:
			weapons[id].set_half_life(pack)
	_prune(pickup_models, {})


func begin_local_motion(motor: Motor) -> void:
	local_position = motor.position
	local_velocity = motor.velocity
	local_grounded = motor.grounded
	local_on_pad = motor.on_pad


func sample_local_motion(motor: Motor, life: int, health: int, damage_from: Vector3, yaw: float) -> void:
	if life != local_life:
		local_health = health
		damage_time = 1.0
	if health < local_health:
		var incoming := damage_from.rotated(Vector3.UP, -yaw)
		damage_strength = clampf(float(local_health - health) / 32.0, 0.25, 1.0)
		var pitch_kick := 1.8 if incoming.is_zero_approx() else -incoming.z * 1.8 + 0.6
		damage_angles = Vector2(pitch_kick, incoming.x * 3.2) * damage_strength
		damage_time = 0.0
	local_health = health

	if life != local_life or health <= 0:
		audio.forget_actor(0)
		local_life = life
		step_camera_offset = 0.0
		bob_phase = 0.0
		bob_weight = 0.0
		strafe_lean = 0.0
		jump_time = 1.0
		land_time = 1.0
		return

	if local_grounded and motor.grounded:
		var travel := motor.position - local_position
		audio.step(0, travel, Motor.horizontal(motor.velocity).length(), motor.crouched, motor.position)
		# Subtract the vertical travel accounted for by the floor's slope.
		var rise := travel.dot(motor.ground_normal) / motor.ground_normal.y
		if absf(rise) > 0.05 and absf(rise) <= Motor.STEP_HEIGHT:
			step_camera_offset = clampf(step_camera_offset - rise, -Motor.STEP_HEIGHT, STEP_CAMERA_HEADROOM)
	else:
		audio.forget_actor(0)
	if motor.grounded and not local_grounded:
		var impact_speed := -(local_velocity + Vector3.DOWN * Motor.GRAVITY * Motor.DT).dot(motor.ground_normal)
		if impact_speed > 2.5 and land_time > 0.12:
			land_strength = clampf((impact_speed - 2.5) / 9.0, 0.0, 1.0)
			land_time = 0.0
	elif not motor.grounded and motor.velocity.y - local_velocity.y > Motor.JUMP_SPEED * 0.65 and (
			local_grounded or (motor.on_pad and not local_on_pad)) and jump_time > 0.10:
		jump_time = 0.0


func local_camera_motion(motor: Motor, yaw: float, delta: float, weight: float, jump_scale: float, land_scale: float) -> Vector3:
	step_camera_offset *= exp(-delta / STEP_CAMERA_SECONDS)
	var velocity := Motor.horizontal(motor.velocity)
	var speed := velocity.length()
	var gait := clampf(speed / Motor.SPRINT_SPEED, 0.0, 1.0)
	var walk_gait := Motor.WALK_SPEED / Motor.SPRINT_SPEED
	# Give sprinting a quicker stride with only a small increase in bob amplitude.
	var amplitude := minf(gait, walk_gait) + maxf(gait - walk_gait, 0.0) * 0.2
	var target := amplitude * (0.65 if motor.crouched else 1.0) if motor.grounded else 0.0
	var blend := 1.0 - exp(-delta * 18.0)
	bob_weight = lerpf(bob_weight, target, blend)
	if motor.grounded and speed > 0.1:
		bob_phase = fposmod(bob_phase + lerpf(0.8, 1.85, gait) * TAU * delta, TAU)
	var lateral := velocity.dot(Vector3.RIGHT.rotated(Vector3.UP, yaw))
	var lean := clampf(lateral / Motor.SPRINT_SPEED, -1.0, 1.0)
	strafe_lean = lerpf(strafe_lean, lean * (1.0 if motor.grounded else 0.25), blend)

	jump_time = _advance_pulse(jump_time, delta, 0.045)
	land_time = _advance_pulse(land_time, delta, 0.055)
	var lift := _camera_pulse(jump_time, 0.045, 0.18) * jump_scale
	var land := _camera_pulse(land_time, 0.055, 0.27) * land_strength * land_scale
	var flinch := _camera_pulse(damage_time, DAMAGE_PEAK_SECONDS, 0.28) * damage_angles
	var stride := cos(bob_phase * 2.0) * bob_weight
	var height := stride * 0.041 + lift * 0.034 - land * 0.13
	var pitch_degrees := stride * 0.55 + lift * 1.25 - land * 1.9 + flinch.x
	var roll_degrees := sin(bob_phase) * bob_weight * 0.9 - strafe_lean * 0.9 + flinch.y
	return Vector3(minf(step_camera_offset + height * weight, STEP_CAMERA_HEADROOM),
		deg_to_rad(pitch_degrees) * weight, deg_to_rad(roll_degrees) * weight)


func advance_damage_flash(delta: float) -> float:
	damage_time = _advance_pulse(damage_time, delta, DAMAGE_PEAK_SECONDS)
	return _camera_pulse(damage_time, DAMAGE_PEAK_SECONDS, 0.21) * damage_strength


static func _camera_pulse(time: float, peak: float, end: float) -> float:
	return smoothstep(0.0, peak, time) * (1.0 - smoothstep(peak, end, time))


static func _advance_pulse(time: float, delta: float, peak: float) -> float:
	# A long frame can contain both the impact and the start of its recovery.
	return minf(delta, peak) if time == 0.0 else minf(time + delta, 1.0)


func show_capture_points(mission: Arena.CarmickMission, state: Dictionary) -> void:
	if displayed_mission != mission:
		for marker in capture_markers:
			marker.free()
		capture_markers.clear()
		displayed_mission = mission
	if not mission:
		return
	if capture_markers.is_empty():
		for point: Marker3D in mission.capture_points.get_children():
			var capture_pad := CylinderMesh.new()
			capture_pad.top_radius = Arena.CarmickMission.CAPTURE_RADIUS
			capture_pad.bottom_radius = capture_pad.top_radius
			capture_pad.height = 0.04
			capture_markers.append(_objective_marker(point.global_position, capture_pad,
				Color("#72dafa"), mission.use_point_names))
	var points: Dictionary = state["points"]
	for index in capture_markers.size():
		var marker := capture_markers[index]
		marker.visible = points.has(index)
		if marker.visible:
			var title := "Capture %02d" % (index + 1)
			if mission.use_point_names:
				title = mission.capture_points.get_child(index).name.capitalize()
			if mission.use_point_names and points[index] == 0:
				marker.text = title
			else:
				marker.text = "%s  ·  %d%%" % [title, points[index] * 100.0 / Arena.CarmickMission.CAPTURE_TICKS]


func show_extractions(mission: Arena.CarmickMission, state: Dictionary) -> void:
	var missions: Array[Arena.CarmickMission] = [mission]
	var states: Array = [state]
	var regional := mission is Arena.FortressMission
	if regional:
		missions = mission.regions
		states = state["regions"]
	if extraction_markers.is_empty():
		var pad := BoxMesh.new()
		var width := Arena.CarmickMission.EXTRACTION_HALF_WIDTH * 2.0
		pad.size = Vector3(width, 0.04, width)
		for region in missions:
			extraction_markers.append(_objective_marker(region.extraction.global_position, pad,
				Color("#aaf288"), region.use_point_names))
	for index in extraction_markers.size():
		var marker := extraction_markers[index]
		var objective: Dictionary = states[index]
		marker.visible = objective["phase"] == Arena.CarmickMission.Phase.EXTRACTION
		if marker.visible:
			var title := "%s Extraction" % missions[index].name.capitalize() if regional else "Extraction"
			marker.text = "%s  ·  %d%%" % [title, objective["extraction"] * 100.0 / Arena.CarmickMission.EXTRACTION_TICKS]


func _objective_marker(at: Vector3, pad: Mesh, color: Color, named_site: bool) -> Label3D:
	var label := Label3D.new()
	label.position = to_local(at + Vector3.UP * 2.1)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.ignore_occlusion_culling = true
	label.font_size = 40
	# Named sites can be over 100 m apart. Keep names legible at any range.
	label.fixed_size = named_site
	label.pixel_size = 0.00085 if named_site else 0.016
	label.modulate = color
	_set_objective_label_alpha(label)
	add_child(label)
	var surface := _mesh(pad, Color(color, 0.24), label, true)
	surface.position.y = -2.07
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	(surface.material_override as StandardMaterial3D).transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return label


func set_objective_labels_visible(show_labels: bool) -> void:
	objective_labels_visible = show_labels
	for marker in capture_markers:
		_set_objective_label_alpha(marker)
	for marker in extraction_markers:
		_set_objective_label_alpha(marker)


func _set_objective_label_alpha(label: Label3D) -> void:
	# The floor zone is a child mesh with its own material.
	label.modulate.a = float(objective_labels_visible)
	label.outline_modulate.a = label.modulate.a


func _mob_art(actor: Node3D, ranged: bool, npc_template := 0) -> MobArt:
	var model_name: String = Arena.Fortress.Population.MODELS.get(npc_template, "")
	if not model_name.is_empty():
		if not fortress_models.has(model_name):
			fortress_models[model_name] = FortressMobArt.load_model(model_name)
		if fortress_models[model_name]:
			var fortress_mob := FortressMobArt.new()
			actor.add_child(fortress_mob)
			fortress_mob.attach(fortress_models[model_name].instantiate(), ranged)
			return fortress_mob
	if enemy_models:
		var model := enemy_models.instantiate(ranged)
		if model:
			var hollow := HollowArt.new()
			actor.add_child(hollow)
			hollow.attach(model, ranged)
			return hollow
	var mob := MobArt.new()
	actor.add_child(mob)
	if mob.equip(ranged):
		return mob
	mob.queue_free()
	return null


func push(tick: int, own: int, roster: Dictionary, rows: Dictionary, shots: Dictionary, beams: Dictionary) -> void:
	var poses := {}
	for id in rows:
		if id == own:
			continue
		var row: Array = rows[id]
		var kind: int = roster[id] if roster.has(id) else row[10]
		if not actors.has(id):
			var color: Color = [Color("#3399fa"), Color("#e84b31"), Color("#ff883d")][kind]
			var hull := BoxMesh.new()
			hull.size = Vector3(Motor.BODY_WIDTH, Motor.STANDING_HEIGHT, Motor.BODY_WIDTH)
			var actor := Node3D.new()
			actor.hide()
			add_child(actor)
			var shape := _mesh(hull, color, actor)
			shape.name = "Hull"
			var face := BoxMesh.new()
			face.size = Vector3(0.38, 0.16, 0.06)
			var marker := _mesh(face, Color("#e0e7ed"), shape)
			marker.position = Vector3(0, Motor.STANDING_HEIGHT * 0.5 - 0.25, -0.36)
			actors[id] = actor
			var held := Weapon.new()
			held.position = Motor.EYE
			actor.add_child(held)
			if kind == Arena.Kind.PLAYER:
				held.set_half_life(half_life)
			weapons[id] = held
			if kind != Arena.Kind.PLAYER:
				if debug_mobs:
					var tint := Color("#ffb64a") if kind == Arena.Kind.RANGED_AI else Color("#48d9ff")
					var overlay := _mesh(hull, Color(tint, 0.32), actor, true)
					overlay.name = "DebugMobHull"
					overlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					var draw := overlay.material_override as StandardMaterial3D
					draw.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
					draw.no_depth_test = true
				var template: int = row[15] if row.size() > 15 else 0
				var mob := _mob_art(actor, kind == Arena.Kind.RANGED_AI, template)
				if mob:
					mobs[id] = mob
					shape.hide()
					held.hide()
		var crouch := float(bool(int(row[0][3]) & Motor.CROUCH_STATE))
		var speed := Motor.horizontal(row[0][1]).length()
		var grounded := bool(int(row[0][3]) & Motor.GROUNDED_STATE)
		var stagger_until: int = row[16] if kind != Arena.Kind.PLAYER and row.size() > 16 else 0
		poses[id] = [row[0][0], row[1], row[2], crouch, row[3] > 0, row[5], row[4], row[6], speed, row[7],
			stagger_until, grounded, kind != Arena.Kind.PLAYER, row[11], row[13], row[14]]
	for id in actors:
		if not poses.has(id):
			weapons.erase(id)
			ragdolls.erase(id)
			mobs.erase(id)
			seen_shot.erase(id)
			audio.forget_actor(id)
	_prune(actors, poses)

	for id in shots:
		projectile_samples[id] = [tick, shots[id]]
		if not projectiles.has(id):
			var shot: Array = shots[id]
			var is_arrow: bool = shot[4] == Arena.Attack.BOW
			var model := CombatArt.instantiate("arrow") if is_arrow else null
			if model:
				add_child(model)
				model.hide()
				var direction: Vector3 = shot[3]
				if not direction.is_zero_approx():
					model.basis = Basis.looking_at(direction, Vector3.FORWARD if absf(direction.y) > 0.99 else Vector3.UP)
				projectiles[id] = model
			elif is_arrow:
				var sphere := SphereMesh.new()
				sphere.radius = Arena.ARROW_RADIUS
				sphere.height = Arena.ARROW_RADIUS * 2.0
				projectiles[id] = _mesh(sphere, Weapon.PROJECTILE_COLOR, null, true)
			elif shot[4] == Arena.Attack.CROSSBOW:
				projectiles[id] = _crossbow_projectile(shot[3])
			else:
				var streak := BoxMesh.new()
				streak.size = Vector3(0.015, 0.015, 0.24)
				projectiles[id] = _mesh(streak, Weapon.TRACER_COLOR, null, true)
	for id in projectiles:
		if not shots.has(id) and not projectile_ends.has(id):
			projectile_ends[id] = tick

	for id in beams:
		if traces.has(id):
			continue
		var beam: Array = beams[id]
		var start: Vector3 = beam[0]
		var end: Vector3 = beam[1]
		if beam[3] == Arena.Attack.CROSSBOW:
			# A point-blank shot may hit before its first in-flight snapshot.
			var projectile: Node3D
			if not projectiles.has(id):
				projectile = _crossbow_projectile(start.direction_to(end))
				projectile.position = end
			traces[id] = projectile
			continue
		if start.distance_squared_to(end) < 0.0001:
			continue
		var line := BoxMesh.new()
		line.size = Vector3(0.025, 0.025, start.distance_to(end))
		var tint := Weapon.PROJECTILE_COLOR if beam[3] == Arena.Attack.BOW else Weapon.TRACER_COLOR
		var shape := _mesh(line, tint, null, true)
		shape.position = (start + end) / 2.0
		shape.look_at(end, Vector3.FORWARD if absf((end - start).normalized().y) > 0.99 else Vector3.UP)
		traces[id] = shape
	_prune(traces, beams)

	frames.append([tick, poses, shots, {}])
	if frames.size() > 32:
		frames.pop_front()
	if clock < 0.0:
		clock = tick - INTERPOLATION_TICKS


func _process(delta: float) -> void:
	if frames.is_empty():
		return
	var newest: int = frames.back()[0]
	var target := newest - INTERPOLATION_TICKS
	if absf(clock - target) > 18.0:
		clock = target
	clock = minf(newest, clock + delta * (TICKS_PER_SECOND + clampf((target - clock) * 3.0, -15.0, 15.0)))
	audio.play_pending(clock)
	for mark: MeshInstance3D in hitmark_nodes.values():
		if not mark.visible and clock >= int(mark.get_meta("impact_tick")):
			mark.show()
	while frames.size() > 2 and frames[1][0] <= clock:
		frames.pop_front()
	var first: Array = frames[0]
	var second: Array = frames[1] if frames.size() > 1 else first
	var weight := clampf((clock - first[0]) / maxf(second[0] - first[0], 1.0), 0.0, 1.0)
	for id in first[3]:
		if pickup_models.has(id):
			var start: Transform3D = first[3][id]
			pickup_models[id].transform = start.interpolate_with(second[3].get(id, start), weight)
	for id in actors:
		var actor: Node3D = actors[id]
		var a: Array = first[1].get(id, [])
		var b: Array = second[1].get(id, a)
		# Lifetimes switch at the snapshot boundary, including when all death
		# snapshots were lost. Preserve the old corpse until the new life begins.
		if weight >= 1.0:
			a = b
		elif a.is_empty() or not a[4] or not b[4] or a[5] != b[5]:
			b = a
		actor.visible = not a.is_empty() and (a[4] or not a[9].is_empty())
		if ragdolls.has(id) and (not actor.visible or a[4] or a[5] != ragdolls[id].life):
			ragdolls[id].queue_free()
			ragdolls.erase(id)
			if mobs.has(id):
				mobs[id].skeleton.reset_bone_poses()
				mobs[id].life = -1
		if not actor.visible:
			audio.forget_actor(id)
			continue
		var body_position: Vector3 = a[0].lerp(b[0], weight)
		actor.rotation.y = lerp_angle(a[1], b[1], weight)
		var crouch := lerpf(a[3], b[3], weight)
		if debug_mobs:
			var overlay := actor.get_node_or_null("DebugMobHull") as MeshInstance3D
			if overlay:
				overlay.visible = a[4]
		if not a[4]:
			audio.forget_actor(id)
			var death: Array = a[9]
			if a[12]:
				actor.position = body_position
				if mobs.get(id) is FortressMobArt:
					actor.position.y = death[1] + Motor.STANDING_HEIGHT * 0.5
					mobs[id].present_death(maxf(0.0, (clock - death[0]) * Motor.DT))
					continue
				if not ragdolls.has(id):
					var mob := mobs.get(id) as MobArt
					if mob and mob.life != a[5]:
						mob.present(0.0, 0.0, crouch, a[5], -1, clock, -1.0)
						mob.player.advance(0.0)
					weapons[id].hide()
					var ragdoll := MobRagdoll.new()
					actor.add_child(ragdoll)
					ragdoll.start(mob, actor.get_node("Hull"), a[5], death[2])
					ragdolls[id] = ragdoll
				ragdolls[id].update_pose()
				continue
			var elapsed := maxf(0.0, (clock - death[0]) / TICKS_PER_SECOND)
			var progress := smoothstep(0.0, CORPSE_FALL_SECONDS, elapsed)
			actor.position = body_position
			actor.position.y = lerpf(body_position.y, death[1] + Motor.STANDING_HEIGHT * 0.5, progress)
			_present_corpse(id, actor, crouch, progress)
			continue
		actor.position = body_position
		var speed := lerpf(a[8], b[8], weight)
		var stagger_until: int = a[10]
		if b[10] > stagger_until and clock >= b[10] - Arena.Mob.STAGGER_TICKS:
			stagger_until = b[10]
		var stagger_start := stagger_until - Arena.Mob.STAGGER_TICKS
		var staggered := stagger_until > 0 and clock >= stagger_start and clock < stagger_until
		var stagger_elapsed := (clock - stagger_start) * Motor.DT
		audio.remote_step(id, body_position, a[5], a[11], 0.0 if staggered else speed, crouch > 0.5, a[12])
		if mobs.has(id):
			var mob: MobArt = mobs[id]
			if staggered:
				mob.present_stagger(delta, stagger_elapsed, a[5])
				continue
			mob.rotation.x = 0.0
			var windup_until: int = a[13]
			var shot_tick: int = a[7]
			# Contact can fall between the two snapshots. Switch at the exact
			# tick so the arrow leaves the hand when the projectile appears.
			if b[7] > shot_tick and b[7] <= clock:
				shot_tick = b[7]
				windup_until = 0
			if shot_tick < stagger_until:
				shot_tick = -1
			var windup_progress := -1.0
			if windup_until > 0:
				var duration := Arena.BOW_WINDUP_TICKS if mob.ranged else Arena.Mob.WINDUP_TICKS
				windup_progress = clampf(1.0 - (windup_until - clock) / duration, 0.0, 1.0)
			mob.present(delta, speed, crouch, a[5], shot_tick, clock, windup_progress)
		else:
			var held: Weapon = weapons.get(id)
			if held:
				held.visible = a[6] != Arena.Attack.NONE
				held.select(a[6])
				# A shotgun deadline can roll straight into another insertion.
				held.set_reloading(a[14] > 0 and (a[6] == Arena.Attack.SHOTGUN or a[14] > clock))
				held.rotation.x = lerpf(a[2], b[2], weight)
				held.position.y = Motor.EYE.y - crouch * Motor.EYE_DROP
				if a[7] >= 0 and a[7] != seen_shot.get(id, -1) and a[7] <= clock:
					seen_shot[id] = a[7]
					if a[7] >= stagger_until and clock - a[7] < 12.0 and a[15] == a[6]:
						held.play_attack(a[15])
			var hull := actor.get_node("Hull") as MeshInstance3D
			hull.rotation = Vector3(MobArt.stagger_angle(stagger_elapsed) if staggered else 0.0, 0.0, 0.0)
			hull.scale.y = 1.0 - crouch * Motor.HEIGHT_CHANGE / Motor.STANDING_HEIGHT
			hull.position.y = -crouch * Motor.HEIGHT_CHANGE * 0.5
	for id in projectiles.keys():
		var projectile: Node3D = projectiles[id]
		if projectile_ends.has(id) and projectile_ends[id] <= clock:
			projectile.queue_free()
			projectiles.erase(id)
			projectile_samples.erase(id)
			projectile_ends.erase(id)
			continue
		var latest: Array = projectile_samples[id][1]
		var born: int = latest[2]
		var direction: Vector3 = latest[3]
		if not direction.is_zero_approx():
			projectile.basis = Basis.looking_at(direction, Vector3.FORWARD if absf(direction.y) > 0.99 else Vector3.UP)
		projectile.visible = clock >= born
		if not projectile.visible:
			projectile.position = latest[1]
		elif first[2].has(id):
			var a: Array = first[2][id]
			var b: Array = second[2].get(id, a)
			projectile.position = a[0].lerp(b[0], weight)
		else:
			# The first received sample may be several ticks past the muzzle.
			var sample: Array = second[2].get(id, latest)
			var sample_tick: int = second[0] if second[2].has(id) else projectile_samples[id][0]
			var flight := clampf((clock - born) / maxf(sample_tick - born, 1.0), 0.0, 1.0)
			projectile.position = sample[1].lerp(sample[0], flight)


func _present_corpse(id: int, actor: Node3D, crouch: float, progress: float) -> void:
	if weapons.has(id):
		weapons[id].hide()
	var hull := actor.get_node("Hull") as MeshInstance3D
	var angle := PI * 0.5 * progress
	var height := Motor.STANDING_HEIGHT - crouch * Motor.HEIGHT_CHANGE
	hull.scale.y = height / Motor.STANDING_HEIGHT
	hull.rotation.x = angle
	# The box tips from its feet and rests on its back above the floor.
	hull.position = Vector3(0.0,
		-Motor.STANDING_HEIGHT * 0.5 + height * 0.5 * cos(angle) + Motor.BODY_WIDTH * 0.5 * sin(angle),
		height * 0.5 * sin(angle))


func _prune(nodes: Dictionary, present: Dictionary) -> void:
	for id in nodes.keys():
		if not present.has(id):
			if nodes[id]:
				nodes[id].queue_free()
			nodes.erase(id)


func show_hitmarks(marks: Dictionary) -> void:
	_prune(hitmark_nodes, marks)
	for id in marks:
		if hitmark_nodes.has(id):
			continue
		var impact: Array = marks[id]
		var normal: Vector3 = impact[1]
		var up := Vector3.RIGHT if absf(normal.y) > 0.99 else Vector3.UP
		var mark := MeshInstance3D.new()
		mark.name = "Hitmark"
		mark.mesh = hitmark_mesh
		mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var size := 0.14 if impact[2] == Arena.Attack.MELEE else (0.08 if impact[2] == Arena.Attack.SHOTGUN else 0.11)
		mark.basis = Basis.looking_at(-normal, up).rotated(normal, float(id % 13) * 0.48).scaled(Vector3.ONE * size)
		mark.position = impact[0] + normal * 0.003
		mark.set_meta("impact_tick", impact[3])
		mark.visible = clock >= impact[3]
		add_child(mark)
		hitmark_nodes[id] = mark


func show_pickups(items: Dictionary) -> void:
	_prune(pickup_models, items)
	for id in items:
		var pickup: Array = items[id]
		var model := pickup_models.get(id) as Node3D
		var fresh := model == null
		if fresh:
			model = Node3D.new()
			add_child(model)
			pickup_models[id] = model
		if pickup.size() > 3:
			var pose := Transform3D(Basis(pickup[3]), pickup[0])
			if not frames.is_empty():
				frames.back()[3][id] = pose
			if fresh or frames.is_empty():
				model.transform = pose
		if not fresh:
			continue
		model.position = pickup[0]
		if half_life:
			var item := half_life.pickup(pickup[1], Arena.PICKUP_HEIGHT)
			if item:
				model.add_child(item)
				continue
		var weapon := Inventory.weapon_type(pickup[1])
		if weapon:
			_dropped_weapon(model, weapon)
			continue
		var medkit: bool = pickup[1] == Inventory.MEDKIT
		var color: Color = AmmoArt.MEDKIT_COLOR if medkit else AmmoArt.COLORS[pickup[1]]
		var box := BoxMesh.new()
		box.size = Arena.BOX_SIZE
		_mesh(box, color.darkened(0.60), model)
		var lid := BoxMesh.new()
		lid.size = Vector3(0.44, 0.035, 0.28)
		_mesh(lid, color, model).position.y = 0.08
		if medkit:
			for extent in [Vector3(0.17, 0.012, 0.057), Vector3(0.057, 0.012, 0.17)]:
				var arm := BoxMesh.new()
				arm.size = extent
				_mesh(arm, Color.WHITE, model).position.y = 0.103
			continue
		var icon := Sprite3D.new()
		icon.texture = AmmoArt.ICONS[pickup[1]]
		icon.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		icon.pixel_size = 0.003
		icon.position.y = 0.21
		model.add_child(icon)


func _dropped_weapon(parent: Node3D, slot: int) -> void:
	var gun := Weapon.new()
	parent.add_child(gun)
	gun.select(slot)
	gun.rotation.z = PI / 2.0
	# Center the visible geometry, including the bundled and placeholder models.
	var bounds := AABB()
	for part: MeshInstance3D in gun.find_children("*", "MeshInstance3D", true, false):
		if part.is_visible_in_tree():
			var box := parent.global_transform.affine_inverse() * part.global_transform * part.get_aabb()
			bounds = bounds.merge(box) if bounds.has_volume() else box
	gun.position = -Vector3(bounds.get_center().x, bounds.position.y + Arena.PICKUP_HEIGHT, bounds.get_center().z)


func _crossbow_projectile(direction: Vector3) -> Node3D:
	var bolt := half_life.bolt() if half_life else null
	if bolt:
		if not direction.is_zero_approx():
			bolt.basis = Basis.looking_at(direction, Vector3.FORWARD if absf(direction.y) > 0.99 else Vector3.UP)
		add_child(bolt)
		return bolt
	var sphere := SphereMesh.new()
	sphere.radius = Arena.CROSSBOW_RADIUS
	sphere.height = Arena.CROSSBOW_RADIUS * 2.0
	sphere.radial_segments = 16
	sphere.rings = 8
	var ball := _mesh(sphere, Color("#a3a3a3"))
	ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return ball


func _mesh(mesh: Mesh, tint: Color, parent: Node3D = null, unlit := false) -> MeshInstance3D:
	var render := MeshInstance3D.new()
	var material := StandardMaterial3D.new()
	material.albedo_color = tint
	if unlit:
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	render.mesh = mesh
	render.material_override = material
	if parent:
		parent.add_child(render)
	else:
		add_child(render)
	return render
